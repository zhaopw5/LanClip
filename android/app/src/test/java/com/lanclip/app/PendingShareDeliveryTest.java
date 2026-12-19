package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import com.lanclip.app.ShareDeliveryEngine.ImagePreparer;
import com.lanclip.app.ShareDeliveryEngine.PrepareFailure;
import com.lanclip.app.ShareDeliveryEngine.PreparedImage;

import org.junit.After;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;

/**
 * JVM regression tests for Phase 07-R1-2: an old pending share must never be delivered to another
 * computer. Two loopback-only fake protocol-v1 servers (A, B) + a deterministic UI executor +
 * controllable gates for image preparation / HTTP responses cover the race windows without any
 * device, real clipboard or internet access.
 */
public class PendingShareDeliveryTest {

    private static final String TOK_A = "fake-token-A";
    private static final String TOK_B = "fake-token-B";

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    private FakeClipServer serverA;
    private FakeClipServer serverB;
    private InMemoryShareStore store;
    private ManualUiExecutor ui;
    private File pendingDir;
    private PairingBinding bindingA;
    private PairingBinding bindingB;
    private Harness h;

    @Before
    public void setUp() throws Exception {
        serverA = new FakeClipServer("A", TOK_A);
        serverB = new FakeClipServer("B", TOK_B);
        store = new InMemoryShareStore();
        ui = new ManualUiExecutor();
        pendingDir = tmp.newFolder("pending");
        bindingA = new PairingBinding(PairingBinding.receiverIdFor("127.0.0.1", serverA.port()), "sessA");
        bindingB = new PairingBinding(PairingBinding.receiverIdFor("127.0.0.1", serverB.port()), "sessB");
        h = new Harness(store, ui);
    }

    @After
    public void tearDown() {
        try {
            h.close();
        } finally {
            serverA.close();
            serverB.close();
        }
    }

    // ------------------------------------------------------------------ helpers

    private static final class Prompt {
        final PendingShare pending;
        final PendingSharePolicy.AutoDecision reason;

        Prompt(PendingShare pending, PendingSharePolicy.AutoDecision reason) {
            this.pending = pending;
            this.reason = reason;
        }
    }

    private static final class Failure {
        final ApiException error;
        final String kind;
        final String sourceTag;
        final boolean pending;

        Failure(ApiException error, String kind, String sourceTag, boolean pending) {
            this.error = error;
            this.kind = kind;
            this.sourceTag = sourceTag;
            this.pending = pending;
        }
    }

    private final class Harness implements ShareDeliveryEngine.Listener {
        final InMemoryShareStore store;
        final ManualUiExecutor ui;
        final List<ShareDeliveryEngine> engines = new ArrayList<>();
        final List<PairingBinding> snapshots = Collections.synchronizedList(new ArrayList<PairingBinding>());
        final List<Clip> history = new ArrayList<>();
        final List<Clip> successes = new ArrayList<>();
        final List<Failure> failures = new ArrayList<>();
        final List<String> localFailures = new ArrayList<>();
        final List<PairingBinding> unauthorized = new ArrayList<>();
        final List<Prompt> prompts = new ArrayList<>();
        final List<String> started = new ArrayList<>();
        int discarded;

        Harness(InMemoryShareStore store, ManualUiExecutor ui) {
            this.store = store;
            this.ui = ui;
        }

        ShareDeliveryEngine newEngine() {
            return newEngine(new ImagePreparer() {
                @Override
                public PreparedImage prepare(byte[] raw, String sourceTag) {
                    return new PreparedImage(raw, "image/png", 2, 2);
                }
            }, (host, port, token) -> new ApiClient(host, port, token, 250));
        }

        ShareDeliveryEngine newEngine(ImagePreparer preparer) {
            return newEngine(preparer, (host, port, token) -> new ApiClient(host, port, token, 250));
        }

        ShareDeliveryEngine newEngine(ImagePreparer preparer, ShareDeliveryEngine.ClientFactory clients) {
            ShareDeliveryEngine engine = new ShareDeliveryEngine(store, this::snapshot, preparer,
                    Executors.newSingleThreadExecutor(), ui, pendingDir, clients, this);
            engines.add(engine);
            return engine;
        }

