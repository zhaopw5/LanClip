using LanClip.Core;

namespace LanClip.App;

/// <summary>
/// Shared application services used by every module and by the shell: data paths, settings,
/// paired-device directory, pairing codes, clipboard history and logging (through <see cref="Logs"/>).
/// Shared does not reference any module; modules do not reference each other.
/// </summary>
public sealed class SharedServices
{
    /// <summary>A device is shown as online when it authenticated within this window (v1 polling rhythm).</summary>
    public const double OnlineWindowSeconds = 35;

    public LaunchOptions Options { get; }
    public AppPaths Paths { get; }
    public SettingsStore Settings { get; }
    public DeviceStore Devices { get; }
    public PairingService Pairing { get; }
    public HistoryStore History { get; }

    public AppSettings Current => Settings.Current;
    public string DataDir => Paths.DataDir;
    public int Port => Settings.Current.Port;
    public string ServerName => Settings.Current.ServerName;

    public SharedServices(LaunchOptions options, AppPaths paths, SettingsStore settings)
    {
        Options = options;
        Paths = paths;
        Settings = settings;
        Devices = new DeviceStore(paths);
        Pairing = new PairingService();
        History = new HistoryStore(paths);
    }

    /// <summary>
    /// Real device views. When the legacy clipboard host is not running nothing can be online;
    /// the offline history stays available locally.
    /// </summary>
    public List<DeviceView> GetDeviceViews(bool hostRunning)
    {
        var views = Devices.GetViews(TimeSpan.FromSeconds(OnlineWindowSeconds));
        return hostRunning ? views : views.Select(v => v with { IsOnline = false }).ToList();
    }

    public List<DeviceView> GetDeviceViews() => GetDeviceViews(true);
}
