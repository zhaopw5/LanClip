package com.lanclip.app;

/**
 * Phase 07 file transfer is a closed placeholder. This pure state is the single source of truth
 * for "no file actions, no badge": there are no real pending invitations, so the badge count is
 * zero and the bottom-nav badge is hidden. No file routes, credentials, stores or permissions
 * exist in this phase.
 */
public final class FilesPlaceholderState {

    /** File transfer is not enabled in Phase 07; the Files tab is a read-only placeholder. */
    public static final boolean TRANSFER_ENABLED = false;

    /** There are no incoming pending invitations because the transfer module does not run. */
    public static final int PENDING_INVITE_COUNT = 0;

    private FilesPlaceholderState() {
    }

    public static boolean transferEnabled() {
        return TRANSFER_ENABLED;
    }

    public static int pendingInviteCount() {
        return PENDING_INVITE_COUNT;
    }

    /** Badge count rule: only incoming pending invitations count; Phase 07 has none. */
    public static boolean showsBadge() {
        return pendingInviteCount() > 0;
    }

    /** No pick/send/receive/progress/accept/reject actions may be offered while disabled. */
    public static boolean offersFileActions() {
        return TRANSFER_ENABLED;
    }

    public static boolean canPickOrSendFiles() {
        return false;
    }

    public static boolean canReceiveFiles() {
        return false;
    }

    /** A8/footer: back from the Files tab returns to Clipboard. */
    public static AppTab backTarget() {
        return AppTab.CLIPBOARD;
    }
}
