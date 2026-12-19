package com.lanclip.app;

/**
 * In-memory credential snapshot for one already-pinned pairing binding.
 *
 * <p>Captured on the UI thread when a send task is submitted and handed to that task only. It
 * is never persisted, never logged, and never re-read for a different computer. {@link #token}
 * must not appear in logs or test assertions' messages.</p>
 */
public final class DeliveryCredentials {

    public final PairingBinding binding;
    public final String host;
    public final int port;
    public final String token;

    public DeliveryCredentials(PairingBinding binding, String host, int port, String token) {
        this.binding = binding;
        this.host = host == null ? "" : host;
        this.port = port;
        this.token = token == null ? "" : token;
    }

    @Override
    public String toString() {
        return "DeliveryCredentials{" + binding + ", " + host + ":" + port + ", token=***}";
    }
}
