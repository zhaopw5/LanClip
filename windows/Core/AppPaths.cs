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
    /// Default data for an installed copy. New installer markers contain "data-dir=<absolute path>"
    /// so the installer's DataDir (default or custom) is also what double-click, shortcuts and the
    /// Run-key autostart use. Legacy markers without that line fall back to %LOCALAPPDATA%\LanClip\data.
    /// </summary>
    public static string InstalledDataDir =>
        ResolveInstalledDataDir(
            Path.Combine(AppContext.BaseDirectory, InstalledMarkerFileName),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LanClip", "data"));

    /// <summary>
    /// Reads "data-dir=..." from an installed marker. Only a fully-qualified path is accepted;
    /// missing/invalid/relative values fall back so a damaged marker cannot silently redirect data
    /// to a relative path. Pure helper (testable without touching the real installed layout).
    /// </summary>
    public static string ResolveInstalledDataDir(string markerPath, string fallback)
    {
        try
        {
            if (File.Exists(markerPath))
            {
                foreach (var raw in File.ReadLines(markerPath))
                {
                    var line = raw.Trim();
                    if (!line.StartsWith("data-dir=", StringComparison.OrdinalIgnoreCase)) continue;
                    var candidate = line.Substring("data-dir=".Length).Trim().Trim('"');
                    if (candidate.Length > 0 && Path.IsPathFullyQualified(candidate))
                    {
                        return Path.GetFullPath(candidate).TrimEnd('\\');
                    }
                }
            }
        }
        catch
        {
            // Damaged/unreadable marker: use the standard LocalAppData location.
        }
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
            if (IsInstalledLayout)
            {
                return InstalledDataDir;
            }
            var portable = Path.Combine(AppContext.BaseDirectory, "data");
            try
            {
                Directory.CreateDirectory(portable);
                var probe = Path.Combine(portable, ".write-test");
                File.WriteAllText(probe, "ok");
                File.Delete(probe);
                return portable;
            }
            catch
            {
                return InstalledDataDir;
            }
        }
    }
}
