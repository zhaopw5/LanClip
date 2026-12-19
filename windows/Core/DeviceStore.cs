using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace LanClip.Core;

public sealed class DeviceStore
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    private readonly AppPaths _paths;
    private readonly object _gate = new();
    private readonly List<DeviceRecord> _devices = new();
    private readonly Dictionary<string, long> _runtimeSeen = new();

    public DeviceStore(AppPaths paths)
    {
        _paths = paths;
        Load();
    }

    private void Load()
    {
        try
        {
            if (!File.Exists(_paths.DevicesFile)) return;
            var json = File.ReadAllText(_paths.DevicesFile);
            var devices = JsonSerializer.Deserialize<List<DeviceRecord>>(json, JsonOptions);
            if (devices is null) return;
            lock (_gate)
            {
                _devices.AddRange(devices.Where(d => !string.IsNullOrWhiteSpace(d.Id) && !string.IsNullOrWhiteSpace(d.TokenHash)));
            }
            Logs.Server.Info($"devices: loaded {devices.Count} paired devices");
        }
        catch (Exception ex)
        {
            Logs.Server.Error($"devices load failed, starting empty: {ex.GetType().Name}: {ex.Message}");
            try { File.Copy(_paths.DevicesFile, _paths.DevicesFile + ".broken", overwrite: true); } catch { /* best effort */ }
        }
    }

    public (DeviceRecord Device, string Token) Create(string name, string platform)
    {
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        var token = Convert.ToHexString(RandomNumberGenerator.GetBytes(32)).ToLowerInvariant();
        var device = new DeviceRecord
        {
            Id = "d_" + Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant(),
            Name = Logs.Clean(name, 48),
            Platform = Logs.Clean(platform, 24),
            TokenHash = HashToken(token),
            PairedAt = now,
            LastSeenAt = now,
        };
        lock (_gate)
        {
            _devices.Add(device);
            _runtimeSeen[device.Id] = now;
            SaveLocked();
        }
        Logs.Server.Info($"device paired: id={device.Id} name={Logs.SingleLine(device.Name, 48)} platform={device.Platform}; token length=64 (not logged)");
        return (device, token);
    }

    public DeviceRecord? Authenticate(string? token)
    {
        if (string.IsNullOrWhiteSpace(token) || token.Length != 64) return null;
        var normalized = token.Trim().ToLowerInvariant();
        if (!normalized.All(Uri.IsHexDigit)) return null;

        var candidate = Convert.FromHexString(HashToken(normalized));
        DeviceRecord? found = null;
        lock (_gate)
        {
            foreach (var device in _devices)
            {
                byte[] known;
                try
                {
                    known = Convert.FromHexString(device.TokenHash);
                }
                catch
                {
                    continue;
                }
                if (known.Length == candidate.Length && CryptographicOperations.FixedTimeEquals(known, candidate))
                {
                    found = device;
                    break;
                }
            }

            if (found is null) return null;
            found.LastSeenAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            _runtimeSeen[found.Id] = found.LastSeenAt;
            return Clone(found);
        }
    }

    /// <summary>
    /// Revokes a paired device: removes its v1 token hash from devices.json and forgets its runtime
    /// presence. The next request from that phone gets 401 and it must pair again. Clipboard history
    /// and settings are untouched.
    /// </summary>
    public bool Remove(string id)
    {
        if (string.IsNullOrWhiteSpace(id)) return false;
        lock (_gate)
        {
            var removed = _devices.RemoveAll(d => d.Id == id) > 0;
            _runtimeSeen.Remove(id);
            if (removed)
            {
                SaveLocked();
                Logs.Server.Info($"device removed: id={id}; token hash deleted; history untouched");
            }
            return removed;
        }
    }

    public List<DeviceView> GetViews(TimeSpan onlineWindow)
    {
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        lock (_gate)
        {
            return _devices
                .OrderByDescending(d => d.LastSeenAt)
                .Select(d => new DeviceView(
                    d.Id,
                    d.Name,
                    d.Platform,
                    d.PairedAt,
                    d.LastSeenAt,
                    _runtimeSeen.TryGetValue(d.Id, out var seen) && now - seen <= onlineWindow.TotalMilliseconds))
                .ToList();
        }
    }

    public int GetOnlineCount(TimeSpan onlineWindow)
    {
        var now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        lock (_gate)
        {
            return _runtimeSeen.Count(kv => now - kv.Value <= onlineWindow.TotalMilliseconds);
        }
    }

    public void Save()
    {
        lock (_gate)
        {
            SaveLocked();
        }
    }

    private void SaveLocked()
    {
        try
        {
            Directory.CreateDirectory(_paths.DataDir);
            var json = JsonSerializer.Serialize(_devices, JsonOptions);
            var temp = _paths.DevicesFile + ".tmp";
            File.WriteAllText(temp, json, new UTF8Encoding(false));
            File.Move(temp, _paths.DevicesFile, overwrite: true);
        }
        catch (Exception ex)
        {
            Logs.Server.Error($"devices save failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private static DeviceRecord Clone(DeviceRecord d) => new()
    {
        Id = d.Id,
        Name = d.Name,
        Platform = d.Platform,
        TokenHash = d.TokenHash,
        PairedAt = d.PairedAt,
        LastSeenAt = d.LastSeenAt,
    };

    private static string HashToken(string token) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token))).ToLowerInvariant();
}
