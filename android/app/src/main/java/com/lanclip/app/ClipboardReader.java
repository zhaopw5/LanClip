package com.lanclip.app;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Parcelable;
import android.os.PersistableBundle;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;

/**
 * Extracts a sendable payload from the phone clipboard or a share intent.
 *
 * <p>Android 10+ only lets the foreground app read the clipboard, so this is only invoked from a
 * foreground button or from the share sheet - never from a background listener. Handles plain
 * text, content URIs, and the Intent form that Android 13+ may place on the clipboard.</p>
 */
public final class ClipboardReader {

    public enum Kind {
        EMPTY,
        UNSUPPORTED,
        NO_ACCESS,
        /** The clipboard / share content carries android.content.extra.IS_SENSITIVE. Never send it. */
        SENSITIVE,
        TEXT,
        IMAGE
    }

    public static final class Payload {
        public final Kind kind;
        public final String text;
        public final Uri imageUri;

        private Payload(Kind kind, String text, Uri imageUri) {
            this.kind = kind;
            this.text = text;
            this.imageUri = imageUri;
        }
    }

    public static final int MAX_TEXT_CHARS = 100000;

    private static final int MAX_TEXT_URI_BYTES = 8 * 1024 * 1024;

    private ClipboardReader() {
    }

    private static Payload empty() {
        return new Payload(Kind.EMPTY, null, null);
    }

    private static Payload unsupported() {
        return new Payload(Kind.UNSUPPORTED, null, null);
    }

    private static Payload text(String text) {
        return new Payload(Kind.TEXT, text, null);
    }

    private static Payload image(Uri uri) {
        return new Payload(Kind.IMAGE, null, uri);
    }

    private static Payload sensitive() {
        return new Payload(Kind.SENSITIVE, null, null);
    }

    /**
     * Read the current primary clip. Call on the main thread while the app is in the foreground;
     * it reports NO_ACCESS when the system refuses clipboard access.
     */
    public static Payload readPrimaryClip(Context context) {
        ClipboardManager manager = (ClipboardManager) context.getSystemService(Context.CLIPBOARD_SERVICE);
        if (manager == null) {
            return empty();
        }
        try {
            if (!manager.hasPrimaryClip()) {
                return empty();
            }
            ClipData clip = manager.getPrimaryClip();
            if (clip == null || clip.getItemCount() == 0) {
                return empty();
            }
            return fromClipData(context, clip);
        } catch (SecurityException e) {
            LogStore.appWarn("clipboard access denied: " + LogStore.describe(e));
            return new Payload(Kind.NO_ACCESS, null, null);
        } catch (RuntimeException e) {
            LogStore.appWarn("clipboard read failed: " + LogStore.describe(e));
            return new Payload(Kind.NO_ACCESS, null, null);
        }
    }

    /**
     * Inspect all items of a ClipData. When the clip advertises an image MIME type, image URIs /
     * image Intents win over any descriptive text item (clipboard managers often attach a label);
     * otherwise text wins, then URI, then Intent.
     */
    public static Payload fromClipData(Context context, ClipData clip) {
        if (clip == null || clip.getItemCount() == 0) {
            return empty();
        }
        // Check the sensitive flag before inspecting or extracting any item (text, URI or
        // Intent). This covers clipboard text, image URIs and Intent-form clipboard entries.
        if (isSensitiveClip(clip)) {
            return sensitive();
        }
        if (clipMentionsImage(clip)) {
            boolean sawSomething = false;
            String firstText = null;
            for (int i = 0; i < clip.getItemCount(); i++) {
                ClipData.Item item = clip.getItemAt(i);
                if (item == null) {
                    continue;
                }
                Uri uri = item.getUri();
                if (uri != null) {
                    Payload p = inspectUri(context, uri);
                    if (p != null && p.kind == Kind.IMAGE) {
                        return p;
                    }
                    if (p == null) {
                        sawSomething = true;
                    }
                }
                Intent intent = item.getIntent();
                if (intent != null) {
                    Payload p = fromIntent(context, intent);
                    if (p != null && p.kind == Kind.IMAGE) {
                        return p;
                    }
                    if (p == null) {
                        sawSomething = true;
                    }
                }
                CharSequence text = item.getText();
                if (text != null && text.length() > 0 && firstText == null) {
                    firstText = text.toString();
                }
            }
            if (firstText != null) {
                return text(firstText);
            }
            return sawSomething ? unsupported() : empty();
        }
        boolean sawSomething = false;
        for (int i = 0; i < clip.getItemCount(); i++) {
            ClipData.Item item = clip.getItemAt(i);
            if (item == null) {
                continue;
            }
            CharSequence text = item.getText();
            if (text != null && text.length() > 0) {
                return text(text.toString());
            }
            Uri uri = item.getUri();
            if (uri != null) {
                Payload p = inspectUri(context, uri);
                if (p != null) {
                    return p;
                }
                sawSomething = true;
            }
            Intent intent = item.getIntent();
            if (intent != null) {
                Payload p = fromIntent(context, intent);
                if (p != null) {
                    return p;
                }
                sawSomething = true;
            }
        }
        return sawSomething ? unsupported() : empty();
    }

