package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.util.Arrays;
import java.util.Collections;

/**
 * Pure lifecycle policy behind ForegroundSession: shell start/stop, bounded holds (SAF picker)
 * and retention of already-loaded in-memory history across a temporary background.
 */
public class ForegroundPolicyTest {

    @Test
    public void nothingRunsBeforeShellStarts() {
        ForegroundPolicy policy = new ForegroundPolicy();
        assertFalse(policy.shouldRun());
        assertFalse(policy.isShellStarted());
        assertEquals(0, policy.holdCount());
    }

    @Test
    public void shellStartRunsAndShellStopStops() {
        ForegroundPolicy policy = new ForegroundPolicy();
        assertTrue(policy.onShellStarted());
        assertTrue(policy.shouldRun());
        assertTrue(policy.isShellStarted());
        assertFalse(policy.onShellStopped());
        assertFalse(policy.shouldRun());
        assertTrue(policy.onShellStarted());
    }

    @Test
    public void pickerHoldKeepsSingleSyncAliveAcrossStopThenReleases() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.onShellStarted();
        assertTrue(policy.hold("picker"));
        assertTrue(policy.isHeld("picker"));
        // SAF picker opens: MainActivity.onStop calls onShellStopped, but the hold keeps sync on.
        assertTrue(policy.onShellStopped());
        assertTrue(policy.shouldRun());
        // Result arrives while still stopped: last hold released -> sync must stop.
        assertFalse(policy.releaseHold("picker"));
        assertFalse(policy.isHeld("picker"));
        assertFalse(policy.shouldRun());
    }

    @Test
    public void releasingAHoldWhileShellIsStillStartedKeepsRunning() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.onShellStarted();
        policy.hold("picker");
        assertTrue(policy.releaseHold("picker"));
        assertTrue(policy.shouldRun());
    }

    @Test
    public void multipleHoldsRequireAllToBeReleased() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.onShellStarted();
        policy.hold("picker");
        policy.hold("permission");
        policy.onShellStopped();
        assertTrue(policy.releaseHold("picker"));
        assertTrue("one hold still active", policy.shouldRun());
        assertEquals(Collections.singletonList("permission"), policy.holdsSnapshot());
        assertFalse(policy.releaseHold("permission"));
        assertFalse(policy.shouldRun());
    }

    @Test
    public void duplicateAndBlankHoldsAreHarmless() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.onShellStarted();
        policy.hold("picker");
        policy.hold("picker");
        assertEquals(1, policy.holdCount());
        policy.hold("");
        policy.hold("   ");
        policy.hold(null);
        assertEquals(1, policy.holdCount());
        policy.onShellStopped();
        // A single release clears the duplicated reason.
        assertFalse(policy.releaseHold("picker"));
        // Releasing an unknown reason does nothing.
        policy.onShellStarted();
        assertTrue(policy.releaseHold("nope"));
        assertTrue(policy.shouldRun());
    }

    @Test
    public void resetDropsEverything() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.onShellStarted();
        policy.hold("picker");
        policy.reset();
        assertFalse(policy.shouldRun());
        assertFalse(policy.isShellStarted());
        assertEquals(0, policy.holdCount());
    }

    @Test
    public void holdAloneIsNotShellStartedAndReleasingReturnsIdle() {
        ForegroundPolicy policy = new ForegroundPolicy();
        policy.hold("picker");
        assertTrue(policy.shouldRun());
        assertFalse(policy.isShellStarted());
        policy.releaseHold("picker");
        assertFalse(policy.shouldRun());
    }

    @Test
    public void loadedHistorySurvivesBackgroundAndOnlyExplicitClearRemovesIt() throws Exception {
        // Simulates the session contract: policy stops/starts sync, history is independent;
        // a temporary offline/background period must not erase what this process already loaded.
        ForegroundPolicy policy = new ForegroundPolicy();
        ClipboardHistory history = new ClipboardHistory();
        policy.onShellStarted();
        history.replace(Arrays.asList(clip("c_1", 1), clip("c_2", 2)));
        assertTrue(history.isLoaded());
        assertEquals(2, history.size());

        policy.onShellStopped(); // app goes to background: polling stops
        assertFalse(policy.shouldRun());
        assertTrue("history stays in memory", history.isLoaded());
        assertEquals(2, history.size());
        assertEquals("c_2", history.snapshot().get(0).id);

        policy.onShellStarted(); // return to foreground: same history, no duplicates added
        history.addAll(Collections.singletonList(clip("c_2", 2)));
        assertEquals(2, history.size());

        history.clear(); // only disconnect / 401 / explicit wipe calls clear()
        assertFalse(history.isLoaded());
        assertEquals(0, history.size());
    }

    private static Clip clip(String id, long seq) throws Exception {
        JSONObject o = new JSONObject();
        o.put("id", id);
        o.put("seq", seq);
        o.put("kind", "text");
        o.put("text", "t");
        return Clip.fromJson(o);
    }
}
