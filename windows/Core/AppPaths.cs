namespace LanClip.Core;

public sealed class LaunchOptions
{
    public string? DataDir { get; set; }
    public int? Port { get; set; }
    public bool Minimized { get; set; }
    public bool NoElevate { get; set; }

    public static LaunchOptions Parse(string[] args)
    {
        var options = new LaunchOptions();
        for (var i = 0; i < args.Length; i++)
        {
            switch (args[i])
            {
                case "--data-dir" when i + 1 < args.Length:
                    options.DataDir = args[++i];
                    break;
                case "--port" when i + 1 < args.Length && int.TryParse(args[++i], out var port):
                    options.Port = port;
                    break;
                case "--minimized":
                    options.Minimized = true;
                    break;
                case "--no-elevate":
                    options.NoElevate = true;
                    break;
            }
        }
        return options;
    }
}

public sealed class AppPaths
{
    /// <summary>Written by scripts\install-windows.ps1 into the installed program directory.</summary>
    public const string InstalledMarkerFileName = "lanclip-installed.flag";

    public string DataDir { get; }
    public string LogsDir => Path.Combine(DataDir, "logs");
    public string MediaDir => Path.Combine(DataDir, "media");
    public string HistoryFile => Path.Combine(DataDir, "history.json");
    public string DevicesFile => Path.Combine(DataDir, "devices.json");
    public string SettingsFile => Path.Combine(DataDir, "settings.json");
    public string SeqFile => Path.Combine(DataDir, "seq.txt");

    public AppPaths(string dataDir)
    {
        DataDir = Path.GetFullPath(dataDir);
        Directory.CreateDirectory(DataDir);
        Directory.CreateDirectory(LogsDir);
        Directory.CreateDirectory(MediaDir);
    }

    /// <summary>True only for the copy installed under the user's normal LocalAppData location.</summary>
    public static bool IsInstalledLayout =>
        File.Exists(Path.Combine(AppContext.BaseDirectory, InstalledMarkerFileName));

    /// <summary>
    /// Last installed-marker resolution error (null when missing/legacy/valid). The app logs this
    /// after Logs.Init so a damaged/unreadable marker is never silently swallowed; resolution falls
    /// back to the standard LocalAppData data directory. Phase 05-R.
    /// </summary>
    public static string? InstalledDataDirError { get; private set; }

