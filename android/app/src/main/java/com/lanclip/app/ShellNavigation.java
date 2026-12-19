package com.lanclip.app;

/**
 * Pure navigation state for the shell: default tab, tab selection and back-key hierarchy.
 *
 * <p>Back from Files/Device returns to Clipboard. Back on Clipboard is left to the system
 * (EXIT). Switching tabs never touches networking; ForegroundSession lives outside this class.</p>
 */
public final class ShellNavigation {

    public static final AppTab DEFAULT_TAB = AppTab.CLIPBOARD;

    public enum BackAction {
        SWITCH_TO_CLIPBOARD,
        EXIT
    }

    private AppTab current = DEFAULT_TAB;

    public AppTab currentTab() {
        return current;
    }

    /** Select a tab; null is ignored. */
    public void select(AppTab tab) {
        if (tab != null) {
            current = tab;
        }
    }

    /** Restore after Activity recreation; null/unknown falls back to the default tab. */
    public void restore(String savedTabName) {
        current = AppTab.fromName(savedTabName, DEFAULT_TAB);
    }

    /**
     * Handle a system back press. Files/Device go back to Clipboard; Clipboard returns EXIT so
     * the Activity can delegate to the default back behaviour.
     */
    public BackAction handleBack() {
        if (current != AppTab.CLIPBOARD) {
            current = AppTab.CLIPBOARD;
            return BackAction.SWITCH_TO_CLIPBOARD;
        }
        return BackAction.EXIT;
    }

    public String toSavedName() {
        return current.name();
    }
}