        DeliveryCredentials snapshot(PairingBinding binding) {
            snapshots.add(binding);
            if (binding.equals(bindingA)) {
                return new DeliveryCredentials(binding, "127.0.0.1", serverA.port(), TOK_A);
            }
            if (binding.equals(bindingB)) {
                return new DeliveryCredentials(binding, "127.0.0.1", serverB.port(), TOK_B);
            }
            return null;
        }

        @Override
        public void onSendStarted(String kind, String sourceTag, boolean pending) {
            started.add(kind + "|" + sourceTag + "|" + pending);
        }

        @Override
        public void onSendSuccess(Clip clip, String kind, String sourceTag) {
            successes.add(clip);
            history.add(clip);
        }

        @Override
        public void onSendFailure(ApiException error, String kind, String sourceTag, boolean pending) {
            failures.add(new Failure(error, kind, sourceTag, pending));
        }

        @Override
        public void onLocalFailure(String messageKey, String kind, String sourceTag) {
            localFailures.add(messageKey);
        }

        @Override
        public void onUnauthorized(PairingBinding binding) {
            unauthorized.add(binding);
            // Mirrors ForegroundSession.reportUnauthorized(binding): only the exact current pairing
            // may be cleared; a stale binding must be ignored by the session as well.
            if (binding != null && binding.equals(store.currentBinding())) {
                store.setBinding(null);
                history.clear();
            }
        }

        @Override
        public void onPendingPrompt(PendingShare pending, PendingSharePolicy.AutoDecision reason) {
            prompts.add(new Prompt(pending, reason));
        }

        @Override
        public void onPendingDiscarded() {
            discarded++;
        }

        void pairTo(PairingBinding binding, boolean bindFirstShare) {
            store.setBinding(binding);
            if (bindFirstShare) {
                PendingShare p = store.readPendingShare();
                PendingShare bound = PendingSharePolicy.bindFirstShareOnPairing(p, binding);
                if (bound != null && !bound.equals(p)) {
                    store.writePendingShare(bound);
                }
            }
        }

        void switchTo(PairingBinding binding) {
            store.setBinding(null);
            history.clear();
            store.setBinding(binding);
        }

        void close() {
            for (ShareDeliveryEngine engine : engines) {
                engine.dispose();
            }
            engines.clear();
        }
    }

    private void writeOwnedImage(String name, byte[] bytes) throws IOException {
        File file = new File(pendingDir, name);
        try (FileOutputStream out = new FileOutputStream(file, false)) {
            out.write(bytes);
        }
    }

    private String stashFirstShareImage(byte[] bytes) throws IOException {
        writeOwnedImage("share_image.raw", bytes);
        String path = new File(pendingDir, "share_image.raw").getAbsolutePath();
        store.writePendingShare(PendingShare.firstShareImage(path));
        return path;
    }

    private static boolean waitUntil(BooleanSupplier condition, long timeoutMs) {
        long deadline = System.currentTimeMillis() + timeoutMs;
        while (System.currentTimeMillis() < deadline) {
            if (condition.getAsBoolean()) {
                return true;
            }
            try {
                Thread.sleep(10L);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return condition.getAsBoolean();
            }
        }
        return condition.getAsBoolean();
    }

