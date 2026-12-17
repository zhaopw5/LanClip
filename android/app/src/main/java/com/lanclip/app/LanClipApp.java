package com.lanclip.app;

import android.app.Application;

import java.io.File;

/** Process-wide bootstrap: persistent logging first, then runtime localization. */
public class LanClipApp extends Application {

    @Override
    public void onCreate() {
        super.onCreate();
        try {
            File logs = new File(getFilesDir(), "logs");
            LogStore.init(logs);
            LogStore.appInfo("LanClip Android " + BuildConfig.VERSION_NAME + " starting; protocol="
                    + ApiClient.PROTOCOL + "; filesDir=" + getFilesDir().getAbsolutePath()
                    + "; logsDir=" + logs.getAbsolutePath());
            final Thread.UncaughtExceptionHandler previous = Thread.getDefaultUncaughtExceptionHandler();
            Thread.setDefaultUncaughtExceptionHandler((thread, throwable) -> {
                try {
                    LogStore.appError("uncaught exception on thread " + thread.getName(), throwable);
                } catch (Throwable ignored) {
                    // never mask the original crash
                }
                if (previous != null) {
                    previous.uncaughtException(thread, throwable);
                }
            });
            I18n i18n = I18n.get(this);
            Prefs prefs = Prefs.get(this);
            LogStore.appInfo("locale=" + i18n.language() + "; languages=" + i18n.languages()
                    + "; paired=" + prefs.isPaired() + "; pendingShare=" + prefs.hasPendingShare());
        } catch (Throwable t) {
            // Application start must not be blocked by diagnostics setup.
        }
    }
}
