package com.lanclip.app;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.After;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;

/**
 * Phase 07-R1-2 media ownership tests: an old download that returns after clearAll() must not
 * rebuild the previous computer's cache, must not remove/replace the new same-id download's
 * callbacks, and must not deliver old UI callbacks.
 */
public class MediaFileCacheTest {

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    private File dir;
    private ExecutorService pool;
    private ManualUiExecutor ui;
    private Map<String, Deque<GatedFetcher>> fetchers;
    private List<String> created;
    private MediaFileCache cache;

    @Before
    public void setUp() throws Exception {
        dir = tmp.newFolder("media");
        pool = Executors.newFixedThreadPool(2);
        ui = new ManualUiExecutor();
        fetchers = new HashMap<>();
        created = new ArrayList<>();
        cache = new MediaFileCache(dir, pool, ui, clipId -> {
            created.add(clipId);
            Deque<GatedFetcher> queue = fetchers.get(clipId);
            GatedFetcher next = queue == null ? null : queue.pollFirst();
            if (next == null) {
                throw new ApiException(ApiException.Kind.BAD_RESPONSE, "no fake fetcher for " + clipId);
            }
            return next;
        });
    }

    @After
    public void tearDown() {
        pool.shutdownNow();
    }

    private final class GatedFetcher implements MediaFileCache.Fetcher {
        final CountDownLatch entered = new CountDownLatch(1);
        final CountDownLatch release = new CountDownLatch(1);
        final CountDownLatch exited = new CountDownLatch(1);
        final byte[] payload;
        final boolean throwError;
        volatile boolean cancelled;

        GatedFetcher(byte[] payload, boolean throwError) {
            this.payload = payload;
            this.throwError = throwError;
        }

        @Override
        public byte[] fetch() throws ApiException {
            entered.countDown();
            try {
                if (!release.await(6, TimeUnit.SECONDS)) {
                    throw new ApiException(ApiException.Kind.TIMEOUT, "fake gate timeout");
                }
                if (throwError) {
                    throw new ApiException(ApiException.Kind.SERVER, "fake 503 after switch");
                }
                return payload;
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new ApiException(ApiException.Kind.NETWORK, "interrupted");
            } finally {
                exited.countDown();
            }
        }

        @Override
        public void cancel() {
            cancelled = true;
        }
    }

    private static final class Recording implements MediaFileCache.Callback {
        final List<File> files = new ArrayList<>();
        final List<ApiException> errors = new ArrayList<>();

        @Override
        public void onFile(File file) {
            files.add(file);
        }

        @Override
        public void onError(ApiException error) {
            errors.add(error);
        }
    }

    private void addFetcher(String clipId, GatedFetcher fetcher) {
        Deque<GatedFetcher> queue = fetchers.get(clipId);
        if (queue == null) {
            queue = new ArrayDeque<>();
            fetchers.put(clipId, queue);
        }
        queue.add(fetcher);
    }