    private static boolean clipMentionsImage(ClipData clip) {
        ClipDescription description = clip.getDescription();
        if (description == null) {
            return false;
        }
        for (int i = 0; i < description.getMimeTypeCount(); i++) {
            String mime = description.getMimeType(i);
            if (mime != null && mime.startsWith("image/")) {
                return true;
            }
        }
        return false;
    }

    /**
     * True when the ClipData itself is flagged sensitive, or any item Intent / nested ClipData
     * carries the flag. Only metadata is inspected; no text or URI content is read here.
     */
    private static boolean isSensitiveClip(ClipData clip) {
        if (clip == null) {
            return false;
        }
        if (isSensitiveDescription(clip.getDescription())) {
            return true;
        }
        for (int i = 0; i < clip.getItemCount(); i++) {
            ClipData.Item item = clip.getItemAt(i);
            if (item != null && isSensitiveIntent(item.getIntent(), 0)) {
                return true;
            }
        }
        return false;
    }

    private static boolean isSensitiveDescription(ClipDescription description) {
        if (description == null) {
            return false;
        }
        try {
            // ClipDescription.getExtras() returns a PersistableBundle (Intent extras are a Bundle).
            PersistableBundle extras = description.getExtras();
            if (extras == null) {
                return false;
            }
            return SensitiveContent.isFlagSet(extras.get(SensitiveContent.EXTRA_IS_SENSITIVE));
        } catch (RuntimeException e) {
            return false;
        }
    }

