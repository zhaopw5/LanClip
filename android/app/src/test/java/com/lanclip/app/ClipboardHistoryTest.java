package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Pure in-memory clipboard history used by ForegroundSession. Guards newest-first ordering,
 * dedupe across long-poll / own-send races, authoritative snapshots and explicit clear.
 */
public class ClipboardHistoryTest {

    private static Clip clip(String id, long seq) throws Exception {
        JSONObject o = new JSONObject();
        o.put("id", id);
        o.put("seq", seq);
        o.put("kind", "text");
        o.put("text", "text-" + id);
        o.put("createdAt", 1000L + seq);
        return Clip.fromJson(o);
    }

    private static List<String> ids(List<Clip> clips) {
        List<String> out = new ArrayList<>();
        for (Clip c : clips) {
            out.add(c.id);
        }
        return out;
    }

    @Test
    public void startsEmptyAndNotLoaded() {
        ClipboardHistory history = new ClipboardHistory();
        assertFalse(history.isLoaded());
        assertTrue(history.isEmpty());
        assertEquals(0, history.size());
    }

    @Test
    public void replaceSortsNewestFirstAndMarksLoaded() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        List<Clip> snapshot = history.replace(Arrays.asList(clip("c_1", 1), clip("c_3", 3), clip("c_2", 2)));
        assertEquals(Arrays.asList("c_3", "c_2", "c_1"), ids(snapshot));
        assertTrue(history.isLoaded());
        assertEquals(3, history.size());
        assertEquals(Arrays.asList("c_3", "c_2", "c_1"), ids(history.snapshot()));
    }

    @Test
    public void replaceIsAuthoritativeAndDropsOldSessionClips() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Collections.singletonList(clip("c_2", 2)));
        history.addOwn(clip("c_9", 9));
        assertTrue(history.contains("c_9"));
        // Server reset / reconnect snapshot replaces everything from the old cursor.
        List<Clip> snapshot = history.replace(Collections.singletonList(clip("c_5", 5)));
        assertEquals(Collections.singletonList("c_5"), ids(snapshot));
        assertFalse(history.contains("c_9"));
        assertEquals(1, history.size());
    }

    @Test
    public void addAllDeduplicatesAgainstHistoryAndWithinBatch() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Collections.singletonList(clip("c_2", 2)));
        List<Clip> added = history.addAll(Arrays.asList(
                clip("c_2", 2), clip("c_3", 3), clip("c_3", 3), clip("c_1", 1)));
        assertEquals(Arrays.asList("c_3", "c_1"), ids(added));
        assertEquals(Arrays.asList("c_3", "c_2", "c_1"), ids(history.snapshot()));
        assertEquals(3, history.size());
    }

    @Test
    public void ownClipMergesBySeqWithOlderPollResultsArrivingLater() throws Exception {
        // Regression for the Phase 06 ordering race: own-send clip seq 12 arrives before the
        // long poll returns older clips 11 and 12. Ordering must stay 12, 11, 10 and 12 is not
        // duplicated when the poll finally delivers it.
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Collections.singletonList(clip("c_10", 10)));
        assertTrue(history.addOwn(clip("c_12", 12)));
        assertFalse("same id must not be added twice", history.addOwn(clip("c_12", 12)));
        List<Clip> added = history.addAll(Arrays.asList(clip("c_11", 11), clip("c_12", 12)));
        assertEquals(Collections.singletonList("c_11"), ids(added));
        assertEquals(Arrays.asList("c_12", "c_11", "c_10"), ids(history.snapshot()));
    }

    @Test
    public void imageAndTextClipsKeepTheirFieldsAndOrder() throws Exception {
        JSONObject image = new JSONObject();
        image.put("id", "c_img");
        image.put("seq", 7);
        image.put("kind", "image");
        image.put("mime", "image/png");
        image.put("width", 1280);
        image.put("height", 720);
        image.put("source", "pc");
        image.put("sourceName", "MY-PC");
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Arrays.asList(clip("c_txt", 6), Clip.fromJson(image)));
        Clip first = history.snapshot().get(0);
        assertEquals("c_img", first.id);
        assertTrue(first.isImage());
        assertEquals(1280, first.width);
        assertEquals(720, first.height);
        assertEquals("c_txt", history.snapshot().get(1).id);
    }

    @Test
    public void clearResetsLoadedStateAndContent() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Collections.singletonList(clip("c_1", 1)));
        history.clear();
        assertFalse(history.isLoaded());
        assertTrue(history.isEmpty());
        assertEquals(0, history.size());
        assertFalse(history.contains("c_1"));
        // A late long-poll batch after clear must not resurrect old ids.
        List<Clip> added = history.addAll(Collections.singletonList(clip("c_2", 2)));
        assertEquals(Collections.singletonList("c_2"), ids(added));
    }

    @Test
    public void snapshotIsAnImmutableCopy() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        history.replace(Collections.singletonList(clip("c_1", 1)));
        List<Clip> snapshot = history.snapshot();
        try {
            snapshot.add(clip("c_99", 99));
            throw new AssertionError("snapshot must be unmodifiable");
        } catch (UnsupportedOperationException expected) {
            // expected
        }
        history.addOwn(clip("c_2", 2));
        assertEquals("earlier snapshot must not change", 1, snapshot.size());
        assertEquals(2, history.size());
    }

    @Test
    public void nullsAndEmptyBatchesAreSafe() throws Exception {
        ClipboardHistory history = new ClipboardHistory();
        assertTrue(history.replace(null).isEmpty());
        assertTrue(history.addAll(null).isEmpty());
        assertFalse(history.addOwn(null));
        history.replace(Arrays.asList(null, clip("c_1", 1), null));
        assertEquals(1, history.size());
        assertTrue(history.addAll(Collections.<Clip>emptyList()).isEmpty());
    }
}
