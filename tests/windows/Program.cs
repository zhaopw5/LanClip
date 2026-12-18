using LanClip.Core;

// Plain executable test harness (no test-framework packages needed). Exit code 0 = all passed.
var failures = new List<string>();
var passed = 0;

void Check(string name, bool condition, string detail = "")
{
    if (condition)
    {
        passed++;
        Console.WriteLine($"PASS {name}");
    }
    else
    {
        failures.Add(name + (detail.Length > 0 ? $" ({detail})" : ""));
        Console.WriteLine($"FAIL {name} {detail}");
    }
}

// Required RID baselines and range decoding (4096 Low, 8192 Medium, 8448 Medium-in-range, 12288 High).
Check("RID 4096 decodes as Low", IntegrityRid.LevelName(4096) == "Low", IntegrityRid.Describe(4096));
Check("RID 8192 decodes as Medium", IntegrityRid.LevelName(8192) == "Medium", IntegrityRid.Describe(8192));
Check("RID 8448 (0x2100) decodes as Medium by range", IntegrityRid.LevelName(8448) == "Medium", IntegrityRid.Describe(8448));
Check("RID 12288 decodes as High", IntegrityRid.LevelName(12288) == "High", IntegrityRid.Describe(12288));
Check("Describe keeps the raw RID", IntegrityRid.Describe(8448).Contains("0x2100") && IntegrityRid.Describe(8448).Contains("8448"), IntegrityRid.Describe(8448));
Check("Unknown -1 decodes as unknown", IntegrityRid.LevelName(-1) == "unknown" && IntegrityRid.Describe(-1) == "unknown");
Check("0 decodes as Untrusted", IntegrityRid.LevelName(0) == "Untrusted");
Check("16384 decodes as System", IntegrityRid.LevelName(16384) == "System");
Check("20480+ decodes as Protected+", IntegrityRid.LevelName(20480) == "Protected+");

// Comparisons: lower fails; equal and higher do not; unknown never counts as below.
Check("Low 4096 is below Medium 8192", IntegrityRid.IsBelow(4096, 8192));
Check("Medium 8192 equals Medium 8192 -> not below", !IntegrityRid.IsBelow(8192, 8192));
Check("Equal in-range 8448 == 8448 -> not below", !IntegrityRid.IsBelow(8448, 8448));
Check("High 12288 is not below Medium 8192", !IntegrityRid.IsBelow(12288, 8192));
Check("Medium 8192 is below High 12288", IntegrityRid.IsBelow(8192, 12288));
Check("Query failure (self -1) is not below", !IntegrityRid.IsBelow(-1, 8192));
Check("Query failure (taskbar -1) is not below", !IntegrityRid.IsBelow(8192, -1));

var equal = new TrayIntegrityReport(true, 8192, true, 8192, 10636, "Ok");
Check("Report equal: known, not below, permission sufficient", equal.IsKnown && equal.IsBelowTaskbar == false && equal.PermissionSufficient);
Check("Report equal summary keeps raw RIDs", equal.Summary.Contains("self=Medium (0x2000, 8192)") && equal.Summary.Contains("taskbar=Medium (0x2000, 8192)"), equal.Summary);

var below = new TrayIntegrityReport(true, 4096, true, 8192, 10636, "Ok");
Check("Report Low vs Medium: below, not sufficient", below.IsKnown && below.IsBelowTaskbar == true && !below.PermissionSufficient);

var selfUnknown = new TrayIntegrityReport(false, -1, true, 8192, 10636, "SelfUnknown", "token unavailable");
Check("Self query failure: unknown, not below, not sufficient, status preserved",
    !selfUnknown.IsKnown && selfUnknown.IsBelowTaskbar is null && !selfUnknown.PermissionSufficient && selfUnknown.Status == "SelfUnknown");
var taskbarUnknown = new TrayIntegrityReport(true, 8192, false, -1, 10636, "TaskbarTokenUnknown", "token unavailable");
Check("Taskbar query failure: unknown, not below, not sufficient, status preserved",
    !taskbarUnknown.IsKnown && taskbarUnknown.IsBelowTaskbar is null && !taskbarUnknown.PermissionSufficient && taskbarUnknown.Status == "TaskbarTokenUnknown");
var missing = new TrayIntegrityReport(true, 8192, false, -1, 0, "TaskbarWindowMissing", "FindWindow returned 0");
Check("Taskbar missing: unknown taskbar PID preserved, not sufficient",
    !missing.IsKnown && missing.TaskbarPid == 0 && missing.Status == "TaskbarWindowMissing" && !missing.PermissionSufficient);

