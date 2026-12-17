package com.lanclip.app;

/**
 * Hard client-side response caps in bytes. Kept in a pure-Java class so the caps and the bounded
 * reader can be unit tested on the JVM.
 */
public final class ApiLimits {

    /**
     * JSON responses: /api/pair, /api/info, GET /api/clips, POST /api/clips.
     * Worst case for 50 text clips is 50 x 100,000 UTF-16 chars. Even when a legacy server
     * escapes every character as a unicode escape (~15 MB) or sends multi-byte UTF-8, 40 MiB
     * leaves ample headroom while still being a firm upper bound.
     */
    public static final long MAX_JSON_BYTES = 40L * 1024L * 1024L;

    /**
     * Image downloads: GET /api/media/{id}. The server-side image cap is 10 MiB, so 24 MiB is
     * already generous; kept separate so a 40 MiB JSON cap does not also widen media reads.
     */
    public static final long MAX_MEDIA_BYTES = 24L * 1024L * 1024L;

    private ApiLimits() {
    }
}
