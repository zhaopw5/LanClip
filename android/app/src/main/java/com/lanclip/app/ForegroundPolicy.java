package com.lanclip.app;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;

/**
 * Pure lifecycle policy for {@link ForegroundSession}.
 *
 * <p>Sync should run only while the shell is started. A short, explicit hold (for example the SAF
 * image picker or a permission dialog) keeps it alive across the temporary onStop; the hold is
 * released when the result arrives or the timeout fires. This class contains no Android
 * dependencies so the start/stop/hold matrix can be unit-tested on the JVM.</p>
 */
public final class ForegroundPolicy {

    private boolean shellStarted;
    private final LinkedHashSet<String> holds = new LinkedHashSet<>();

    /** @return whether sync should currently be running. */
    public boolean onShellStarted() {
        shellStarted = true;
        return shouldRun();
    }

    /** @return whether sync should currently be running. */
    public boolean onShellStopped() {
        shellStarted = false;
        return shouldRun();
    }

    /**
     * Keep sync alive across a short background transition. Blank reasons are ignored so a buggy
     * caller cannot create an unnamed permanent hold.
     *
     * @return whether sync should currently be running.
     */
    public boolean hold(String reason) {
        if (reason != null && !reason.trim().isEmpty()) {
            holds.add(reason);
        }
        return shouldRun();
    }

    /** @return whether sync should currently be running. */
    public boolean releaseHold(String reason) {
        if (reason != null) {
            holds.remove(reason);
        }
        return shouldRun();
    }

    public boolean shouldRun() {
        return shellStarted || !holds.isEmpty();
    }

    public boolean isShellStarted() {
        return shellStarted;
    }

    public boolean isHeld(String reason) {
        return reason != null && holds.contains(reason);
    }

    public int holdCount() {
        return holds.size();
    }

    public List<String> holdsSnapshot() {
        return Collections.unmodifiableList(new ArrayList<>(holds));
    }

    /** Drop all holds and shell state (used when the process-level session is torn down). */
    public void reset() {
        shellStarted = false;
        holds.clear();
    }
}
