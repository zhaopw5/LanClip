package com.lanclip.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

import java.util.UUID;

/**
 * SharedPreferences-backed local state: pairing credentials, device name, UI language and a
 * pending share that arrived before pairing completed. Secrets are never logged.
 *
 * <p>Phase 07-R1-2: each successful pairing also mints a random {@code pairingSessionId}; the
 * token remains stored only under its original key and is never copied into pending records.
 * Pending shares persist their explicit origin plus (when bound) receiverId + sessionId +
 * attempt state + idempotency clientId.</p>
 */
public final class Prefs implements ShareStore {

    private static final String FILE = "lanclip_prefs";

    private static final String K_TOKEN = "token";
    private static final String K_DEVICE_ID = "deviceId";
    private static final String K_SERVER_NAME = "serverName";
    private static final String K_HOST = "host";
    private static final String K_PORT = "port";
    private static final String K_DEVICE_NAME = "deviceName";
    private static final String K_LANGUAGE = "language";
    private static final String K_PENDING_KIND = "pendingKind";
    private static final String K_PENDING_TEXT = "pendingText";
    private static final String K_PENDING_IMAGE = "pendingImagePath";
    private static final String K_PENDING_ORIGIN = "pendingOrigin";
    private static final String K_PENDING_RECEIVER = "pendingReceiverId";
    private static final String K_PENDING_SESSION = "pendingSessionId";
    private static final String K_PENDING_ATTEMPT = "pendingAttempt";
    private static final String K_PENDING_CLIENT_ID = "pendingClientId";
    private static final String K_PAIRING_SESSION = "pairingSessionId";

    private static final String ORIGIN_FIRST = "first_share";
    private static final String ORIGIN_BOUND = "bound";
    private static final String ATTEMPT_IN_FLIGHT = "in_flight";

    private static volatile Prefs instance;

    private final SharedPreferences sp;

    private Prefs(Context context) {
        Context appContext = context.getApplicationContext();
        sp = appContext.getSharedPreferences(FILE, Context.MODE_PRIVATE);
    }

    /** Package-visible test seam: lets JVM tests exercise the exact persistence mapping. */
    Prefs(SharedPreferences sp) {
        this.sp = sp;
    }

    public static Prefs get(Context context) {
        if (instance == null) {
            synchronized (Prefs.class) {
                if (instance == null) {
                    instance = new Prefs(context);
                }
            }
        }
        return instance;
    }

    // ---- pairing ---------------------------------------------------------

    public boolean isPaired() {
        return !getToken().isEmpty() && !getHost().isEmpty() && getPort() > 0 && !getDeviceId().isEmpty();
    }

    public void savePairing(String token, String deviceId, String serverName, String host, int port) {
        // A new pairing always gets a fresh session id, even for the same computer address.
        String pairingSession = "p_" + UUID.randomUUID().toString().replace("-", "");
        sp.edit()
                .putString(K_TOKEN, token)
                .putString(K_DEVICE_ID, deviceId)
                .putString(K_SERVER_NAME, serverName)
                .putString(K_HOST, host)
                .putInt(K_PORT, port)
                .putString(K_PAIRING_SESSION, pairingSession)
                .commit();
    }

    public void clearPairing() {
        sp.edit()
                .remove(K_TOKEN)
                .remove(K_DEVICE_ID)
                .remove(K_SERVER_NAME)
                .remove(K_HOST)
                .remove(K_PORT)
                .remove(K_PAIRING_SESSION)
                .commit();
    }

    /**
     * Session id for the current pairing. Legacy paired installs (no session id yet) get one
     * generated lazily; this does not bind any legacy pending record (those stay origin-unknown).
     */
    public synchronized String getPairingSessionId() {
        if (!isPaired()) {
            return "";
        }
        String existing = sp.getString(K_PAIRING_SESSION, "");
        if (existing != null && !existing.isEmpty()) {
            return existing;
        }
        if (!isPaired()) {
            return "";
        }
        String created = "p_" + UUID.randomUUID().toString().replace("-", "");
        sp.edit().putString(K_PAIRING_SESSION, created).commit();
        return created;
    }

