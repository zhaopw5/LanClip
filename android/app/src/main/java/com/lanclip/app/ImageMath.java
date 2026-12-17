package com.lanclip.app;

/** Pure arithmetic helpers for image decoding/encoding; unit-testable on the JVM. */
public final class ImageMath {

    /** Bytes we are willing to decode in one pass; sampled dimensions stay at or below this. */
    public static final int MAX_DECODE_SIDE = 3840;

    private ImageMath() {
    }

    /**
     * Largest power-of-two inSampleSize that keeps the decoded long side at or below
     * maxDecodeSide. Very large originals are sampled before decoding so we do not allocate a
     * full-resolution bitmap.
     */
    public static int decodeSampleSize(int srcWidth, int srcHeight, int maxDecodeSide) {
        if (srcWidth <= 0 || srcHeight <= 0 || maxDecodeSide <= 0) {
            return 1;
        }
        long longSide = Math.max(srcWidth, srcHeight);
        int sample = 1;
        while (longSide / sample > maxDecodeSide && sample < (1 << 20)) {
            sample *= 2;
        }
        return sample;
    }

    /**
     * Fit (width, height) inside maxSide x maxSide, preserving aspect ratio. Never upscales.
     * Returns {0, 0} for invalid input.
     */
    public static int[] scaleToMaxSide(int width, int height, int maxSide) {
        if (width <= 0 || height <= 0 || maxSide <= 0) {
            return new int[]{0, 0};
        }
        int longSide = Math.max(width, height);
        if (longSide <= maxSide) {
            return new int[]{width, height};
        }
        double ratio = (double) maxSide / (double) longSide;
        int w = (int) Math.round(width * ratio);
        int h = (int) Math.round(height * ratio);
        return new int[]{Math.max(1, w), Math.max(1, h)};
    }

    public static boolean isPng(byte[] data) {
        return data != null && data.length >= 8
                && (data[0] & 0xFF) == 0x89 && data[1] == 'P' && data[2] == 'N' && data[3] == 'G'
                && (data[4] & 0xFF) == 0x0D && (data[5] & 0xFF) == 0x0A
                && (data[6] & 0xFF) == 0x1A && (data[7] & 0xFF) == 0x0A;
    }

    public static boolean isJpeg(byte[] data) {
        return data != null && data.length >= 3
                && (data[0] & 0xFF) == 0xFF && (data[1] & 0xFF) == 0xD8 && (data[2] & 0xFF) == 0xFF;
    }

    /** MIME type sniffed from magic bytes, or null when unknown. */
    public static String mimeOf(byte[] data) {
        if (isPng(data)) {
            return "image/png";
        }
        if (isJpeg(data)) {
            return "image/jpeg";
        }
        return null;
    }
}
