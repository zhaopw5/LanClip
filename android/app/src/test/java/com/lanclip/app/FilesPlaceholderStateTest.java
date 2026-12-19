package com.lanclip.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * A8 / Phase 07: file transfer is closed. No badge, no pending invitations, no file actions.
 */
public class FilesPlaceholderStateTest {

    @Test
    public void transferModuleIsClosedInPhase07() {
        assertFalse(FilesPlaceholderState.transferEnabled());
        assertFalse(FilesPlaceholderState.TRANSFER_ENABLED);
        assertEquals(0, FilesPlaceholderState.PENDING_INVITE_COUNT);
    }

    @Test
    public void badgeIsZeroAndHidden() {
        assertEquals(0, FilesPlaceholderState.pendingInviteCount());
        assertFalse("no incoming pending invites => no badge", FilesPlaceholderState.showsBadge());
    }

    @Test
    public void noFileOperationsAreOffered() {
        assertFalse(FilesPlaceholderState.offersFileActions());
        assertFalse(FilesPlaceholderState.canPickOrSendFiles());
        assertFalse(FilesPlaceholderState.canReceiveFiles());
    }

    @Test
    public void backTargetRemainsClipboard() {
        assertEquals(AppTab.CLIPBOARD, FilesPlaceholderState.backTarget());
        assertEquals(AppTab.FILES, AppTab.fromName("FILES", AppTab.CLIPBOARD));
    }
}
