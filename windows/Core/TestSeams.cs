namespace LanClip.Core;

/// <summary>
/// Test-only safety seams. Both are disabled unless the process environment variable is exactly "1";
/// normal runs never set them, so production behaviour is unchanged.
///
/// <list type="bullet">
/// <item><c>LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1</c> — the app must not call the Windows clipboard at
/// all: no <c>AddClipboardFormatListener</c>/<c>RemoveClipboardFormatListener</c>, no
/// <c>Clipboard.Contains*/Get*/Set*</c> reads or writes, and the "send current clipboard" / "copy
/// from history" / "copy address" buttons do not touch the OS clipboard. The clipboard message window
/// still exists for UI-thread marshalling; history, HTTP <c>POST /api/clips</c>, <c>ClipboardController</c>
/// events, persistence, dedupe and UI updates all run through the normal code path. OS-clipboard
/// results are simulated: copy actions return success, "send current" is a no-op, and a remote clip
/// is recorded + delivered to the UI without writing the PC clipboard. Use this seam together with
/// synthetic <c>POST /api/clips</c> input (virtual device token) so stress tests never touch the
/// user's real clipboard.
/// </item>
/// <item><c>LANCLIP_TEST_UI_TELEMETRY=1</c> — append UI timing/counter events to
/// <c>&lt;dataDir&gt;\logs\ui-telemetry.log</c> (timer gaps, page refresh/reload counts, list update
/// mode, scroll/selection positions, clip seq numbers, navigation elapsed ms). No clipboard text,
/// image bytes, tokens or other content are written; only sequence numbers, kinds, durations and counts.
/// </item>
/// </list>
/// </summary>
public static class TestSeams
{
    public const string SuppressOsClipboardVariable = "LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD";
    public const string UiTelemetryVariable = "LANCLIP_TEST_UI_TELEMETRY";

    /// <summary>True only when LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 was set for this process.</summary>
    public static bool SuppressOsClipboard { get; } = IsEnabled(SuppressOsClipboardVariable);

    /// <summary>True only when LANCLIP_TEST_UI_TELEMETRY=1 was set for this process.</summary>
    public static bool UiTelemetry { get; } = IsEnabled(UiTelemetryVariable);

    private static bool IsEnabled(string variable) =>
        string.Equals(Environment.GetEnvironmentVariable(variable), "1", StringComparison.Ordinal);
}
