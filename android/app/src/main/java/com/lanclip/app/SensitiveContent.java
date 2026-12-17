package com.lanclip.app;

/**
 * Helpers for Android's sensitive-content flag.
 *
 * <p>Password managers and other apps mark a clipboard clip as sensitive by putting
 * {@code android.content.extra.IS_SENSITIVE=true} into the {@link android.content.ClipDescription}
 * extras (the public {@code ClipDescription.EXTRA_IS_SENSITIVE} constant only exists from API 33,
 * so the stable raw key is used here to keep minSdk 26 source-compatible). Some apps also put the
 * same extra on an Intent. LanClip must never upload content carrying this flag.</p>
 */
public final class SensitiveContent {

    public static final String EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE";

    private SensitiveContent() {
    }

    /**
     * Pure decision function for a raw extras value: only an explicit truthy value suppresses
     * sending. Absent / null / false / unknown values are treated as not sensitive.
     */
    public static boolean isFlagSet(Object value) {
        if (value instanceof Boolean) {
            return (Boolean) value;
        }
        if (value instanceof Number) {
            return ((Number) value).intValue() != 0;
        }
        if (value instanceof CharSequence) {
            String text = value.toString().trim();
            return "true".equalsIgnoreCase(text) || "1".equals(text);
        }
        return false;
    }
}
