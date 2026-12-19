package com.lanclip.app;

import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Loopback-only fake protocol-v1 server for JVM tests (plain ServerSocket, no Android or JDK
 * httpserver module dependency). It binds 127.0.0.1:0 and records synthetic POST requests.
 *
 * <p>Controls: {@link #unauthorized}, {@link #failRemaining}/{@link #failStatus},
 * {@link #responseGate} (hold the response after recording the request), per-clientId
 * idempotency, and a gated media endpoint for MediaFileCache tests.</p>
 */
final class FakeClipServer implements AutoCloseable {

    static final class Post {
        final String kind;
        final String text;
        final String clientId;
        final String authorization;
        final byte[] imageBytes;

        Post(String kind, String text, String clientId, String authorization, byte[] imageBytes) {
            this.kind = kind;
            this.text = text;
            this.clientId = clientId;
            this.authorization = authorization;
            this.imageBytes = imageBytes;
        }
    }

    final String name;
    final String token;
    final List<Post> posts = Collections.synchronizedList(new ArrayList<Post>());
    final AtomicInteger clipsCreated = new AtomicInteger();
    final AtomicInteger mediaRequests = new AtomicInteger();
    final List<String> mediaPaths = Collections.synchronizedList(new ArrayList<String>());
    final AtomicInteger seq = new AtomicInteger();
    private final Map<String, JSONObject> idempotent = new ConcurrentHashMap<>();
    private final Map<String, byte[]> mediaPayloads = new ConcurrentHashMap<>();
    private final ServerSocket serverSocket;
    private final ExecutorService pool = Executors.newCachedThreadPool();
    private final Thread acceptThread;
    private final int port;

    volatile boolean unauthorized = false;
    volatile CountDownLatch responseGate = null;
    volatile CountDownLatch mediaGate = null;
    final AtomicInteger failRemaining = new AtomicInteger();
    volatile int failStatus = 503;

    FakeClipServer(String name, String token) {
        this.name = name;
        this.token = token;
        try {
            serverSocket = new ServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
            port = serverSocket.getLocalPort();
        } catch (IOException e) {
            throw new IllegalStateException("cannot start fake clip server", e);
        }
        acceptThread = new Thread(this::acceptLoop, "fake-clips-" + name);
        acceptThread.setDaemon(true);
        acceptThread.start();
    }

    int port() {
        return port;
    }

    int postCount() {
        synchronized (posts) {
            return posts.size();
        }
    }

    List<Post> postsSnapshot() {
        synchronized (posts) {
            return new ArrayList<>(posts);
        }
    }

    void putMedia(String clipId, byte[] payload) {
        mediaPayloads.put(clipId, payload);
    }

    private void acceptLoop() {
        while (!serverSocket.isClosed()) {
            try {
                final Socket socket = serverSocket.accept();
                pool.execute(() -> handle(socket));
            } catch (IOException e) {
                if (serverSocket.isClosed()) {
                    return;
                }
            }
        }
    }

    private void handle(Socket socket) {
        try (Socket s = socket) {
            s.setSoTimeout(7000);
            BufferedInputStream in = new BufferedInputStream(s.getInputStream());
            String requestLine = readLine(in);
            if (requestLine == null || requestLine.isEmpty()) {
                return;
            }
            String[] parts = requestLine.split(" ");
            String method = parts.length > 0 ? parts[0] : "";
            String path = parts.length > 1 ? parts[1] : "/";
            Map<String, String> headers = new HashMap<>();
            String line;
            while ((line = readLine(in)) != null && !line.isEmpty()) {
                int colon = line.indexOf(':');
                if (colon > 0) {
                    headers.put(line.substring(0, colon).trim().toLowerCase(Locale.ROOT),
                            line.substring(colon + 1).trim());
                }
            }
            int length = 0;
            try {
                length = Integer.parseInt(headers.getOrDefault("content-length", "0"));
            } catch (NumberFormatException ignored) {
                // treat as zero
            }
            byte[] body = new byte[Math.max(0, length)];
            int off = 0;
            while (off < body.length) {
                int read = in.read(body, off, body.length - off);
                if (read < 0) {
                    break;
                }
                off += read;
            }
            String auth = headers.getOrDefault("authorization", "");
            if (path.startsWith("/api/media/")) {
                handleMedia(s, path, auth);
            } else if ("POST".equals(method) && path.startsWith("/api/clips")) {
                handleClips(s, body, auth);
            } else {
                respond(s, 404, "{\"error\":\"not_found\"}", "application/json");
            }
        } catch (Exception ignored) {
            // client may have timed out/disconnected; tests assert on recorded requests instead
        }
    }

    private void handleClips(Socket socket, byte[] bodyBytes, String auth) throws Exception {
        JSONObject req = new JSONObject(new String(bodyBytes, StandardCharsets.UTF_8));
        String kind = req.optString("kind", "");
        String text = req.optString("text", "");
        String clientId = req.optString("clientId", "");
        byte[] imageBytes = null;
        if ("image".equals(kind)) {
            imageBytes = Base64.getDecoder().decode(req.optString("dataBase64", ""));
        }
        posts.add(new Post(kind, text, clientId, auth, imageBytes));

        CountDownLatch gate = responseGate;
        if (gate != null) {
            awaitQuietly(gate);
        }

        if (!("Bearer " + token).equals(auth) || unauthorized) {
            respond(socket, 401, "{\"error\":\"unauthorized\"}", "application/json");
            return;
        }
        if (failRemaining.getAndUpdate(v -> v > 0 ? v - 1 : 0) > 0) {
            respond(socket, failStatus, "{\"error\":\"internal\"}", "application/json");
            return;
        }
        JSONObject clip;
        synchronized (idempotent) {
            if (!clientId.isEmpty() && idempotent.containsKey(clientId)) {
                clip = idempotent.get(clientId);
            } else {
                int n = seq.incrementAndGet();
                clipsCreated.incrementAndGet();
                clip = buildClip(n, kind, text, imageBytes);
                if (!clientId.isEmpty()) {
                    idempotent.put(clientId, clip);
                }
            }
        }
        JSONObject response = new JSONObject();
        response.put("clip", clip);
        respond(socket, 200, response.toString(), "application/json");
    }

    private void handleMedia(Socket socket, String path, String auth) throws IOException {
        String clipId = path.substring("/api/media/".length());
        if (clipId.contains("?")) {
            clipId = clipId.substring(0, clipId.indexOf('?'));
        }
        mediaPaths.add(clipId);
        mediaRequests.incrementAndGet();
        CountDownLatch gate = mediaGate;
        if (gate != null) {
            awaitQuietly(gate);
        }
        if (!("Bearer " + token).equals(auth) || unauthorized) {
            respond(socket, 401, "{\"error\":\"unauthorized\"}", "application/json");
            return;
        }
        byte[] payload = mediaPayloads.get(clipId);
        if (payload == null) {
            respond(socket, 404, "{\"error\":\"not_found\"}", "application/json");
            return;
        }
        respondBytes(socket, 200, payload, "image/png");
    }

    private JSONObject buildClip(int n, String kind, String text, byte[] imageBytes) {
        try {
            JSONObject clip = new JSONObject();
            clip.put("id", "c_" + name.toLowerCase(Locale.ROOT) + "_" + n);
            clip.put("kind", kind);
            clip.put("seq", n);
            clip.put("source", "phone");
            clip.put("sourceName", "Fake " + name);
            clip.put("createdAt", 1700000000000L + n);
            if ("image".equals(kind)) {
                clip.put("mime", "image/png");
                clip.put("width", 2);
                clip.put("height", 2);
                clip.put("size", imageBytes == null ? 0 : imageBytes.length);
            } else {
                clip.put("text", text);
                clip.put("chars", text.length());
                clip.put("size", text.getBytes(StandardCharsets.UTF_8).length);
            }
            return clip;
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static void awaitQuietly(CountDownLatch latch) {
        try {
            latch.await(6, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private static void respond(Socket socket, int status, String body, String contentType)
            throws IOException {
        respondBytes(socket, status, body.getBytes(StandardCharsets.UTF_8), contentType);
    }

    private static void respondBytes(Socket socket, int status, byte[] bytes, String contentType)
            throws IOException {
        String reason;
        switch (status) {
            case 200:
                reason = "OK";
                break;
            case 400:
                reason = "Bad Request";
                break;
            case 401:
                reason = "Unauthorized";
                break;
            case 404:
                reason = "Not Found";
                break;
            case 503:
                reason = "Service Unavailable";
                break;
            default:
                reason = "Error";
        }
        String head = "HTTP/1.1 " + status + " " + reason + "\r\n"
                + "Content-Type: " + contentType + "\r\n"
                + "Content-Length: " + bytes.length + "\r\n"
                + "Connection: close\r\n\r\n";
        OutputStream out = socket.getOutputStream();
        out.write(head.getBytes(StandardCharsets.US_ASCII));
        out.write(bytes);
        out.flush();
    }

    private static String readLine(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        int c;
        boolean any = false;
        while ((c = in.read()) != -1) {
            any = true;
            if (c == '\n') {
                break;
            }
            if (c != '\r') {
                out.write(c);
            }
        }
        if (!any && out.size() == 0) {
            return null;
        }
        return out.toString(StandardCharsets.US_ASCII.name());
    }

    @Override
    public void close() {
        try {
            serverSocket.close();
        } catch (IOException ignored) {
            // best effort
        }
        pool.shutdownNow();
        acceptThread.interrupt();
    }
}
