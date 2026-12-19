package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Before;
import org.junit.Test;

import java.util.Map;

/**
 * Persistence-mapping tests for Prefs using an in-memory SharedPreferences fake: legacy pending
 * upgrade, new first-share origin, binding at pairing, session rotation, and no token copy into
 * pending state.
 */
public class PendingSharePrefsTest {

    private FakeSharedPreferences sp;
    private Prefs prefs;

    @Before
    public void setUp() {
        sp = new FakeSharedPreferences();
        prefs = new Prefs(sp);
    }

    private void seedLegacyPairing(String token) {
        sp.edit()
                .putString("token", token)
                .putString("deviceId", "d_legacy")
                .putString("serverName", "Legacy PC")
                .putString("host", "192.168.1.50")
                .putInt("port", 8765)
                .commit();
    }

    @Test
    public void savePairingCreatesFreshSessionAndClearRemovesIt() {
        assertNull(prefs.currentBinding());
        assertNull(prefs.snapshotCredentials(null));
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding first = prefs.currentBinding();
        assertNotNull(first);
        assertEquals("192.168.1.10:8765", first.receiverId);
        assertTrue(first.sessionId.startsWith("p_"));
        assertTrue(first.isComplete());

        DeliveryCredentials creds = prefs.snapshotCredentials(first);
        assertNotNull(creds);
        assertEquals("token-A", creds.token);
        assertEquals(8765, creds.port);
        assertEquals(first, creds.binding);
        assertFalse("toString must not leak the token", creds.toString().contains("token-A"));

        // Re-pairing even to the same address rotates the session id.
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding second = prefs.currentBinding();
        assertNotEquals("a new pairing must be a new session", first, second);
        assertEquals(first.receiverId, second.receiverId);
        assertNull("old binding credentials must no longer be snapshot-able",
                prefs.snapshotCredentials(first));

        prefs.clearPairing();
        assertNull(prefs.currentBinding());
        assertNull(prefs.snapshotCredentials(second));
        assertFalse(prefs.isPaired());
    }

    @Test
    public void newFirstShareRoundTripsAsUnboundFirstShare_withoutToken() {
        prefs.savePairing("super-secret-token-value", "d_A", "PC-A", "192.168.1.10", 8765);
        prefs.writePendingShare(PendingShare.firstShareText("hello first"));
        PendingShare read = prefs.readPendingShare();
        assertNotNull(read);
        assertEquals(PendingShare.Kind.TEXT, read.kind);
        assertEquals(PendingShare.Origin.FIRST_SHARE, read.origin);
        assertNull(read.binding);
        assertEquals(PendingShare.Attempt.IDLE, read.attempt);
        assertEquals("hello first", read.text);
        assertEquals("", read.imagePath);
        assertEquals("", read.clientId);
        assertTrue(prefs.hasPendingShare());

        Map<String, Object> raw = sp.snapshot();
        assertEquals("first_share", raw.get("pendingOrigin"));
        assertEquals("text", raw.get("pendingKind"));
        assertEquals("hello first", raw.get("pendingText"));
        assertEquals("idle", raw.get("pendingAttempt"));
        assertFalse("receiver must be absent on an unbound first share", raw.containsKey("pendingReceiverId"));
        assertFalse("session must be absent on an unbound first share", raw.containsKey("pendingSessionId"));
        for (Map.Entry<String, Object> entry : raw.entrySet()) {
            String key = entry.getKey();
            String value = String.valueOf(entry.getValue());
            assertFalse("pending state must never contain the token: " + key,
                    key.startsWith("pending") && value.contains("super-secret-token-value"));
        }
        assertEquals("token remains only in its original key", "super-secret-token-value", raw.get("token"));
        assertFalse("no new token copy key is written", raw.containsKey("pendingToken"));
    }

    @Test
    public void legacyPendingUpgradeIsOriginUnknown_andNeverBoundByPairing() {
        seedLegacyPairing("token-A");
        // Exactly the old 0.2.0-preview.1 shape: only pendingKind + pendingText (no origin/binding).
        sp.edit()
                .putString("pendingKind", "text")
                .putString("pendingText", "legacy content")
                .commit();
        PendingShare legacy = prefs.readPendingShare();
        assertNotNull(legacy);
        assertEquals(PendingShare.Origin.LEGACY_UNKNOWN, legacy.origin);
        assertNull(legacy.binding);
        assertEquals(PendingShare.Attempt.IDLE, legacy.attempt);
        assertEquals("legacy content", legacy.text);
        assertTrue(prefs.hasPendingShare());

        PairingBinding current = prefs.currentBinding();
        assertNotNull("legacy paired install gets a stable session id lazily", current);
        assertTrue(current.sessionId.startsWith("p_"));
        assertEquals(current, prefs.currentBinding());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY,
                PendingSharePolicy.autoDecision(legacy, current));

