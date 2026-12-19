package com.lanclip.app;

/** JVM fake for ShareStore: models the pairing binding + single pending record (no Android). */
final class InMemoryShareStore implements ShareStore {

    private PairingBinding binding;
    private PendingShare pending;

    @Override
    public synchronized PairingBinding currentBinding() {
        return binding;
    }

    @Override
    public synchronized PendingShare readPendingShare() {
        return pending;
    }

    @Override
    public synchronized void writePendingShare(PendingShare pending) {
        this.pending = pending;
    }

    @Override
    public synchronized void clearPendingShare() {
        this.pending = null;
    }

    synchronized void setBinding(PairingBinding binding) {
        this.binding = binding;
    }
}
