package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.After;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

public class LogStoreTest {

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    @After
    public void reset() {
        LogStore.init(null);
    }

    private static final String LINE_RE =
            "^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}\\.\\d{3} \\[(INFO|WARN|ERROR)\\] .+$";

    @Test
    public void writesFormattedSingleLineEntriesAndKeepsSensitiveInputOut() throws Exception {
        File dir = tmp.newFolder("logs");
        LogStore.init(dir, LogStore.DEFAULT_MAX_BYTES);
        LogStore.appInfo("hello world");
        LogStore.netWarn("GET /api/clips -> 500 (12 ms)");
        LogStore.appError("line one\nline two\r\nline three");
        List<String> lines = Files.readAllLines(LogStore.appFile().toPath(), StandardCharsets.UTF_8);
        assertEquals(2, lines.size());
        assertTrue(lines.get(0).matches(LINE_RE));
        assertTrue(lines.get(1).matches(LINE_RE));
        assertTrue(lines.get(1).contains("line one | line two | line three"));
        assertTrue(Files.readAllLines(LogStore.netFile().toPath(), StandardCharsets.UTF_8).get(0)
                .matches(LINE_RE));
        assertTrue(LogStore.netFile().getName().equals("net.log"));
        assertTrue(LogStore.appFile().getName().equals("app.log"));
    }

    @Test
    public void rotatesAtConfiguredSizeKeepingOneBackup() throws Exception {
        File dir = tmp.newFolder("logs-rotate");
        LogStore.init(dir, 400);
        for (int i = 0; i < 20; i++) {
            LogStore.appInfo("entry " + i + " " + "x".repeat(40));
        }
        File app = LogStore.appFile();
        File backup = new File(dir, "app.log.1");
        assertTrue("backup should exist after rotation", backup.isFile());
        assertTrue("current log should stay under budget", app.length() <= 500);
        assertTrue("backup should be non-empty", backup.length() > 0);
        String current = new String(Files.readAllBytes(app.toPath()), StandardCharsets.UTF_8);
        assertTrue("newest entry must be in current log", current.contains("entry 19"));
        String tail = LogStore.readTail(app, 2, 64 * 1024);
        assertEquals(2, tail.split("\n").length);
        assertTrue(tail.contains("entry 19"));
        // Only one backup is retained.
        assertEquals(1, dir.listFiles((d, name) -> name.endsWith(".log.1")).length);
    }

    @Test
    public void readTailLimitsLinesAndHandlesMissingFiles() throws Exception {
        File dir = tmp.newFolder("logs-tail");
        LogStore.init(dir, LogStore.DEFAULT_MAX_BYTES);
        for (int i = 0; i < 30; i++) {
            LogStore.netInfo("line-" + i);
        }
        String tail = LogStore.readTail(LogStore.netFile(), 5, 64 * 1024);
        String[] lines = tail.split("\n");
        assertEquals(5, lines.length);
        assertTrue(lines[4].endsWith("line-29"));
        assertEquals("", LogStore.readTail(new File(dir, "nope.log"), 5, 1024));
        assertEquals("", LogStore.readTail(null, 5, 1024));
    }

    @Test
    public void buildExportContainsBothLogsAndNeverThrows() throws Exception {
        File dir = tmp.newFolder("logs-export");
        LogStore.init(dir, LogStore.DEFAULT_MAX_BYTES);
        LogStore.appInfo("app marker");
        LogStore.netInfo("net marker");
        File out = new File(tmp.getRoot(), "export/out.txt");
        File result = LogStore.buildExport(out);
        assertNotNull(result);
        assertTrue(result.isFile());
        String content = new String(Files.readAllBytes(result.toPath()), StandardCharsets.UTF_8);
        assertTrue(content.contains("app.log"));
        assertTrue(content.contains("net.log"));
        assertTrue(content.contains("app marker"));
        assertTrue(content.contains("net marker"));
    }

    @Test
    public void loggingWithoutInitOrWithBadDirectoryIsSilent() throws Exception {
        LogStore.init(null);
        LogStore.appInfo("should be dropped");
        assertFalse(LogStore.appFile() != null);
        // A path whose parent is a regular file cannot become a directory; must not throw.
        File blocker = tmp.newFile("blocker");
        LogStore.init(new File(blocker, "child"), 1000);
        LogStore.appInfo("still should not throw");
        LogStore.netError("nope", new RuntimeException("boom"));
    }
}
