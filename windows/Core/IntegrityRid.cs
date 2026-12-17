namespace LanClip.Core;

/// <summary>
/// Windows mandatory integrity RID helpers (Microsoft: Event 4688 / Mandatory Integrity Control).
/// 4096 = Low, 8192 = Medium, 12288 = High. Values inside a range are decoded by range, not by
/// equality; -1 (or any negative value) means the query failed and must not be treated as a level.
/// </summary>
public static class IntegrityRid
{
    public const int Untrusted = 0x0000; // 0
    public const int Low = 0x1000;       // 4096
    public const int Medium = 0x2000;    // 8192
    public const int High = 0x3000;      // 12288
    public const int System = 0x4000;    // 16384
    public const int Protected = 0x5000; // 20480+ (Protected/System+; not used for normal apps)

    public static string LevelName(int rid)
    {
        if (rid < 0) return "unknown";
        if (rid >= Protected) return "Protected+";
        if (rid >= System) return "System";
        if (rid >= High) return "High";
        if (rid >= Medium) return "Medium";
        if (rid >= Low) return "Low";
        return "Untrusted";
    }

    public static string Describe(int rid) => rid < 0 ? "unknown" : $"{LevelName(rid)} (0x{rid:X}, {rid})";

    /// <summary>True only when both RIDs are known and the app's RID is lower than the taskbar's.</summary>
    public static bool IsBelow(int selfRid, int taskbarRid) => selfRid >= 0 && taskbarRid >= 0 && selfRid < taskbarRid;
}

/// <summary>
/// Raw result of comparing this process's token integrity with the Shell_TrayWnd owner's token.
/// Unknown values stay -1 / false so callers can distinguish "not lower" from "could not query".
/// </summary>
public sealed record TrayIntegrityReport(
    bool SelfKnown,
    int SelfRid,
    bool TaskbarKnown,
    int TaskbarRid,
    uint TaskbarPid,
    string Status,
    string Detail = "")
{
    public bool IsKnown => SelfKnown && TaskbarKnown;

    /// <summary>null when either side is unknown; otherwise raw RID comparison.</summary>
    public bool? IsBelowTaskbar => IsKnown ? IntegrityRid.IsBelow(SelfRid, TaskbarRid) : null;

    /// <summary>
    /// True only when both sides were measured and the app is not below the taskbar. This is a
    /// necessary condition for a tray icon, not proof that Windows accepted a registration.
    /// </summary>
    public bool PermissionSufficient => IsKnown && IntegrityRid.IsBelow(SelfRid, TaskbarRid) == false;

    public string SelfLabel => SelfKnown ? IntegrityRid.Describe(SelfRid) : "unknown";
    public string TaskbarLabel => TaskbarKnown ? IntegrityRid.Describe(TaskbarRid) : "unknown";

    public string Summary =>
        $"status={Status}; self={SelfLabel}; taskbar={TaskbarLabel}; taskbarPid={TaskbarPid}; " +
        $"belowTaskbar={(IsBelowTaskbar.HasValue ? IsBelowTaskbar.Value.ToString().ToLowerInvariant() : "unknown")}" +
        (string.IsNullOrEmpty(Detail) ? "" : $"; detail={Detail}");
}
