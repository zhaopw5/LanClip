package com.lanclip.app;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;

import java.io.File;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Disk + memory cache for authenticated image clips. The original PNG/JPEG bytes are kept under
 * filesDir/media/<clipId> so the clipboard ContentProvider can serve them; thumbnails are LRU
 * cached in memory. All callbacks are delivered on the main thread.
 *
 * <p>Phase 07-R1-2: downloads are delegated to {@link MediaFileCache}, which pins the fetcher's
 * credentials at request time and guards commits/callbacks with a cache generation. After
 * {@link #clearAll()} a returning old download can neither rebuild the previous computer's cache
 * nor remove/replace a newer same-id download's callbacks. The thumbnail memory cache is also
 * generation-checked so a late decode cannot reinsert the old computer's bitmap.</p>
 */
public final class MediaStore {

    public interface FileCallback {
        void onFile(File file);

        void onError(ApiException error);
    }

    public interface BitmapCallback {
        void onBitmap(Bitmap bitmap);

        void onError(ApiException error);
    }

    private static volatile MediaStore instance;

    private final Context appContext;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService pool = Executors.newFixedThreadPool(3);
    private final LruCache<String, Bitmap> memory;
    private final Object memoryLock = new Object();
    private final MediaFileCache cache;

    private MediaStore(Context context) {
        appContext = context.getApplicationContext();
        int maxKb = (int) Math.min(24L * 1024L, Runtime.getRuntime().maxMemory() / 1024L / 8L);
        memory = new LruCache<String, Bitmap>(Math.max(4096, maxKb)) {
            @Override
            protected int sizeOf(String key, Bitmap value) {
                return Math.max(1, value.getByteCount() / 1024);
            }
        };
        cache = new MediaFileCache(dir(appContext), pool, runnable -> main.post(runnable), clipId -> {
            // Pin credentials when the request is created (caller/UI thread), not inside the
            // worker: a later pairing switch can never redirect this download.
            final ApiClient client = ApiClient.forStoredPairing(appContext);
            return new MediaFileCache.Fetcher() {
                @Override
                public byte[] fetch() throws ApiException {
                    return client.getMedia(clipId).bytes;
                }

                @Override
                public void cancel() {
                    client.disconnectActive();
                }
            };
        });
    }

    public static MediaStore get(Context context) {
        if (instance == null) {
            synchronized (MediaStore.class) {
                if (instance == null) {
                    instance = new MediaStore(context);
                }
            }
        }
        return instance;
    }

    public static File dir(Context context) {
        return new File(context.getApplicationContext().getFilesDir(), "media");
    }

    public static File fileFor(Context context, String clipId) {
        return new File(dir(context), clipId);
    }

    /** Only ids that are safe as file names are accepted (clip ids are c_<hex> in protocol v1). */
    public static String validateId(String clipId) {
        if (clipId == null || !clipId.matches("[A-Za-z0-9_-]{1,80}")) {
            return null;
        }
        return clipId;
    }

    /**
     * Ensure the original media bytes for clipId are cached on disk (downloads with auth if
     * needed), then call back with the file. Concurrent callers for the same pairing share one
     * download; callbacks from a previous pairing generation are dropped after clearAll().
     */
    public void ensureFile(final String clipId, final FileCallback callback) {
        if (validateId(clipId) == null) {
            main.post(new Runnable() {
                @Override
                public void run() {
                    callback.onError(new ApiException(ApiException.Kind.BAD_RESPONSE, "invalid media id"));
                }
            });
            return;
        }
        cache.ensureFile(clipId, new MediaFileCache.Callback() {
            @Override
            public void onFile(File file) {
                callback.onFile(file);
            }

            @Override
            public void onError(ApiException error) {
                callback.onError(error);
            }
        });
    }

    /**
     * Load a downsampled bitmap for list display. Uses the memory cache, then disk cache, then
     * network (authenticated). Callbacks are on the main thread. Generation checks prevent a
     * thumbnail produced for the previous computer from being reinserted or delivered after
     * clearAll().
     */
    public void loadBitmap(final String clipId, final int reqWidth, final int reqHeight,
                           final BitmapCallback callback) {
        final long generation = cache.generation();
        Bitmap cached;
        synchronized (memoryLock) {
            cached = memory.get(clipId);
        }
        if (cached != null && !cached.isRecycled()) {
            final Bitmap hit = cached;
            main.post(new Runnable() {
                @Override
                public void run() {
                    if (cache.isCurrent(generation)) {
                        callback.onBitmap(hit);
                    }
                }
            });
            return;
        }
        cache.ensureFile(clipId, new MediaFileCache.Callback() {
            @Override
            public void onFile(final File file) {
                if (!cache.isCurrent(generation)) {
                    return;
                }
                pool.execute(new Runnable() {
                    @Override
                    public void run() {
                        final Bitmap bitmap = decodeThumbnail(file, reqWidth, reqHeight);
                        if (bitmap == null) {
                            LogStore.appWarn("thumbnail decode failed: id=" + clipId);
                            if (cache.isCurrent(generation)) {
                                //noinspection ResultOfMethodCallIgnored
                                file.delete();
                                main.post(new Runnable() {
                                    @Override
                                    public void run() {
                                        if (cache.isCurrent(generation)) {
                                            callback.onError(new ApiException(ApiException.Kind.BAD_RESPONSE,
                                                    "image decode failed"));
                                        }
                                    }
                                });
                            }
                            return;
                        }
                        synchronized (memoryLock) {
                            if (!cache.isCurrent(generation)) {
                                bitmap.recycle();
                                return;
                            }
                            memory.put(clipId, bitmap);
                        }
                        main.post(new Runnable() {
                            @Override
                            public void run() {
                                if (cache.isCurrent(generation)) {
                                    callback.onBitmap(bitmap);
                                }
                            }
                        });
                    }
                });
            }

            @Override
            public void onError(final ApiException error) {
                if (cache.isCurrent(generation)) {
                    callback.onError(error);
                }
            }
        });
    }

    private static Bitmap decodeThumbnail(File file, int reqWidth, int reqHeight) {
        try {
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeFile(file.getAbsolutePath(), bounds);
            int width = bounds.outWidth;
            int height = bounds.outHeight;
            if (width <= 0 || height <= 0) {
                return null;
            }
            int wanted = Math.min(2560, Math.max(1280, Math.max(reqWidth, reqHeight) * 2));
            int sample = ImageMath.decodeSampleSize(width, height, wanted);
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = sample;
            options.inPreferredConfig = Bitmap.Config.ARGB_8888;
            return BitmapFactory.decodeFile(file.getAbsolutePath(), options);
        } catch (Throwable t) {
            LogStore.appWarn("thumbnail decode error: " + LogStore.describe(t));
            return null;
        }
    }

    /** Drop a bad cached file so the next attempt re-downloads it. */
    public void invalidate(String clipId) {
        if (validateId(clipId) == null) {
            return;
        }
        synchronized (memoryLock) {
            memory.remove(clipId);
        }
        File file = fileFor(appContext, clipId);
        if (file.isFile()) {
            //noinspection ResultOfMethodCallIgnored
            file.delete();
        }
    }

    /**
     * Remove every cached clipboard image (memory + filesDir/media) and invalidate in-flight
     * downloads. Called on disconnect, v1 401 and switching computers: clipboard image cache is
     * not retained as offline history.
     */
    public void clearAll() {
        // Bump the cache generation and delete owned files first; then evict thumbnails. A late
        // decode checks the generation inside memoryLock and cannot reinsert an old bitmap.
        cache.clearAll();
        synchronized (memoryLock) {
            memory.evictAll();
        }
    }
}
