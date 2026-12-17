package com.lanclip.app;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import java.util.List;

/**
 * Long-poll sync loop: /api/info -> initial latest 50 -> GET /api/clips?after=cursor&wait=20.
 * Runs on a plain daemon thread while the Activity is started; stopped in onStop. There is no
 * background service and no background clipboard reading.
 */
public final class SyncController {

    public enum State {
        CONNECTING,
        CONNECTED,
        OFFLINE
    }

    public interface Listener {
        void onState(State state);

        void onInitialClips(List<Clip> clips, long cursor);

        void onNewClips(List<Clip> clips);

        void onServerName(String serverName);

        /** 401: token is no longer valid; the Activity should clear pairing and go to pairing. */
        void onUnauthorized();

        /** Server speaks another protocol version; show an upgrade hint. */
        void onProtocolMismatch();
    }

    private static final long BASE_BACKOFF_MS = 1000L;
    private static final long MAX_BACKOFF_MS = 30000L;
    private static final int INITIAL_LIMIT = 50;
    private static final int POLL_WAIT_SECONDS = 20;

    private final Context appContext;
    private final Prefs prefs;
    private final Listener listener;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Object lock = new Object();

    private long generation = 1L;
    private boolean running;
    private Thread worker;
    private volatile boolean retryNow;
    private volatile boolean reloadNow;
    private volatile ApiClient api;

    private State lastPostedState;
    private boolean mainAlive = true;

    public SyncController(Context context, Listener listener) {
        this.appContext = context.getApplicationContext();
        this.prefs = Prefs.get(this.appContext);
        this.listener = listener;
    }

    /** Start (or restart) polling. Safe to call from onStart. */
    public void start() {
        stop();
        final long gen;
        final ApiClient client;
        synchronized (lock) {
            generation++;
            gen = generation;
            running = true;
            retryNow = false;
            reloadNow = false;
            client = new ApiClient(prefs.getHost(), prefs.getPort(), prefs.getToken());
            api = client;
        }
        Thread thread = new Thread(new Runnable() {
            @Override
            public void run() {
                runLoop(gen, client);
            }
        }, "lanclip-sync");
        thread.setDaemon(true);
        worker = thread;
        thread.start();
    }

    /** Stop polling and abort any in-flight long poll. */
    public void stop() {
        final ApiClient client;
        final Thread thread;
        synchronized (lock) {
            running = false;
            generation++;
            client = api;
            api = null;
            thread = worker;
            worker = null;
        }
        retryNow = false;
        reloadNow = false;
        if (client != null) {
            client.disconnectActive();
        }
        if (thread != null) {
            thread.interrupt();
        }
    }

    /** Skip the remaining backoff delay and retry immediately. */
    public void retryNow() {
        retryNow = true;
        ApiClient client = api;
        if (client != null) {
            client.disconnectActive();
        }
    }

    /** Re-fetch the latest 50 clips from scratch (manual refresh). */
    public void reload() {
        reloadNow = true;
        ApiClient client = api;
        if (client != null) {
            client.disconnectActive();
        }
    }

    /** Drop pending callbacks; call from Activity.onDestroy. */
    public void release() {
        mainAlive = false;
        stop();
        main.removeCallbacksAndMessages(null);
    }

    private boolean alive(long gen) {
        synchronized (lock) {
            return running && generation == gen;
        }
    }