    @Override
    public PairingBinding currentBinding() {
        if (!isPaired()) {
            return null;
        }
        String session = getPairingSessionId();
        if (session.isEmpty() || !isPaired()) {
            return null;
        }
        return new PairingBinding(PairingBinding.receiverIdFor(getHost(), getPort()), session);
    }

    /**
     * In-memory credential snapshot for an already-pinned binding. Called only when a send task
     * is submitted; the token is not copied to pending state or logs.
     */
    public DeliveryCredentials snapshotCredentials(PairingBinding expected) {
        if (expected == null) {
            return null;
        }
        PairingBinding now = currentBinding();
        if (now == null || !now.equals(expected)) {
            return null;
        }
        String host = getHost();
        int port = getPort();
        String token = getToken();
        if (host.isEmpty() || port <= 0 || token.isEmpty() || !isPaired()) {
            return null;
        }
        return new DeliveryCredentials(now, host, port, token);
    }

    public String getToken() {
        return sp.getString(K_TOKEN, "");
    }

    public String getDeviceId() {
        return sp.getString(K_DEVICE_ID, "");
    }

    public String getServerName() {
        return sp.getString(K_SERVER_NAME, "");
    }

    public void setServerName(String serverName) {
        if (serverName != null && !serverName.isEmpty()) {
            sp.edit().putString(K_SERVER_NAME, serverName).apply();
        }
    }

    public String getHost() {
        return sp.getString(K_HOST, "");
    }

    public int getPort() {
        return sp.getInt(K_PORT, 0);
    }

    public String addressText() {
        if (getHost().isEmpty() || getPort() <= 0) {
            return "";
        }
        return new ServerAddress(getHost(), getPort()).hostPort();
    }

    // ---- device name -----------------------------------------------------

    public String getDeviceName() {
        String stored = sp.getString(K_DEVICE_NAME, "");
        if (stored != null && !stored.trim().isEmpty()) {
            return stored.trim();
        }
        return defaultDeviceName();
    }

    /** 1..48 characters; empty input is rejected by the settings screen. */
    public boolean setDeviceName(String name) {
        String trimmed = name == null ? "" : name.trim();
        if (trimmed.isEmpty() || trimmed.length() > 48) {
            return false;
        }
        sp.edit().putString(K_DEVICE_NAME, trimmed).apply();
        return true;
    }

    public static String defaultDeviceName() {
        String name = (Build.MANUFACTURER + " " + Build.MODEL).trim().replaceAll("\\s+", " ");
        if (name.isEmpty()) {
            name = "Android";
        }
        return name.length() > 48 ? name.substring(0, 48) : name;
    }

    // ---- language --------------------------------------------------------

    public String getLanguage() {
        return sp.getString(K_LANGUAGE, "");
    }

    public void setLanguage(String code) {
        sp.edit().putString(K_LANGUAGE, code).apply();
    }

    // ---- pending share (arrived while not paired) -------------------------

    public boolean hasPendingShare() {
        return readPendingShare() != null;
    }

    public String getPendingKind() {
        return sp.getString(K_PENDING_KIND, "");
    }

    public String getPendingText() {
        return sp.getString(K_PENDING_TEXT, "");
    }

    public String getPendingImagePath() {
        return sp.getString(K_PENDING_IMAGE, "");
    }

    public void setPendingText(String text) {
        writePendingShare(PendingShare.firstShareText(text));
    }

    public void setPendingImage(String path) {
        writePendingShare(PendingShare.firstShareImage(path));
    }

