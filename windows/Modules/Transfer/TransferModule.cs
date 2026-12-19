namespace LanClip.Transfer;

/// <summary>
/// Transfer module — Phase 07 state: disabled. It exposes only the real, closed state and the
/// placeholder page. No secure host, no 8766 listener, no file routes, no file credentials, no
/// transfer tasks and no file storage are created by this module.
///
/// The pending-invitation count only ever represents real incoming pending invitations; with the
/// module disabled it is always zero, so the shell draws no badge at all.
/// </summary>
public sealed class TransferModule
{
    public const string PlaceholderTitleKey = "windows.shell.files.placeholder_title";
    public const string PlaceholderBodyKey = "windows.shell.files.placeholder_body";

    /// <summary>Feature switch for Phase 07. File transfer is off; clipboard is unaffected.</summary>
    public bool Enabled => false;

    /// <summary>Real incoming pending invitations. Always zero while the module is disabled.</summary>
    public int PendingInvitationCount => 0;

    /// <summary>No secure file listener exists in Phase 07 (8766 is not bound).</summary>
    public int? FilePort => null;

    /// <summary>True only when a file invitation area with real data could be shown.</summary>
    public bool HasInvitationInbox => PendingInvitationCount > 0;
}
