package com.lanclip.app;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;

/**
 * Bounded stream copy with exact byte accounting. Pure Java so the response caps and the
 * over-limit path can be unit tested on the JVM.
 */
public final class LimitedReader {

    private static final int BUFFER_SIZE = 16 * 1024;

    /** Thrown as soon as the number of bytes read exceeds the configured cap. */
    public static final class TooLargeException extends IOException {
        /** Total bytes consumed from the stream, including the chunk that crossed the limit. */
        public final long bytesRead;
        /** The configured maximum in bytes. */
        public final long limitBytes;

        public TooLargeException(long bytesRead, long limitBytes) {
            super("response exceeds the client limit of " + limitBytes + " bytes (read "
                    + bytesRead + " bytes so far)");
            this.bytesRead = bytesRead;
            this.limitBytes = limitBytes;
        }
    }

    private LimitedReader() {
    }

    /**
     * Read the whole stream, or throw {@link TooLargeException} before buffering more than
     * {@code maxBytes}. A stream of exactly {@code maxBytes} bytes is accepted. Null input is
     * treated as an empty stream.
     */
    public static byte[] read(InputStream in, long maxBytes) throws IOException, TooLargeException {
        if (in == null) {
            return new byte[0];
        }
        if (maxBytes < 0) {
            throw new IllegalArgumentException("maxBytes must not be negative");
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[BUFFER_SIZE];
        long total = 0L;
        int read;
        while ((read = in.read(buffer)) != -1) {
            if (read == 0) {
                continue;
            }
            total += read;
            if (total > maxBytes) {
                throw new TooLargeException(total, maxBytes);
            }
            out.write(buffer, 0, read);
        }
        return out.toByteArray();
    }
}
