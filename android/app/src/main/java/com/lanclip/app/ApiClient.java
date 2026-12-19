package com.lanclip.app;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.SocketTimeoutException;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * LanClip protocol v1 HTTP client (HttpURLConnection + org.json; no third-party network stack).
 *
 * <p>net.log records method, endpoint, status code, timing and byte counts only. Request
 * bodies, tokens, pairing codes, clipboard text and image bytes are never logged.</p>
 */
public final class ApiClient {

    public static final int PROTOCOL = 1;

    private static final int CONNECT_TIMEOUT_MS = 8000;
    private static final int READ_TIMEOUT_MS = 15000;
    private static final int PAIR_READ_TIMEOUT_MS = 15000;
    private static final int POST_READ_TIMEOUT_MS = 30000;
    private static final int LONG_POLL_READ_TIMEOUT_MS = 40000;
    private static final int MEDIA_READ_TIMEOUT_MS = 30000;

    private final ServerAddress address;
    private final String token;
    private final int postReadTimeoutMs;
    private final Set<HttpURLConnection> active =
            Collections.newSetFromMap(new ConcurrentHashMap<HttpURLConnection, Boolean>());

    public ApiClient(String host, int port, String token) {
        this(host, port, token, POST_READ_TIMEOUT_MS);
    }

    /** Package-visible timeout override for local fake-server tests (production uses 30 s). */
    ApiClient(String host, int port, String token, int postReadTimeoutMs) {
        this.address = new ServerAddress(host, port);
        this.token = token == null ? "" : token;
        this.postReadTimeoutMs = postReadTimeoutMs > 0 ? postReadTimeoutMs : POST_READ_TIMEOUT_MS;
    }

    /** Build a client from the saved pairing, or fail cleanly when there is none. */
    public static ApiClient forStoredPairing(Context context) throws ApiException {
        Prefs prefs = Prefs.get(context);
        if (!prefs.isPaired()) {
            throw new ApiException(ApiException.Kind.NOT_PAIRED, "not paired");
        }
        return new ApiClient(prefs.getHost(), prefs.getPort(), prefs.getToken());
    }

    /** Abort whatever request is running on this client (used for manual retry/refresh/stop). */
    public void disconnectActive() {
        for (HttpURLConnection conn : active) {
            try {
                conn.disconnect();
            } catch (Throwable ignored) {
                // best effort
            }
        }
        active.clear();
    }

    public ServerAddress address() {
        return address;
    }

    // ------------------------------------------------------------------ wire models

    public static final class PairResult {
        public final String token;
        public final String deviceId;
        public final String serverName;
        public final String version;
        public final int protocol;

        PairResult(String token, String deviceId, String serverName, String version, int protocol) {
            this.token = token;
            this.deviceId = deviceId;
            this.serverName = serverName;
            this.version = version;
            this.protocol = protocol;
        }
    }

    public static final class Info {
        public final String serverName;
        public final String version;
        public final long latestSeq;

        Info(String serverName, String version, long latestSeq) {
            this.serverName = serverName;
            this.version = version;
            this.latestSeq = latestSeq;
        }
    }

    public static final class ClipsPage {
        public final List<Clip> clips;
        public final long cursor;
        public final long latestSeq;

        ClipsPage(List<Clip> clips, long cursor, long latestSeq) {
            this.clips = clips;
            this.cursor = cursor;
            this.latestSeq = latestSeq;
        }
    }

    public static final class Media {
        public final byte[] bytes;
        public final String mime;

        Media(byte[] bytes, String mime) {
            this.bytes = bytes;
            this.mime = mime;
        }
    }

    private static final class HttpResult {
        final int code;
        final String contentType;
        final byte[] bytes;

        HttpResult(int code, String contentType, byte[] bytes) {
            this.code = code;
            this.contentType = contentType == null ? "" : contentType;
            this.bytes = bytes == null ? new byte[0] : bytes;
        }
    }

    // ------------------------------------------------------------------ endpoints

