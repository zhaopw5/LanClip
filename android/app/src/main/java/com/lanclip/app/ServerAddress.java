package com.lanclip.app;

import java.util.Locale;

/** Address handling shared by manual pairing and QR pairing. Pure Java. */
public final class ServerAddress {

    public static final int DEFAULT_PORT = 8765;

    public final String host;
    public final int port;

    public ServerAddress(String host, int port) {
        this.host = normalizeHost(host);
        this.port = port;
    }

    public static String normalizeHost(String host) {
        String h = host == null ? "" : host.trim();
        if (h.startsWith("[") && h.endsWith("]") && h.length() > 2) {
            h = h.substring(1, h.length() - 1);
        }
        return h;
    }

    public static boolean isValidHost(String rawHost) {
        String host = normalizeHost(rawHost);
        if (host.isEmpty() || host.length() > 253) {
            return false;
        }
        if (host.indexOf(':') >= 0) {
            // IPv6 literal (possibly with a zone suffix). Kept deliberately permissive but
            // restricted to literal characters so it cannot smuggle in a path or query.
            return host.matches("[0-9A-Fa-f:.%]+");
        }
        return host.matches("[A-Za-z0-9]([A-Za-z0-9._-]{0,251}[A-Za-z0-9])?");
    }

    /** Host in the form suitable for an http:// URL (IPv6 literals get brackets). */
    public String hostForUrl() {
        return host.indexOf(':') >= 0 ? "[" + host + "]" : host;
    }

    public String hostPort() {
        return hostForUrl() + ":" + port;
    }

    public String baseUrl() {
        return "http://" + hostForUrl() + ":" + port;
    }

    /**
     * Parse user input such as "192.168.137.1:8765", "192.168.137.1" (default port),
     * "http://192.168.137.1:8765/" or "[fd00::1]:8765".
     */
    public static ServerAddress parseManual(String input) {
        if (input == null) {
            throw new IllegalArgumentException("empty address");
        }
        String s = input.trim();
        if (s.isEmpty()) {
            throw new IllegalArgumentException("empty address");
        }
        String lower = s.toLowerCase(Locale.ROOT);
        if (lower.startsWith("https://")) {
            throw new IllegalArgumentException("https is not supported by protocol v1");
        }
        if (lower.startsWith("http://")) {
            s = s.substring(7);
        }
        int slash = s.indexOf('/');
        if (slash >= 0) {
            s = s.substring(0, slash);
        }
        int query = s.indexOf('?');
        if (query >= 0) {
            s = s.substring(0, query);
        }
        s = s.trim();
        if (s.isEmpty()) {
            throw new IllegalArgumentException("missing host");
        }

        String host;
        String portText = null;
        if (s.startsWith("[")) {
            int end = s.indexOf(']');
            if (end < 0) {
                throw new IllegalArgumentException("unterminated IPv6 literal");
            }
            host = s.substring(1, end);
            String rest = s.substring(end + 1);
            if (!rest.isEmpty()) {
                if (!rest.startsWith(":")) {
                    throw new IllegalArgumentException("unexpected text after IPv6 literal");
                }
                portText = rest.substring(1);
                if (portText.isEmpty()) {
                    throw new IllegalArgumentException("empty port");
                }
            }
        } else {
            int first = s.indexOf(':');
            int last = s.lastIndexOf(':');
            if (first >= 0) {
                if (first != last) {
                    throw new IllegalArgumentException("IPv6 addresses must be wrapped in [ ]");
                }
                host = s.substring(0, first);
                portText = s.substring(first + 1);
                if (portText.isEmpty()) {
                    throw new IllegalArgumentException("empty port");
                }
            } else {
                host = s;
            }
        }

        host = normalizeHost(host);
        if (!isValidHost(host)) {
            throw new IllegalArgumentException("invalid host");
        }
        int port = DEFAULT_PORT;
        if (portText != null) {
            if (!portText.matches("\\d{1,5}")) {
                throw new IllegalArgumentException("invalid port");
            }
            port = Integer.parseInt(portText);
            if (port < 1 || port > 65535) {
                throw new IllegalArgumentException("port out of range");
            }
        }
        return new ServerAddress(host, port);
    }
}