    /** Wait until either the expected prompt appears or a (buggy) request reaches B, then settle. */
    private void waitForPromptOrPostB() {
        waitUntil(() -> !h.prompts.isEmpty() || serverB.postCount() > 0, 2500);
        try {
            Thread.sleep(120L);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
        h.ui.runAll();
    }

    private static final class GatedPreparer implements ImagePreparer {
        final CountDownLatch entered = new CountDownLatch(1);
        final CountDownLatch release = new CountDownLatch(1);

        @Override
        public PreparedImage prepare(byte[] raw, String sourceTag) throws PrepareFailure {
            entered.countDown();
            try {
                if (!release.await(6, TimeUnit.SECONDS)) {
                    throw new PrepareFailure(PrepareFailure.Reason.DECODE, "gate timeout");
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new PrepareFailure(PrepareFailure.Reason.DECODE, "interrupted");
            }
            return new PreparedImage(raw, "image/png", 2, 2);
        }
    }

    // ------------------------------------------------------------------ headline negative cases

    @Test
    public void textPending401_thenRepairToB_doesNotSendOldTextToB() throws Exception {
        serverA.unauthorized = true;
        store.writePendingShare(PendingShare.firstShareText("A-only-text"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();

        assertTrue("A should receive the first auto-send", waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue("401 callback should arrive", h.ui.awaitAndRun(3000));
        assertTrue("current binding 401 must be reported", h.unauthorized.contains(bindingA));
        assertNull("A pairing is cleared by the 401", store.currentBinding());
        PendingShare after401 = store.readPendingShare();
        assertNotNull("failed pending must be restored for the prompt", after401);
        assertEquals(PendingShare.Attempt.IDLE, after401.attempt);
        assertEquals(bindingA, after401.binding);

        // Re-pair to computer B (fresh session). Entering the clipboard page must NOT auto-send.
        h.pairTo(bindingB, false);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals("B must receive 0 copies of A's old text", 0, serverB.postCount());
        assertTrue("A's old text must not be added to B's history", h.history.isEmpty());
        assertEquals("a stale bound pending must ask, never auto-send", 1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET, h.prompts.get(0).reason);
        assertEquals(bindingA, store.readPendingShare().binding);
        assertEquals(1, serverA.postCount());
    }

    @Test
    public void imagePending401_thenRepairToB_doesNotSendOldImageToB() throws Exception {
        serverA.unauthorized = true;
        byte[] image = "synthetic-A-image".getBytes(StandardCharsets.UTF_8);
        String path = stashFirstShareImage(image);
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();

        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertEquals(image.length, serverA.postsSnapshot().get(0).imageBytes.length);
        assertTrue(h.ui.awaitAndRun(3000));
        assertTrue(h.unauthorized.contains(bindingA));
        PendingShare after401 = store.readPendingShare();
        assertNotNull(after401);
        assertEquals(bindingA, after401.binding);
        assertTrue("pending image content must still be available for the user's decision",
                new File(path).isFile());

        h.pairTo(bindingB, false);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals("B must receive 0 copies of A's old image", 0, serverB.postCount());
        assertTrue(h.history.isEmpty());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET, h.prompts.get(0).reason);
        assertEquals(PendingShare.Attempt.IDLE, store.readPendingShare().attempt);
    }

    @Test
    public void textPendingTimeout_thenManualSwitchToB_doesNotSendOldTextToB() throws Exception {
        serverA.responseGate = new CountDownLatch(1);
        store.writePendingShare(PendingShare.firstShareText("A-timeout-text"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();

        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue("timeout callback should arrive", h.ui.awaitAndRun(4500));
        assertFalse(h.failures.isEmpty());
        assertEquals(ApiException.Kind.TIMEOUT, h.failures.get(0).error.kind);
        PendingShare restored = store.readPendingShare();
        assertNotNull(restored);
        assertEquals(PendingShare.Attempt.IDLE, restored.attempt);
        assertEquals(bindingA, restored.binding);

        // Manual switch to B (user disconnects/re-pairs); the pending record is still bound to A.
        h.switchTo(bindingB);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals("B must receive 0 copies after A timed out", 0, serverB.postCount());
        assertTrue(h.history.isEmpty());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET, h.prompts.get(0).reason);

        // Let A's old handler finish; its late response must not cast the pending to B or add history.
        serverA.responseGate.countDown();
        Thread.sleep(250L);
        h.ui.runAll();
        assertEquals(0, serverB.postCount());
        assertTrue(h.history.isEmpty());
        assertEquals(bindingA, store.readPendingShare().binding);
    }

    @Test
    public void imagePendingTimeout_thenManualSwitchToB_doesNotSendOldImageToB() throws Exception {
        serverA.responseGate = new CountDownLatch(1);
        byte[] image = "synthetic-A-image-timeout".getBytes(StandardCharsets.UTF_8);
        stashFirstShareImage(image);
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();

        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(4500));
        assertFalse(h.failures.isEmpty());
        assertEquals(ApiException.Kind.TIMEOUT, h.failures.get(0).error.kind);
        PendingShare restored = store.readPendingShare();
        assertNotNull(restored);
        assertEquals(PendingShare.Attempt.IDLE, restored.attempt);
        assertEquals(bindingA, restored.binding);

        h.switchTo(bindingB);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals("B must receive 0 copies after A's image timed out", 0, serverB.postCount());
        assertTrue(h.history.isEmpty());
        assertEquals(1, h.prompts.size());

        serverA.responseGate.countDown();
        Thread.sleep(250L);
        h.ui.runAll();
        assertEquals(0, serverB.postCount());
        assertEquals(0, serverA.postsSnapshot().size() - 1); // only the original timed-out attempt
        assertTrue(h.history.isEmpty());
    }

    // ------------------------------------------------------------------ late callbacks / cancellation

    @Test
    public void directImageProcessingSwitchToB_neverReadsBCredentialsOrPostsToB() throws Exception {
        h.pairTo(bindingA, true);
        GatedPreparer preparer = new GatedPreparer();
        ShareDeliveryEngine engineA = h.newEngine(preparer);
        engineA.sendImage(() -> "raw-image".getBytes(StandardCharsets.UTF_8), ShareDeliveryEngine.SOURCE_SHARE);
        assertTrue("worker should reach image preparation", preparer.entered.await(4, TimeUnit.SECONDS));

        // Switch to B while the image is still being prepared on the old worker.
        h.switchTo(bindingB);
        preparer.release.countDown();
        waitUntil(() -> serverB.postCount() > 0 || serverA.postCount() > 0, 900);
        Thread.sleep(200L);
        h.ui.runAll();

        assertEquals("switch during image processing must not POST to A", 0, serverA.postCount());
        assertEquals("switch during image processing must not POST to B", 0, serverB.postCount());
        assertTrue(h.successes.isEmpty());
        assertTrue(h.history.isEmpty());
        assertTrue("the old task must never snapshot B's credentials", !h.snapshots.contains(bindingB));
        assertEquals(bindingB, store.currentBinding());
    }

    @Test
    public void pendingImageProcessingSwitchToB_noPostAndBOnlyPrompts() throws Exception {
        byte[] image = "pending-image-processing".getBytes(StandardCharsets.UTF_8);
        stashFirstShareImage(image);
        h.pairTo(bindingA, true);
        GatedPreparer preparer = new GatedPreparer();
        ShareDeliveryEngine engineA = h.newEngine(preparer);
        engineA.onPageStarted();
        assertTrue("worker should reach pending image preparation", preparer.entered.await(4, TimeUnit.SECONDS));

        h.switchTo(bindingB);
        preparer.release.countDown();
        Thread.sleep(300L);
        h.ui.runAll();
        assertEquals(0, serverA.postCount());
        assertEquals(0, serverB.postCount());
        PendingShare claimed = store.readPendingShare();
        assertNotNull(claimed);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, claimed.attempt);
        assertEquals(bindingA, claimed.binding);

        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();
        assertEquals(0, serverB.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED, h.prompts.get(0).reason);
        assertTrue(h.history.isEmpty());
    }

    @Test
    public void lateSuccessFromA_afterSwitchToB_doesNotModifyBHistoryOrUi() throws Exception {
        h.pairTo(bindingA, true);
        serverA.responseGate = new CountDownLatch(1);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.sendText("late-A-success", ShareDeliveryEngine.SOURCE_SHARE);
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));

        h.switchTo(bindingB);
        serverA.responseGate.countDown();
        assertTrue(h.ui.awaitAndRun(3000));
        Thread.sleep(120L);
        h.ui.runAll();

        assertTrue("A's late success must not call the success/UI callback", h.successes.isEmpty());
        assertTrue("A's clip must not be inserted into B's history", h.history.isEmpty());
        assertTrue(h.unauthorized.isEmpty());
        assertEquals(bindingB, store.currentBinding());
        assertEquals(0, serverB.postCount());
    }

    @Test
    public void late401FromA_afterSwitchToB_doesNotDisconnectB() throws Exception {
        h.pairTo(bindingA, true);
        serverA.unauthorized = true;
        serverA.responseGate = new CountDownLatch(1);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.sendText("late-A-401", ShareDeliveryEngine.SOURCE_SHARE);
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));

