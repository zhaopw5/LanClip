package com.lanclip.app;

/**
 * Storage boundary for pairing identity + the single pending share. Implemented by {@link Prefs}
 * on Android and by an in-memory fake in JVM tests, so the delivery state machine never touches
 * SharedPreferences directly.
 */
public interface ShareStore {

    /** Current pairing binding, or null when unpaired. Generates a session id for legacy pairings. */
    PairingBinding currentBinding();

    /** The persisted pending share, or null when there is none. */
    PendingShare readPendingShare();

    /** Atomically (synchronously) replace the pending share. */
    void writePendingShare(PendingShare pending);

    /** Remove the pending share record (content file cleanup is separate and ownership-checked). */
    void clearPendingShare();
}
