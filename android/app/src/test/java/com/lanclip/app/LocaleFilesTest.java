package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Guards the shared dictionaries in the repository root (the Android app packages them as
 * assets without copying). This test only reads them.
 */
public class LocaleFilesTest {

    private static final Pattern PLACEHOLDER = Pattern.compile("\\{([a-z_]+)\\}");

    private static File localeDir() {
        File[] candidates = {
                new File("../../locale"),
                new File("../locale"),
                new File("locale"),
                new File("C:/Users/zpw/Desktop/myApps/lanclip/locale")
        };
        for (File candidate : candidates) {
            if (new File(candidate, "zh.json").isFile() && new File(candidate, "en.json").isFile()) {
                return candidate;
            }
        }
        throw new AssertionError("shared locale directory not found; looked from " + new File(".").getAbsolutePath());
    }

    private static Map<String, String> readFlat(File file) throws Exception {
        String json = new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
        JSONObject object = new JSONObject(json);
        Map<String, String> map = new LinkedHashMap<>();
        Iterator<String> keys = object.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            Object value = object.opt(key);
            if (value instanceof String) {
                map.put(key, (String) value);
            }
        }
        return map;
    }

    private static Set<String> placeholders(String value) {
        Set<String> result = new TreeSet<>();
        Matcher matcher = PLACEHOLDER.matcher(value == null ? "" : value);
        while (matcher.find()) {
            result.add(matcher.group(1));
        }
        return result;
    }

    @Test
    public void sharedDictionariesExistAndParse() throws Exception {
        File dir = localeDir();
        Map<String, String> zh = readFlat(new File(dir, "zh.json"));
        Map<String, String> en = readFlat(new File(dir, "en.json"));
        assertTrue("zh.json should have plenty of keys", zh.size() > 100);
        assertEquals(zh.size(), en.size());
        assertNotNull(zh.get("_language_name"));
        assertNotNull(en.get("_language_name"));
        assertFalse(zh.get("_language_name").isEmpty());
        assertFalse(en.get("_language_name").isEmpty());

        LocaleCatalog catalog = LocaleCatalog.fromJson(
                java.util.Collections.singletonMap("zh.json", new String(
                        Files.readAllBytes(new File(dir, "zh.json").toPath()), StandardCharsets.UTF_8)),
                new ArrayList<>());
        // Even if en.json were missing, zh keys must resolve.
        assertEquals(zh.get("android.pair.title"), catalog.translate("zh", "android.pair.title"));
        assertEquals(zh.get("android.pair.title"), catalog.translate("xx", "android.pair.title"));
    }

    @Test
    public void zhAndEnHaveTheSameKeysAndPlaceholders() throws Exception {
        File dir = localeDir();
        Map<String, String> zh = readFlat(new File(dir, "zh.json"));
        Map<String, String> en = readFlat(new File(dir, "en.json"));
        List<String> missingInEn = new ArrayList<>();
        List<String> missingInZh = new ArrayList<>();
        for (String key : zh.keySet()) {
            if (!en.containsKey(key)) {
                missingInEn.add(key);
            }
        }
        for (String key : en.keySet()) {
            if (!zh.containsKey(key)) {
                missingInZh.add(key);
            }
        }
        assertTrue("keys missing in en.json: " + missingInEn, missingInEn.isEmpty());
        assertTrue("keys missing in zh.json: " + missingInZh, missingInZh.isEmpty());

        List<String> mismatchedPlaceholders = new ArrayList<>();
        for (Map.Entry<String, String> entry : zh.entrySet()) {
            String key = entry.getKey();
            Set<String> a = placeholders(entry.getValue());
            Set<String> b = placeholders(en.get(key));
            if (!a.equals(b)) {
                mismatchedPlaceholders.add(key + " zh=" + a + " en=" + b);
            }
        }
        assertTrue("placeholder mismatch between zh/en: " + mismatchedPlaceholders,
                mismatchedPlaceholders.isEmpty());
    }

    @Test
    public void androidKeysHaveNonBlankValues() throws Exception {
        File dir = localeDir();
        Map<String, String> zh = readFlat(new File(dir, "zh.json"));
        Map<String, String> en = readFlat(new File(dir, "en.json"));
        List<String> blank = new ArrayList<>();
        for (String key : zh.keySet()) {
            if (!key.startsWith("android.")) {
                continue;
            }
            String a = zh.get(key);
            String b = en.get(key);
            if (a == null || a.trim().isEmpty() || b == null || b.trim().isEmpty()) {
                blank.add(key);
            }
        }
        assertTrue("blank android.* strings: " + blank, blank.isEmpty());
    }
}
