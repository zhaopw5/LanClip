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
    public const string SimulateDoubleClickVariable = "LANCLIP_TEST_SIMULATE_DOUBLE_CLICK";
    public const string SimulateDoubleClickDelayVariable = "LANCLIP_TEST_SIMULATE_DOUBLE_CLICK_DELAY_MS";

    /// <summary>True only when LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 was set for this process.</summary>
    public static bool SuppressOsClipboard { get; } = IsEnabled(SuppressOsClipboardVariable);

    /// <summary>True only when LANCLIP_TEST_UI_TELEMETRY=1 was set for this process.</summary>
    public static bool UiTelemetry { get; } = IsEnabled(UiTelemetryVariable);

    /// <summary>
    /// Optional UI-event seam for automated tests on hosts where physical mouse input cannot be
    /// injected reliably: "single" | "image" | "text" | "copy" triggers the same owner-drawn list
    /// mouse handler at the laid-out card point once, after the first history load. Empty/unknown
    /// values disable it completely; normal runs never set it. It does not alter the open/copy logic.
    /// </summary>
    public static string SimulateDoubleClick { get; } =
        (Environment.GetEnvironmentVariable(SimulateDoubleClickVariable) ?? "").Trim().ToLowerInvariant() switch
        {
            "single" or "image" or "text" or "copy" => (Environment.GetEnvironmentVariable(SimulateDoubleClickVariable) ?? "").Trim().ToLowerInvariant(),
            _ => "",
        };

    /// <summary>Optional delay (0..15000 ms) before the simulated handler runs; 0 means immediately.</summary>
    public static int SimulateDoubleClickDelayMs { get; } =
        int.TryParse(Environment.GetEnvironmentVariable(SimulateDoubleClickDelayVariable), out var d) && d >= 0 && d <= 15000 ? d : 0;

    private static bool IsEnabled(string variable) =>
        string.Equals(Environment.GetEnvironmentVariable(variable), "1", StringComparison.Ordinal);
}
