package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.FileOutputStream;

/** Pure policy tests for pending-share binding, claims, explicit confirmation and ownership. */
public class PendingSharePolicyTest {

    private static final PairingBinding A =
            new PairingBinding("192.168.137.1:8765", "p_sessionA");
    private static final PairingBinding B =
            new PairingBinding("192.168.137.2:8765", "p_sessionB");
    private static final PairingBinding A_REPAIRED =
            new PairingBinding("192.168.137.1:8765", "p_sessionA2");

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    @Test
    public void nullOrUnpairedPendingIsNeverAutoSent() {
        assertEquals(PendingSharePolicy.AutoDecision.NONE,
                PendingSharePolicy.autoDecision(null, A));
        assertEquals(PendingSharePolicy.AutoDecision.NONE,
                PendingSharePolicy.autoDecision(PendingShare.firstShareText("x"), null));
    }

    @Test
    public void newUnboundFirstShareMayOnlyBeSentToTheFirstPairing() {
        PendingShare first = PendingShare.firstShareText("hello");
        assertEquals(PendingSharePolicy.AutoDecision.SEND_FIRST_SHARE,
                PendingSharePolicy.autoDecision(first, A));
        // Once bound to A it is a normal BOUND record: same binding only.
        PendingShare bound = PendingSharePolicy.bindFirstShareOnPairing(first, A);
        assertEquals(PendingShare.Origin.BOUND, bound.origin);
        assertEquals(A, bound.binding);
        assertEquals(PendingSharePolicy.AutoDecision.SEND_SAME_TARGET,
                PendingSharePolicy.autoDecision(bound, A));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(bound, B));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(bound, A_REPAIRED));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(bound, null));
    }

    @Test
    public void legacyPendingNeverAutoSendsRegardlessOfPairing() {
        PendingShare legacyText = PendingShare.legacyText("old");
        PendingShare legacyImage = PendingShare.legacyImage("/tmp/whatever");
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY,
                PendingSharePolicy.autoDecision(legacyText, A));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY,
                PendingSharePolicy.autoDecision(legacyImage, B));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY,
                PendingSharePolicy.autoDecision(legacyText, null));
        // A legacy record can never be bound by pairing completion.
        PendingShare afterPair = PendingSharePolicy.bindFirstShareOnPairing(legacyText, A);
        assertTrue(legacyText == afterPair);
        assertEquals(PendingShare.Origin.LEGACY_UNKNOWN, afterPair.origin);
        assertNull(afterPair.binding);
    }

    @Test
    public void inFlightClaimAlwaysNeedsConfirmationEvenForTheSameBinding() {
        PendingShare bound = PendingShare.boundText(A, "retry");
        PendingShare claimed = PendingSharePolicy.claim(bound, A, "a-fixed-client");
        assertEquals(PendingShare.Attempt.IN_FLIGHT, claimed.attempt);
        assertEquals(A, claimed.binding);
        assertEquals("a-fixed-client", claimed.clientId);
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED,
                PendingSharePolicy.autoDecision(claimed, A));
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED,
                PendingSharePolicy.autoDecision(claimed, B));
    }

    @Test
    public void bindingAtPairingOnlyAffectsNewFirstShares() {
        PendingShare first = PendingShare.firstShareText("first");
        PendingShare bound = PendingSharePolicy.bindFirstShareOnPairing(first, A);
        assertEquals(PendingShare.Origin.BOUND, bound.origin);
        assertEquals(A, bound.binding);
        assertEquals(PendingShare.Attempt.IDLE, bound.attempt);
        // Already bound / already in flight / legacy must not be rebound by a later pairing.
        PendingShare alreadyA = PendingShare.boundText(A, "already");
        assertTrue(alreadyA == PendingSharePolicy.bindFirstShareOnPairing(alreadyA, B));
        PendingShare inFlight = PendingSharePolicy.claim(first, A, null);
        assertTrue(inFlight == PendingSharePolicy.bindFirstShareOnPairing(inFlight, B));
        PendingShare legacy = PendingShare.legacyText("legacy");
        assertTrue(legacy == PendingSharePolicy.bindFirstShareOnPairing(legacy, B));
        assertTrue(first == PendingSharePolicy.bindFirstShareOnPairing(first, null));
    }

    @Test
    public void claimAssignsFreshClientIdAndRetryReusesIt() {
        PendingShare first = PendingShare.firstShareText("once");
        PendingShare claim1 = PendingSharePolicy.claim(first, A, null);
        assertFalse(claim1.clientId.isEmpty());
        assertTrue(claim1.clientId.length() <= 64);
        assertEquals(PendingShare.Origin.BOUND, claim1.origin);
        PendingShare restored = PendingSharePolicy.restoreIdle(claim1);
        assertEquals(PendingShare.Attempt.IDLE, restored.attempt);
        assertEquals(claim1.clientId, restored.clientId);
        assertEquals(A, restored.binding);
        PendingShare claim2 = PendingSharePolicy.claim(restored, A, null);
        assertEquals("same-target retry keeps the idempotency key", claim1.clientId, claim2.clientId);
        PendingShare reRestored = PendingSharePolicy.restoreIdle(claim2);
        assertEquals(PendingSharePolicy.AutoDecision.SEND_SAME_TARGET,
                PendingSharePolicy.autoDecision(reRestored, A));
    }

    @Test
    public void explicitConfirmReusesClientIdOnlyForUnfinishedSameBinding() {
        // Unfinished claim on A, user explicitly retries on A: same clientId (idempotent).
        PendingShare claimA = PendingSharePolicy.claim(PendingShare.boundText(A, "x"), A, null);
        PendingShare confirmedSame = PendingSharePolicy.confirmToCurrent(claimA, A);
        assertEquals(PendingShare.Origin.BOUND, confirmedSame.origin);
        assertEquals(A, confirmedSame.binding);
        assertEquals(PendingShare.Attempt.IDLE, confirmedSame.attempt);
        assertEquals(claimA.clientId, confirmedSame.clientId);

        // Same content now confirmed for B: new target = new clientId on claim.
        PendingShare confirmedB = PendingSharePolicy.confirmToCurrent(claimA, B);
        assertEquals(B, confirmedB.binding);
        assertEquals(PendingShare.Attempt.IDLE, confirmedB.attempt);
        assertTrue(confirmedB.clientId.isEmpty());
        PendingShare claimedB = PendingSharePolicy.claim(confirmedB, B, null);
        assertFalse(claimedB.clientId.isEmpty());
        assertNotEquals(claimA.clientId, claimedB.clientId);

        // Legacy record confirmed to current: fresh BOUND/IDLE with no clientId yet.
        PendingShare legacy = PendingShare.legacyText("old");
        PendingShare legacyConfirmed = PendingSharePolicy.confirmToCurrent(legacy, B);
        assertEquals(PendingShare.Origin.BOUND, legacyConfirmed.origin);
        assertEquals(B, legacyConfirmed.binding);
        assertEquals(PendingShare.Attempt.IDLE, legacyConfirmed.attempt);
        assertTrue(legacyConfirmed.clientId.isEmpty());

        // Confirming an IDLE stale target also resets the clientId (nothing in flight).
        PendingShare idleA = PendingShare.boundText(A, "idle");
        PendingShare idleB = PendingSharePolicy.confirmToCurrent(idleA, B);
        assertTrue(idleB.clientId.isEmpty());
        assertTrue(PendingSharePolicy.confirmToCurrent(idleA, null) == idleA);
    }

    @Test
    public void claimMatchingIsStrict() {
        PendingShare claim = PendingSharePolicy.claim(PendingShare.boundText(A, "x"), A, "cid");
        assertTrue(PendingSharePolicy.matchesClaim(claim, claim));
        assertFalse(PendingSharePolicy.matchesClaim(null, claim));
        assertFalse(PendingSharePolicy.matchesClaim(claim, null));
        assertFalse("restored IDLE record is no longer the claim",
                PendingSharePolicy.matchesClaim(PendingSharePolicy.restoreIdle(claim), claim));
        PendingShare otherClient = claim.withClientId("other");
        assertFalse(PendingSharePolicy.matchesClaim(otherClient, claim));
        PendingShare otherTarget = claim.withBinding(B);
        assertFalse("a re-bound claim must not match the old target's claim",
                PendingSharePolicy.matchesClaim(otherTarget, claim));
        PendingShare otherKind = PendingShare.restore(PendingShare.Kind.IMAGE, PendingShare.Origin.BOUND,
                "", "/tmp/x", A, PendingShare.Attempt.IN_FLIGHT, "cid");
        assertFalse("a different kind must not match", PendingSharePolicy.matchesClaim(otherKind, claim));
        assertFalse(PendingSharePolicy.matchesClaim(claim, claim.withClientId("")));
        assertFalse(PendingSharePolicy.matchesClaim(claim.withClientId(""), claim));
    }

    @Test
    public void clientIdsAreUniqueAndProtocolSafe() {
        String one = PendingSharePolicy.newClientId();
        String two = PendingSharePolicy.newClientId();
        assertNotNull(one);
        assertTrue(one.matches("[A-Za-z0-9_-]{8,64}"));
        assertNotEquals(one, two);
        assertEquals(6, PendingSharePolicy.AutoDecision.values().length);
    }

    @Test
    public void pendingImageCleanupOnlyTouchesFilesInsideOurPendingDirectory() throws Exception {
        File pendingDir = tmp.newFolder("pending");
        File owned = new File(pendingDir, "share_image.raw");
        try (FileOutputStream out = new FileOutputStream(owned)) {
            out.write(new byte[]{1, 2, 3});
        }
        File ownedAlt = new File(pendingDir, "share_image_2.raw");
        try (FileOutputStream out = new FileOutputStream(ownedAlt)) {
            out.write(new byte[]{4, 5});
        }
        File otherName = new File(pendingDir, "not-ours.txt");
        try (FileOutputStream out = new FileOutputStream(otherName)) {
            out.write(new byte[]{6});
        }
        File outside = new File(tmp.getRoot(), "share_image.raw");
        try (FileOutputStream out = new FileOutputStream(outside)) {
            out.write(new byte[]{7});
        }
        File nested = new File(pendingDir, "sub");
        assertTrue(nested.mkdirs());
        File nestedImage = new File(nested, "share_image.raw");
        try (FileOutputStream out = new FileOutputStream(nestedImage)) {
            out.write(new byte[]{8});
        }

        assertTrue(PendingShareFiles.isOwnedPendingImage(pendingDir, owned.getAbsolutePath()));
        assertTrue(PendingShareFiles.isOwnedPendingImage(pendingDir, ownedAlt.getAbsolutePath()));
        assertFalse(PendingShareFiles.isOwnedPendingImage(pendingDir, otherName.getAbsolutePath()));
        assertFalse("same filename outside the pending dir is not ours",
                PendingShareFiles.isOwnedPendingImage(pendingDir, outside.getAbsolutePath()));
        assertFalse("nested files are not ours",
                PendingShareFiles.isOwnedPendingImage(pendingDir, nestedImage.getAbsolutePath()));
        assertFalse(PendingShareFiles.isOwnedPendingImage(pendingDir, null));
        assertFalse(PendingShareFiles.isOwnedPendingImage(null, owned.getAbsolutePath()));
        assertFalse("path traversal is rejected",
                PendingShareFiles.isOwnedPendingImage(pendingDir,
                        new File(pendingDir, "../share_image.raw").getAbsolutePath()));

        assertTrue(PendingShareFiles.deleteOwnedPendingImage(pendingDir, owned.getAbsolutePath()));
        assertFalse(owned.exists());
        assertFalse("deleting the same path twice is false, not an exception",
                PendingShareFiles.deleteOwnedPendingImage(pendingDir, owned.getAbsolutePath()));
        assertTrue(outside.isFile());
        assertTrue(otherName.isFile());
        assertTrue(nestedImage.isFile());
        assertFalse(PendingShareFiles.deleteOwnedPendingImage(pendingDir, outside.getAbsolutePath()));
        assertTrue(outside.isFile());
        assertTrue(PendingShareFiles.deleteOwnedPendingImage(pendingDir, ownedAlt.getAbsolutePath()));
        assertFalse(ownedAlt.exists());
    }
}
