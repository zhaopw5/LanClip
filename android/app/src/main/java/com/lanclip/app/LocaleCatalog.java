package com.lanclip.app;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Pure-Java view of the shared locale dictionaries.
 *
 * <p>Lookup order is current language -> zh -> key itself, so a missing translation never
 * blanks out a label.</p>
 */
public final class LocaleCatalog {

    public static final String FALLBACK_LANGUAGE = "zh";
    public static final String LANGUAGE_NAME_KEY = "_language_name";

    private final Map<String, Map<String, String>> catalogs;

    private LocaleCatalog(Map<String, Map<String, String>> catalogs) {
        this.catalogs = catalogs;
    }

    /**
     * @param files  file name (e.g. "zh.json") -> raw JSON text
     * @param errors optional sink for human-readable parse failures
     */
    public static LocaleCatalog fromJson(Map<String, String> files, List<String> errors) {
        Map<String, Map<String, String>> catalogs = new LinkedHashMap<>();
        if (files != null) {
            for (Map.Entry<String, String> entry : files.entrySet()) {
                String name = entry.getKey();
                String json = entry.getValue();
                if (name == null || json == null || !name.endsWith(".json")) {
                    continue;
                }
                String code = name.substring(0, name.length() - 5).trim();
                if (code.isEmpty()) {
                    continue;
                }
                try {
                    JSONObject obj = new JSONObject(json);
                    Map<String, String> map = new LinkedHashMap<>();
                    Iterator<String> keys = obj.keys();
                    while (keys.hasNext()) {
                        String key = keys.next();
                        Object value = obj.opt(key);
                        if (value instanceof String) {
                            map.put(key, (String) value);
                        }
                    }
                    String displayName = map.get(LANGUAGE_NAME_KEY);
                    if (displayName == null || displayName.trim().isEmpty()) {
                        // Any stray *.json asset (a dependency file, a test fixture, an older build
                        // leftover) must not turn into a language-picker row. Previously its name
                        // fell back to zh's "简体中文", producing several identical entries.
                        if (errors != null) {
                            errors.add(name + ": missing or empty " + LANGUAGE_NAME_KEY + "; hidden from language picker");
                        }
                    }
                    catalogs.put(code, map);
                } catch (JSONException | RuntimeException e) {
                    if (errors != null) {
                        errors.add(name + ": " + describe(e));
                    }
                }
            }
        }
        return new LocaleCatalog(catalogs);
    }

    private static String describe(Throwable t) {
        String message = t.getMessage();
        return message == null || message.isEmpty()
                ? t.getClass().getSimpleName()
                : t.getClass().getSimpleName() + ": " + message;
    }

    public boolean hasLanguage(String code) {
        return code != null && catalogs.containsKey(code);
    }

    public int size() {
        return catalogs.size();
    }

    /**
     * Selectable languages discovered from asset file names; "zh" first, the rest by display name.
     * Dictionaries without an explicit {@code _language_name} and duplicate display names are
     * hidden from the picker so one language can never appear several times.
     */
    public List<String> languages() {
        List<String> candidates = new ArrayList<>(catalogs.keySet());
        Collections.sort(candidates, new Comparator<String>() {
            @Override
            public int compare(String a, String b) {
                if (FALLBACK_LANGUAGE.equals(a) && !FALLBACK_LANGUAGE.equals(b)) {
                    return -1;
                }
                if (FALLBACK_LANGUAGE.equals(b) && !FALLBACK_LANGUAGE.equals(a)) {
                    return 1;
                }
                int byName = languageName(a).compareToIgnoreCase(languageName(b));
                return byName != 0 ? byName : a.compareTo(b);
            }
        });
        List<String> codes = new ArrayList<>();
        Map<String, Boolean> seenNames = new LinkedHashMap<>();
        for (String code : candidates) {
            String name = raw(code, LANGUAGE_NAME_KEY);
            if (name == null) {
                continue;
            }
            String normalized = name.trim().toLowerCase(Locale.ROOT);
            if (normalized.isEmpty() || seenNames.containsKey(normalized)) {
                continue;
            }
            seenNames.put(normalized, Boolean.TRUE);
            codes.add(code);
        }
        return codes;
    }

    public String languageName(String code) {
        String name = raw(code, LANGUAGE_NAME_KEY);
        if (name != null) {
            return name;
        }
        // Never borrow zh's display name for an unknown/unnamed dictionary: that made stray JSON
        // files look like several "简体中文" rows in the language picker.
        return code == null ? "" : code;
    }

    /** Stored preference -> system language -> zh -> first available -> "zh". */
    public String resolveLanguage(String saved, String systemLanguage) {
        if (hasLanguage(saved)) {
            return saved;
        }
        if (hasLanguage(systemLanguage)) {
            return systemLanguage;
        }
        if (hasLanguage(FALLBACK_LANGUAGE)) {
            return FALLBACK_LANGUAGE;
        }
        if (!catalogs.isEmpty()) {
            return catalogs.keySet().iterator().next();
        }
        return FALLBACK_LANGUAGE;
    }

    private String raw(String lang, String key) {
        if (lang == null || key == null) {
            return null;
        }
        Map<String, String> map = catalogs.get(lang);
        if (map == null) {
            return null;
        }
        String value = map.get(key);
        return value == null || value.isEmpty() ? null : value;
    }

    /** current -> zh -> key. Never returns null. */
    public String translate(String language, String key) {
        if (key == null) {
            return "";
        }
        String value = raw(language, key);
        if (value == null) {
            value = raw(FALLBACK_LANGUAGE, key);
        }
        return value != null ? value : key;
    }

    /**
     * Translate and replace named placeholders. Arguments are alternating name/value pairs:
     * {@code format("en", "android.main.sent_to", "name", "MY-PC")}.
     */
    public String format(String language, String key, String... nameValuePairs) {
        String text = translate(language, key);
        if (nameValuePairs == null) {
            return text;
        }
        for (int i = 0; i + 1 < nameValuePairs.length; i += 2) {
            String name = nameValuePairs[i];
            if (name == null) {
                continue;
            }
            String value = nameValuePairs[i + 1] == null ? "" : nameValuePairs[i + 1];
            text = text.replace("{" + name + "}", value);
        }
        return text;
    }
}
