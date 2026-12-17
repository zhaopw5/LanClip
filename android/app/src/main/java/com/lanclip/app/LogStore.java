package com.lanclip.app;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.PrintWriter;
import java.io.RandomAccessFile;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Small persistent, size-rotated logger. Pure Java (no Android dependency) so rotation and
 * formatting can be unit tested on the JVM.
 *
 * <p>Files live in the app's private data directory: {@code files/logs/app.log} for lifecycle,
 * pairing, send/copy decisions and errors, and {@code files/logs/net.log} for HTTP endpoints,
 * status codes, retries and network failures. Each file rolls at 2 MiB and keeps one
 * {@code .log.1} backup. Logging failures are swallowed and never break the caller.</p>
 *
 * <p>Never pass tokens, pairing codes, clipboard text, image bytes, Base64 payloads or raw
 * server response bodies to this class.</p>
 */
public final class LogStore {

    public static final long DEFAULT_MAX_BYTES = 2L * 1024L * 1024L;
    private static final int MAX_ENTRY_CHARS = 12000;
    private static final Object LOCK = new Object();

    private static File logDir;
    private static long maxBytes = DEFAULT_MAX_BYTES;

    private LogStore() {
    }

    public static void init(File dir) {
        init(dir, DEFAULT_MAX_BYTES);
    }

    public static void init(File dir, long maxFileBytes) {
        synchronized (LOCK) {
            logDir = dir;
            maxBytes = Math.max(256L, maxFileBytes);
            try {
                if (dir != null && !dir.exists()) {
                    //noinspection ResultOfMethodCallIgnored
                    dir.mkdirs();
                }
            } catch (Throwable ignored) {
                // logging must never break startup
            }
        }
    }

    public static File dir() {
        synchronized (LOCK) {
            return logDir;
        }
    }

    public static File appFile() {
        return file("app.log");
    }

    public static File netFile() {
        return file("net.log");
    }

    private static File file(String name) {
        synchronized (LOCK) {
            return logDir == null ? null : new File(logDir, name);
        }
    }

    public static void appInfo(String message) {
        write("app.log", "INFO", message);
    }

    public static void appWarn(String message) {
        write("app.log", "WARN", message);
    }

    public static void appError(String message) {
        write("app.log", "ERROR", message);
    }

    public static void appError(String message, Throwable error) {
        write("app.log", "ERROR", error == null ? message : message + " | " + trace(error));
    }

    public static void netInfo(String message) {
        write("net.log", "INFO", message);
    }

    public static void netWarn(String message) {
        write("net.log", "WARN", message);
    }

    public static void netError(String message) {
        write("net.log", "ERROR", message);
    }

    public static void netError(String message, Throwable error) {
        write("net.log", "ERROR", error == null ? message : message + " | " + trace(error));
    }

