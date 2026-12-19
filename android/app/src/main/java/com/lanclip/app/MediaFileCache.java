package com.lanclip.app;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Generation-guarded on-disk media cache (Phase 07-R1-2), extracted from MediaStore so the
 * download/clearAll race can be tested on a plain JVM.
 *
 * <p>{@link #clearAll()} bumps the generation, cancels active fetchers (best effort) and deletes
 * only regular files directly inside the app's own media directory. A download that returns after
 * clearAll sees a stale generation: it deletes only its unique {@code .part-*} temp file, never
 * writes the target, never removes a newer same-id download's callbacks, and never invokes its
 * old callbacks. New downloads for the same clip id on the next pairing have their own
 * {@link Download} object and callback list.</p>
 */
public final class MediaFileCache {

    public interface Fetcher {
        /** Fetch the media bytes using credentials pinned when this fetcher was created. */
        byte[] fetch() throws ApiException;

        /** Best-effort abort of an in-flight request (e.g. ApiClient.disconnectActive). */
        void cancel();
    }

    public interface FetcherFactory {
        Fetcher create(String clipId) throws ApiException;
    }

    public interface Callback {
        void onFile(File file);

        void onError(ApiException error);
    }

    private static final class Download {
        final long attemptId;
        final long generation;
        final String clipId;
        final Fetcher fetcher;
        final List<Callback> callbacks = new ArrayList<>();

        Download(long attemptId, long generation, String clipId, Fetcher fetcher) {
            this.attemptId = attemptId;
            this.generation = generation;
            this.clipId = clipId;
            this.fetcher = fetcher;
        }
    }

    private static final String ID_PATTERN = "[A-Za-z0-9_-]{1,80}";

    private final File dir;
    private final ExecutorService pool;
    private final Executor ui;
    private final FetcherFactory factory;
    private final Object lock = new Object();
    private final AtomicLong attempts = new AtomicLong();
    private final Map<String, Download> waiting = new HashMap<>();
    private final Set<Download> active =
            Collections.newSetFromMap(new IdentityHashMap<Download, Boolean>());
    private long generation = 1L;

    public MediaFileCache(File dir, ExecutorService pool, Executor ui, FetcherFactory factory) {
        this.dir = dir;
        this.pool = pool;
        this.ui = ui;
        this.factory = factory;
    }

    public long generation() {
        synchronized (lock) {
            return generation;
        }
    }

    public boolean isCurrent(long generationAtRequest) {
        synchronized (lock) {
            return generation == generationAtRequest;
        }
    }

    public File fileFor(String clipId) {
        return new File(dir, clipId);
    }

    public void ensureFile(final String clipId, final Callback callback) {
        if (callback == null) {
            return;
        }
        if (clipId == null || !clipId.matches(ID_PATTERN)) {
            postError(new ApiException(ApiException.Kind.BAD_RESPONSE, "invalid media id"), callback);
            return;
        }
        final File target = new File(dir, clipId);
        final Download download;
        final boolean owner;
        synchronized (lock) {
            if (target.isFile() && target.length() > 0) {
                final long gen = generation;
                final File file = target;
                ui.execute(() -> {
                    synchronized (lock) {
                        if (gen != generation) {
                            return;
                        }
                    }
                    callback.onFile(file);
                });
                return;
            }
            Download existing = waiting.get(clipId);
            if (existing != null && existing.generation == generation) {
                existing.callbacks.add(callback);
                return;
            }
            Fetcher fetcher;
            try {
                fetcher = factory.create(clipId);
            } catch (ApiException e) {
                postError(e, callback);
                return;
            } catch (RuntimeException e) {
                postError(new ApiException(ApiException.Kind.NETWORK, "media fetcher creation failed"), callback);
                return;
            }
            if (fetcher == null) {
                postError(new ApiException(ApiException.Kind.NETWORK, "media fetcher unavailable"), callback);
                return;
            }
            download = new Download(attempts.incrementAndGet(), generation, clipId, fetcher);
            download.callbacks.add(callback);
            waiting.put(clipId, download);
            active.add(download);
            owner = true;
        }
        if (owner) {
            try {
                pool.execute(() -> runDownload(download));
            } catch (RuntimeException e) {
                finishError(download, new ApiException(ApiException.Kind.NETWORK, "media worker unavailable"),
                        tempFile(download));
            }
        }
    }

    private File tempFile(Download d) {
        // Unique per attempt + generation: an old attempt can only ever delete its own temp file.
        return new File(dir, d.clipId + ".part-" + d.attemptId + "-" + d.generation);
    }

    private void runDownload(Download d) {
        File temp = tempFile(d);
        try {
            if (!dir.exists() && !dir.mkdirs()) {
                throw new ApiException(ApiException.Kind.NETWORK, "cannot create media directory");
            }
            byte[] bytes = d.fetcher.fetch();
            if (bytes == null || bytes.length == 0) {
                throw new ApiException(ApiException.Kind.BAD_RESPONSE, "empty media response");
            }
            try (FileOutputStream out = new FileOutputStream(temp, false)) {
                out.write(bytes);
            }
            File target = new File(dir, d.clipId);
            List<Callback> callbacks = null;
            boolean stale;
            synchronized (lock) {
                active.remove(d);
                stale = d.generation != generation;
                if (!stale) {
                    if (target.exists()) {
                        //noinspection ResultOfMethodCallIgnored
                        target.delete();
                    }
                    if (!temp.renameTo(target)) {
                        try (FileOutputStream out = new FileOutputStream(target, false)) {
                            out.write(bytes);
                        }
                    }
                    Download mapped = waiting.get(d.clipId);
                    if (mapped == d) {
                        waiting.remove(d.clipId);
                    }
                    callbacks = new ArrayList<>(d.callbacks);
                }
            }
            if (stale) {
                deleteQuietly(temp);
                LogStore.appInfo("media download ignored: stale generation (id=" + d.clipId + ")");
                return;
            }
            deleteQuietly(temp);
            final List<Callback> cbs = callbacks;
            final long gen = d.generation;
            final File file = target;
            ui.execute(() -> {
                synchronized (lock) {
                    if (gen != generation) {
                        return;
                    }
                }
                if (cbs != null) {
                    for (Callback cb : cbs) {
                        cb.onFile(file);
                    }
                }
            });
        } catch (ApiException e) {
            finishError(d, e, temp);
        } catch (Throwable t) {
            finishError(d, new ApiException(ApiException.Kind.NETWORK,
                    "media cache failed: " + LogStore.describe(t)), temp);
        }
    }

    private void finishError(Download d, ApiException error, File temp) {
        List<Callback> callbacks = null;
        boolean stale;
        synchronized (lock) {
            active.remove(d);
            stale = d.generation != generation;
            if (!stale) {
                Download mapped = waiting.get(d.clipId);
                if (mapped == d) {
                    waiting.remove(d.clipId);
                }
                callbacks = new ArrayList<>(d.callbacks);
            }
        }
        deleteQuietly(temp);
        if (stale) {
            LogStore.appInfo("media download failure ignored: stale generation (id=" + d.clipId + ")");
            return;
        }
        final List<Callback> cbs = callbacks;
        final long gen = d.generation;
        ui.execute(() -> {
            synchronized (lock) {
                if (gen != generation) {
                    return;
                }
            }
            if (cbs != null) {
                for (Callback cb : cbs) {
                    cb.onError(error);
                }
            }
        });
    }

    private void postError(final ApiException error, final Callback callback) {
        final long gen = generation();
        ui.execute(() -> {
            synchronized (lock) {
                if (gen != generation) {
                    return;
                }
            }
            callback.onError(error);
        });
    }

    /** Only regular files directly inside our own media directory are removed. */
    private void deleteOwnedFilesLocked() {
        File[] files = dir.listFiles();
        if (files == null) {
            return;
        }
        for (File file : files) {
            if (file != null && file.isFile()) {
                //noinspection ResultOfMethodCallIgnored
                file.delete();
            }
        }
    }

    private static void deleteQuietly(File file) {
        try {
            if (file != null && file.isFile()) {
                //noinspection ResultOfMethodCallIgnored
                file.delete();
            }
        } catch (RuntimeException ignored) {
            // best effort
        }
    }

    /**
     * Bump generation, drop callbacks of all current downloads, abort fetchers and delete the
     * app-owned media files. Called when pairing is cleared / 401 / switching computers.
     */
    public void clearAll() {
        List<Fetcher> toCancel = new ArrayList<>();
        synchronized (lock) {
            generation++;
            waiting.clear();
            for (Download d : active) {
                toCancel.add(d.fetcher);
            }
            deleteOwnedFilesLocked();
        }
        for (Fetcher fetcher : toCancel) {
            try {
                fetcher.cancel();
            } catch (Throwable ignored) {
                // best effort
            }
        }
        LogStore.appInfo("media cache cleared (generation=" + generation + ")");
    }
}