        prefs.bindFirstShareAfterPairing();
        PendingShare afterPairing = prefs.readPendingShare();
        assertEquals("legacy pending must stay origin-unknown after pairing", legacy, afterPairing);
        assertNull(afterPairing.binding);
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_LEGACY,
                PendingSharePolicy.autoDecision(afterPairing, prefs.currentBinding()));
    }

    @Test
    public void legacyImagePendingUpgradeKeepsItsStashPath_originUnknown() {
        seedLegacyPairing("token-A");
        String oldPath = "C:\\app\\files\\pending\\share_image.raw";
        sp.edit()
                .putString("pendingKind", "image")
                .putString("pendingImagePath", oldPath)
                .commit();
        PendingShare legacy = prefs.readPendingShare();
        assertNotNull(legacy);
        assertEquals(PendingShare.Kind.IMAGE, legacy.kind);
        assertEquals(PendingShare.Origin.LEGACY_UNKNOWN, legacy.origin);
        assertNull(legacy.binding);
        assertEquals(oldPath, legacy.imagePath);
        assertEquals("", legacy.text);
        prefs.bindFirstShareAfterPairing();
        assertEquals(PendingShare.Origin.LEGACY_UNKNOWN, prefs.readPendingShare().origin);
        assertNull(prefs.readPendingShare().binding);
    }

    @Test
    public void pairingBindsTheNewFirstShareToItsReceiverAndSession() {
        prefs.writePendingShare(PendingShare.firstShareText("first for A"));
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        prefs.bindFirstShareAfterPairing();
        PendingShare bound = prefs.readPendingShare();
        assertNotNull(bound);
        assertEquals(PendingShare.Origin.BOUND, bound.origin);
        PairingBinding binding = prefs.currentBinding();
        assertEquals(binding, bound.binding);
        assertEquals(PendingShare.Attempt.IDLE, bound.attempt);
        assertEquals("", bound.clientId);
        assertEquals("first for A", bound.text);
        assertEquals(PendingSharePolicy.AutoDecision.SEND_SAME_TARGET,
                PendingSharePolicy.autoDecision(bound, binding));

        Map<String, Object> raw = sp.snapshot();
        assertEquals("bound", raw.get("pendingOrigin"));
        assertEquals(binding.receiverId, raw.get("pendingReceiverId"));
        assertEquals(binding.sessionId, raw.get("pendingSessionId"));
        assertFalse("the token is never copied into pending fields", raw.containsKey("pendingToken"));
        for (Map.Entry<String, Object> entry : raw.entrySet()) {
            if (entry.getKey().startsWith("pending")) {
                assertFalse(String.valueOf(entry.getValue()).contains("token-A"));
            }
        }

        // Claim/restore round-trip: target, session, attempt and clientId persist exactly.
        PendingShare claimed = PendingSharePolicy.claim(bound, binding, null);
        prefs.writePendingShare(claimed);
        PendingShare readClaim = prefs.readPendingShare();
        assertEquals(claimed, readClaim);
        assertEquals(PendingShare.Attempt.IN_FLIGHT, readClaim.attempt);
        assertEquals(binding, readClaim.binding);
        assertFalse(readClaim.clientId.isEmpty());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_UNFINISHED,
                PendingSharePolicy.autoDecision(readClaim, binding));

        PendingShare restored = PendingSharePolicy.restoreIdle(readClaim);
        prefs.writePendingShare(restored);
        assertEquals(restored, prefs.readPendingShare());
        assertEquals(PendingSharePolicy.AutoDecision.SEND_SAME_TARGET,
                PendingSharePolicy.autoDecision(prefs.readPendingShare(), binding));
    }

    @Test
    public void oldBoundPendingIsNeverReboundToANewPairingSession() {
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding bindingA = prefs.currentBinding();
        prefs.writePendingShare(PendingShare.boundText(bindingA, "bound to A"));
        prefs.clearPairing(); // explicit disconnect; pending stays for the prompt
        PendingShare stillBound = prefs.readPendingShare();
        assertNotNull(stillBound);
        assertEquals(bindingA, stillBound.binding);
        assertNull(prefs.currentBinding());
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(stillBound, null));

        // Re-pair to B and run the normal pairing hook: only FIRST_SHARE is bindable.
        prefs.savePairing("token-B", "d_B", "PC-B", "192.168.1.11", 8765);
        prefs.bindFirstShareAfterPairing();
        PairingBinding bindingB = prefs.currentBinding();
        PendingShare afterB = prefs.readPendingShare();
        assertEquals("bound to A", afterB.text);
        assertEquals(bindingA, afterB.binding);
        assertNotEquals(bindingB, afterB.binding);
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(afterB, bindingB));
        assertEquals("pending content is retained for the explicit prompt", "bound to A", afterB.text);
    }

    @Test
    public void oldBoundPendingUnderBRemainsAfterBAndSurvivesNewPairingSession() {
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding a1 = prefs.currentBinding();
        prefs.writePendingShare(PendingShare.boundText(a1, "A's text"));
        // Disconnect A, then pair the SAME address again → new session id, still not a match.
        prefs.clearPairing();
        prefs.savePairing("token-A2", "d_A2", "PC-A", "192.168.1.10", 8765);
        prefs.bindFirstShareAfterPairing();
        PairingBinding a2 = prefs.currentBinding();
        assertNotEquals("same receiver but new session is a new pairing", a1, a2);
        PendingShare pending = prefs.readPendingShare();
        assertEquals(PendingShare.Origin.BOUND, pending.origin);
        assertEquals(a1, pending.binding);
        assertEquals(PendingSharePolicy.AutoDecision.CONFIRM_STALE_TARGET,
                PendingSharePolicy.autoDecision(pending, a2));
    }

    @Test
    public void clearPendingRemovesAllNewAndOldKeys_andNullWriteClears() {
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding binding = prefs.currentBinding();
        PendingShare claimed = PendingSharePolicy.claim(
                PendingShare.boundImage(binding, "/x/share_image.raw"), binding, null);
        prefs.writePendingShare(claimed);
        assertTrue(prefs.hasPendingShare());
        prefs.clearPendingShare();
        assertFalse(prefs.hasPendingShare());
        assertNull(prefs.readPendingShare());
        Map<String, Object> raw = sp.snapshot();
        for (String key : raw.keySet()) {
            assertFalse("clearPendingShare must remove " + key, key.startsWith("pending"));
        }
        assertNotNull("pairing data must survive pending clear", prefs.currentBinding());

        prefs.writePendingShare(PendingShare.firstShareText("again"));
        assertTrue(prefs.hasPendingShare());
        prefs.writePendingShare(null);
        assertFalse(prefs.hasPendingShare());
        assertNull(prefs.readPendingShare());
    }

    @Test
    public void imagePendingRoundTripAndInvalidKindIsIgnored() {
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        PairingBinding binding = prefs.currentBinding();
        String path = "/data/user/0/com.lanclip.app/files/pending/share_image.raw";
        PendingShare claimed = PendingSharePolicy.claim(
                PendingShare.boundImage(binding, path), binding, "a-client-1");
        prefs.writePendingShare(claimed);
        PendingShare read = prefs.readPendingShare();
        assertEquals(claimed, read);
        assertEquals(PendingShare.Kind.IMAGE, read.kind);
        assertEquals(path, read.imagePath);
        assertEquals("", read.text);
        assertEquals("a-client-1", read.clientId);
        assertTrue(read.isImage());
        assertTrue(read.isInFlight());

        sp.edit().putString("pendingKind", "bogus").commit();
        assertNull("unknown pending kind must not be treated as pending", prefs.readPendingShare());
        assertFalse(prefs.hasPendingShare());
    }

    @Test
    public void oldStyleSettersNowWriteExplicitFirstShareOrigin() {
        prefs.savePairing("token-A", "d_A", "PC-A", "192.168.1.10", 8765);
        prefs.setPendingText("setter text");
        PendingShare p = prefs.readPendingShare();
        assertEquals(PendingShare.Origin.FIRST_SHARE, p.origin);
        assertNull(p.binding);
        assertEquals("setter text", p.text);
        prefs.setPendingImage("/tmp/share_image.raw");
        PendingShare img = prefs.readPendingShare();
        assertEquals(PendingShare.Kind.IMAGE, img.kind);
        assertEquals(PendingShare.Origin.FIRST_SHARE, img.origin);
        assertEquals("/tmp/share_image.raw", img.imagePath);
        assertEquals("", img.text);
    }
}
