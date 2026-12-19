package com.lanclip.app;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Process-unique foreground session (Phase 07-D).
 *
 * <p>Owns the single {@link SyncController}, the in-memory {@link ClipboardHistory} and the
 * lifecycle decision ({@link ForegroundPolicy}). The shell calls {@link #onShellStarted()} /
 * {@link #onShellStopped()} from MainActivity.onStart/onStop. Tab switches inside the shell never
 * touch this class, so they cannot restart polling or create a second connection. Holding for the
 * SAF picker keeps the single sync alive across the picker's onStop; releasing the last hold or
 * the timeout stops it when the shell is no longer started.</p>
 *
 * <p>All methods and listener callbacks run on the main thread. SyncController itself posts its
 * callbacks to the main looper, so no additional locking is needed.</p>
 */
public final class ForegroundSession {

    public enum State {
        CONNECTING,
        CONNECTED,
        OFFLINE
    }

    /** UI observers (shell top bar, clipboard page, device page). */
    public interface Listener {
        default void onSessionState(State state) {
        }

        default void onClipsReset(List<Clip> clips, boolean loaded) {
        }

        default void onClipsAdded(List<Clip> clips) {
        }

        default void onHistoryCleared() {
        }

        default void onServerName(String serverName) {
        }

        /** v1 token rejected: pairing was already cleared by the session; the shell must re-pair. */
        default void onUnauthorized() {
        }

        /**
         * Pairing was cleared/changed (disconnect, 401, re-pair). In-flight send/download tasks
         * and old UI callbacks must be invalidated/cancelled; pending records stay bound to the
         * old target and will be shown as a prompt (never auto-sent) by the next page.
         */
        default void onPairingInvalidated() {
        }

        /** Server protocol is not v1; sync is suspended until the user reconnects. */
        default void onProtocolMismatch() {
        }
    }

    private static volatile ForegroundSession instance;

    private final Context appContext;
    private final Prefs prefs;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ClipboardHistory history = new ClipboardHistory();
    private final ForegroundPolicy policy = new ForegroundPolicy();
    private final CopyOnWriteArrayList<Listener> listeners = new CopyOnWriteArrayList<>();
    private final Map<String, Runnable> holdTimeouts = new LinkedHashMap<>();

    private SyncController controller;
    private boolean running;
    private boolean suspended;
    private State state = State.CONNECTING;
    private String serverName;
    private long cursor;

    private ForegroundSession(Context context) {
        appContext = context.getApplicationContext();
        prefs = Prefs.get(appContext);
        serverName = prefs.getServerName();
    }

    public static ForegroundSession get(Context context) {
        if (instance == null) {
            synchronized (ForegroundSession.class) {
                if (instance == null) {
                    instance = new ForegroundSession(context);
                    LogStore.appInfo("session: process singleton created (not started yet)");
                }
            }
        }
        return instance;
    }

    // ------------------------------------------------------------------ observers

    /**
     * Register a UI listener and immediately replay the current state + history snapshot, so a
     * recreated Activity/fragment can render without asking the network again.
     */
    public void addListener(Listener listener) {
        if (listener == null) {
            return;
        }
        listeners.addIfAbsent(listener);
        listener.onSessionState(state);
        listener.onServerName(serverName);
        if (history.isLoaded()) {
            listener.onClipsReset(history.snapshot(), true);
        } else {
            listener.onHistoryCleared();
        }
    }

    public void removeListener(Listener listener) {
        if (listener != null) {
            listeners.remove(listener);
        }
    }

    // ------------------------------------------------------------------ lifecycle

    /** MainActivity.onStart: the shell is visible again. Idempotent. */
    public void onShellStarted() {
        boolean shouldRun = policy.onShellStarted();
        if (!prefs.isPaired()) {
            // No pairing: never sync and drop leftovers from a previous computer.
            stopSyncInternal();
            suspended = false;
            clearLocalData(true);
            setState(State.OFFLINE);
            return;
        }
        if (shouldRun) {
            ensureRunning();
        }
    }

    /** MainActivity.onStop: stop unless a short hold (SAF picker) is active. */
    public void onShellStopped() {
        boolean shouldRun = policy.onShellStopped();
        if (!shouldRun) {
            stopSyncInternal();
        } else {
            LogStore.appInfo("session: shell stopped but hold keeps sync alive: " + policy.holdsSnapshot());
        }
    }

    /** MainActivity.onDestroy when isFinishing(): release the controller; history stays in-memory. */
    public void onShellDestroyed() {
        policy.reset();
        for (Runnable timeout : holdTimeouts.values()) {
            main.removeCallbacks(timeout);
        }
        holdTimeouts.clear();
        if (controller != null) {
            controller.release();
            controller = null;
        }
        running = false;
        suspended = false;
        LogStore.appInfo("session: shell destroyed; sync released (history kept in memory)");
    }

    /**
     * Allow a short background transition (for example the SAF picker) without stopping sync.
     * The hold is released by {@link #releaseHold(String)} or automatically after timeoutMs.
     */
    public void hold(String reason, long timeoutMs) {
        if (reason == null || reason.trim().isEmpty()) {
            return;
        }
        policy.hold(reason);
        Runnable previous = holdTimeouts.remove(reason);
        if (previous != null) {
            main.removeCallbacks(previous);
        }
        final String holdReason = reason;
        Runnable timeout = new Runnable() {
            @Override
            public void run() {
                holdTimeouts.remove(holdReason);
                LogStore.appWarn("session: hold timed out: " + holdReason);
                releaseHold(holdReason);
            }
        };
        holdTimeouts.put(reason, timeout);
        main.postDelayed(timeout, Math.max(1000L, timeoutMs));
        LogStore.appInfo("session: hold acquired: " + reason + " (" + timeoutMs + " ms)");
    }

    public void releaseHold(String reason) {
        if (reason == null) {
            return;
        }
        Runnable timeout = holdTimeouts.remove(reason);
        if (timeout != null) {
            main.removeCallbacks(timeout);
        }
        boolean shouldRun = policy.releaseHold(reason);
        LogStore.appInfo("session: hold released: " + reason + " (shouldRun=" + shouldRun + ")");
        if (!shouldRun && running) {
            stopSyncInternal();
        }
    }

    public boolean isHeld(String reason) {
        return policy.isHeld(reason);
    }

    // ------------------------------------------------------------------ control

    /**
     * Restart polling / re-fetch the latest snapshot. Used by refresh, retry, device reconnect and
     * to revive polling after a protocol mismatch. Never creates more than one controller.
     */
    public void reconnect(String reason) {
        if (!prefs.isPaired()) {
            return;
        }
        LogStore.appInfo("session: reconnect requested (" + reason + ")");
        running = false;
        suspended = false;
        if (controller != null) {
            controller.stop();
        }
        ensureRunning();
    }

    private void ensureRunning() {
        if (running && controller != null) {
            return;
        }
        if (!prefs.isPaired()) {
            return;
        }
        if (controller == null) {
            controller = new SyncController(appContext, new SyncEvents());
        }
        running = true;
        suspended = false;
        setState(State.CONNECTING);
        LogStore.appInfo("session: foreground sync start (shellStarted=" + policy.isShellStarted()
                + ", holds=" + policy.holdsSnapshot() + ")");
        controller.start();
    }

    private void stopSyncInternal() {
        if (!running) {
            return;
        }
        running = false;
        LogStore.appInfo("session: foreground sync stop (shellStarted=" + policy.isShellStarted()
                + ", holds=" + policy.holdsSnapshot() + ")");
        if (controller != null) {
            controller.stop();
        }
    }

    /**
     * v1 401 from sync, or from a POST/media call: clear pairing + in-memory history + image cache
     * and ask the shell to go back to pairing. Safe to call more than once (second call is a
     * no-op because the pairing is already gone).
     */
    public void reportUnauthorized() {
        if (!prefs.isPaired()) {
            return;
        }
        LogStore.appWarn("session: server rejected token (401); clearing pairing, history and media cache");
        running = false;
        suspended = true;
        if (controller != null) {
            controller.stop();
        }
        prefs.clearPairing();
        clearLocalData(true);
        setState(State.OFFLINE);
        for (Listener listener : listeners) {
            listener.onPairingInvalidated();
        }
        for (Listener listener : listeners) {
            listener.onUnauthorized();
        }
    }

    /**
     * 401 reported by a send task. Only the pairing that the task pinned may be cleared: a late
     * 401 from computer A arriving after the user switched to B must not disconnect B.
     *
     * @return true when the binding was still current and the session was cleared.
     */
    public boolean reportUnauthorized(PairingBinding from) {
        if (from == null) {
            return false;
        }
        PairingBinding current = prefs.currentBinding();
        if (current == null || !current.equals(from)) {
            LogStore.appInfo("session: stale task 401 ignored (receiver=" + from.receiverId + ")");
            return false;
        }
        reportUnauthorized();
        return true;
    }

    /**
     * Explicit "disconnect and change computer": stop sync, clear pairing, current-process history
     * and the clipboard image cache. Logs are kept. The caller navigates to PairActivity.
     */
    public void disconnectAndForget() {
        LogStore.appInfo("session: disconnect requested; clearing pairing, history and media cache");
        running = false;
        suspended = true;
        if (controller != null) {
            controller.stop();
        }
        prefs.clearPairing();
        clearLocalData(true);
        setState(State.OFFLINE);
        for (Listener listener : listeners) {
            listener.onPairingInvalidated();
        }
    }

    private void clearLocalData(boolean clearMedia) {
        boolean hadHistory = history.size() > 0 || history.isLoaded();
        history.clear();
        cursor = 0L;
        // Pairing may just have been cleared; never keep showing the previous computer's name.
        serverName = prefs.getServerName();
        if (clearMedia) {
            MediaStore.get(appContext).clearAll();
        }
        if (hadHistory) {
            LogStore.appInfo("session: in-memory history cleared (text history is never persisted)");
        }
        for (Listener listener : listeners) {
            listener.onHistoryCleared();
        }
    }

    // ------------------------------------------------------------------ reads

    public State state() {
        return state;
    }

    public boolean isRunning() {
        return running;
    }

    public boolean isProtocolSuspended() {
        return suspended;
    }

    public boolean isInitialLoaded() {
        return history.isLoaded();
    }

    public List<Clip> getClips() {
        return history.snapshot();
    }

    public int clipCount() {
        return history.size();
    }

    public String getServerName() {
        if (serverName == null || serverName.isEmpty()) {
            serverName = prefs.getServerName();
        }
        return serverName == null ? "" : serverName;
    }

    public long getCursor() {
        return cursor;
    }

    public boolean isPaired() {
        return prefs.isPaired();
    }

    /**
     * Add the clip returned by a successful POST /api/clips. The long poll may already have
     * delivered the same id; dedupe is handled by {@link ClipboardHistory}.
     *
     * @return true when it was newly added.
     */
    public boolean addOwnClip(Clip clip) {
        boolean added = history.addOwn(clip);
        if (added) {
            for (Listener listener : listeners) {
                listener.onClipsAdded(java.util.Collections.singletonList(clip));
            }
        }
        return added;
    }

    private void setState(State next) {
        if (next == null || next == state) {
            return;
        }
        state = next;
        LogStore.appInfo("session state -> " + next);
        for (Listener listener : listeners) {
            listener.onSessionState(next);
        }
    }

    // ------------------------------------------------------------------ SyncController callbacks

    private final class SyncEvents implements SyncController.Listener {

        @Override
        public void onState(SyncController.State newState) {
            if (newState == SyncController.State.CONNECTED) {
                setState(State.CONNECTED);
            } else if (newState == SyncController.State.OFFLINE) {
                setState(State.OFFLINE);
            } else {
                setState(State.CONNECTING);
            }
        }

        @Override
        public void onInitialClips(List<Clip> clips, long newCursor) {
            cursor = newCursor;
            List<Clip> snapshot = history.replace(clips);
            LogStore.appInfo("session: history snapshot applied; count=" + snapshot.size());
            for (Listener listener : listeners) {
                listener.onClipsReset(snapshot, true);
            }
        }

        @Override
        public void onNewClips(List<Clip> clips) {
            List<Clip> added = history.addAll(clips);
            if (added.isEmpty()) {
                return;
            }
            for (Listener listener : listeners) {
                listener.onClipsAdded(added);
            }
        }

        @Override
        public void onServerName(String name) {
            if (name != null && !name.isEmpty()) {
                serverName = name;
                prefs.setServerName(name);
                for (Listener listener : listeners) {
                    listener.onServerName(name);
                }
            }
        }

        @Override
        public void onUnauthorized() {
            reportUnauthorized();
        }

        @Override
        public void onProtocolMismatch() {
            running = false;
            suspended = true;
            setState(State.OFFLINE);
            LogStore.appError("session: protocol mismatch; sync suspended until reconnect");
            for (Listener listener : listeners) {
                listener.onProtocolMismatch();
            }
        }
    }
}