// Installed-marker data-dir resolution (installer custom -DataDir must apply to double-click,
// shortcuts and autostart; legacy/invalid markers fall back to %LOCALAPPDATA%\LanClip\data).
// The test executable inherits the Low label from the project tree, so use its own isolated
// directory (writable at the same integrity) instead of LocalAppData/Temp.
var markerRoot = Path.Combine(AppContext.BaseDirectory, "marker-tests-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(markerRoot);
try
{
    var fallback = Path.Combine(markerRoot, "fallback-data");
    var custom = Path.Combine(markerRoot, "custom-data");
    var marker2 = Path.Combine(markerRoot, "lanclip-installed.flag");
    File.WriteAllText(marker2, $"format=2\ninstalled-at=20261218-000000\nsource=C:\\build\ndata-dir={custom}\n");
    Check("Installed marker data-dir is used (custom DataDir)", AppPaths.ResolveInstalledDataDir(marker2, fallback) == custom);
    Check("Valid installed marker records no resolution error", AppPaths.InstalledDataDirError is null);
    var customWithSpace = Path.Combine(markerRoot, "custom data dir");
    File.WriteAllText(marker2, $"format=2\ndata-dir=\"{customWithSpace}\"\n");
    Check("Quoted data-dir with spaces is accepted", AppPaths.ResolveInstalledDataDir(marker2, fallback) == customWithSpace && AppPaths.InstalledDataDirError is null);
    File.WriteAllText(marker2, "installed-at=20261217-000000\nsource=C:\\old-build\n");
    Check("Legacy installed marker (no data-dir) falls back", AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback);
    Check("Legacy installed marker is not an error", AppPaths.InstalledDataDirError is null);
    File.WriteAllText(marker2, "format=2\ndata-dir=relative\\data\n");
    Check("Relative data-dir is rejected, falls back, and is reported (not silent)",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    File.WriteAllText(marker2, "format=2\ndata-dir=\n");
    Check("Empty data-dir is rejected, falls back, and is reported",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    Check("Missing marker falls back", AppPaths.ResolveInstalledDataDir(Path.Combine(markerRoot, "missing.flag"), fallback) == fallback);
    Check("Missing marker is not an error", AppPaths.InstalledDataDirError is null);
    File.WriteAllText(marker2, "format=2\ninstalled-at=20261218-000000\n");
    Check("format=2 without data-dir falls back and reports an error",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    File.WriteAllText(marker2, "format=2\nthis is not key value\ndata-dir=" + custom + "\n");
    Check("Malformed marker line falls back and reports an error",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    File.WriteAllText(marker2, $"format=2\ndata-dir={custom}\ndata-dir={Path.Combine(markerRoot, "other-data")}\n");
    Check("Conflicting data-dir values fall back and report an error",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    File.WriteAllText(marker2, "format=3\ndata-dir=" + custom + "\n");
    Check("Unsupported future marker format falls back and reports an error",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    File.WriteAllText(marker2, "format=2\ndata-dir=C:\\\n");
    Check("Drive-root data-dir is rejected, falls back, and reports an error",
        AppPaths.ResolveInstalledDataDir(marker2, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    var markerDir = Path.Combine(markerRoot, "marker-is-a-directory.flag");
    Directory.CreateDirectory(markerDir);
    Check("Directory in place of marker falls back and reports an error",
        AppPaths.ResolveInstalledDataDir(markerDir, fallback) == fallback && AppPaths.InstalledDataDirError is not null);
    // Legacy marker containing data-dir (no format line) is accepted so hand-authored/old-format
    // markers do not lose their configured directory.
    File.WriteAllText(marker2, "installed-at=20261217-000000\ndata-dir=" + custom + "\n");
    Check("Data-dir without format line is accepted", AppPaths.ResolveInstalledDataDir(marker2, fallback) == custom && AppPaths.InstalledDataDirError is null);
}
finally
{
    try { Directory.Delete(markerRoot, recursive: true); } catch { }
}

Console.WriteLine();
if (failures.Count > 0)
{
    Console.WriteLine($"FAILED: {failures.Count} failure(s), {passed} passed");
    foreach (var f in failures) Console.WriteLine("  - " + f);
    return 1;
}
Console.WriteLine($"OK: {passed} checks passed");
return 0;
