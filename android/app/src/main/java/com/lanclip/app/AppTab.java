package com.lanclip.app;

/**
 * Top-level destinations inside the single-shell MainActivity. Pure enum so tab/back behaviour is
 * unit-testable without an Activity.
 */
public enum AppTab {
    CLIPBOARD("android.shell.clipboard_title"),
    FILES("android.shell.files_tab"),
    DEVICE("android.shell.device_title");

    /** Locale key used for the bottom-navigation label (resolved through I18n at runtime). */
    public final String titleKey;

    AppTab(String titleKey) {
        this.titleKey = titleKey;
    }

    /** Restore a tab saved in instance state; unknown/null falls back to Clipboard. */
    public static AppTab fromName(String name, AppTab fallback) {
        if (name != null) {
            for (AppTab tab : values()) {
                if (tab.name().equals(name)) {
                    return tab;
                }
            }
        }
        return fallback == null ? CLIPBOARD : fallback;
    }
}
