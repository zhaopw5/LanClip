package com.lanclip.app;

import org.json.JSONException;
import org.json.JSONObject;

/** Immutable clip model. Pure Java so the wire parsing can be unit tested. */
public final class Clip {

    public static final String KIND_TEXT = "text";
    public static final String KIND_IMAGE = "image";

    public final String id;
    public final String kind;
    public final long seq;
    public final String text;
    public final String mime;
    public final long size;
    public final int chars;
    public final long createdAt;
    public final String source;
    public final String sourceName;
    public final int width;
    public final int height;
    public final String sha256;

    private Clip(String id, String kind, long seq, String text, String mime, long size, int chars,
                 long createdAt, String source, String sourceName, int width, int height, String sha256) {
        this.id = id;
        this.kind = kind;
        this.seq = seq;
        this.text = text;
        this.mime = mime;
        this.size = size;
        this.chars = chars;
        this.createdAt = createdAt;
        this.source = source;
        this.sourceName = sourceName;
        this.width = width;
        this.height = height;
        this.sha256 = sha256;
    }

    public boolean isText() {
        return KIND_TEXT.equals(kind);
    }

    public boolean isImage() {
        return KIND_IMAGE.equals(kind);
    }

    public boolean isFromPc() {
        return "pc".equals(source);
    }

    public boolean isFromPhone() {
        return "phone".equals(source);
    }

    public static Clip fromJson(JSONObject o) throws JSONException {
        if (o == null) {
            throw new JSONException("clip is null");
        }
        String id = o.getString("id");
        if (id.isEmpty() || id.length() > 80) {
            throw new JSONException("bad clip id");
        }
        String kind = o.getString("kind");
        long seq = o.getLong("seq");
        long createdAt = o.optLong("createdAt", 0L);
        String source = o.optString("source", "");
        String sourceName = o.optString("sourceName", "");
        String sha256 = o.optString("sha256", "");
        if (KIND_TEXT.equals(kind)) {
            String text = o.getString("text");
            int chars = o.has("chars") ? o.optInt("chars", text.length()) : text.length();
            long size = o.optLong("size", 0L);
            return new Clip(id, kind, seq, text, "", size, chars, createdAt, source, sourceName, 0, 0, sha256);
        }
        if (KIND_IMAGE.equals(kind)) {
            String mime = o.optString("mime", "image/jpeg");
            int width = o.optInt("width", 0);
            int height = o.optInt("height", 0);
            long size = o.optLong("size", 0L);
            return new Clip(id, kind, seq, "", mime, size, 0, createdAt, source, sourceName, width, height, sha256);
        }
        throw new JSONException("unknown clip kind: " + kind);
    }
}