    private static void writeFile(File file, String text) throws IOException {
        try (FileOutputStream out = new FileOutputStream(file, false)) {
            out.write(text.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String readFile(File file) throws IOException {
        return new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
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

    private void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    @Test
    public void oldDownloadReturningAfterClearAllCannotRebuildCacheOrRemoveNewSameIdCallbacks() throws Exception {
        byte[] bytesA = "AAA-old-computer".getBytes(StandardCharsets.UTF_8);
        byte[] bytesB = "BBB-new-computer".getBytes(StandardCharsets.UTF_8);
        GatedFetcher fetcherA = new GatedFetcher(bytesA, false);
        GatedFetcher fetcherB = new GatedFetcher(bytesB, false);
        addFetcher("c_same", fetcherA);
        addFetcher("c_same", fetcherB);

        // Ownership boundary: files outside the app's media dir must never be touched.
        File outside = new File(tmp.getRoot(), "outside-keep.txt");
        writeFile(outside, "keep");
        File subdir = new File(dir, "subdir-not-a-file");
        assertTrue(subdir.mkdirs());

        Recording oldCallback = new Recording();
        cache.ensureFile("c_same", oldCallback);
        assertTrue("A download should start", fetcherA.entered.await(3, TimeUnit.SECONDS));

        // Pairing switches / 401: the session clears the cache while A is still downloading.
        cache.clearAll();
        assertTrue("clearAll should ask the old fetcher to cancel", fetcherA.cancelled);
        assertFalse("old cache file must be gone", new File(dir, "c_same").exists());

        // B starts its own download of the same clip id, and registers its callback.
        Recording newCallback = new Recording();
        cache.ensureFile("c_same", newCallback);
        assertTrue("B download should start", fetcherB.entered.await(3, TimeUnit.SECONDS));
        assertEquals("A must not be reused for B's generation", 2, created.size());

        // A's old HTTP request finally returns AFTER clearAll and while B is in flight.
        fetcherA.release.countDown();
        assertTrue(fetcherA.exited.await(3, TimeUnit.SECONDS));
        sleep(250L);
        ui.runAll();

        assertTrue("old callback must not fire", oldCallback.files.isEmpty());
        assertTrue("old callback must not receive an error either", oldCallback.errors.isEmpty());
        assertFalse("A must not rebuild its cache file", new File(dir, "c_same").exists());
        assertTrue("B's callbacks must still be pending, not removed by A's completion",
                newCallback.files.isEmpty() && newCallback.errors.isEmpty());
        assertEquals("B's callback must still be registered (no spurious extra fetch)", 2, created.size());

        // Now B's download completes and must be the only delivered result / cached bytes.
        fetcherB.release.countDown();
        assertTrue(fetcherB.exited.await(3, TimeUnit.SECONDS));
        assertTrue("B callback should be delivered", waitUntil(() -> ui.pendingCount() > 0, 2500));
        ui.runAll();
        assertEquals(1, newCallback.files.size());
        assertTrue(newCallback.errors.isEmpty());
        assertEquals(0, oldCallback.files.size());
        File cached = new File(dir, "c_same");
        assertTrue("B's cache file must exist", cached.isFile());
        assertArrayEquals(bytesB, Files.readAllBytes(cached.toPath()));
        assertEquals("B bytes, never A bytes", "BBB-new-computer", readFile(cached));
        assertTrue("outside file must be untouched", outside.isFile());
        assertTrue("non-file entry in the media dir must be untouched", subdir.isDirectory());

        // No temp files left behind; only the final target remains as a regular file.
        File[] files = dir.listFiles();
        assertTrue(files != null);
        for (File f : files) {
            if (f.isFile()) {
                assertEquals("only B's final cache file may remain", "c_same", f.getName());
            }
        }
    }

    @Test
    public void oldDownloadErrorAfterClearAllIsDroppedAndDoesNotAffectNewDownload() throws Exception {
        GatedFetcher fetcherA = new GatedFetcher(new byte[]{1}, true);
        GatedFetcher fetcherB = new GatedFetcher("fresh-B".getBytes(StandardCharsets.UTF_8), false);
        addFetcher("c_err", fetcherA);
        addFetcher("c_err", fetcherB);
        Recording oldCallback = new Recording();
        Recording newCallback = new Recording();

        cache.ensureFile("c_err", oldCallback);
        assertTrue(fetcherA.entered.await(3, TimeUnit.SECONDS));
        cache.clearAll();
        cache.ensureFile("c_err", newCallback);
        assertTrue(fetcherB.entered.await(3, TimeUnit.SECONDS));

        // Old A returns an error late; must not be delivered and must not remove B's waiters.
        fetcherA.release.countDown();
        assertTrue(fetcherA.exited.await(3, TimeUnit.SECONDS));
        sleep(200L);
        ui.runAll();
        assertTrue(oldCallback.errors.isEmpty());
        assertTrue(oldCallback.files.isEmpty());
        assertTrue(newCallback.files.isEmpty() && newCallback.errors.isEmpty());

        fetcherB.release.countDown();
        assertTrue(fetcherB.exited.await(3, TimeUnit.SECONDS));
        assertTrue(waitUntil(() -> ui.pendingCount() > 0, 2500));
        ui.runAll();
        assertEquals(1, newCallback.files.size());
        assertTrue(newCallback.errors.isEmpty());
        assertEquals("fresh-B", readFile(new File(dir, "c_err")));
    }

    @Test
    public void clearAllCancelsActiveFetcherAndSuppressesItsCallbacks() throws Exception {
        GatedFetcher fetcherA = new GatedFetcher("old".getBytes(StandardCharsets.UTF_8), false);
        addFetcher("c_cancel", fetcherA);
        Recording callback = new Recording();
        cache.ensureFile("c_cancel", callback);
        assertTrue(fetcherA.entered.await(3, TimeUnit.SECONDS));
        long before = cache.generation();

        cache.clearAll();
        assertTrue(cache.generation() != before);
        assertFalse(cache.isCurrent(before));
        assertTrue(fetcherA.cancelled);

        fetcherA.release.countDown();
        assertTrue(fetcherA.exited.await(3, TimeUnit.SECONDS));
        sleep(200L);
        ui.runAll();
        assertTrue(callback.files.isEmpty());
        assertTrue(callback.errors.isEmpty());
        assertFalse(new File(dir, "c_cancel").exists());
        File[] files = dir.listFiles();
        if (files != null) {
            for (File f : files) {
                assertFalse("no stale temp file may remain: " + f.getName(),
                        f.isFile() && f.getName().contains(".part-"));
            }
        }
    }

    @Test
    public void concurrentCallersForSameClipInOneGenerationShareOneFetchAndAllCallbacksFire() throws Exception {
        GatedFetcher fetcher = new GatedFetcher("shared".getBytes(StandardCharsets.UTF_8), false);
        addFetcher("c_shared", fetcher);
        Recording first = new Recording();
        Recording second = new Recording();

        cache.ensureFile("c_shared", first);
        assertTrue(fetcher.entered.await(3, TimeUnit.SECONDS));
        cache.ensureFile("c_shared", second);
        assertEquals("a concurrent caller in the same generation joins the download", 1, created.size());

        fetcher.release.countDown();
        assertTrue(fetcher.exited.await(3, TimeUnit.SECONDS));
        assertTrue(waitUntil(() -> ui.pendingCount() > 0, 2500));
        ui.runAll();
        assertEquals(1, first.files.size());
        assertEquals(1, second.files.size());
        assertTrue(first.errors.isEmpty() && second.errors.isEmpty());
        assertEquals("shared", readFile(new File(dir, "c_shared")));
    }

    @Test
    public void cachedFileFastPathIsGenerationChecked() throws Exception {
        File existing = new File(dir, "c_cached");
        writeFile(existing, "already-cached");
        Recording callback = new Recording();
        cache.ensureFile("c_cached", callback);
        assertTrue(waitUntil(() -> ui.pendingCount() > 0, 1500));
        // clearAll before the posted fast-path callback runs: it must be dropped.
        cache.clearAll();
        ui.runAll();
        assertTrue("stale cached-file callback must be dropped", callback.files.isEmpty());
        assertFalse(existing.exists());
        assertEquals(0, created.size());
    }
}
