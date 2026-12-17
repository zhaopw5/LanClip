package com.lanclip.app;

import java.net.URI;
import java.net.URISyntaxException;
import java.net.URLDecoder;
import java.io.UnsupportedEncodingException;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * Parsed lanclip://pair?host=..&amp;port=..&amp;code=..&amp;name=.. QR payload. Pure Java.
 */
public final class PairLink {

    public final String host;
    public final int port;
    public final String code;
    public final String name;

    public PairLink(String host, int port, String code, String name) {
        this.host = host;
        this.port = port;
        this.code = code;
        this.name = name == null ? "" : name;
    }

    public ServerAddress toAddress() {
        return new ServerAddress(host, port);
    }

    public static final class InvalidPairLinkException extends Exception {
        public InvalidPairLinkException(String message) {
            super(message);
        }
    }

    public static PairLink parse(String raw) throws InvalidPairLinkException {
        if (raw == null) {
            throw new InvalidPairLinkException("empty payload");
        }
        String s = raw.trim();
        if (s.length() > 2048) {
            throw new InvalidPairLinkException("payload too long");
        }
        if (!s.regionMatches(true, 0, "lanclip://", 0, 10)) {
            throw new InvalidPairLinkException("wrong scheme");
        }
        URI uri;
        try {
            uri = new URI(s);
        } catch (URISyntaxException e) {
            throw new InvalidPairLinkException("unparseable URI");
        }
        if (!"lanclip".equalsIgnoreCase(uri.getScheme())) {
            throw new InvalidPairLinkException("wrong scheme");
        }
        String authority = uri.getAuthority();
        if (authority == null || !"pair".equalsIgnoreCase(authority)) {
            throw new InvalidPairLinkException("wrong authority");
        }
        Map<String, String> params;
        try {
            params = parseQuery(uri.getRawQuery());
        } catch (IllegalArgumentException e) {
            throw new InvalidPairLinkException("bad query encoding");
        }
        String host = ServerAddress.normalizeHost(params.get("host"));
        String portText = params.get("port");
        String code = params.get("code");
        String name = params.get("name");
        if (host.isEmpty() || portText == null || code == null) {
            throw new InvalidPairLinkException("missing parameter");
        }
        if (!ServerAddress.isValidHost(host)) {
            throw new InvalidPairLinkException("invalid host");
        }
        if (!portText.matches("\\d{1,5}")) {
            throw new InvalidPairLinkException("invalid port");
        }
        int port;
        try {
            port = Integer.parseInt(portText);
        } catch (NumberFormatException e) {
            throw new InvalidPairLinkException("invalid port");
        }
        if (port < 1 || port > 65535) {
            throw new InvalidPairLinkException("port out of range");
        }
        if (!code.matches("\\d{6}")) {
            throw new InvalidPairLinkException("invalid code");
        }
        if (name == null) {
            name = "";
        }
        if (name.length() > 120) {
            name = name.substring(0, 120);
        }
        return new PairLink(host, port, code, name);
    }

    private static Map<String, String> parseQuery(String rawQuery) {
        Map<String, String> params = new HashMap<>();
        if (rawQuery == null || rawQuery.isEmpty()) {
            return params;
        }
        for (String pair : rawQuery.split("&")) {
            if (pair.isEmpty()) {
                continue;
            }
            int eq = pair.indexOf('=');
            String key = eq >= 0 ? pair.substring(0, eq) : pair;
            String value = eq >= 0 ? pair.substring(eq + 1) : "";
            // Use the String overload: URLDecoder.decode(String, Charset) only exists on API 33+.
            String decodedKey;
            String decodedValue;
            try {
                decodedKey = URLDecoder.decode(key, StandardCharsets.UTF_8.name());
                decodedValue = URLDecoder.decode(value, StandardCharsets.UTF_8.name());
            } catch (UnsupportedEncodingException e) {
                // UTF-8 is guaranteed by the JVM/Android; treat as malformed input if it ever is not.
                throw new IllegalArgumentException("unsupported encoding");
            }
            params.put(decodedKey, decodedValue);
        }
        return params;
    }
}
