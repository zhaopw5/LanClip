package com.lanclip.app;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * In-memory clipboard history owned by {@link ForegroundSession}. Newest first (seq descending),
 * deduplicated by clip id. Nothing here is written to disk: text history is never persisted, so
 * an offline cold start has no history (A2); already-loaded history stays visible for this
 * process only while temporarily offline.
 */
public final class ClipboardHistory {

    /** Newest first; tie-break by id so ordering is deterministic for tests and re-sorts. */
    public static final Comparator<Clip> NEWEST_FIRST = new Comparator<Clip>() {
        @Override
        public int compare(Clip a, Clip b) {
            int bySeq = Long.compare(b.seq, a.seq);
            return bySeq != 0 ? bySeq : a.id.compareTo(b.id);
        }
    };

    private final Map<String, Clip> byId = new LinkedHashMap<>();
    private final List<Clip> sorted = new ArrayList<>();
    private boolean loaded;

    /**
     * Replace with an authoritative server snapshot (initial page or re-sync after history reset).
     * Duplicate ids inside the batch keep the first occurrence.
     *
     * @return sorted snapshot after replacing.
     */
    public List<Clip> replace(List<Clip> clips) {
        byId.clear();
        sorted.clear();
        loaded = true;
        addInternal(clips);
        sort();
        return snapshot();
    }

    /**
     * Merge clips (long-poll batch or a locally sent clip) without duplicates, then re-sort.
     *
     * @return only the clips that were not present before, sorted newest first.
     */
    public List<Clip> addAll(List<Clip> clips) {
        List<Clip> added = addInternal(clips);
        sort();
        return added;
    }

    /** Add a clip returned by POST /api/clips. @return true when it was new. */
    public boolean addOwn(Clip clip) {
        if (clip == null) {
            return false;
        }
        List<Clip> added = addInternal(Collections.singletonList(clip));
        sort();
        return !added.isEmpty();
    }

    private List<Clip> addInternal(List<Clip> clips) {
        List<Clip> added = new ArrayList<>();
        if (clips == null) {
            return added;
        }
        for (Clip clip : clips) {
            if (clip == null || clip.id == null || clip.id.isEmpty() || byId.containsKey(clip.id)) {
                continue;
            }
            byId.put(clip.id, clip);
            added.add(clip);
        }
        if (!added.isEmpty()) {
            sorted.addAll(added);
        }
        Collections.sort(added, NEWEST_FIRST);
        return added;
    }

    private void sort() {
        Collections.sort(sorted, NEWEST_FIRST);
    }

    /** Clear history and mark it unloaded (disconnect / 401 / local wipe). */
    public void clear() {
        byId.clear();
        sorted.clear();
        loaded = false;
    }

    /** Immutable newest-first snapshot; safe to hand to UI code. */
    public List<Clip> snapshot() {
        return Collections.unmodifiableList(new ArrayList<>(sorted));
    }

    public boolean isLoaded() {
        return loaded;
    }

    public int size() {
        return sorted.size();
    }

    public boolean isEmpty() {
        return sorted.isEmpty();
    }

    public boolean contains(String clipId) {
        return clipId != null && byId.containsKey(clipId);
    }
}
