package com.lanclip.app;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Share / pending-share delivery state machine (Phase 07-R1-2).
 *
 * <p>Security invariant: a task pins its {@link PairingBinding} and captures its
 * {@link DeliveryCredentials} at submission (UI thread). The worker uses only that captured
 * credential snapshot and never calls {@code Prefs}/{@code ShareStore} for credentials. Before
 * uploading it checks that the binding is still current and (for pending) that its persisted
 * IN_FLIGHT claim is still the stored record. Success/failure/401 callbacks re-check the same
 * binding; a late callback from computer A after switching to B is dropped without touching
 * B's history, UI, pending or pairing.</p>
 *
 * <p>Pending-state rules (see {@link PendingSharePolicy}):</p>
 * <ul>
 *   <li>new unbound FIRST_SHARE: may be bound at pairing time and auto-sent once to that first
 *       receiver;</li>
 *   <li>BOUND + same receiver + same pairing session: automatic same-target retry is kept
 *       (retry reuses the claim's clientId);</li>
 *   <li>LEGACY_UNKNOWN, stale BOUND, or IN_FLIGHT: never auto-sent — the listener receives
 *       {@link #onPendingPrompt} and the user must explicitly confirm the current computer or
 *       discard/re-share;</li>
 *   <li>a claimed pending record is written IN_FLIGHT (with its target + clientId) before the
 *       network attempt starts; confirmed retryable failures restore it IDLE for the SAME
 *       binding; 401 restores it for the prompt and then reports the 401 with the task's own
 *       binding; non-retryable/local failures discard it (and only its ownership-checked
 *       image stash).</li>
 * </ul>
 *
 * <p>All public methods and listener callbacks run on the UI thread (a Handler in production, a
 * manual queue in tests). Worker threads only do I/O / preparation and post a runnable to the UI
 * executor. Pending writes and listener notifications happen only on the UI thread.</p>
 */
public final class ShareDeliveryEngine implements AutoCloseable {

    public static final String SOURCE_PENDING = "pending";
    public static final String SOURCE_SHARE = "share";
    public static final String SOURCE_CLIPBOARD = "clipboard";
    public static final String SOURCE_PICKER = "picker";

    public static final String KIND_TEXT = "text";
    public static final String KIND_IMAGE = "image";

    private static final long MAX_PENDING_IMAGE_BYTES = 96L * 1024L * 1024L;

    public interface CredentialsSource {
        /**
         * Snapshot credentials for an already-pinned binding (called at submit time on the UI
         * thread). Must return null when the binding is no longer the current pairing.
         */
        DeliveryCredentials snapshot(PairingBinding binding);
    }

    public interface ImageBytesProvider {
        byte[] read() throws ImageReadFailure;
    }

    public static final class ImageReadFailure extends Exception {
        public final String messageKey;

        public ImageReadFailure(String messageKey) {
            super(messageKey);
            this.messageKey = messageKey == null || messageKey.isEmpty()
                    ? "error.image_decode" : messageKey;
        }
    }

    public static final class PreparedImage {
        public final byte[] bytes;
        public final String mime;
        public final int width;
        public final int height;

        public PreparedImage(byte[] bytes, String mime, int width, int height) {
            this.bytes = bytes == null ? new byte[0] : bytes;
            this.mime = mime == null ? "" : mime;
            this.width = width;
            this.height = height;
        }
    }

    public static final class PrepareFailure extends Exception {
        public enum Reason {
            TOO_LARGE,
            DECODE
        }

        public final Reason reason;

        public PrepareFailure(Reason reason, String message) {
            super(message);
            this.reason = reason == null ? Reason.DECODE : reason;
        }
    }

    public interface ImagePreparer {
        PreparedImage prepare(byte[] raw, String sourceTag) throws PrepareFailure;
    }

    public interface ClientFactory {
        ApiClient create(String host, int port, String token);
    }

    public interface Listener {
        /** Started callback. For pending auto-send it runs after the IN_FLIGHT claim is stored. */
        void onSendStarted(String kind, String sourceTag, boolean pending);

        /** Current-session success only (stale/late callbacks are dropped before this). */
        void onSendSuccess(Clip clip, String kind, String sourceTag);

        /** Current-session non-401 failure. Pending state has already been restored/discarded. */
        void onSendFailure(ApiException error, String kind, String sourceTag, boolean pending);

        /** Local validation / image read / decode failure (never called for stale tasks). */
        void onLocalFailure(String messageKey, String kind, String sourceTag);

        /**
         * A 401 from the still-current task. The host must call
         * {@code ForegroundSession.reportUnauthorized(binding)}, which re-checks the binding.
         */
        void onUnauthorized(PairingBinding binding);

        /** Pending exists but must not be auto-delivered; ask the user explicitly. */
        void onPendingPrompt(PendingShare pending, PendingSharePolicy.AutoDecision reason);

        /** User chose "share again": old pending record + owned image stash were cleared. */
        void onPendingDiscarded();
    }

    private static final class Task {
        final long id;
        final String kind;
        final String sourceTag;
        final boolean pending;
        final String text;
        final ImageBytesProvider provider;
        final String imagePath;
        final String clientId;
        /** The exact IN_FLIGHT record written before this attempt (pending tasks only). */
        final PendingShare pendingRecord;
        final PairingBinding binding;
        final DeliveryCredentials credentials;
        volatile boolean cancelled;
        volatile ApiClient client;
        volatile Future<?> future;

        Task(long id, String kind, String sourceTag, boolean pending, String text,
             ImageBytesProvider provider, String imagePath, String clientId,
             PendingShare pendingRecord, PairingBinding binding, DeliveryCredentials credentials) {
            this.id = id;
            this.kind = kind;
            this.sourceTag = sourceTag;
            this.pending = pending;
            this.text = text;
            this.provider = provider;
            this.imagePath = imagePath;
            this.clientId = clientId;
            this.pendingRecord = pendingRecord;
            this.binding = binding;
            this.credentials = credentials;
        }

        boolean isImage() {
            return KIND_IMAGE.equals(kind);
        }
    }

    private final ShareStore store;
    private final CredentialsSource credentials;
    private final ImagePreparer preparer;
    private final ExecutorService worker;
    private final Executor ui;
    private final File pendingDir;
    private final ClientFactory clients;
    private final Listener listener;

    private final Object lock = new Object();
    private final AtomicLong ids = new AtomicLong();
    private final Set<Task> tasks = Collections.newSetFromMap(new ConcurrentHashMap<Task, Boolean>());
    private volatile boolean active = true;
    private long pendingTaskId;

    public ShareDeliveryEngine(ShareStore store, CredentialsSource credentials, ImagePreparer preparer,
                               ExecutorService worker, Executor ui, File pendingDir, Listener listener) {
        this(store, credentials, preparer, worker, ui, pendingDir,
                (host, port, token) -> new ApiClient(host, port, token), listener);
    }

    public ShareDeliveryEngine(ShareStore store, CredentialsSource credentials, ImagePreparer preparer,
                               ExecutorService worker, Executor ui, File pendingDir,
                               ClientFactory clients, Listener listener) {
        this.store = store;
        this.credentials = credentials;
        this.preparer = preparer;
        this.worker = worker;
        this.ui = ui;
        this.pendingDir = pendingDir;
        this.clients = clients;
        this.listener = listener;
    }

    // ------------------------------------------------------------------ public entry points

    /** Called when the clipboard page (re)enters the foreground. */
    public void onPageStarted() {
        PendingShare pending;
        PairingBinding current;
        synchronized (lock) {
            if (!active || pendingTaskId != 0) {
                return;
            }
            pending = store.readPendingShare();
            current = store.currentBinding();
        }
        if (pending == null) {
            return;
        }
        PendingSharePolicy.AutoDecision decision = PendingSharePolicy.autoDecision(pending, current);
        switch (decision) {
            case SEND_SAME_TARGET:
                beginPendingAttempt(pending, pending, pending.binding);
                break;
            case SEND_FIRST_SHARE:
                beginPendingAttempt(pending, pending, current);
                break;
            case CONFIRM_STALE_TARGET:
            case CONFIRM_LEGACY:
            case CONFIRM_UNFINISHED:
                listener.onPendingPrompt(pending, decision);
                break;
            case NONE:
            default:
                break;
        }
    }

    public void sendText(String text, String sourceTag) {
        if (text == null || text.trim().isEmpty()) {
            listener.onLocalFailure("android.main.clipboard_empty", KIND_TEXT, sourceTag);
            return;
        }
        if (text.length() > ClipboardReader.MAX_TEXT_CHARS) {
            listener.onLocalFailure("android.main.clipboard_too_large", KIND_TEXT, sourceTag);
            return;
        }
        PairingBinding current = store.currentBinding();
        DeliveryCredentials creds = current == null ? null : credentials.snapshot(current);
        listener.onSendStarted(KIND_TEXT, sourceTag, false);
        if (current == null || creds == null || !current.equals(creds.binding)) {
            listener.onSendFailure(new ApiException(ApiException.Kind.NOT_PAIRED, "not paired"),
                    KIND_TEXT, sourceTag, false);
            return;
        }
        Task task = new Task(ids.incrementAndGet(), KIND_TEXT, sourceTag, false, text,
                null, "", PendingSharePolicy.newClientId(), null, current, creds);
        submit(task);
    }

    public void sendImage(ImageBytesProvider provider, String sourceTag) {
        PairingBinding current = store.currentBinding();
        DeliveryCredentials creds = current == null ? null : credentials.snapshot(current);
        listener.onSendStarted(KIND_IMAGE, sourceTag, false);
        if (current == null || creds == null || !current.equals(creds.binding)) {
            listener.onSendFailure(new ApiException(ApiException.Kind.NOT_PAIRED, "not paired"),
                    KIND_IMAGE, sourceTag, false);
            return;
        }
        Task task = new Task(ids.incrementAndGet(), KIND_IMAGE, sourceTag, false, null,
                provider, "", PendingSharePolicy.newClientId(), null, current, creds);
        submit(task);
    }

    /**
     * Explicit user confirmation from the pending prompt: bind/deliver to the CURRENT computer.
     * A stale target or legacy record gets a fresh clientId; an unfinished attempt for the same
     * binding keeps its clientId so the retry is idempotent on the server.
     */
    public void confirmPendingToCurrent() {
        PendingShare pending;
        PairingBinding current;
        synchronized (lock) {
            if (!active || pendingTaskId != 0) {
                return;
            }
            pending = store.readPendingShare();
            current = store.currentBinding();
        }
        if (pending == null || current == null) {
            return;
        }
        PendingShare rebound = PendingSharePolicy.confirmToCurrent(pending, current);
        beginPendingAttempt(pending, rebound, current);
    }

    /** User chose "share again": drop the old pending record + ownership-checked image stash. */
    public void discardPending() {
        PendingShare pending;
        synchronized (lock) {
            if (pendingTaskId != 0) {
                return;
            }
            pending = store.readPendingShare();
            if (pending == null) {
                return;
            }
            store.clearPendingShare();
        }
        PendingShareFiles.deleteOwnedPendingImage(pendingDir, pending.imagePath);
        LogStore.appInfo("pending share discarded by user: " + pending.describeForLog());
        listener.onPendingDiscarded();
    }

    /**
     * Pairing changed / cleared: invalidate and try to abort every in-flight task. Pending state
     * is NOT rewritten here: a claimed record stays IN_FLIGHT bound to the old target and will be
     * shown as a prompt (never auto-sent) under the next pairing.
     */
    public void cancelInFlight() {
        List<Task> snapshot;
        synchronized (lock) {
            snapshot = new ArrayList<>(tasks);
            pendingTaskId = 0;
        }
        for (Task task : snapshot) {
            task.cancelled = true;
            Future<?> future = task.future;
            if (future != null) {
                future.cancel(true);
            }
            ApiClient client = task.client;
            if (client != null) {
                try {
                    client.disconnectActive();
                } catch (Throwable ignored) {
                    // best effort
                }
            }
        }
    }

    @Override
    public void close() {
        dispose();
    }

    /** Page/Activity teardown. Drops all callbacks; pending is left for the next page's prompt. */
    public void dispose() {
        active = false;
        cancelInFlight();
        tasks.clear();
        worker.shutdownNow();
    }

    // ------------------------------------------------------------------ claims / submission

    private boolean beginPendingAttempt(PendingShare expectedStored, PendingShare pendingToClaim,
                                        PairingBinding target) {
        if (expectedStored == null || pendingToClaim == null || target == null) {
            return false;
        }
        DeliveryCredentials creds = credentials.snapshot(target);
        if (creds == null || creds.binding == null || !creds.binding.equals(target)) {
            LogStore.appWarn("pending share not started: credentials no longer match target");
            return false;
        }
        PendingShare claimed = PendingSharePolicy.claim(pendingToClaim, target, null);
        if (claimed == null) {
            return false;
        }
        Task task = new Task(ids.incrementAndGet(),
                claimed.isImage() ? KIND_IMAGE : KIND_TEXT, SOURCE_PENDING, true,
                claimed.text, claimed.isImage() ? pendingImageProvider(claimed.imagePath) : null,
                claimed.imagePath, claimed.clientId, claimed, target, creds);
        synchronized (lock) {
            if (!active || pendingTaskId != 0) {
                return false;
            }
            PairingBinding now = store.currentBinding();
            if (now == null || !now.equals(target)) {
                return false;
            }
            PendingShare storedNow = store.readPendingShare();
            if (storedNow == null || !storedNow.equals(expectedStored)) {
                return false;
            }
            // Persist the target + session + clientId claim BEFORE any network attempt.
            store.writePendingShare(claimed);
            pendingTaskId = task.id;
        }
        LogStore.appInfo("pending share claimed for " + target.receiverId + ": "
                + claimed.describeForLog() + " clientId=" + claimed.clientId);
        listener.onSendStarted(task.kind, task.sourceTag, true);
        submit(task);
        return true;
    }

    private void submit(Task task) {
        synchronized (lock) {
            if (!active || task.cancelled) {
                return;
            }
            tasks.add(task);
        }
        try {
            task.future = worker.submit(() -> runTask(task));
        } catch (RuntimeException e) {
            ui.execute(() -> handleFailure(task, new ApiException(ApiException.Kind.NETWORK, "could not queue send")));
        }
    }

    // ------------------------------------------------------------------ worker (no listener / no pending writes)

    private void runTask(Task task) {
        if (!isTaskValid(task)) {
            return;
        }
        try {
            ApiClient client;
            Clip clip;
            if (task.isImage()) {
                if (!isTaskValid(task)) {
                    return;
                }
                byte[] raw = task.provider == null ? null : task.provider.read();
                if (!isTaskValid(task)) {
                    return;
                }
                PreparedImage prepared = preparer.prepare(raw, task.sourceTag);
                if (!isTaskValid(task)) {
                    return;
                }
                client = clients.create(task.credentials.host, task.credentials.port, task.credentials.token);
                task.client = client;
                if (!isTaskValid(task)) {
                    return;
                }
                clip = client.postImage(prepared.mime, prepared.bytes, task.clientId);
                LogStore.appInfo("send image: " + prepared.width + "x" + prepared.height + " "
                        + prepared.mime + " bytes=" + prepared.bytes.length + " source=" + task.sourceTag
                        + " target=" + task.binding.receiverId + (task.pending ? " pending" : ""));
            } else {
                client = clients.create(task.credentials.host, task.credentials.port, task.credentials.token);
                task.client = client;
                if (!isTaskValid(task)) {
                    return;
                }
                clip = client.postText(task.text, task.clientId);
                LogStore.appInfo("send text: chars=" + task.text.length() + " source=" + task.sourceTag
                        + " target=" + task.binding.receiverId + (task.pending ? " pending" : ""));
            }
            ui.execute(() -> handleSuccess(task, clip));
        } catch (ImageReadFailure e) {
            ui.execute(() -> handleLocalFailure(task, e.messageKey));
        } catch (PrepareFailure e) {
            ui.execute(() -> handleLocalFailure(task, prepareMessageKey(e, task)));
        } catch (ApiException e) {
            ui.execute(() -> handleFailure(task, e));
        } catch (OutOfMemoryError e) {
            ui.execute(() -> handleLocalFailure(task, tooLargeKey(task)));
        } catch (RuntimeException e) {
            LogStore.appError("send task crashed", e);
            ui.execute(() -> handleFailure(task, new ApiException(ApiException.Kind.NETWORK, "unexpected error")));
        }
    }

    /** Current-session + still-claimed check; safe from worker or UI thread. */
    private boolean isTaskValid(Task task) {
        synchronized (lock) {
            return isTaskCurrentLocked(task);
        }
    }

    private boolean isTaskCurrentLocked(Task task) {
        if (!active || task.cancelled) {
            return false;
        }
        PairingBinding current = store.currentBinding();
        if (current == null || !current.equals(task.binding)) {
            return false;
        }
        if (task.pending) {
            return PendingSharePolicy.matchesClaim(store.readPendingShare(), task.pendingRecord);
        }
        return true;
    }

    // ------------------------------------------------------------------ UI callbacks (all re-check binding)

    private void handleSuccess(Task task, Clip clip) {
        boolean current;
        synchronized (lock) {
            current = isTaskCurrentLocked(task);
            tasks.remove(task);
            if (task.pending && pendingTaskId == task.id) {
                pendingTaskId = 0;
            }
            if (current && task.pending) {
                PendingShare stored = store.readPendingShare();
                if (PendingSharePolicy.matchesClaim(stored, task.pendingRecord)) {
                    store.clearPendingShare();
                    PendingShareFiles.deleteOwnedPendingImage(pendingDir, task.imagePath);
                } else {
                    current = false;
                }
            }
        }
        if (!current) {
            LogStore.appInfo("send success ignored: task is stale for the current pairing (source="
                    + task.sourceTag + ")");
            return;
        }
        listener.onSendSuccess(clip, task.kind, task.sourceTag);
    }

    private void handleFailure(Task task, ApiException error) {
        boolean current;
        boolean unauthorized;
        synchronized (lock) {
            current = isTaskCurrentLocked(task);
            tasks.remove(task);
            if (task.pending && pendingTaskId == task.id) {
                pendingTaskId = 0;
            }
            unauthorized = error.kind == ApiException.Kind.UNAUTHORIZED;
            if (current && task.pending) {
                PendingShare stored = store.readPendingShare();
                if (PendingSharePolicy.matchesClaim(stored, task.pendingRecord)) {
                    if (unauthorized || isRetryable(error)) {
                        // 401 keeps the old target+session so a later pairing can only prompt;
                        // confirmed retryable failures may auto-retry the SAME target later.
                        store.writePendingShare(PendingSharePolicy.restoreIdle(stored));
                    } else {
                        store.clearPendingShare();
                        PendingShareFiles.deleteOwnedPendingImage(pendingDir, task.imagePath);
                    }
                } else {
                    current = false;
                }
            }
        }
        if (!current) {
            LogStore.appInfo("send failure ignored: task is stale for the current pairing (source="
                    + task.sourceTag + " kind=" + error.kind + ")");
            return;
        }
        if (unauthorized) {
            listener.onUnauthorized(task.binding);
            return;
        }
        listener.onSendFailure(error, task.kind, task.sourceTag, task.pending);
    }

    private void handleLocalFailure(Task task, String messageKey) {
        boolean current;
        synchronized (lock) {
            current = isTaskCurrentLocked(task);
            tasks.remove(task);
            if (task.pending && pendingTaskId == task.id) {
                pendingTaskId = 0;
            }
            if (current && task.pending && PendingSharePolicy.matchesClaim(
                    store.readPendingShare(), task.pendingRecord)) {
                store.clearPendingShare();
                PendingShareFiles.deleteOwnedPendingImage(pendingDir, task.imagePath);
            }
        }
        if (!current) {
            LogStore.appInfo("local send failure ignored: task is stale for the current pairing (source="
                    + task.sourceTag + ")");
            return;
        }
        listener.onLocalFailure(messageKey, task.kind, task.sourceTag);
    }

    // ------------------------------------------------------------------ helpers

    private ImageBytesProvider pendingImageProvider(final String path) {
        return () -> {
            File file = new File(path == null ? "" : path);
            if (!file.isFile()) {
                throw new ImageReadFailure("error.image_decode");
            }
            if (file.length() > MAX_PENDING_IMAGE_BYTES) {
                throw new ImageReadFailure("android.main.image_too_large");
            }
            try (FileInputStream in = new FileInputStream(file)) {
                byte[] buffer = new byte[(int) file.length()];
                int off = 0;
                while (off < buffer.length) {
                    int read = in.read(buffer, off, buffer.length - off);
                    if (read < 0) {
                        break;
                    }
                    off += read;
                }
                if (off != buffer.length) {
                    throw new ImageReadFailure("error.image_decode");
                }
                return buffer;
            } catch (IOException e) {
                throw new ImageReadFailure("error.image_decode");
            }
        };
    }

    private String prepareMessageKey(PrepareFailure failure, Task task) {
        if (failure.reason == PrepareFailure.Reason.TOO_LARGE) {
            return tooLargeKey(task);
        }
        return "error.image_decode";
    }

    private String tooLargeKey(Task task) {
        return SOURCE_CLIPBOARD.equals(task.sourceTag)
                ? "android.main.clipboard_too_large" : "android.main.image_too_large";
    }

    private static boolean isRetryable(ApiException e) {
        return e.kind == ApiException.Kind.NETWORK
                || e.kind == ApiException.Kind.TIMEOUT
                || e.kind == ApiException.Kind.SERVER;
    }
}