    @Override
    public PendingShare readPendingShare() {
        String kindText = sp.getString(K_PENDING_KIND, "");
        PendingShare.Kind kind;
        if ("text".equals(kindText)) {
            kind = PendingShare.Kind.TEXT;
        } else if ("image".equals(kindText)) {
            kind = PendingShare.Kind.IMAGE;
        } else {
            return null;
        }
        String originText = sp.getString(K_PENDING_ORIGIN, "");
        PendingShare.Origin origin;
        if (ORIGIN_FIRST.equals(originText)) {
            origin = PendingShare.Origin.FIRST_SHARE;
        } else if (ORIGIN_BOUND.equals(originText)) {
            origin = PendingShare.Origin.BOUND;
        } else {
            // Version 0.2.0-preview.1 and older wrote only kind/text|imagePath: origin unknown.
            origin = PendingShare.Origin.LEGACY_UNKNOWN;
        }
        String receiver = sp.getString(K_PENDING_RECEIVER, "");
        String session = sp.getString(K_PENDING_SESSION, "");
        PairingBinding binding = null;
        if (!receiver.isEmpty() && !session.isEmpty()) {
            binding = new PairingBinding(receiver, session);
        }
        PendingShare.Attempt attempt = ATTEMPT_IN_FLIGHT.equals(sp.getString(K_PENDING_ATTEMPT, ""))
                ? PendingShare.Attempt.IN_FLIGHT : PendingShare.Attempt.IDLE;
        return PendingShare.restore(kind, origin, sp.getString(K_PENDING_TEXT, ""),
                sp.getString(K_PENDING_IMAGE, ""), binding, attempt,
                sp.getString(K_PENDING_CLIENT_ID, ""));
    }

    @Override
    public void writePendingShare(PendingShare pending) {
        if (pending == null) {
            clearPendingShare();
            return;
        }
        SharedPreferences.Editor edit = sp.edit();
        edit.putString(K_PENDING_KIND, pending.isImage() ? "image" : "text");
        if (pending.isImage()) {
            edit.putString(K_PENDING_IMAGE, pending.imagePath);
            edit.remove(K_PENDING_TEXT);
        } else {
            edit.putString(K_PENDING_TEXT, pending.text);
            edit.remove(K_PENDING_IMAGE);
        }
        if (pending.origin == PendingShare.Origin.LEGACY_UNKNOWN) {
            edit.remove(K_PENDING_ORIGIN);
        } else if (pending.origin == PendingShare.Origin.FIRST_SHARE) {
            edit.putString(K_PENDING_ORIGIN, ORIGIN_FIRST);
        } else {
            edit.putString(K_PENDING_ORIGIN, ORIGIN_BOUND);
        }
        if (pending.binding != null && pending.binding.isComplete()) {
            edit.putString(K_PENDING_RECEIVER, pending.binding.receiverId);
            edit.putString(K_PENDING_SESSION, pending.binding.sessionId);
        } else {
            edit.remove(K_PENDING_RECEIVER);
            edit.remove(K_PENDING_SESSION);
        }
        edit.putString(K_PENDING_ATTEMPT,
                pending.attempt == PendingShare.Attempt.IN_FLIGHT ? ATTEMPT_IN_FLIGHT : "idle");
        if (pending.clientId.isEmpty()) {
            edit.remove(K_PENDING_CLIENT_ID);
        } else {
            edit.putString(K_PENDING_CLIENT_ID, pending.clientId);
        }
        edit.commit();
    }

    /**
     * PairActivity calls this immediately after savePairing: only an explicitly NEW first-share
     * pending becomes bound to this first receiver. Legacy/old-bound records are never rebound.
     */
    public void bindFirstShareAfterPairing() {
        PendingShare pending = readPendingShare();
        PairingBinding binding = currentBinding();
        if (pending == null || binding == null) {
            return;
        }
        PendingShare bound = PendingSharePolicy.bindFirstShareOnPairing(pending, binding);
        if (!bound.equals(pending)) {
            writePendingShare(bound);
            LogStore.appInfo("pairing bound the new first-share pending to " + binding.receiverId);
        }
    }

    public void clearPendingShare() {
        sp.edit()
                .remove(K_PENDING_KIND)
                .remove(K_PENDING_TEXT)
                .remove(K_PENDING_IMAGE)
                .remove(K_PENDING_ORIGIN)
                .remove(K_PENDING_RECEIVER)
                .remove(K_PENDING_SESSION)
                .remove(K_PENDING_ATTEMPT)
                .remove(K_PENDING_CLIENT_ID)
                .commit();
    }
}