        h.switchTo(bindingB);
        serverA.responseGate.countDown();
        assertTrue(h.ui.awaitAndRun(3000));
        Thread.sleep(120L);
        h.ui.runAll();

        assertTrue("A's late 401 must not be reported as a current-session 401", h.unauthorized.isEmpty());
        assertEquals("B's pairing must stay intact", bindingB, store.currentBinding());
        assertTrue(h.failures.isEmpty());
        assertTrue(h.history.isEmpty());
    }

    // ------------------------------------------------------------------ legacy / stale / confirm

    @Test
    public void legacyPending_neverAutoSends_promptsAndExplicitConfirmSendsOnce() throws Exception {
        h.pairTo(bindingB, true);
        store.writePendingShare(PendingShare.legacyText("legacy-unbound-content"));
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals("legacy pending must not be auto-delivered", 0, serverB.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY, h.prompts.get(0).reason);
        assertEquals("legacy-unbound-content", store.readPendingShare().text);

        // Explicit user confirmation: allowed to send to the current computer once.
        engineB.confirmPendingToCurrent();
        assertTrue(waitUntil(() -> serverB.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, serverB.postCount());
        assertEquals("legacy-unbound-content", serverB.postsSnapshot().get(0).text);
        assertNull(store.readPendingShare());
        assertEquals(1, h.successes.size());
        assertTrue(h.history.isEmpty() == false);
        // A further page start must not send it again.
        engineB.onPageStarted();
        Thread.sleep(200L);
        h.ui.runAll();
        assertEquals(1, serverB.postCount());
    }

    @Test
    public void legacyPendingImage_discardClearsOwnedFileWithoutSending() throws Exception {
        h.pairTo(bindingB, true);
        byte[] image = "legacy-image".getBytes(StandardCharsets.UTF_8);
        String path = stashFirstShareImage(image);
        store.writePendingShare(PendingShare.legacyImage(path));
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();
        assertEquals(0, serverB.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY, h.prompts.get(0).reason);

        engineB.discardPending();
        assertNull(store.readPendingShare());
        assertFalse("discarding an owned pending image must delete only our stash file", new File(path).isFile());
        assertEquals(1, h.discarded);
        assertEquals(0, serverB.postCount());
    }

    @Test
    public void staleBoundPending_asksAndOnlyExplicitConfirmSendsToBOnce() throws Exception {
        h.pairTo(bindingA, true);
        store.writePendingShare(PendingShare.boundText(bindingA, "bound-to-A"));
        h.switchTo(bindingB);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();

        assertEquals(0, serverB.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET, h.prompts.get(0).reason);

        engineB.confirmPendingToCurrent();
        assertTrue(waitUntil(() -> serverB.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals("bound-to-A", serverB.postsSnapshot().get(0).text);
        assertNull(store.readPendingShare());
        engineB.onPageStarted();
        Thread.sleep(200L);
        assertEquals(1, serverB.postCount());
    }

    // ------------------------------------------------------------------ positive controls

    @Test
    public void firstShareAfterPairing_sendsExactlyOnceToA() throws Exception {
        store.writePendingShare(PendingShare.firstShareText("first-share-once"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, serverA.postCount());
        assertEquals(0, serverB.postCount());
        assertEquals("first-share-once", serverA.postsSnapshot().get(0).text);
        assertNull(store.readPendingShare());
        assertEquals(1, h.successes.size());
        assertEquals(1, h.history.size());
        assertTrue("no pending prompt for a clean first share", h.prompts.isEmpty());

        engineA.onPageStarted();
        Thread.sleep(200L);
        h.ui.runAll();
        assertEquals("a second page start must not resend", 1, serverA.postCount());
    }

    @Test
    public void firstShareImageAfterPairing_sendsExactlyOnceToA() throws Exception {
        byte[] image = "first-share-image-once".getBytes(StandardCharsets.UTF_8);
        stashFirstShareImage(image);
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, serverA.postCount());
        assertEquals(0, serverB.postCount());
        assertNull(store.readPendingShare());
        assertEquals(1, h.successes.size());
        assertTrue("pending image stash is removed after confirmed success",
                !new File(pendingDir, "share_image.raw").isFile());
        engineA.onPageStarted();
        Thread.sleep(200L);
        assertEquals(1, serverA.postCount());
    }

    @Test
    public void sameTargetRetry_afterRetryableFailure_reusesClientIdAndSendsToAOnly() throws Exception {
        serverA.failRemaining.set(1);
        serverA.failStatus = 503;
        store.writePendingShare(PendingShare.firstShareText("retry-same-A"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, h.failures.size());
        assertEquals(ApiException.Kind.SERVER, h.failures.get(0).error.kind);
        PendingShare restored = store.readPendingShare();
        assertNotNull(restored);
        assertEquals(PendingShare.Attempt.IDLE, restored.attempt);
        assertEquals(bindingA, restored.binding);

        // Entering the clipboard page again (or app restart) may auto-retry the SAME target A.
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 2, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        List<FakeClipServer.Post> posts = serverA.postsSnapshot();
        assertEquals(2, posts.size());
        assertEquals("retry of the same pending must reuse the idempotency key",
                posts.get(0).clientId, posts.get(1).clientId);
        assertEquals(1, serverA.clipsCreated.get());
        assertEquals(0, serverB.postCount());
        assertNull(store.readPendingShare());
        assertEquals(1, h.successes.size());
        assertTrue(h.history.isEmpty() == false);
    }

    @Test
    public void userNewSendToB_afterSwitch_succeedsAndNeverTouchesA() throws Exception {
        h.pairTo(bindingA, true);
        h.switchTo(bindingB);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.sendText("new-user-content-for-B", ShareDeliveryEngine.SOURCE_SHARE);
        assertTrue(waitUntil(() -> serverB.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));

        assertEquals(1, serverB.postCount());
        assertEquals(0, serverA.postCount());
        FakeClipServer.Post post = serverB.postsSnapshot().get(0);
        assertEquals("new-user-content-for-B", post.text);
        assertEquals("Bearer " + TOK_B, post.authorization);
        assertEquals(1, h.successes.size());
        assertNull(store.readPendingShare());
    }

    @Test
    public void firstShareImageAfterPairing_newImageSendToBAlsoWorks() throws Exception {
        h.pairTo(bindingB, true);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.sendImage(() -> "new-B-image".getBytes(StandardCharsets.UTF_8), ShareDeliveryEngine.SOURCE_PICKER);
        assertTrue(waitUntil(() -> serverB.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, serverB.postCount());
        assertEquals(0, serverA.postCount());
        assertEquals("Bearer " + TOK_B, serverB.postsSnapshot().get(0).authorization);
        assertEquals(1, h.successes.size());
    }

    @Test
    public void currentDirect401_reportsTheTasksOwnBindingOnly() throws Exception {
        h.pairTo(bindingA, true);
        serverA.unauthorized = true;
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.sendText("direct-A-401", ShareDeliveryEngine.SOURCE_SHARE);
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        assertEquals(1, h.unauthorized.size());
        assertEquals(bindingA, h.unauthorized.get(0));
        assertNull("current-session 401 clears the pairing", store.currentBinding());
        assertEquals("direct 401 is not also reported as a generic failure", 0, h.failures.size());
    }

    @Test
    public void pageRebuild_inFlightPendingIsNotAutoResent_andExplicitRetryIsIdempotent() throws Exception {
        serverA.responseGate = new CountDownLatch(1);
        store.writePendingShare(PendingShare.firstShareText("rebuild-pending"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine oldPage = h.newEngine();
        oldPage.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        PendingShare claimed = store.readPendingShare();
        assertNotNull(claimed);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, claimed.attempt);
        assertEquals(bindingA, claimed.binding);
        String claimClientId = claimed.clientId;
        assertFalse(claimClientId.isEmpty());

        // Page/Activity is rebuilt (language change etc.): old engine callbacks are dropped and
        // the old in-flight HTTP request is aborted as far as possible.
        oldPage.dispose();
        ShareDeliveryEngine newPage = h.newEngine();
        newPage.onPageStarted();
        waitForPromptOrPostB();
        assertEquals("a rebuilt page must not auto-resend an IN_FLIGHT claim", 1, serverA.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED, h.prompts.get(0).reason);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, store.readPendingShare().attempt);

        // The old server response finally arrives; the disposed page must not deliver success.
        serverA.responseGate.countDown();
        Thread.sleep(250L);
        h.ui.runAll();
        assertTrue("disposed page must not report success", h.successes.isEmpty());

        // Explicit retry keeps the persisted clientId; the fake server's idempotency returns the
        // existing clip instead of creating a duplicate.
        newPage.confirmPendingToCurrent();
        assertTrue(waitUntil(() -> serverA.postCount() == 2, 3000));
        assertTrue(h.ui.awaitAndRun(3000));
        List<FakeClipServer.Post> posts = serverA.postsSnapshot();
        assertEquals(2, posts.size());
        assertEquals("explicit retry must reuse the claim id", claimClientId, posts.get(0).clientId);
        assertEquals(claimClientId, posts.get(1).clientId);
        assertEquals("server idempotency keeps a single clip", 1, serverA.clipsCreated.get());
        assertEquals(1, h.successes.size());
        assertNull(store.readPendingShare());
        assertTrue(h.history.size() == 1);
    }

    @Test
    public void processRestart_inFlightPendingIsPromptedNotAutoSent_andExplicitRetryIsIdempotent() throws Exception {
        serverA.responseGate = new CountDownLatch(1);
        store.writePendingShare(PendingShare.firstShareText("restart-pending"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine beforeRestart = h.newEngine();
        beforeRestart.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        PendingShare claimed = store.readPendingShare();
        assertNotNull(claimed);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, claimed.attempt);
        String claimClientId = claimed.clientId;
        beforeRestart.dispose();

        // Simulate process restart: only persisted binding + pending survive; all engine/UI
        // objects (and any in-memory "in flight" knowledge) are new.
        InMemoryShareStore restartedStore = new InMemoryShareStore();
        restartedStore.setBinding(store.currentBinding());
        restartedStore.writePendingShare(store.readPendingShare());
        ManualUiExecutor restartedUi = new ManualUiExecutor();
        Harness restarted = new Harness(restartedStore, restartedUi);
        try {
            ShareDeliveryEngine engine = restarted.newEngine();
            engine.onPageStarted();
            waitUntil(() -> !restarted.prompts.isEmpty() || serverA.postCount() > 1, 2500);
            Thread.sleep(150L);
            restarted.ui.runAll();
            assertEquals("restart must not auto-send an IN_FLIGHT claim", 1, serverA.postCount());
            assertEquals(1, restarted.prompts.size());
            assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED,
                    restarted.prompts.get(0).reason);
            assertEquals(bindingA, restartedStore.readPendingShare().binding);

            serverA.responseGate.countDown();
            Thread.sleep(200L);
            restarted.ui.runAll();
            assertTrue(restarted.successes.isEmpty());

            engine.confirmPendingToCurrent();
            assertTrue(waitUntil(() -> serverA.postCount() == 2, 3000));
            assertTrue(restarted.ui.awaitAndRun(3000));
            assertEquals(claimClientId, serverA.postsSnapshot().get(1).clientId);
            assertEquals(1, serverA.clipsCreated.get());
            assertEquals(1, restarted.successes.size());
            assertNull(restartedStore.readPendingShare());
        } finally {
            restarted.close();
        }
    }

    @Test
    public void processRestart_boundIdlePendingAutoRetriesOnlyToSameComputer() throws Exception {
        store.writePendingShare(PendingShare.firstShareText("restart-idle-same-A"));
        h.pairTo(bindingA, true);
        // No engine has run yet: pending is BOUND A + IDLE, as persisted after a retryable
        // failure/timeout. Restart copies only the persisted store.
        InMemoryShareStore restartedStore = new InMemoryShareStore();
        restartedStore.setBinding(store.currentBinding());
        restartedStore.writePendingShare(store.readPendingShare());
        ManualUiExecutor restartedUi = new ManualUiExecutor();
        Harness restarted = new Harness(restartedStore, restartedUi);
        try {
            ShareDeliveryEngine engine = restarted.newEngine();
            engine.onPageStarted();
            assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
            assertTrue(restarted.ui.awaitAndRun(3000));
            assertEquals(1, serverA.postCount());
            assertEquals(0, serverB.postCount());
            assertEquals(1, restarted.successes.size());
            assertNull(restartedStore.readPendingShare());
            assertEquals("A auto-retry uses A's credentials", "Bearer " + TOK_A,
                    serverA.postsSnapshot().get(0).authorization);
        } finally {
            restarted.close();
        }
    }

    @Test
    public void lateSuccessFromA_forPendingClaim_doesNotClearOrRebindPendingAfterSwitchToB() throws Exception {
        serverA.responseGate = new CountDownLatch(1);
        store.writePendingShare(PendingShare.firstShareText("pending-late-success"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        PendingShare claim = store.readPendingShare();
        assertNotNull(claim);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, claim.attempt);

        h.switchTo(bindingB);
        serverA.responseGate.countDown();
        assertTrue(h.ui.awaitAndRun(3000));
        Thread.sleep(150L);
        h.ui.runAll();

        assertTrue("A's late success must not notify the UI/history", h.successes.isEmpty());
        assertTrue(h.history.isEmpty());
        assertTrue(h.unauthorized.isEmpty());
        PendingShare after = store.readPendingShare();
        assertNotNull("A's late success must not clear B's prompt state", after);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, after.attempt);
        assertEquals(bindingA, after.binding);
        assertEquals(claim.clientId, after.clientId);

        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();
        assertEquals(0, serverB.postCount());
        assertEquals(1, h.prompts.size());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED, h.prompts.get(0).reason);
    }

    @Test
    public void late401FromA_forPendingClaim_doesNotDisconnectBOrTouchPending() throws Exception {
        serverA.unauthorized = true;
        serverA.responseGate = new CountDownLatch(1);
        store.writePendingShare(PendingShare.firstShareText("pending-late-401"));
        h.pairTo(bindingA, true);
        ShareDeliveryEngine engineA = h.newEngine();
        engineA.onPageStarted();
        assertTrue(waitUntil(() -> serverA.postCount() == 1, 3000));
        PendingShare claim = store.readPendingShare();
        assertNotNull(claim);

        h.switchTo(bindingB);
        serverA.responseGate.countDown();
        assertTrue(h.ui.awaitAndRun(3000));
        Thread.sleep(150L);
        h.ui.runAll();

        assertTrue("A's late 401 must not be treated as a current-session 401", h.unauthorized.isEmpty());
        assertEquals("B's pairing must remain", bindingB, store.currentBinding());
        assertTrue(h.history.isEmpty());
        PendingShare after = store.readPendingShare();
        assertNotNull(after);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, after.attempt);
        assertEquals(bindingA, after.binding);
        assertEquals(claim.clientId, after.clientId);
        ShareDeliveryEngine engineB = h.newEngine();
        engineB.onPageStarted();
        waitForPromptOrPostB();
        assertEquals(0, serverB.postCount());
        assertEquals(1, h.prompts.size());
    }
}