    /**
     * Checks Intent extras ("android.content.extra.IS_SENSITIVE") and the Intent's own ClipData
     * (description extras / nested Intent items). Depth is bounded to avoid pathological cycles.
     */
    private static boolean isSensitiveIntent(Intent intent, int depth) {
        if (intent == null || depth > 3) {
            return false;
        }
        try {
            Bundle extras = intent.getExtras();
            if (extras != null
                    && SensitiveContent.isFlagSet(extras.get(SensitiveContent.EXTRA_IS_SENSITIVE))) {
                return true;
            }
        } catch (RuntimeException ignored) {
            // A malformed Intent extras bundle must not break normal reading.
        }
        try {
            ClipData clipData = intent.getClipData();
            if (clipData != null) {
                if (isSensitiveDescription(clipData.getDescription())) {
                    return true;
                }
                for (int i = 0; i < clipData.getItemCount(); i++) {
                    ClipData.Item item = clipData.getItemAt(i);
                    if (item == null) {
                        continue;
                    }
                    Intent nested = item.getIntent();
                    if (nested != null && nested != intent && isSensitiveIntent(nested, depth + 1)) {
                        return true;
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // fall through: treat as not flagged
        }
        return false;
    }

    /** Extract text or an image URI from an ACTION_SEND intent. */
    public static Payload fromShareIntent(Context context, Intent intent) {
        if (intent == null || !Intent.ACTION_SEND.equals(intent.getAction())) {
            return unsupported();
        }
        try {
            // Sharing has no system-wide flag, but if the sender set EXTRA_IS_SENSITIVE (on the
            // Intent or its ClipData) we honour it and refuse to read/send the content.
            if (isSensitiveIntent(intent, 0)) {
                return sensitive();
            }
            Payload p = fromIntent(context, intent);
            return p != null ? p : empty();
        } catch (SecurityException e) {
            LogStore.appWarn("share content access denied: " + LogStore.describe(e));
            return new Payload(Kind.NO_ACCESS, null, null);
        }
    }

    private static Payload fromIntent(Context context, Intent intent) {
        if (intent == null) {
            return null;
        }
        if (isSensitiveIntent(intent, 0)) {
            return sensitive();
        }
        String type = intent.getType() == null ? "" : intent.getType();
        Uri stream = streamExtra(intent);
        CharSequence text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT);
        ClipData clipData = intent.getClipData();

        if (type.startsWith("image/")) {
            if (stream != null) {
                return image(stream);
            }
            Uri clipUri = firstUri(clipData);
            if (clipUri != null) {
                return image(clipUri);
            }
            Uri data = intent.getData();
            if (data != null) {
                return image(data);
            }
            if (text != null && text.length() > 0) {
                return text(text.toString());
            }
            return null;
        }

        if (text != null && text.length() > 0) {
            return text(text.toString());
        }
        if (stream != null) {
            Payload p = inspectUri(context, stream);
            if (p != null) {
                return p;
            }
        }
        Uri data = intent.getData();
        if (data != null) {
            Payload p = inspectUri(context, data);
            if (p != null) {
                return p;
            }
        }
        if (clipData != null) {
            for (int i = 0; i < clipData.getItemCount(); i++) {
                ClipData.Item item = clipData.getItemAt(i);
                if (item == null) {
                    continue;
                }
                CharSequence t = item.getText();
                if (t != null && t.length() > 0) {
                    return text(t.toString());
                }
                Uri u = item.getUri();
                if (u != null) {
                    Payload p = inspectUri(context, u);
                    if (p != null) {
                        return p;
                    }
                }
                Intent nested = item.getIntent();
                if (nested != null && nested != intent) {
                    Payload p = fromIntent(context, nested);
                    if (p != null) {
                        return p;
                    }
                }
            }
        }
        if (type.startsWith("text/")) {
            CharSequence html = intent.getCharSequenceExtra(Intent.EXTRA_HTML_TEXT);
            if (html != null && html.length() > 0) {
                return text(html.toString());
            }
        }
        return null;
    }

    /** Resolve a content URI to text or image; returns null for unsupported content. */
    private static Payload inspectUri(Context context, Uri uri) {
        if (uri == null) {
            return null;
        }
        ContentResolver resolver = context.getContentResolver();
        String type;
        try {
            type = resolver.getType(uri);
        } catch (SecurityException e) {
            throw e;
        } catch (RuntimeException e) {
            type = null;
        }
        if (type != null) {
            if (type.startsWith("text/")) {
                String body = readTextUri(resolver, uri);
                return body != null && !body.isEmpty() ? text(body) : null;
            }
            if (type.startsWith("image/")) {
                return image(uri);
            }
            boolean generic = type.startsWith("application/octet-stream")
                    || type.startsWith("application/*")
                    || "*/*".equals(type)
                    || type.startsWith("binary/");
            if (!generic) {
                return null;
            }
        }
        // Unknown/generic MIME: sniff the magic bytes so clipboard-manager URIs still work.
        if (looksLikeImage(resolver, uri)) {
            return image(uri);
        }
        return null;
    }

    private static boolean looksLikeImage(ContentResolver resolver, Uri uri) {
        try (InputStream in = resolver.openInputStream(uri)) {
            if (in == null) {
                return false;
            }
            byte[] header = new byte[8];
            int total = 0;
            int read;
            while (total < header.length && (read = in.read(header, total, header.length - total)) != -1) {
                total += read;
            }
            return ImageMath.mimeOf(Arrays.copyOf(header, total)) != null;
        } catch (SecurityException e) {
            throw e;
        } catch (IOException | RuntimeException e) {
            return false;
        }
    }

    private static String readTextUri(ContentResolver resolver, Uri uri) {
        try (InputStream in = resolver.openInputStream(uri)) {
            if (in == null) {
                return null;
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            long total = 0;
            int read;
            while ((read = in.read(buffer)) != -1) {
                total += read;
                if (total > MAX_TEXT_URI_BYTES) {
                    // Return an over-long string; the caller maps >100000 chars to "too large".
                    break;
                }
                out.write(buffer, 0, read);
            }
            return out.toString(StandardCharsets.UTF_8.name());
        } catch (SecurityException e) {
            throw e;
        } catch (IOException | RuntimeException e) {
            return null;
        }
    }

    @SuppressWarnings("deprecation")
    private static Uri streamExtra(Intent intent) {
        try {
            Parcelable extra = intent.getParcelableExtra(Intent.EXTRA_STREAM);
            if (extra instanceof Uri) {
                return (Uri) extra;
            }
            if (extra instanceof ArrayList) {
                for (Object value : (ArrayList<?>) extra) {
                    if (value instanceof Uri) {
                        return (Uri) value;
                    }
                }
            }
        } catch (RuntimeException ignored) {
            // fall through to ClipData
        }
        return null;
    }

    private static Uri firstUri(ClipData clipData) {
        if (clipData == null) {
            return null;
        }
        for (int i = 0; i < clipData.getItemCount(); i++) {
            ClipData.Item item = clipData.getItemAt(i);
            if (item != null && item.getUri() != null) {
                return item.getUri();
            }
        }
        return null;
    }
}
