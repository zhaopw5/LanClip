namespace LanClip.Core;

public sealed class AppSettings
{
    public string Language { get; set; } = "zh";
    public int Port { get; set; } = 8765;
    public string ServerName { get; set; } = Environment.MachineName;
    public bool AutoStart { get; set; }
    public string? SelectedHost { get; set; }

    public AppSettings Clone() => (AppSettings)MemberwiseClone();

    public AppSettings Normalized()
    {
        var copy = Clone();
        if (copy.Port < 1024 || copy.Port > 65535) copy.Port = 8765;
        copy.ServerName = Logs.Clean(copy.ServerName, 32);
        if (string.IsNullOrWhiteSpace(copy.ServerName)) copy.ServerName = Logs.Clean(Environment.MachineName, 32);
        if (string.IsNullOrWhiteSpace(copy.Language)) copy.Language = "zh";
        return copy;
    }
}

public sealed class SettingsStore
{
    private static readonly System.Text.Json.JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = System.Text.Json.JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = System.Text.Json.JsonCommentHandling.Skip,
        AllowTrailingCommas = true,
    };

    private readonly AppPaths _paths;
    public AppSettings Current { get; private set; }

    public SettingsStore(AppPaths paths)
    {
        _paths = paths;
        Current = LoadInternal();
    }

    private AppSettings LoadInternal()
    {
        try
        {
            if (File.Exists(_paths.SettingsFile))
            {
                var json = File.ReadAllText(_paths.SettingsFile);
                var loaded = System.Text.Json.JsonSerializer.Deserialize<AppSettings>(json, JsonOptions);
                if (loaded is not null)
                {
                    Logs.App.Info("settings loaded");
                    return loaded.Normalized();
                }
            }
        }
        catch (Exception ex)
        {
            Logs.App.Error($"settings load failed, using defaults: {ex.GetType().Name}: {ex.Message}");
            try
            {
                File.Copy(_paths.SettingsFile, _paths.SettingsFile + ".broken", overwrite: true);
            }
            catch
            {
                // Best effort only.
            }
        }

        return new AppSettings().Normalized();
    }

    public void Save(AppSettings settings)
    {
        var normalized = settings.Normalized();
        Current = normalized;
        SaveInternal(normalized);
    }

    public void SaveCurrent() => SaveInternal(Current);

    private void SaveInternal(AppSettings settings)
    {
        try
        {
            Directory.CreateDirectory(_paths.DataDir);
            var json = System.Text.Json.JsonSerializer.Serialize(settings, JsonOptions);
            var temp = _paths.SettingsFile + ".tmp";
            File.WriteAllText(temp, json, new System.Text.UTF8Encoding(false));
            File.Move(temp, _paths.SettingsFile, overwrite: true);
        }
        catch (Exception ex)
        {
            Logs.App.Error($"settings save failed: {ex.GetType().Name}: {ex.Message}");
        }
    }
}
