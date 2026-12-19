package com.lanclip.app;

import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.Executor;

/**
 * Deterministic replacement for Handler(Looper.getMainLooper()): worker callbacks are queued and
 * executed only when the test calls runAll(), so a pairing switch can be injected between the
 * worker finishing and the UI callback running.
 */
final class ManualUiExecutor implements Executor {

    private final ConcurrentLinkedQueue<Runnable> queue = new ConcurrentLinkedQueue<>();

    @Override
    public void execute(Runnable command) {
        if (command != null) {
            queue.add(command);
        }
    }

    int runAll() {
        int count = 0;
        Runnable runnable;
        while ((runnable = queue.poll()) != null) {
            count++;
            runnable.run();
        }
        return count;
    }

    boolean awaitNonEmpty(long timeoutMs) {
        long deadline = System.currentTimeMillis() + timeoutMs;
        while (queue.isEmpty()) {
            if (System.currentTimeMillis() >= deadline) {
                return false;
            }
            try {
                Thread.sleep(10L);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return false;
            }
        }
        return true;
    }

    boolean awaitAndRun(long timeoutMs) {
        if (!awaitNonEmpty(timeoutMs)) {
            return false;
        }
        runAll();
        return true;
    }

    void clear() {
        queue.clear();
    }

    int pendingCount() {
        return queue.size();
    }
}
