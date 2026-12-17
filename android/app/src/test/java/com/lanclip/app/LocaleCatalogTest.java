package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public class LocaleCatalogTest {

    private static Map<String, String> files() {
        Map<String, String> files = new LinkedHashMap<>();
        files.put("zh.json", "{"
                + "\"_language_name\":\"简体中文\","
                + "\"only_zh\":\"只有中文\","
                + "\"same\":\"中文同文\","
                + "\"greet\":\"你好 {name}，共 {count} 条\","
                + "\"empty\":\"\""
                + "}");
        files.put("en.json", "{"
                + "\"_language_name\":\"English\","
                + "\"same\":\"English text\","
                + "\"greet\":\"Hi {name}, {count} items\""
                + "}");
        files.put("ja.json", "{"
                + "\"_language_name\":\"日本語\","
                + "\"same\":\"日本語のテキスト\""
                + "}");
        return files;
    }

    @Test
    public void discoversLanguagesFromFileNames() {
        LocaleCatalog catalog = LocaleCatalog.fromJson(files(), new ArrayList<>());
        // zh is pinned first; the rest are ordered by their _language_name.
        assertEquals(Arrays.asList("zh", "en", "ja"), catalog.languages());
        assertEquals("简体中文", catalog.languageName("zh"));
        assertEquals("English", catalog.languageName("en"));
        assertEquals("日本語", catalog.languageName("ja"));
        assertTrue(catalog.hasLanguage("ja"));
        assertFalse(catalog.hasLanguage("fr"));
    }

    @Test
    public void unnamedDictionariesAreHiddenAndNeverBorrowZhName() {
        Map<String, String> files = new LinkedHashMap<>();
        files.put("zh.json", "{\"_language_name\":\"简体中文\",\"a\":\"甲\"}");
        files.put("xx.json", "{\"a\":\"xx-a\"}");
        List<String> errors = new ArrayList<>();
        LocaleCatalog catalog = LocaleCatalog.fromJson(files, errors);
        // A stray JSON asset without _language_name must not become a second "简体中文" row.
        assertEquals(Arrays.asList("zh"), catalog.languages());
        assertTrue(catalog.hasLanguage("xx"));
        assertEquals("xx", catalog.languageName("xx"));
        assertEquals("zz", catalog.languageName("zz"));
        assertEquals("xx-a", catalog.translate("xx", "a"));
        assertEquals(1, errors.size());
        assertTrue(errors.get(0).startsWith("xx.json"));
    }

    @Test
    public void duplicateDisplayNamesAppearOnlyOnce() {
        Map<String, String> files = new LinkedHashMap<>();
        files.put("zh.json", "{\"_language_name\":\"简体中文\",\"a\":\"甲\"}");
        files.put("zh-cn.json", "{\"_language_name\":\"简体中文\",\"a\":\"甲（大陆）\"}");
        files.put("en.json", "{\"_language_name\":\"English\",\"a\":\"A\"}");
        files.put("zh-tw.json", "{\"_language_name\":\"繁體中文\",\"a\":\"甲\"}");
        LocaleCatalog catalog = LocaleCatalog.fromJson(files, new ArrayList<>());
        // zh is pinned first; the second dictionary claiming the same display name is hidden.
        assertEquals(Arrays.asList("zh", "en", "zh-tw"), catalog.languages());
    }

    @Test
    public void fallbackChainIsCurrentThenZhThenKey() {
        LocaleCatalog catalog = LocaleCatalog.fromJson(files(), new ArrayList<>());
        assertEquals("English text", catalog.translate("en", "same"));
        // missing in en -> zh
        assertEquals("只有中文", catalog.translate("en", "only_zh"));
        // missing everywhere -> key itself, never blank
        assertEquals("does.not.exist", catalog.translate("en", "does.not.exist"));
        // unknown language -> zh -> key
        assertEquals("只有中文", catalog.translate("fr", "only_zh"));
        assertEquals("does.not.exist", catalog.translate("fr", "does.not.exist"));
        // present in a third language is used when that language is selected
        assertEquals("日本語のテキスト", catalog.translate("ja", "same"));
        // empty value is treated as missing: fall through to zh (same value) and finally the key,
        // so a label is never rendered blank
        assertEquals("empty", catalog.translate("zh", "empty"));
        assertEquals("empty", catalog.translate("en", "empty"));
    }

    @Test
    public void formatsNamedPlaceholders() {
        LocaleCatalog catalog = LocaleCatalog.fromJson(files(), new ArrayList<>());
        assertEquals("Hi MY-PC, 3 items", catalog.format("en", "greet", "name", "MY-PC", "count", "3"));
        assertEquals("你好 手机，共 12 条", catalog.format("zh", "greet", "name", "手机", "count", "12"));
        // missing arguments leave the placeholder untouched rather than crashing
        assertEquals("Hi MY-PC, {count} items", catalog.format("en", "greet", "name", "MY-PC"));
        // odd argument lists are ignored safely
        assertEquals("Hi {name}, {count} items", catalog.format("en", "greet", "name"));
    }

    @Test
    public void resolveLanguagePrefersSavedThenSystemThenZh() {
        LocaleCatalog catalog = LocaleCatalog.fromJson(files(), new ArrayList<>());
        assertEquals("en", catalog.resolveLanguage("en", "zh"));
        assertEquals("zh", catalog.resolveLanguage("fr", "zh"));
        assertEquals("en", catalog.resolveLanguage("", "en"));
        assertEquals("zh", catalog.resolveLanguage(null, "fr"));
        assertEquals("zh", catalog.resolveLanguage("de", "de"));
    }

    @Test
    public void invalidJsonIsReportedAndSkipped() {
        Map<String, String> files = new LinkedHashMap<>();
        files.put("zh.json", "{\"_language_name\":\"简体中文\",\"a\":\"甲\"}");
        files.put("bad.json", "{not json");
        List<String> errors = new ArrayList<>();
        LocaleCatalog catalog = LocaleCatalog.fromJson(files, errors);
        assertEquals(1, errors.size());
        assertTrue(errors.get(0).startsWith("bad.json"));
        assertEquals(Arrays.asList("zh"), catalog.languages());
        assertEquals("甲", catalog.translate("zh", "a"));
    }

    @Test
    public void emptyCatalogNeverBreaksTranslation() {
        LocaleCatalog catalog = LocaleCatalog.fromJson(new LinkedHashMap<>(), null);
        assertEquals(Arrays.asList(), catalog.languages());
        assertEquals("some.key", catalog.translate("en", "some.key"));
        assertEquals("zh", catalog.resolveLanguage("en", "en"));
    }
}
