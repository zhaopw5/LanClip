package com.lanclip.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

/**
 * SharedPreferences-backed local state: pairing credentials, device name, UI language and a
 * pending share that arrived before pairing completed. Secrets are never logged.
 */
public final class Prefs {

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

    private static volatile Prefs instance;

    private final SharedPreferences sp;
    private final Context appContext;

    private Prefs(Context context) {
        appContext = context.getApplicationContext();
        sp = appContext.getSharedPreferences(FILE, Context.MODE_PRIVATE);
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
        sp.edit()
                .putString(K_TOKEN, token)
                .putString(K_DEVICE_ID, deviceId)
                .putString(K_SERVER_NAME, serverName)
                .putString(K_HOST, host)
                .putInt(K_PORT, port)
                .commit();
    }

    public void clearPairing() {
        sp.edit()
                .remove(K_TOKEN)
                .remove(K_DEVICE_ID)
                .remove(K_SERVER_NAME)
                .remove(K_HOST)
                .remove(K_PORT)
                .commit();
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
        return K_PENDING_KIND.equals(sp.getString(K_PENDING_KIND, ""));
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
        sp.edit()
                .putString(K_PENDING_KIND, "text")
                .putString(K_PENDING_TEXT, text == null ? "" : text)
                .remove(K_PENDING_IMAGE)
                .commit();
    }

    public void setPendingImage(String path) {
        sp.edit()
                .putString(K_PENDING_KIND, "image")
                .putString(K_PENDING_IMAGE, path == null ? "" : path)
                .remove(K_PENDING_TEXT)
                .commit();
    }

    public void clearPendingShare() {
        sp.edit()
                .remove(K_PENDING_KIND)
                .remove(K_PENDING_TEXT)
                .remove(K_PENDING_IMAGE)
                .commit();
    }
}
