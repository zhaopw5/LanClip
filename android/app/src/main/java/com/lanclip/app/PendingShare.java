package com.lanclip.app;

import java.util.Objects;

/**
 * Immutable pending-share record (Phase 07-R1).
 *
 * <p>Three origins are distinguished explicitly:</p>
 * <ul>
 *   <li>{@link Origin#FIRST_SHARE}: arrived while unpaired, before any receiver was chosen.
 *       It may be bound to the first completed pairing (and only that pairing).</li>
 *   <li>{@link Origin#BOUND}: already bound to a receiver + pairing session. It may only be
 *       auto-sent while that exact binding is still current.</li>
 *   <li>{@link Origin#LEGACY_UNKNOWN}: written by an older app version without any binding
 *       record. Origin is unknown, so it must never be auto-delivered.</li>
 * </ul>
 *
 * <p>{@code IN_FLIGHT} means a claim (with its deterministic clientId) was persisted before the
 * network attempt. A later page/process must not auto-send an IN_FLIGHT record: it asks the user
 * to retry explicitly (same clientId → server-side idempotency) or to share again.</p>
 */
public final class PendingShare {

    public enum Kind {
        TEXT,
        IMAGE
    }

    public enum Origin {
        FIRST_SHARE,
        BOUND,
        LEGACY_UNKNOWN
    }

    public enum Attempt {
        IDLE,
        IN_FLIGHT
    }

    public final Kind kind;
    public final String text;
    public final String imagePath;
    public final Origin origin;
    /** Non-null for BOUND records; null for FIRST_SHARE / LEGACY_UNKNOWN. */
    public final PairingBinding binding;
    public final Attempt attempt;
    /** Idempotency key persisted with the claim; reused for retries of the same target. */
    public final String clientId;

    PendingShare(Kind kind, String text, String imagePath, Origin origin,
                 PairingBinding binding, Attempt attempt, String clientId) {
        this.kind = kind == null ? Kind.TEXT : kind;
        this.text = text == null ? "" : text;
        this.imagePath = imagePath == null ? "" : imagePath;
        this.origin = origin == null ? Origin.LEGACY_UNKNOWN : origin;
        this.binding = binding;
        this.attempt = attempt == null ? Attempt.IDLE : attempt;
        this.clientId = clientId == null ? "" : clientId;
    }

    public static PendingShare firstShareText(String text) {
        return new PendingShare(Kind.TEXT, text, "", Origin.FIRST_SHARE, null, Attempt.IDLE, "");
    }

    public static PendingShare firstShareImage(String path) {
        return new PendingShare(Kind.IMAGE, "", path, Origin.FIRST_SHARE, null, Attempt.IDLE, "");
    }

    public static PendingShare legacyText(String text) {
        return new PendingShare(Kind.TEXT, text, "", Origin.LEGACY_UNKNOWN, null, Attempt.IDLE, "");
    }

    public static PendingShare legacyImage(String path) {
        return new PendingShare(Kind.IMAGE, "", path, Origin.LEGACY_UNKNOWN, null, Attempt.IDLE, "");
    }

    public static PendingShare boundText(PairingBinding binding, String text) {
        return new PendingShare(Kind.TEXT, text, "", Origin.BOUND, binding, Attempt.IDLE, "");
    }

    public static PendingShare boundImage(PairingBinding binding, String path) {
        return new PendingShare(Kind.IMAGE, "", path, Origin.BOUND, binding, Attempt.IDLE, "");
    }

    /** Rebuild a stored record without guessing: missing legacy markers stay LEGACY_UNKNOWN. */
    public static PendingShare restore(Kind kind, Origin origin, String text, String imagePath,
                                       PairingBinding binding, Attempt attempt, String clientId) {
        Origin safeOrigin = origin == null ? Origin.LEGACY_UNKNOWN : origin;
        PairingBinding safeBinding = binding;
        if (safeOrigin == Origin.LEGACY_UNKNOWN) {
            safeBinding = null;
        }
        return new PendingShare(kind, text, imagePath, safeOrigin, safeBinding, attempt, clientId);
    }

    public boolean isImage() {
        return kind == Kind.IMAGE;
    }

    public boolean isText() {
        return kind == Kind.TEXT;
    }

    public boolean isInFlight() {
        return attempt == Attempt.IN_FLIGHT;
    }

    public PendingShare withBinding(PairingBinding newBinding) {
        return new PendingShare(kind, text, imagePath, origin, newBinding, attempt, clientId);
    }

    public PendingShare withOrigin(Origin newOrigin) {
        return new PendingShare(kind, text, imagePath, newOrigin, binding, attempt, clientId);
    }

    public PendingShare withBindingAndOrigin(PairingBinding newBinding, Origin newOrigin) {
        return new PendingShare(kind, text, imagePath, newOrigin, newBinding, attempt, clientId);
    }

    public PendingShare withAttempt(Attempt newAttempt) {
        return new PendingShare(kind, text, imagePath, origin, binding, newAttempt, clientId);
    }

    public PendingShare withClientId(String newClientId) {
        return new PendingShare(kind, text, imagePath, origin, binding, attempt, newClientId);
    }

    /** Secret-free description for logs. */
    public String describeForLog() {
        return "kind=" + kind + " origin=" + origin + " attempt=" + attempt
                + " target=" + (binding == null ? "-" : binding.receiverId)
                + " chars=" + (isText() ? text.length() : 0);
    }

    @Override
    public boolean equals(Object other) {
        if (this == other) {
            return true;
        }
        if (!(other instanceof PendingShare)) {
            return false;
        }
        PendingShare that = (PendingShare) other;
        return kind == that.kind
                && text.equals(that.text)
                && imagePath.equals(that.imagePath)
                && origin == that.origin
                && Objects.equals(binding, that.binding)
                && attempt == that.attempt
                && clientId.equals(that.clientId);
    }

    @Override
    public int hashCode() {
        return Objects.hash(kind, text, imagePath, origin, binding, attempt, clientId);
    }

    @Override
    public String toString() {
        return "PendingShare{" + describeForLog() + "}";
    }
}