    private static void write(String fileName, String level, String message) {
        synchronized (LOCK) {
            if (logDir == null) {
                return;
            }
            try {
                String safe = sanitize(message);
                String line = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.ROOT)
                        .format(new Date()) + " [" + level + "] " + safe + "\n";
                byte[] bytes = line.getBytes(StandardCharsets.UTF_8);
                File target = new File(logDir, fileName);
                if (target.length() > 0 && target.length() + bytes.length > maxBytes) {
                    rotate(target);
                }
                try (FileOutputStream out = new FileOutputStream(target, true)) {
                    out.write(bytes);
                }
            } catch (Throwable ignored) {
                // Logging must never take the app down.
            }
        }
    }

    private static void rotate(File target) {
        try {
            File backup = new File(target.getParentFile(), target.getName() + ".1");
            if (backup.exists()) {
                //noinspection ResultOfMethodCallIgnored
                backup.delete();
            }
            //noinspection ResultOfMethodCallIgnored
            target.renameTo(backup);
        } catch (Throwable ignored) {
            // If rotation fails we still try to append below.
        }
    }

    /** Keep one log entry on one line and bound its length. */
    static String sanitize(String message) {
        String text = message == null ? "" : message;
        text = text.replace("\r\n", "\n").replace('\r', '\n').trim();
        if (text.length() > MAX_ENTRY_CHARS) {
            text = text.substring(0, MAX_ENTRY_CHARS) + " …[truncated]";
        }
        return text.replace("\n", " | ");
    }

    public static String describe(Throwable error) {
        if (error == null) {
            return "unknown error";
        }
        String msg = error.getMessage();
        return error.getClass().getSimpleName() + (msg == null || msg.isEmpty() ? "" : ": " + msg);
    }

    public static String trace(Throwable error) {
        if (error == null) {
            return "";
        }
        try {
            StringWriter sw = new StringWriter();
            PrintWriter pw = new PrintWriter(sw);
            error.printStackTrace(pw);
            pw.flush();
            return sw.toString();
        } catch (Throwable ignored) {
            return describe(error);
        }
    }

    /**
     * Read the last {@code maxLines} lines of a log file, reading at most maxBytes from its end.
     * Returns an empty string when the file does not exist.
     */
    public static String readTail(File file, int maxLines, int maxBytes) {
        if (file == null || !file.isFile() || file.length() == 0 || maxLines <= 0 || maxBytes <= 0) {
            return "";
        }
        try (RandomAccessFile raf = new RandomAccessFile(file, "r")) {
            long length = raf.length();
            int toRead = (int) Math.min(length, (long) maxBytes);
            byte[] buffer = new byte[toRead];
            raf.seek(length - toRead);
            raf.readFully(buffer);
            String text = new String(buffer, StandardCharsets.UTF_8);
            if (toRead < length) {
                int firstNewline = text.indexOf('\n');
                if (firstNewline >= 0) {
                    text = text.substring(firstNewline + 1);
                }
            }
            String[] lines = text.split("\n", -1);
            int usable = lines.length;
            while (usable > 0 && lines[usable - 1].isEmpty()) {
                usable--;
            }
            int start = Math.max(0, usable - maxLines);
            StringBuilder sb = new StringBuilder();
            for (int i = start; i < usable; i++) {
                if (sb.length() > 0) {
                    sb.append('\n');
                }
                sb.append(lines[i]);
            }
            return sb.toString();
        } catch (Throwable ignored) {
            return "";
        }
    }

    /**
     * Create a plain-text bundle with the tail of all log files (including rotated backups)
     * for sharing. Returns null if the output cannot be written.
     */
    public static File buildExport(File outFile) {
        File dir;
        synchronized (LOCK) {
            dir = logDir;
        }
        if (dir == null || outFile == null) {
            return null;
        }
        String[] names = {"app.log.1", "app.log", "net.log.1", "net.log"};
        StringBuilder sb = new StringBuilder();
        sb.append("LanClip Android logs\n");
        sb.append("log dir: ").append(dir.getAbsolutePath()).append('\n');
        sb.append("exported: ").append(new SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.ROOT)
                .format(new Date())).append('\n');
        boolean any = false;
        for (String name : names) {
            File file = new File(dir, name);
            if (!file.isFile()) {
                continue;
            }
            any = true;
            sb.append('\n').append("===== ").append(name).append(" (").append(file.length())
                    .append(" bytes) =====").append('\n');
            String tail = readTail(file, 6000, 1024 * 1024);
            sb.append(tail.isEmpty() ? "(empty)" : tail).append('\n');
        }
        if (!any) {
            return null;
        }
        try {
            File parent = outFile.getParentFile();
            if (parent != null && !parent.exists()) {
                //noinspection ResultOfMethodCallIgnored
                parent.mkdirs();
            }
            try (FileOutputStream out = new FileOutputStream(outFile, false)) {
                out.write(sb.toString().getBytes(StandardCharsets.UTF_8));
            }
            return outFile;
        } catch (IOException | RuntimeException e) {
            return null;
        }
    }

    /** Read a whole small UTF-8 log file; only used by diagnostics. */
    static String readAll(File file) {
        if (file == null || !file.isFile()) {
            return "";
        }
        try (FileInputStream in = new FileInputStream(file)) {
            byte[] data = new byte[(int) Math.min(file.length(), 512 * 1024)];
            int read = in.read(data);
            return read <= 0 ? "" : new String(data, 0, read, StandardCharsets.UTF_8);
        } catch (Throwable ignored) {
            return "";
        }
    }
}