    /** POST /api/pair (no auth). Validates protocol == 1 and returns the freshly issued credentials. */
    public PairResult pair(String code, String deviceName) throws ApiException {
        try {
            JSONObject req = new JSONObject();
            req.put("code", code == null ? "" : code);
            req.put("deviceName", deviceName == null ? "" : deviceName);
            req.put("platform", "android");
            HttpResult r = request("POST", "/api/pair", jsonBytes(req), false, PAIR_READ_TIMEOUT_MS,
                    ApiLimits.MAX_JSON_BYTES);
            JSONObject o = parseObject(r.bytes, "pair");
            checkProtocol(o);
            String newToken = o.optString("token", "");
            String deviceId = o.optString("deviceId", "");
            String serverName = o.optString("serverName", "");
            if (newToken.isEmpty() || deviceId.isEmpty()) {
                throw new ApiException(ApiException.Kind.BAD_RESPONSE, "pair response is missing token or deviceId");
            }
            if (serverName.isEmpty()) {
                serverName = address.host;
            }
            return new PairResult(newToken, deviceId, serverName, o.optString("version", ""),
                    o.optInt("protocol", PROTOCOL));
        } catch (JSONException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "invalid pair response");
        }
    }

    /** GET /api/info (auth). Used to validate an existing token and the protocol version. */
    public Info info() throws ApiException {
        HttpResult r = request("GET", "/api/info", null, true, READ_TIMEOUT_MS, ApiLimits.MAX_JSON_BYTES);
        JSONObject o = parseObject(r.bytes, "info");
        checkProtocol(o);
        return new Info(o.optString("serverName", ""), o.optString("version", ""), o.optLong("latestSeq", 0L));
    }

    /**
     * GET /api/clips (auth). Pass after == null for the latest snapshot, otherwise the sync
     * cursor. wait &gt; 0 enables server-side long polling (only meaningful with after).
     */
    public ClipsPage getClips(Long after, int limit, int wait) throws ApiException {
        int safeLimit = Math.max(1, Math.min(100, limit));
        StringBuilder path = new StringBuilder("/api/clips?limit=").append(safeLimit);
        if (after != null) {
            path.append("&after=").append(after);
            if (wait > 0) {
                path.append("&wait=").append(Math.min(25, wait));
            }
        }
        boolean longPoll = after != null && wait > 0;
        HttpResult r = request("GET", path.toString(), null, true,
                longPoll ? LONG_POLL_READ_TIMEOUT_MS : READ_TIMEOUT_MS, ApiLimits.MAX_JSON_BYTES);
        JSONObject o = parseObject(r.bytes, "clips");
        JSONArray arr = o.optJSONArray("clips");
        if (arr == null) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "clips response has no clips array");
        }
        List<Clip> clips = new ArrayList<>(arr.length());
        long lastSeq = after == null ? 0L : after;
        try {
            for (int i = 0; i < arr.length(); i++) {
                JSONObject item = arr.optJSONObject(i);
                if (item == null) {
                    throw new JSONException("clip is not an object");
                }
                Clip clip = Clip.fromJson(item);
                clips.add(clip);
                if (clip.seq > lastSeq) {
                    lastSeq = clip.seq;
                }
            }
        } catch (JSONException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "clips response contains a malformed clip");
        }
        long cursor = o.has("cursor") ? o.optLong("cursor", lastSeq) : lastSeq;
        if (cursor < lastSeq) {
            // The protocol defines cursor as the seq of the last returned clip; never move backwards.
            cursor = lastSeq;
        }
        long latestSeq = o.optLong("latestSeq", cursor);
        return new ClipsPage(Collections.unmodifiableList(clips), cursor, latestSeq);
    }

    /** POST /api/clips with kind=text. clientId is the idempotency key (<= 64 chars). */
    public Clip postText(String text, String clientId) throws ApiException {
        try {
            JSONObject req = new JSONObject();
            req.put("kind", "text");
            req.put("text", text);
            if (clientId != null && !clientId.isEmpty()) {
                req.put("clientId", clientId);
            }
            HttpResult r = request("POST", "/api/clips", jsonBytes(req), true, postReadTimeoutMs,
                    ApiLimits.MAX_JSON_BYTES);
            return parsePostedClip(r.bytes);
        } catch (JSONException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "could not encode text clip");
        }
    }

    /** POST /api/clips with kind=image (Base64 body). bytes must already be JPEG or PNG. */
    public Clip postImage(String mime, byte[] bytes, String clientId) throws ApiException {
        try {
            JSONObject req = new JSONObject();
            req.put("kind", "image");
            req.put("mime", mime);
            // java.util.Base64 works on minSdk 26+ and is also available to plain JVM tests; the
            // basic encoder never inserts line breaks (equivalent to Android's NO_WRAP).
            req.put("dataBase64", Base64.getEncoder().encodeToString(bytes));
            if (clientId != null && !clientId.isEmpty()) {
                req.put("clientId", clientId);
            }
            HttpResult r = request("POST", "/api/clips", jsonBytes(req), true, postReadTimeoutMs,
                    ApiLimits.MAX_JSON_BYTES);
            return parsePostedClip(r.bytes);
        } catch (JSONException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "could not encode image clip");
        }
    }

    /** GET /api/media/{id} (auth). Returns the original bytes plus sniffed mime type. */
    public Media getMedia(String clipId) throws ApiException {
        if (clipId == null || !clipId.matches("[A-Za-z0-9_-]{1,80}")) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "invalid media id");
        }
        HttpResult r = request("GET", "/api/media/" + clipId, null, true, MEDIA_READ_TIMEOUT_MS,
                ApiLimits.MAX_MEDIA_BYTES);
        if (r.bytes.length == 0) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "empty media response");
        }
        String mime = ImageMath.mimeOf(r.bytes);
        if (mime == null) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "media is not PNG or JPEG");
        }
        return new Media(r.bytes, mime);
    }

    // ------------------------------------------------------------------ HTTP core

    private byte[] jsonBytes(JSONObject object) {
        return object.toString().getBytes(StandardCharsets.UTF_8);
    }

    private JSONObject parseObject(byte[] bytes, String what) throws ApiException {
        try {
            return new JSONObject(new String(bytes, StandardCharsets.UTF_8));
        } catch (JSONException | RuntimeException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, what + " response is not valid JSON");
        }
    }

    private void checkProtocol(JSONObject o) throws ApiException {
        if (!o.has("protocol")) {
            throw new ApiException(ApiException.Kind.PROTOCOL, "server response has no protocol field");
        }
        int protocol = o.optInt("protocol", -1);
        if (protocol != PROTOCOL) {
            throw new ApiException(ApiException.Kind.PROTOCOL, "server protocol " + protocol + " is not supported");
        }
    }

    private Clip parsePostedClip(byte[] bytes) throws ApiException {
        JSONObject o = parseObject(bytes, "clip");
        JSONObject c = o.optJSONObject("clip");
        if (c == null) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "response has no clip");
        }
        try {
            return Clip.fromJson(c);
        } catch (JSONException e) {
            throw new ApiException(ApiException.Kind.BAD_RESPONSE, "posted clip is malformed");
        }
    }

    private HttpResult request(String method, String path, byte[] body, boolean auth,
                               int readTimeoutMs, long maxResponseBytes) throws ApiException {
        final String urlText = address.baseUrl() + path;
        final long startedAt = System.nanoTime();
        HttpURLConnection conn = null;
        try {
            URL url = new URL(urlText);
            conn = (HttpURLConnection) url.openConnection();
            conn.setRequestMethod(method);
            conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
            conn.setReadTimeout(readTimeoutMs);
            conn.setUseCaches(false);
            conn.setInstanceFollowRedirects(false);
            conn.setRequestProperty("Accept", "application/json, image/*");
            conn.setRequestProperty("User-Agent", "LanClip-Android/" + BuildConfig.VERSION_NAME);
            if (auth && !token.isEmpty()) {
                conn.setRequestProperty("Authorization", "Bearer " + token);
            }
            active.add(conn);
            if (body != null) {
                conn.setDoOutput(true);
                conn.setFixedLengthStreamingMode(body.length);
                conn.setRequestProperty("Content-Type", "application/json; charset=utf-8");
            }
            conn.connect();
            if (body != null) {
                try (OutputStream out = conn.getOutputStream()) {
                    out.write(body);
                    out.flush();
                }
            }
            int code = conn.getResponseCode();
            InputStream in = null;
            try {
                in = code >= 200 && code < 300 ? conn.getInputStream() : conn.getErrorStream();
                byte[] bytes;
                try {
                    bytes = LimitedReader.read(in, maxResponseBytes);
                } catch (LimitedReader.TooLargeException e) {
                    // Firm cap reached: stop reading, record a secret-free net.log line and turn it
                    // into the regular localized BAD_RESPONSE path (never an OOM / crash).
                    long elapsedMs = (System.nanoTime() - startedAt) / 1_000_000L;
                    LogStore.netError(method + " " + path + " -> " + code
                            + " response exceeded client limit: limit=" + e.limitBytes + " B, read="
                            + e.bytesRead + " B, elapsed=" + elapsedMs + " ms; aborted");
                    throw new ApiException(ApiException.Kind.BAD_RESPONSE, code, "response_too_large",
                            "server response exceeds the client limit of " + e.limitBytes + " bytes");
                }
                long elapsedMs = (System.nanoTime() - startedAt) / 1_000_000L;
                String contentType = conn.getContentType() == null ? "" : conn.getContentType();
                if (code >= 200 && code < 300) {
                    LogStore.netInfo(method + " " + path + " -> " + code + " (" + elapsedMs + " ms, "
                            + bytes.length + " B)");
                    return new HttpResult(code, contentType, bytes);
                }
                String errorCode = extractErrorCode(bytes);
                ApiException mapped = mapHttpError(code, errorCode);
                LogStore.netWarn(method + " " + path + " -> " + code + " (" + elapsedMs + " ms, "
                        + bytes.length + " B) error=" + (errorCode.isEmpty() ? "-" : errorCode));
                throw mapped;
            } finally {
                if (in != null) {
                    try {
                        in.close();
                    } catch (IOException ignored) {
                        // ignore
                    }
                }
            }
        } catch (ApiException e) {
            throw e;
        } catch (SocketTimeoutException e) {
            long elapsedMs = (System.nanoTime() - startedAt) / 1_000_000L;
            LogStore.netWarn(method + " " + path + " timeout after " + elapsedMs + " ms");
            throw new ApiException(ApiException.Kind.TIMEOUT, 0, "", "request timed out");
        } catch (IOException e) {
            long elapsedMs = (System.nanoTime() - startedAt) / 1_000_000L;
            LogStore.netWarn(method + " " + path + " failed after " + elapsedMs + " ms: "
                    + LogStore.describe(e));
            throw new ApiException(ApiException.Kind.NETWORK, 0, "", "network error: " + LogStore.describe(e), e);
        } catch (RuntimeException e) {
            LogStore.netError(method + " " + path + " crashed: " + LogStore.describe(e), e);
            throw new ApiException(ApiException.Kind.NETWORK, 0, "", "network error: " + LogStore.describe(e), e);
        } finally {
            if (conn != null) {
                active.remove(conn);
                try {
                    conn.disconnect();
                } catch (Throwable ignored) {
                    // ignore
                }
            }
        }
    }

    private static String extractErrorCode(byte[] bytes) {
        try {
            JSONObject o = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
            String error = o.optString("error", "");
            return error == null ? "" : error;
        } catch (Throwable ignored) {
            return "";
        }
    }

    private static ApiException mapHttpError(int code, String errorCode) {
        ApiException.Kind kind;
        if ("invalid_code".equals(errorCode)) {
            kind = ApiException.Kind.INVALID_CODE;
        } else if ("rate_limited".equals(errorCode)) {
            kind = ApiException.Kind.RATE_LIMITED;
        } else if ("forbidden_network".equals(errorCode)) {
            kind = ApiException.Kind.FORBIDDEN_NETWORK;
        } else if ("unauthorized".equals(errorCode)) {
            kind = ApiException.Kind.UNAUTHORIZED;
        } else if ("too_large".equals(errorCode)) {
            kind = ApiException.Kind.TOO_LARGE;
        } else if ("unsupported_media".equals(errorCode)) {
            kind = ApiException.Kind.UNSUPPORTED_MEDIA;
        } else if ("bad_request".equals(errorCode)) {
            kind = ApiException.Kind.BAD_REQUEST;
        } else if ("not_found".equals(errorCode)) {
            kind = ApiException.Kind.NOT_FOUND;
        } else if ("method_not_allowed".equals(errorCode)) {
            kind = ApiException.Kind.METHOD_NOT_ALLOWED;
        } else if ("internal".equals(errorCode)) {
            kind = ApiException.Kind.SERVER;
        } else if (code == 401) {
            kind = ApiException.Kind.UNAUTHORIZED;
        } else if (code == 403) {
            kind = ApiException.Kind.FORBIDDEN_NETWORK;
        } else if (code == 413) {
            kind = ApiException.Kind.TOO_LARGE;
        } else if (code == 429) {
            kind = ApiException.Kind.RATE_LIMITED;
        } else if (code == 400) {
            kind = ApiException.Kind.BAD_REQUEST;
        } else if (code == 404) {
            kind = ApiException.Kind.NOT_FOUND;
        } else if (code == 405) {
            kind = ApiException.Kind.METHOD_NOT_ALLOWED;
        } else if (code >= 500) {
            kind = ApiException.Kind.SERVER;
        } else {
            kind = ApiException.Kind.UNKNOWN;
        }
        String message = "HTTP " + code + (errorCode.isEmpty() ? "" : " " + errorCode);
        return new ApiException(kind, code, errorCode, message);
    }
}