    private void post(long gen, Runnable action) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (mainAlive && alive(gen)) {
                    action.run();
                }
            }
        });
    }

    private void postState(long gen, State state) {
        main.post(new Runnable() {
            @Override
            public void run() {
                if (!mainAlive || !alive(gen)) {
                    return;
                }
                if (state != lastPostedState) {
                    lastPostedState = state;
                    LogStore.appInfo("connection state -> " + state);
                    listener.onState(state);
                }
            }
        });
    }

    private void runLoop(long gen, ApiClient client) {
        int failures = 0;
        boolean hasLoaded = false;
        long cursor = 0L;

        while (alive(gen)) {
            if (reloadNow) {
                reloadNow = false;
                retryNow = false;
                failures = 0;
                hasLoaded = false;
                cursor = 0L;
                LogStore.appInfo("manual refresh: reloading latest history");
            }
            if (retryNow) {
                retryNow = false;
                failures = 0;
                LogStore.netInfo("manual retry requested");
            }

            try {
                if (!hasLoaded) {
                    postState(gen, State.CONNECTING);
                    ApiClient.Info info = client.info();
                    if (info.serverName != null && !info.serverName.isEmpty()) {
                        prefs.setServerName(info.serverName);
                        final String serverName = info.serverName;
                        post(gen, new Runnable() {
                            @Override
                            public void run() {
                                listener.onServerName(serverName);
                            }
                        });
                    }
                    ApiClient.ClipsPage page = client.getClips(null, INITIAL_LIMIT, 0);
                    cursor = page.cursor;
                    hasLoaded = true;
                    failures = 0;
                    LogStore.netInfo("history snapshot loaded: " + page.clips.size() + " clip(s), cursor=" + cursor);
                    post(gen, new Runnable() {
                        @Override
                        public void run() {
                            listener.onInitialClips(page.clips, page.cursor);
                        }
                    });
                    postState(gen, State.CONNECTED);
                    continue;
                }

                ApiClient.ClipsPage page = client.getClips(cursor, INITIAL_LIMIT, POLL_WAIT_SECONDS);
                if (page.latestSeq < cursor) {
                    // Server history was reset (or we are talking to a different server). Reload snapshot.
                    LogStore.appWarn("server latestSeq " + page.latestSeq + " is behind local cursor " + cursor
                            + "; reloading history");
                    hasLoaded = false;
                    cursor = 0L;
                    continue;
                }
                if (!page.clips.isEmpty() || page.cursor != cursor) {
                    cursor = page.cursor;
                    failures = 0;
                    postState(gen, State.CONNECTED);
                    if (!page.clips.isEmpty()) {
                        final List<Clip> received = page.clips;
                        LogStore.appInfo("received " + received.size() + " new clip(s), cursor=" + cursor);
                        post(gen, new Runnable() {
                            @Override
                            public void run() {
                                listener.onNewClips(received);
                            }
                        });
                    }
                    continue;
                }
                // Empty long poll means the connection is healthy.
                failures = 0;
                postState(gen, State.CONNECTED);
            } catch (ApiException e) {
                if (!alive(gen)) {
                    break;
                }
                if (reloadNow || retryNow) {
                    // A manual refresh/retry aborted the in-flight request; handle the flag at loop top.
                    continue;
                }
                if (e.kind == ApiException.Kind.UNAUTHORIZED) {
                    LogStore.appWarn("server rejected the saved token (401); re-pairing required");
                    post(gen, new Runnable() {
                        @Override
                        public void run() {
                            listener.onUnauthorized();
                        }
                    });
                    break;
                }
                if (e.kind == ApiException.Kind.PROTOCOL) {
                    LogStore.appError("protocol mismatch with server: " + e.getMessage());
                    post(gen, new Runnable() {
                        @Override
                        public void run() {
                            listener.onProtocolMismatch();
                        }
                    });
                    break;
                }
                failures++;
                long delay = Math.min(MAX_BACKOFF_MS, BASE_BACKOFF_MS << Math.min(failures - 1, 5));
                LogStore.netWarn("sync attempt failed: " + e.describeForLog() + "; retry #" + failures
                        + " in " + delay + " ms");
                postState(gen, State.OFFLINE);
                sleepBackoff(gen, delay, hasLoaded);
            } catch (RuntimeException e) {
                if (!alive(gen)) {
                    break;
                }
                if (reloadNow || retryNow) {
                    continue;
                }
                failures++;
                long delay = Math.min(MAX_BACKOFF_MS, BASE_BACKOFF_MS << Math.min(failures - 1, 5));
                LogStore.appError("unexpected sync error; retry #" + failures + " in " + delay + " ms", e);
                postState(gen, State.OFFLINE);
                sleepBackoff(gen, delay, hasLoaded);
            }
        }
    }

    /**
     * Sleep in small slices so retryNow/reload/stop can interrupt the backoff promptly.
     */
    private void sleepBackoff(long gen, long delayMs, boolean hasLoaded) {
        long deadline = System.currentTimeMillis() + delayMs;
        while (alive(gen) && !retryNow && !reloadNow) {
            long remaining = deadline - System.currentTimeMillis();
            if (remaining <= 0) {
                return;
            }
            try {
                Thread.sleep(Math.min(100L, remaining));
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return;
            }
        }
    }
}
