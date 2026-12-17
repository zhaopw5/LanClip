package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;

public class ClipTest {

    @Test
    public void parsesTextClip() throws Exception {
        JSONObject o = new JSONObject("{\"id\":\"c_3f9a1b2c4d5e6f70\",\"seq\":12,\"kind\":\"text\","
                + "\"text\":\"你好\\nLanClip\",\"size\":17,\"chars\":11,\"createdAt\":1765860000123,"
                + "\"source\":\"pc\",\"sourceName\":\"MY-PC\",\"sha256\":\"abc\"}");
        Clip clip = Clip.fromJson(o);
        assertTrue(clip.isText());
        assertFalse(clip.isImage());
        assertTrue(clip.isFromPc());
        assertEquals("c_3f9a1b2c4d5e6f70", clip.id);
        assertEquals(12L, clip.seq);
        assertEquals("你好\nLanClip", clip.text);
        assertEquals(11, clip.chars);
        assertEquals(1765860000123L, clip.createdAt);
        assertEquals("MY-PC", clip.sourceName);
    }

    @Test
    public void parsesImageClip() throws Exception {
        JSONObject o = new JSONObject("{\"id\":\"c_0123456789abcdef\",\"seq\":13,\"kind\":\"image\","
                + "\"mime\":\"image/png\",\"size\":48213,\"width\":1280,\"height\":720,"
                + "\"createdAt\":1765860001234,\"source\":\"phone\",\"sourceName\":\"Pixel 8\"}");
        Clip clip = Clip.fromJson(o);
        assertFalse(clip.isText());
        assertTrue(clip.isImage());
        assertTrue(clip.isFromPhone());
        assertEquals("image/png", clip.mime);
        assertEquals(1280, clip.width);
        assertEquals(720, clip.height);
        assertEquals(48213L, clip.size);
        assertEquals("Pixel 8", clip.sourceName);
    }

    @Test
    public void optionalFieldsHaveDefaults() throws Exception {
        Clip clip = Clip.fromJson(new JSONObject("{\"id\":\"c_1\",\"seq\":1,\"kind\":\"text\",\"text\":\"hi\"}"));
        assertEquals("", clip.source);
        assertEquals("", clip.sourceName);
        assertEquals(0L, clip.createdAt);
        assertEquals(2, clip.chars);
        Clip image = Clip.fromJson(new JSONObject("{\"id\":\"c_2\",\"seq\":2,\"kind\":\"image\"}"));
        assertEquals("image/jpeg", image.mime);
        assertEquals(0, image.width);
    }

    @Test
    public void rejectsUnknownKindAndMissingRequiredFields() {
        try {
            Clip.fromJson(new JSONObject("{\"id\":\"c_1\",\"seq\":1,\"kind\":\"video\"}"));
            fail("unknown kind must be rejected");
        } catch (JSONException expected) {
            // expected
        }
        try {
            Clip.fromJson(new JSONObject("{\"seq\":1,\"kind\":\"text\",\"text\":\"x\"}"));
            fail("missing id must be rejected");
        } catch (JSONException expected) {
            // expected
        }
        try {
            Clip.fromJson(new JSONObject("{\"id\":\"c_1\",\"kind\":\"text\",\"text\":\"x\"}"));
            fail("missing seq must be rejected");
        } catch (JSONException expected) {
            // expected
        }
        try {
            Clip.fromJson(null);
            fail("null must be rejected");
        } catch (JSONException expected) {
            // expected
        }
    }
}