    /// <summary>
    /// Default data for an installed copy. New installer markers contain "data-dir=<absolute path>"
    /// so the installer's DataDir (default or custom) is also what double-click, shortcuts and the
    /// Run-key autostart use. Legacy markers without that line fall back to %LOCALAPPDATA%\LanClip\data.
    /// </summary>
    public static string InstalledDataDir =>
        ResolveInstalledDataDir(
            Path.Combine(AppContext.BaseDirectory, InstalledMarkerFileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LanClip", "data"));

    /// <summary>
    /// Reads the installed marker with the same semantics as scripts/installed-marker.ps1:
    /// - missing marker / legacy marker (no data-dir) -> fallback, no error;
    /// - format=2 (or any marker with data-dir) -> fully-qualified data-dir required (drive roots,
    ///   relative/empty values, duplicate conflicting values, format=2 without data-dir, malformed
    ///   lines, unreadable markers are errors);
    /// - on error the fallback is used AND InstalledDataDirError is set (logged by Program.Main),
    ///   so a damaged marker can never silently redirect or silently lose the configured path.
    /// Pure helper (testable without touching the real installed layout).
    /// </summary>
    public static string ResolveInstalledDataDir(string markerPath, string fallback)
    {
        InstalledDataDirError = null;
        if (Directory.Exists(markerPath))
        {
            InstalledDataDirError = $"installed marker path is a directory, not a file: {markerPath}";
            return fallback;
        }
        if (!File.Exists(markerPath)) return fallback;

        string[] lines;
        try
        {
            lines = File.ReadAllLines(markerPath);
        }
        catch (Exception ex)
        {
            InstalledDataDirError = $"cannot read installed marker '{markerPath}': {ex.Message}";
            return fallback;
        }

        var formatValue = 0;
        var hasFormat = false;
        var dataValues = new List<string>();
        for (var i = 0; i < lines.Length; i++)
        {
            var line = lines[i].Trim();
            if (line.Length == 0 || line.StartsWith('#')) continue;
            var eq = line.IndexOf('=');
            if (eq <= 0)
            {
                InstalledDataDirError = $"malformed installed marker line {i + 1} in '{markerPath}' (expected key=value)";
                return fallback;
            }
            var key = line.Substring(0, eq).Trim();
            var value = line.Substring(eq + 1).Trim();
            if (key.Equals("format", StringComparison.OrdinalIgnoreCase))
            {
                if (value.Length == 0 || !value.All(char.IsDigit) || !int.TryParse(value, out formatValue) || formatValue < 1 || formatValue > 2)
                {
                    InstalledDataDirError = $"invalid/unsupported format '{value}' on line {i + 1} in '{markerPath}'";
                    return fallback;
                }
                hasFormat = true;
            }
            else if (key.Equals("data-dir", StringComparison.OrdinalIgnoreCase))
            {
                dataValues.Add(value);
            }
            // installed-at/source and unknown keys are informational/future fields; ignored here.
        }

        if (dataValues.Count > 0)
        {
            var normalized = new List<string>();
            foreach (var raw in dataValues)
            {
                var candidate = raw.Trim().Trim('"');
                if (candidate.Length == 0 || !Path.IsPathFullyQualified(candidate) || string.Equals(candidate, Path.GetPathRoot(candidate), StringComparison.OrdinalIgnoreCase))
                {
                    InstalledDataDirError = $"invalid data-dir '{candidate}' in '{markerPath}' (must be a fully-qualified non-root path)";
                    return fallback;
                }
                try
                {
                    var full = Path.GetFullPath(candidate).TrimEnd('\\');
                    if (full.Length == 0 || string.Equals(full, (Path.GetPathRoot(full) ?? "").TrimEnd('\\'), StringComparison.OrdinalIgnoreCase))
                    {
                        InstalledDataDirError = $"invalid data-dir '{candidate}' in '{markerPath}' (drive root is not a data directory)";
                        return fallback;
                    }
                    normalized.Add(full);
                }
                catch (Exception ex)
                {
                    InstalledDataDirError = $"invalid data-dir '{candidate}' in '{markerPath}': {ex.Message}";
                    return fallback;
                }
            }
            var distinct = normalized.Distinct(StringComparer.OrdinalIgnoreCase).ToList();
            if (distinct.Count > 1)
            {
                InstalledDataDirError = $"conflicting data-dir values in '{markerPath}'";
                return fallback;
            }
            return distinct[0];
        }
        if (hasFormat && formatValue >= 2)
        {
            InstalledDataDirError = $"format=2 installed marker is missing data-dir: {markerPath}";
            return fallback;
        }
        // Legacy marker (installed-at/source only): fallback is expected, not an error.
        return fallback;
    }

    /// <summary>
    /// Explicit --data-dir always wins. Otherwise:
    /// - an installed copy (lanclip-installed.flag beside LanClip.exe) uses the "data-dir=" recorded
    ///   by scripts\install-windows.ps1 (default %LOCALAPPDATA%\LanClip\data), so double-click,
    ///   shortcuts and the Run-key autostart all resolve the same Medium-labeled data, including a
    ///   custom installer -DataDir;
    /// - a portable copy (e.g. dist\LanClip-win-x64 or a test directory) keeps data in "data" beside
    ///   LanClip.exe, preserving the portable layout (falls back to LocalAppData if not writable).
    /// </summary>
    public static string DefaultDataDir
    {
        get
        {
            PortableDataDirProbeError = null;
            if (IsInstalledLayout)
            {
                return InstalledDataDir;
            }
            var portable = Path.Combine(AppContext.BaseDirectory, "data");
            if (ProbeWritableDirectory(portable, out var probeError))
            {
                return portable;
            }
            PortableDataDirProbeError = $"portable data directory is not writable ({portable}): {probeError}; falling back";
            var testFallbackRoot = Environment.GetEnvironmentVariable("LANCLIP_TEST_FALLBACK_LOCALAPPDATA");
            if (!string.IsNullOrWhiteSpace(testFallbackRoot))
            {
                // Test-only isolation hook for the fallback branch (never set in normal use).
                return Path.Combine(testFallbackRoot, "LanClip", "data");
            }
            return InstalledDataDir;
        }
    }

    /// <summary>Last portable data-dir probe failure (null when the portable directory works). Phase 05-R4.</summary>
    public static string? PortableDataDirProbeError { get; private set; }

    /// <summary>
    /// Test-injectable operations for <see cref="ProbeWritableDirectory"/>; production callers pass null.
    /// </summary>
    public sealed class WritableProbeHooks
    {
        /// <summary>Returns only a file name (not a path) inside the probe directory.</summary>
        public Func<string, string>? FileNameFactory { get; set; }
        /// <summary>Creates a new file; the default uses FileMode.CreateNew (never overwrites).</summary>
        public Func<string, FileStream>? CreateFile { get; set; }
        public Action<FileStream>? Write { get; set; }
        public Action<string>? Delete { get; set; }
    }

    /// <summary>
    /// Phase 05-R4: safe writability probe. Uses a random probe name and FileMode.CreateNew so an
    /// existing .write-test (or any existing file) can never be overwritten or deleted. Only a file
    /// this call successfully created is removed; a failed create never deletes a same-named existing
    /// file. Errors are classified: directory cannot be created / probe file cannot be created /
    /// probe write failed / handle release failed / probe cleanup failed. Pure helper testable with
    /// <see cref="WritableProbeHooks"/>; production uses real file operations.
    /// </summary>
    public static bool ProbeWritableDirectory(string directory, out string error, WritableProbeHooks? hooks = null)
    {
        error = string.Empty;
        try
        {
            Directory.CreateDirectory(directory);
        }
        catch (Exception ex)
        {
            error = $"directory cannot be created: {ex.GetType().Name}: {ex.Message}";
            return false;
        }

        const int maxAttempts = 8;
        for (var attempt = 0; attempt < maxAttempts; attempt++)
        {
            var fileName = hooks?.FileNameFactory?.Invoke(directory)
                ?? (".lanclip-write-probe-" + Guid.NewGuid().ToString("N") + "-" + Environment.ProcessId + "-" + attempt);
            if (string.IsNullOrWhiteSpace(fileName)
                || fileName.IndexOfAny(new[] { Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar }) >= 0
                || Path.IsPathRooted(fileName))
            {
                error = "invalid probe filename";
                return false;
            }
            var probePath = Path.Combine(directory, fileName);
            FileStream? stream = null;
            try
            {
                stream = hooks?.CreateFile is not null
                    ? hooks.CreateFile(probePath)
                    : new FileStream(probePath, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            }
            catch (IOException) when (File.Exists(probePath))
            {
                // Name collision with an existing file: never touch/delete it; try another random name.
                continue;
            }
            catch (Exception ex)
            {
                error = $"cannot create probe file: {ex.GetType().Name}: {ex.Message}";
                return false;
            }

            // From here on, probePath is a file this call created. Clean up only this path.
            var writeError = string.Empty;
            try
            {
                if (hooks?.Write is not null) hooks.Write(stream);
                else
                {
                    stream.WriteByte(1);
                    stream.Flush();
                }
            }
            catch (Exception ex)
            {
                writeError = $"probe write failed: {ex.GetType().Name}: {ex.Message}";
            }
            try
            {
                stream.Dispose();
                stream = null;
            }
            catch (Exception ex)
            {
                writeError = (writeError.Length > 0 ? writeError + "; " : "") + $"probe handle release failed: {ex.GetType().Name}: {ex.Message}";
            }
            finally
            {
                if (stream is not null) { try { stream.Dispose(); } catch { /* best effort; reported above */ } }
            }

            var cleanupError = string.Empty;
            try
            {
                if (hooks?.Delete is not null) hooks.Delete(probePath);
                else File.Delete(probePath);
            }
            catch (Exception ex)
            {
                cleanupError = $"probe cleanup failed: {ex.GetType().Name}: {ex.Message}";
            }

            if (writeError.Length > 0 || cleanupError.Length > 0)
            {
                error = string.Join("; ", new[] { writeError, cleanupError }.Where(x => x.Length > 0));
                return false;
            }
            return true;
        }

        error = $"could not create a unique probe file after {maxAttempts} attempts (name collisions)";
        return false;
    }
}
