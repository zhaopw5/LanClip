package com.lanclip.app;

import android.content.Context;
import android.content.res.AssetManager;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Runtime localization backed by the shared {@code locale/*.json} files packaged as assets.
 *
 * <p>The language list is discovered from the asset file names; adding
 * {@code locale/<lang>.json} to the repository is enough for it to show up in the language
 * picker. Strings are resolved every time they are requested, so a switch + activity recreate
 * applies immediately and is persisted in SharedPreferences.</p>
 */
public final class I18n {

    private static I18n instance;

    private final Prefs prefs;
    private final LocaleCatalog catalog;
    private volatile String current;

    private I18n(Context context) {
        Context app = context.getApplicationContext();
        prefs = Prefs.get(app);
        catalog = loadCatalog(app);
        current = catalog.resolveLanguage(prefs.getLanguage(), Locale.getDefault().getLanguage());
    }

    public static synchronized I18n get(Context context) {
        if (instance == null) {
            instance = new I18n(context);
        }
        return instance;
    }

    private static LocaleCatalog loadCatalog(Context app) {
        Map<String, String> files = new LinkedHashMap<>();
        List<String> errors = new ArrayList<>();
        try {
            AssetManager assets = app.getAssets();
            String[] names = assets.list("");
            if (names != null) {
                Arrays.sort(names);
                for (String name : names) {
                    if (name == null || !name.endsWith(".json")) {
                        continue;
                    }
                    try (InputStream in = assets.open(name)) {
                        files.put(name, readUtf8(in));
                    } catch (Exception e) {
                        errors.add(name + ": " + LogStore.describe(e));
                    }
                }
            }
        } catch (Exception e) {
            errors.add("assets: " + LogStore.describe(e));
        }
        LocaleCatalog result = LocaleCatalog.fromJson(files, errors);
        for (String error : errors) {
            LogStore.appError("locale load failed: " + error);
        }
        if (result.size() == 0) {
            LogStore.appError("no locale dictionaries were found in assets");
        }
        return result;
    }

    private static String readUtf8(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int read;
        while ((read = in.read(buffer)) >= 0) {
            out.write(buffer, 0, read);
        }
        return out.toString(StandardCharsets.UTF_8.name());
    }

    public String language() {
        return current;
    }

    public List<String> languages() {
        return catalog.languages();
    }

    public String languageName(String code) {
        return catalog.languageName(code);
    }

    public String currentLanguageName() {
        return catalog.languageName(current);
    }

    public boolean setLanguage(String code) {
        if (!catalog.hasLanguage(code)) {
            return false;
        }
        current = code;
        prefs.setLanguage(code);
        return true;
    }

    public String t(String key) {
        return catalog.translate(current, key);
    }

    /**
     * Translate with named placeholders, passed as alternating name/value pairs:
     * {@code t("android.main.history_count", "count", "3")}.
     */
    public String t(String key, String... nameValuePairs) {
        return catalog.format(current, key, nameValuePairs);
    }
}
