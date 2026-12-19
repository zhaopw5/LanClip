package com.lanclip.app;

import java.util.UUID;

/**
 * Pure pending-share binding policy (Phase 07-R1). No Android, no I/O, no credentials.
 *
 * <p>Core rule: auto-delivery is allowed only when</p>
 * <ul>
 *   <li>the record is explicitly IDLE, and</li>
 *   <li>it is an unbound new FIRST_SHARE (bound to the first pairing that completes), or a BOUND
 *       record whose receiver + pairing session exactly equal the current binding.</li>
 * </ul>
 * <p>Legacy records, stale bindings and IN_FLIGHT attempts are never auto-sent.</p>
 */
public final class PendingSharePolicy {

    private PendingSharePolicy() {
    }

    public enum AutoDecision {
        /** Nothing can be sent now (no pending, or no current target for a first share). */
        NONE,
        /** BOUND record for exactly the current receiver + session: same-target retry. */
        SEND_SAME_TARGET,
        /** New unbound first share waiting for its first receiver: bind then send. */
        SEND_FIRST_SHARE,
        /** BOUND to another receiver/session: ask before sending to the current computer. */
        CONFIRM_STALE_TARGET,
        /** Legacy record without any binding: origin unknown, ask before sending anywhere. */
        CONFIRM_LEGACY,
        /** A previous attempt was claimed but not confirmed finished: ask before retrying. */
        CONFIRM_UNFINISHED
    }

    public static AutoDecision autoDecision(PendingShare pending, PairingBinding current) {
        if (pending == null) {
            return AutoDecision.NONE;
        }
        if (pending.attempt == PendingShare.Attempt.IN_FLIGHT) {
            return AutoDecision.CONFIRM_UNFINISHED;
        }
        if (pending.origin == PendingShare.Origin.LEGACY_UNKNOWN) {
            return AutoDecision.CONFIRM_LEGACY;
        }
        if (pending.origin == PendingShare.Origin.FIRST_SHARE && pending.binding == null) {
            return current == null ? AutoDecision.NONE : AutoDecision.SEND_FIRST_SHARE;
        }
        if (current == null || pending.binding == null || !pending.binding.equals(current)) {
            return AutoDecision.CONFIRM_STALE_TARGET;
        }
        return AutoDecision.SEND_SAME_TARGET;
    }

    /**
     * Called right after a new pairing is committed (PairActivity): an explicit new FIRST_SHARE
     * becomes bound to that first receiver. Legacy records are NEVER bound here.
     */
    public static PendingShare bindFirstShareOnPairing(PendingShare pending, PairingBinding pairing) {
        if (pending == null || pairing == null) {
            return pending;
        }
        if (pending.origin != PendingShare.Origin.FIRST_SHARE
                || pending.binding != null
                || pending.attempt != PendingShare.Attempt.IDLE) {
            return pending;
        }
        return pending.withBindingAndOrigin(pairing, PendingShare.Origin.BOUND);
    }

    /**
     * Claim a pending record for one network attempt: pin the target binding, persist IN_FLIGHT
     * and a stable clientId before any network call. Reuses an existing clientId on retry.
     */
    public static PendingShare claim(PendingShare pending, PairingBinding target, String freshClientId) {
        if (pending == null || target == null) {
            return null;
        }
        String clientId = pending.clientId.isEmpty()
                ? (freshClientId == null || freshClientId.isEmpty() ? newClientId() : freshClientId)
                : pending.clientId;
        return new PendingShare(pending.kind, pending.text, pending.imagePath,
                PendingShare.Origin.BOUND, target, PendingShare.Attempt.IN_FLIGHT, clientId);
    }

    /** Confirmed retryable failure (timeout / network / 5xx): same target may retry later. */
    public static PendingShare restoreIdle(PendingShare inFlight) {
        if (inFlight == null) {
            return null;
        }
        return inFlight.withAttempt(PendingShare.Attempt.IDLE);
    }

    /**
     * Explicit user confirmation to send to the currently paired computer.
     *
     * <p>For an unfinished attempt of the SAME binding the existing clientId is kept so a retry
     * is idempotent; for a different receiver/session or a legacy record a fresh clientId is
     * generated on claim.</p>
     */
    public static PendingShare confirmToCurrent(PendingShare pending, PairingBinding current) {
        if (pending == null || current == null) {
            return pending;
        }
        boolean sameBinding = pending.binding != null && pending.binding.equals(current);
        String clientId = (sameBinding && pending.attempt == PendingShare.Attempt.IN_FLIGHT)
                ? pending.clientId : "";
        return new PendingShare(pending.kind, pending.text, pending.imagePath,
                PendingShare.Origin.BOUND, current, PendingShare.Attempt.IDLE, clientId);
    }

    /** True when {@code stored} is still the exact IN_FLIGHT claim that {@code claimed} represents. */
    public static boolean matchesClaim(PendingShare stored, PendingShare claimed) {
        if (stored == null || claimed == null) {
            return false;
        }
        if (stored.attempt != PendingShare.Attempt.IN_FLIGHT
                || claimed.attempt != PendingShare.Attempt.IN_FLIGHT) {
            return false;
        }
        return stored.kind == claimed.kind
                && stored.binding != null
                && stored.binding.equals(claimed.binding)
                && !stored.clientId.isEmpty()
                && stored.clientId.equals(claimed.clientId);
    }

    public static String newClientId() {
        return "a" + UUID.randomUUID().toString().replace("-", "");
    }
}
