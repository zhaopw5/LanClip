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

    /// <summary>Default data for an installed copy: %LOCALAPPDATA%\LanClip\data (unlabeled / Medium).</summary>
    public static string InstalledDataDir =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LanClip", "data");

    /// <summary>
    /// Explicit --data-dir always wins. Otherwise:
    /// - an installed copy (lanclip-installed.flag beside LanClip.exe) uses %LOCALAPPDATA%\LanClip\data,
    ///   so double-click, shortcuts and the Run-key autostart all resolve the same Medium-labeled data;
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
