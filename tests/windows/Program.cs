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

// Phase 05-R4: safe portable writability probe. Uses random names + FileMode.CreateNew; existing
// .write-test sentinel must never be touched; failures classified; only own file cleaned up.
var probeRoot = Path.Combine(AppContext.BaseDirectory, "probe-tests-" + Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(probeRoot);
try
{
    var normalDir = Path.Combine(probeRoot, "normal");
    var ok = AppPaths.ProbeWritableDirectory(normalDir, out var probeError);
    Check("Probe: normal writable directory succeeds", ok && probeError.Length == 0, probeError);
    Check("Probe: normal probe leaves no files", Directory.Exists(normalDir) && !Directory.EnumerateFileSystemEntries(normalDir).Any());

    var sentinel = Path.Combine(normalDir, ".write-test");
    File.WriteAllText(sentinel, "sentinel-content-do-not-touch");
    var sentinelHash = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(File.ReadAllBytes(sentinel)));
    ok = AppPaths.ProbeWritableDirectory(normalDir, out probeError);
    var sentinelUnchanged = File.Exists(sentinel)
        && Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(File.ReadAllBytes(sentinel))) == sentinelHash
        && File.ReadAllText(sentinel) == "sentinel-content-do-not-touch";
    Check("Probe: existing .write-test sentinel preserved (content + SHA-256)", ok && sentinelUnchanged);
    Check("Probe: sentinel directory contains no residual probe file", Directory.EnumerateFileSystemEntries(normalDir).Select(Path.GetFileName).SequenceEqual(new[] { ".write-test" }));

    // Name collision with existing sentinel: skip it, choose another name, never delete it.
    var collisionCalls = 0;
    var collisionSuffix = ".lanclip-write-probe-collision-" + Guid.NewGuid().ToString("N");
    var collisionHooks = new AppPaths.WritableProbeHooks
    {
        FileNameFactory = _ => { collisionCalls++; return collisionCalls == 1 ? ".write-test" : collisionSuffix; },
    };
    ok = AppPaths.ProbeWritableDirectory(normalDir, out probeError, collisionHooks);
    Check("Probe: name collision retries safely and succeeds", ok && collisionCalls >= 2, probeError);
    Check("Probe: collision did not touch sentinel or leave probe", sentinelUnchanged
        && File.Exists(sentinel) && File.ReadAllText(sentinel) == "sentinel-content-do-not-touch"
        && !File.Exists(Path.Combine(normalDir, collisionSuffix)));

    // All names collide with an existing file: fail without deleting it.
    var allCollideHooks = new AppPaths.WritableProbeHooks { FileNameFactory = _ => ".write-test" };
    ok = AppPaths.ProbeWritableDirectory(normalDir, out probeError, allCollideHooks);
    Check("Probe: all-attempt name collisions fail without deleting existing file",
        !ok && probeError.Contains("unique probe file") && probeError.Contains("collisions")
        && File.Exists(sentinel) && File.ReadAllText(sentinel) == "sentinel-content-do-not-touch");

    // Directory cannot be created because a regular file occupies that path.
    var blockedPath = Path.Combine(probeRoot, "blocked-as-file");
    File.WriteAllText(blockedPath, "blocking-file");
    ok = AppPaths.ProbeWritableDirectory(blockedPath, out probeError);
    Check("Probe: directory cannot be created is classified and blocking file untouched",
        !ok && probeError.Contains("directory cannot be created") && File.ReadAllText(blockedPath) == "blocking-file");

    // Create failure must not delete an existing same-named file (and must not call delete hook).
    var createFailDir = Path.Combine(probeRoot, "create-fail");
    Directory.CreateDirectory(createFailDir);
    var existingSameName = Path.Combine(createFailDir, "same-name.bin");
    File.WriteAllText(existingSameName, "existing-must-survive");
    var deleteHookCalled = false;
    var createFailHooks = new AppPaths.WritableProbeHooks
    {
        FileNameFactory = _ => "same-name.bin",
        CreateFile = _ => throw new UnauthorizedAccessException("injected create failure"),
        Delete = _ => { deleteHookCalled = true; },
    };
    ok = AppPaths.ProbeWritableDirectory(createFailDir, out probeError, createFailHooks);
    Check("Probe: create failure classified; same-named existing file untouched and delete hook not called",
        !ok && probeError.Contains("cannot create probe file") && !deleteHookCalled
        && File.ReadAllText(existingSameName) == "existing-must-survive");

    // Write exception: classification + own probe cleaned up + handle released.
    var writeFailDir = Path.Combine(probeRoot, "write-fail");
    var writeFailHooks = new AppPaths.WritableProbeHooks
    {
        FileNameFactory = _ => "probe-write-fail.bin",
        Write = _ => throw new InvalidOperationException("injected write failure"),
    };
    ok = AppPaths.ProbeWritableDirectory(writeFailDir, out probeError, writeFailHooks);
    Check("Probe: write failure classified and own probe removed",
        !ok && probeError.Contains("probe write failed") && !File.Exists(Path.Combine(writeFailDir, "probe-write-fail.bin")),
        probeError);

    // Cleanup failure: classified; handle released (file can be deleted by the caller afterwards).
    var cleanFailDir = Path.Combine(probeRoot, "clean-fail");
    var cleanFailPath = Path.Combine(cleanFailDir, "probe-clean-fail.bin");
    var cleanupFailHooks = new AppPaths.WritableProbeHooks
    {
        FileNameFactory = _ => "probe-clean-fail.bin",
        Delete = _ => throw new IOException("injected cleanup failure"),
    };
    ok = AppPaths.ProbeWritableDirectory(cleanFailDir, out probeError, cleanupFailHooks);
    var cleanupFileStillThere = File.Exists(cleanFailPath);
    var cleanupFileDeletable = false;
    try { if (cleanupFileStillThere) { File.Delete(cleanFailPath); } cleanupFileDeletable = !File.Exists(cleanFailPath); } catch { }
    Check("Probe: cleanup failure classified; probe file is deletable (handle released)",
        !ok && probeError.Contains("probe cleanup failed") && cleanupFileStillThere && cleanupFileDeletable, probeError);

    // Success with a fixed name: file removed and handle released (re-create with CreateNew succeeds).
    var releaseDir = Path.Combine(probeRoot, "release");
    var releaseName = "probe-handle.bin";
    ok = AppPaths.ProbeWritableDirectory(releaseDir, out probeError, new AppPaths.WritableProbeHooks { FileNameFactory = _ => releaseName });
    var handleReleased = false;
    if (ok)
    {
        try
        {
            using (var fs = new FileStream(Path.Combine(releaseDir, releaseName), FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                fs.WriteByte(2);
            }
            handleReleased = true;
            File.Delete(Path.Combine(releaseDir, releaseName));
        }
        catch { }
    }
    Check("Probe: success removes own file and releases the handle", ok && handleReleased, probeError);

    // Consecutive probes: no residue.
    var seqDir = Path.Combine(probeRoot, "sequential");
    var seqOk = 0;
    for (var i = 0; i < 20; i++) { if (AppPaths.ProbeWritableDirectory(seqDir, out _)) seqOk++; }
    Check("Probe: 20 consecutive probes succeed with no residue", seqOk == 20 && !Directory.EnumerateFiles(seqDir).Any());

    // Concurrent probes: unique names, all succeed, no residue.
    var concDir = Path.Combine(probeRoot, "concurrent");
    var concOk = 0;
    Parallel.For(0, 16, i => { if (AppPaths.ProbeWritableDirectory(concDir, out var concurrentError)) Interlocked.Increment(ref concOk); });
    Check("Probe: 16 concurrent probes succeed with no residue", concOk == 16 && !Directory.EnumerateFiles(concDir).Any(), $"concOk={concOk}");
}
finally
{
    try { Directory.Delete(probeRoot, recursive: true); } catch { }
}


