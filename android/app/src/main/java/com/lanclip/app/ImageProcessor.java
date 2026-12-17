package com.lanclip.app;

import android.content.ContentResolver;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.net.Uri;

import androidx.exifinterface.media.ExifInterface;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;

/**
 * Turns any decodable clipboard/gallery image into something protocol v1 accepts:
 * JPEG quality ~88 with the long side &lt;= 2560, or PNG when the image has real transparency.
 * Result is always &lt;= 10 MiB.
 */
public final class ImageProcessor {

    public static final int MAX_SIDE = 2560;
    public static final int JPEG_QUALITY = 88;
    public static final long MAX_FILE_BYTES = 10L * 1024L * 1024L;
    public static final int MAX_SOURCE_BYTES = 96 * 1024 * 1024;

    private ImageProcessor() {
    }

    public static final class Prepared {
        public final byte[] bytes;
        public final String mime;
        public final int width;
        public final int height;

        Prepared(byte[] bytes, String mime, int width, int height) {
            this.bytes = bytes;
            this.mime = mime;
            this.width = width;
            this.height = height;
        }
    }

    public static final class ImageDecodeException extends Exception {
        public ImageDecodeException(String message) {
            super(message);
        }
    }

    public static final class ImageTooLargeException extends Exception {
        public ImageTooLargeException(String message) {
            super(message);
        }
    }

