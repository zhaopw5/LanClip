package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * ClipboardReader reads android.content.ClipDescription extras and Intent extras and passes the
 * raw value to SensitiveContent.isFlagSet. Those decisions are pure and covered here; the Android
 * Bundle/ClipData wiring itself is only compile-checked (no device available).
 */
public class SensitiveContentTest {

    @Test
    public void usesAndroidSensitiveExtraKey() {
        // ClipDescription.EXTRA_IS_SENSITIVE (API 33+) has this stable string value; using the
        // literal keeps minSdk 26 free of a NewApi reference.
        assertEquals("android.content.extra.IS_SENSITIVE", SensitiveContent.EXTRA_IS_SENSITIVE);
    }

    @Test
    public void onlyExplicitTruthyValuesAreTreatedAsSensitive() {
        // Truthy values that password managers / Android may put in the extras bundle.
        assertTrue(SensitiveContent.isFlagSet(Boolean.TRUE));
        assertTrue(SensitiveContent.isFlagSet("true"));
        assertTrue(SensitiveContent.isFlagSet("TRUE"));
        assertTrue(SensitiveContent.isFlagSet(" 1 "));
        assertTrue(SensitiveContent.isFlagSet(Integer.valueOf(1)));

        // Everything else must NOT block a normal clipboard send.
        assertFalse(SensitiveContent.isFlagSet(null));
        assertFalse(SensitiveContent.isFlagSet(Boolean.FALSE));
        assertFalse(SensitiveContent.isFlagSet("false"));
        assertFalse(SensitiveContent.isFlagSet("0"));
        assertFalse(SensitiveContent.isFlagSet(""));
        assertFalse(SensitiveContent.isFlagSet(Integer.valueOf(0)));
        assertFalse(SensitiveContent.isFlagSet(new Object()));
    }
}
