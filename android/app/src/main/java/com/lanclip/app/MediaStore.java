package com.lanclip.app;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Disk + memory cache for authenticated image clips. The original PNG/JPEG bytes are kept under
 * filesDir/media/<clipId> so the clipboard ContentProvider can serve them; thumbnails are LRU
 * cached in memory. All callbacks are delivered on the main thread.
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
    private final Object waitLock = new Object();
    private final Map<String, List<FileCallback>> waitingFiles = new HashMap<>();

    private MediaStore(Context context) {
        appContext = context.getApplicationContext();
        int maxKb = (int) Math.min(24L * 1024L, Runtime.getRuntime().maxMemory() / 1024L / 8L);
        memory = new LruCache<String, Bitmap>(Math.max(4096, maxKb)) {
            @Override
            protected int sizeOf(String key, Bitmap value) {
                return Math.max(1, value.getByteCount() / 1024);
            }
        };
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
     * needed), then call back with the file. Concurrent callers share one download.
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
        final File target = fileFor(appContext, clipId);
        if (target.isFile() && target.length() > 0) {
            main.post(new Runnable() {
                @Override
                public void run() {
                    callback.onFile(target);
                }
            });
            return;
        }
        final boolean owner;
        synchronized (waitLock) {
            List<FileCallback> list = waitingFiles.get(clipId);
            if (list == null) {
                list = new ArrayList<>();
                waitingFiles.put(clipId, list);
                owner = true;
            } else {
                owner = false;
            }
            list.add(callback);
        }
        if (!owner) {
            return;
        }
        pool.execute(new Runnable() {
            @Override
            public void run() {
                ApiException error = null;
                File result = null;
                try {
                    File dir = dir(appContext);
                    if (!dir.exists() && !dir.mkdirs()) {
                        throw new IOException("cannot create media directory");
                    }
                    ApiClient client = ApiClient.forStoredPairing(appContext);
                    ApiClient.Media media = client.getMedia(clipId);
                    File temp = new File(dir, clipId + ".part");
                    try (FileOutputStream out = new FileOutputStream(temp, false)) {
                        out.write(media.bytes);
                    }
                    if (target.exists() && !target.delete()) {
                        // fall through: rename may still replace on some file systems
                    }
                    if (!temp.renameTo(target)) {
                        try (FileOutputStream out = new FileOutputStream(target, false)) {
                            out.write(media.bytes);
                        }
                        //noinspection ResultOfMethodCallIgnored
                        temp.delete();
                    }
                    if (!target.isFile() || target.length() <= 0) {
                        throw new IOException("cached media file is empty");
                    }
                    result = target;
                    LogStore.appInfo("media cached: id=" + clipId + " mime=" + media.mime
                            + " bytes=" + media.bytes.length);
                } catch (ApiException e) {
                    error = e;
                } catch (Exception e) {
                    error = new ApiException(ApiException.Kind.NETWORK, "media cache failed: "
                            + LogStore.describe(e));
                    LogStore.appError("media cache failed: id=" + clipId, e);
                }
                final ApiException finalError = error;
                final File finalFile = result;
                List<FileCallback> callbacks;
                synchronized (waitLock) {
                    callbacks = waitingFiles.remove(clipId);
                }
                main.post(new Runnable() {
                    @Override
                    public void run() {
                        if (callbacks == null) {
                            return;
                        }
                        for (FileCallback cb : callbacks) {
                            if (finalFile != null) {
                                cb.onFile(finalFile);
                            } else {
                                cb.onError(finalError != null
                                        ? finalError
                                        : new ApiException(ApiException.Kind.NETWORK, "media download failed"));
                            }
                        }
                    }
                });
            }
        });
    }

    /**
     * Load a downsampled bitmap for list display. Uses the memory cache, then disk cache, then
     * network (authenticated). Callbacks are on the main thread.
     */
    public void loadBitmap(final String clipId, final int reqWidth, final int reqHeight,
                           final BitmapCallback callback) {
        Bitmap cached = memory.get(clipId);
        if (cached != null && !cached.isRecycled()) {
            main.post(new Runnable() {
                @Override
                public void run() {
                    callback.onBitmap(cached);
                }
            });
            return;
        }
        ensureFile(clipId, new FileCallback() {
            @Override
            public void onFile(final File file) {
                pool.execute(new Runnable() {
                    @Override
                    public void run() {
                        final Bitmap bitmap = decodeThumbnail(file, reqWidth, reqHeight);
                        if (bitmap == null) {
                            LogStore.appWarn("thumbnail decode failed: id=" + clipId);
                            //noinspection ResultOfMethodCallIgnored
                            file.delete();
                            main.post(new Runnable() {
                                @Override
                                public void run() {
                                    callback.onError(new ApiException(ApiException.Kind.BAD_RESPONSE,
                                            "image decode failed"));
                                }
                            });
                            return;
                        }
                        memory.put(clipId, bitmap);
                        main.post(new Runnable() {
                            @Override
                            public void run() {
                                callback.onBitmap(bitmap);
                            }
                        });
                    }
                });
            }

            @Override
            public void onError(ApiException error) {
                callback.onError(error);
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
        if (clipId == null) {
            return;
        }
        memory.remove(clipId);
        File file = fileFor(appContext, clipId);
        if (file.isFile()) {
            //noinspection ResultOfMethodCallIgnored
            file.delete();
        }
    }

    /**
     * Remove every cached clipboard image (memory + filesDir/media). Called on disconnect,
     * v1 401 and switching computers: clipboard image cache is not retained as offline history.
     */
    public void clearAll() {
        try {
            memory.evictAll();
            synchronized (waitLock) {
                waitingFiles.clear();
            }
            File directory = dir(appContext);
            File[] files = directory.listFiles();
            if (files != null) {
                for (File file : files) {
                    if (file != null && file.isFile()) {
                        //noinspection ResultOfMethodCallIgnored
                        file.delete();
                    }
                }
            }
            LogStore.appInfo("media cache cleared");
        } catch (RuntimeException e) {
            LogStore.appWarn("media cache clear failed: " + LogStore.describe(e));
        }
    }
}