    /** Read a stream into memory with a hard cap; used for clipboard URIs, SAF and shares. */
    public static byte[] readBytes(InputStream in, int maxBytes) throws IOException, ImageTooLargeException {
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[65536];
            long total = 0L;
            int read;
            while ((read = in.read(buffer)) != -1) {
                total += read;
                if (total > maxBytes) {
                    throw new ImageTooLargeException("image source exceeds " + maxBytes + " bytes");
                }
                out.write(buffer, 0, read);
            }
            return out.toByteArray();
        } catch (OutOfMemoryError e) {
            throw new ImageTooLargeException("out of memory while reading image");
        }
    }

    public static byte[] readUri(ContentResolver resolver, Uri uri) throws IOException, ImageTooLargeException {
        try (InputStream in = resolver.openInputStream(uri)) {
            if (in == null) {
                throw new IOException("content resolver returned no stream");
            }
            return readBytes(in, MAX_SOURCE_BYTES);
        }
    }

    /**
     * Decode, orient, downscale and encode. Does not keep the source bitmap alive.
     */
    public static Prepared prepare(byte[] source) throws ImageDecodeException, ImageTooLargeException {
        if (source == null || source.length == 0) {
            throw new ImageDecodeException("empty image");
        }
        Bitmap bitmap = null;
        try {
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(source, 0, source.length, bounds);
            int srcW = bounds.outWidth;
            int srcH = bounds.outHeight;
            if (srcW <= 0 || srcH <= 0) {
                throw new ImageDecodeException("image cannot be decoded");
            }
            int sample = ImageMath.decodeSampleSize(srcW, srcH, ImageMath.MAX_DECODE_SIDE);
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = sample;
            options.inPreferredConfig = Bitmap.Config.ARGB_8888;
            bitmap = BitmapFactory.decodeByteArray(source, 0, source.length, options);
            if (bitmap == null) {
                throw new ImageDecodeException("bitmap decode failed");
            }

            int orientation = readOrientation(source);
            Bitmap oriented = applyOrientation(bitmap, orientation);
            if (oriented != bitmap) {
                bitmap.recycle();
                bitmap = oriented;
            }

            int[] target = ImageMath.scaleToMaxSide(bitmap.getWidth(), bitmap.getHeight(), MAX_SIDE);
            if (target[0] > 0 && (target[0] != bitmap.getWidth() || target[1] != bitmap.getHeight())) {
                Bitmap scaled = Bitmap.createScaledBitmap(bitmap, target[0], target[1], true);
                if (scaled != bitmap) {
                    bitmap.recycle();
                    bitmap = scaled;
                }
            }

            boolean transparent = hasTransparency(bitmap);
            Prepared result = transparent ? encodePngUnderLimit(bitmap) : encodeJpegUnderLimit(bitmap);
            LogStore.appInfo("image prepared: " + srcW + "x" + srcH + " sample=" + sample + " -> "
                    + result.width + "x" + result.height + " " + result.mime + " " + result.bytes.length
                    + " B transparent=" + transparent);
            return result;
        } catch (OutOfMemoryError e) {
            throw new ImageTooLargeException("out of memory while decoding image");
        } finally {
            if (bitmap != null && !bitmap.isRecycled()) {
                bitmap.recycle();
            }
        }
    }

    private static Prepared encodeJpegUnderLimit(Bitmap bitmap) throws ImageTooLargeException {
        int[] qualities = {JPEG_QUALITY, 80, 70, 60};
        for (int quality : qualities) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)) {
                throw new ImageTooLargeException("JPEG encoder failed");
            }
            byte[] data = out.toByteArray();
            if (data.length <= MAX_FILE_BYTES) {
                return new Prepared(data, "image/jpeg", bitmap.getWidth(), bitmap.getHeight());
            }
        }
        throw new ImageTooLargeException("JPEG exceeds 10 MiB");
    }

    private static Prepared encodePngUnderLimit(Bitmap source) throws ImageTooLargeException {
        Bitmap current = source;
        try {
            for (int attempt = 0; attempt < 5; attempt++) {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                if (!current.compress(Bitmap.CompressFormat.PNG, 100, out)) {
                    throw new ImageTooLargeException("PNG encoder failed");
                }
                byte[] data = out.toByteArray();
                if (data.length <= MAX_FILE_BYTES) {
                    return new Prepared(data, "image/png", current.getWidth(), current.getHeight());
                }
                int longSide = Math.max(current.getWidth(), current.getHeight());
                int nextSide = Math.max(320, (int) Math.round(longSide * 0.75));
                int[] smaller = ImageMath.scaleToMaxSide(current.getWidth(), current.getHeight(), nextSide);
                Bitmap next = Bitmap.createScaledBitmap(current, smaller[0], smaller[1], true);
                if (next == current) {
                    break;
                }
                if (current != source) {
                    current.recycle();
                }
                current = next;
            }
            throw new ImageTooLargeException("transparent PNG exceeds 10 MiB even after downscaling");
        } finally {
            if (current != source && !current.isRecycled()) {
                current.recycle();
            }
        }
    }

    /** True only when at least one pixel is not fully opaque (alpha != 0xFF). */
    static boolean hasTransparency(Bitmap bitmap) {
        if (!bitmap.hasAlpha()) {
            return false;
        }
        int width = bitmap.getWidth();
        int height = bitmap.getHeight();
        if (width <= 0 || height <= 0) {
            return false;
        }
        int[] row = new int[width];
        for (int y = 0; y < height; y++) {
            bitmap.getPixels(row, 0, width, 0, y, width, 1);
            for (int x = 0; x < width; x++) {
                if ((row[x] >>> 24) != 0xFF) {
                    return true;
                }
            }
        }
        return false;
    }

    private static int readOrientation(byte[] source) {
        try (ByteArrayInputStream in = new ByteArrayInputStream(source)) {
            ExifInterface exif = new ExifInterface(in);
            return exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL);
        } catch (Throwable ignored) {
            return ExifInterface.ORIENTATION_NORMAL;
        }
    }

    private static Bitmap applyOrientation(Bitmap source, int orientation) {
        if (orientation == ExifInterface.ORIENTATION_NORMAL || orientation == ExifInterface.ORIENTATION_UNDEFINED) {
            return source;
        }
        Matrix matrix = new Matrix();
        switch (orientation) {
            case ExifInterface.ORIENTATION_FLIP_HORIZONTAL:
                matrix.setScale(-1f, 1f);
                break;
            case ExifInterface.ORIENTATION_ROTATE_180:
                matrix.setRotate(180f);
                break;
            case ExifInterface.ORIENTATION_FLIP_VERTICAL:
                matrix.setScale(1f, -1f);
                break;
            case ExifInterface.ORIENTATION_TRANSPOSE:
                matrix.setRotate(90f);
                matrix.postScale(-1f, 1f);
                break;
            case ExifInterface.ORIENTATION_ROTATE_90:
                matrix.setRotate(90f);
                break;
            case ExifInterface.ORIENTATION_TRANSVERSE:
                matrix.setRotate(270f);
                matrix.postScale(-1f, 1f);
                break;
            case ExifInterface.ORIENTATION_ROTATE_270:
                matrix.setRotate(270f);
                break;
            default:
                return source;
        }
        try {
            Bitmap rotated = Bitmap.createBitmap(source, 0, 0, source.getWidth(), source.getHeight(), matrix, true);
            return rotated != null ? rotated : source;
        } catch (Throwable ignored) {
            return source;
        }
    }
}
