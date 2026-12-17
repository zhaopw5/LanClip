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

    /// <summary>
    /// Portable by default: data lives in a "data" folder beside LanClip.exe (so logs are easy to find).
    /// If that folder is not writable (e.g. installed under Program Files), fall back to %LOCALAPPDATA%\LanClip\data.
    /// </summary>
    public static string DefaultDataDir
    {
        get
        {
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
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LanClip", "data");
            }
        }
    }
}
