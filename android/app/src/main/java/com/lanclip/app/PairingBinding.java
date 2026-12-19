package com.lanclip.app;

import java.util.Objects;

/**
 * Identity of one pairing session (Phase 07-R1).
 *
 * <p>{@code receiverId} pins the receiving computer (normalized host:port); {@code sessionId}
 * is a fresh random id generated whenever {@code Prefs.savePairing} creates a new pairing.
 * Together they identify "this computer, this pairing". The token is deliberately NOT part of
 * this value and is never persisted here: credentials are only read from {@link Prefs} into
 * memory at the moment a send task is submitted.</p>
 */
public final class PairingBinding {

    public final String receiverId;
    public final String sessionId;

    public PairingBinding(String receiverId, String sessionId) {
        this.receiverId = receiverId == null ? "" : receiverId.trim();
        this.sessionId = sessionId == null ? "" : sessionId.trim();
    }

    /** Stable receiver identifier for a computer address (e.g. {@code 192.168.1.9:8765}). */
    public static String receiverIdFor(String host, int port) {
        return new ServerAddress(host, port).hostPort();
    }

    public boolean isComplete() {
        return !receiverId.isEmpty() && !sessionId.isEmpty();
    }

    @Override
    public boolean equals(Object other) {
        if (this == other) {
            return true;
        }
        if (!(other instanceof PairingBinding)) {
            return false;
        }
        PairingBinding that = (PairingBinding) other;
        return receiverId.equals(that.receiverId) && sessionId.equals(that.sessionId);
    }

    @Override
    public int hashCode() {
        return Objects.hash(receiverId, sessionId);
    }

    /** Safe for logs: no token, code or clipboard content. */
    @Override
    public String toString() {
        return receiverId + "#" + sessionId;
    }
}
