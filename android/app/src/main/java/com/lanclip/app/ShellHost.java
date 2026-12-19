package com.lanclip.app;

/**
 * Navigation/lifecycle actions the shell (MainActivity) exposes to its page fragments.
 * Kept as a top-level interface so MainActivity can implement it without cyclic inheritance.
 */
public interface ShellHost {

    void openSettings();

    void openLogs();

    void openLanguagePicker();

    /** Open pairing; when already paired, confirm (this clears pairing/history) first. */
    void requestPairing(boolean autoScan, boolean focusManual);

    /** Disconnect (clear pairing, in-memory history, image cache) and open pairing. */
    void disconnectAndSwitch();

    void selectTab(AppTab tab);
}