// Phase 07 image-open target: only existing PNG/JPEG inside this app's media directory can be opened.
var imageOpenRoot = Path.Combine(AppContext.BaseDirectory, "image-open-tests-" + Guid.NewGuid().ToString("N"));
try
{
    var mediaDir = Path.Combine(imageOpenRoot, "media");
    Directory.CreateDirectory(mediaDir);
    var png = Path.Combine(mediaDir, "c_image.png");
    var jpg = Path.Combine(mediaDir, "c_image.jpg");
    File.WriteAllBytes(png, new byte[] { 1, 2, 3 });
    File.WriteAllBytes(jpg, new byte[] { 4, 5, 6 });
    var outside = Path.Combine(imageOpenRoot, "outside.png");
    File.WriteAllBytes(outside, new byte[] { 7, 8, 9 });

    var st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", png, out var resolved);
    Check("ImageOpen: existing PNG inside media dir resolves", st == ImageOpenTargetStatus.Ok && resolved == Path.GetFullPath(png), st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/jpeg", jpg, out resolved);
    Check("ImageOpen: existing JPEG inside media dir resolves", st == ImageOpenTargetStatus.Ok && resolved == Path.GetFullPath(jpg), st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, false, null, null, out resolved);
    Check("ImageOpen: text clip is not an image target", st == ImageOpenTargetStatus.NotImage && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/gif", png, out resolved);
    Check("ImageOpen: unsupported image MIME is refused", st == ImageOpenTargetStatus.NotImage && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", Path.Combine(mediaDir, "missing.png"), out resolved);
    Check("ImageOpen: missing file inside media dir is Missing", st == ImageOpenTargetStatus.Missing && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", outside, out resolved);
    Check("ImageOpen: file outside media dir is refused", st == ImageOpenTargetStatus.OutsideMediaDirectory && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", Path.Combine(mediaDir, "..", "outside.png"), out resolved);
    Check("ImageOpen: traversal (..) outside media dir is refused", st == ImageOpenTargetStatus.OutsideMediaDirectory && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", Path.Combine(mediaDir, "sub", "..", "c_image.png"), out resolved);
    Check("ImageOpen: normalized path still inside media dir resolves", st == ImageOpenTargetStatus.Ok && resolved == Path.GetFullPath(png), st.ToString());
    var mediaSubDir = Path.Combine(mediaDir, "subdir");
    Directory.CreateDirectory(mediaSubDir);
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", mediaSubDir, out resolved);
    Check("ImageOpen: directory is not an openable image file", st == ImageOpenTargetStatus.Missing && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", mediaDir + "\\bad\0.png", out resolved);
    Check("ImageOpen: invalid path is refused safely", st == ImageOpenTargetStatus.InvalidPath && resolved is null, st.ToString());
    st = ImageOpenTarget.Resolve(mediaDir, true, "image/png", null, out resolved);
    Check("ImageOpen: null candidate is Missing", st == ImageOpenTargetStatus.Missing && resolved is null, st.ToString());
}
finally
{
    try { Directory.Delete(imageOpenRoot, recursive: true); } catch { }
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
