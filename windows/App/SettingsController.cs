using LanClip.Core;
using LanClip.Services;

namespace LanClip.App;

public sealed record SettingsApplyResult(bool Ok, string? Error, bool PortChanged);

/// <summary>
/// Owns configuration changes: start-on-boot command, clipboard port change (through
/// <see cref="HostSupervisor"/> with rollback to the previous port), language switch and persistence.
/// Dialogs and the shell only render values and call this controller.
/// </summary>
public sealed class SettingsController
{
    private readonly SharedServices _shared;
    private readonly HostSupervisor _host;

    /// <summary>Raised after <see cref="L10n"/> switched language, so the shell can re-localize.</summary>
    public event Action? LanguageChanged;

    /// <summary>Raised after settings were persisted and applied.</summary>
    public event Action? SettingsApplied;

    public SettingsController(SharedServices shared, HostSupervisor host)
    {
        _shared = shared;
        _host = host;
    }

    public AppSettings Current => _shared.Current;

    public async Task<SettingsApplyResult> ApplyAsync(AppSettings draft)
    {
        var old = _shared.Current.Clone();
        var autostartChanged = draft.AutoStart != old.AutoStart;
        if (autostartChanged)
        {
            try
            {
                AutoStart.SetEnabled(draft.AutoStart);
            }
            catch (Exception ex)
            {
                Logs.App.Error($"autostart update failed: {ex.GetType().Name}: {ex.Message}");
                return new SettingsApplyResult(false, L10n.F("windows.settings.autostart_failed", ex.Message), false);
            }
        }

        var portChanged = draft.Port != old.Port;
        if (portChanged)
        {
            var (ok, error) = await _host.RestartAsync(draft.Port, old.Port);
            if (!ok)
            {
                if (autostartChanged)
                {
                    try { AutoStart.SetEnabled(old.AutoStart); } catch { /* best effort */ }
                }
                return new SettingsApplyResult(false, error, false);
            }
        }

        var languageChanged = !string.Equals(draft.Language, L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase);
        _shared.Settings.Save(draft);
        if (languageChanged)
        {
            L10n.SetLanguage(draft.Language);
            Logs.App.Info($"language switched to {draft.Language}");
        }
        Logs.App.Info($"settings applied: port={draft.Port} language={draft.Language} autostart={draft.AutoStart} nameChanged={draft.ServerName != old.ServerName}");
        if (languageChanged) Raise(LanguageChanged);
        Raise(SettingsApplied);
        return new SettingsApplyResult(true, null, portChanged);
    }

    /// <summary>Language switch from the shell's language button. Persists the choice.</summary>
    public bool SetLanguage(string code)
    {
        if (!L10n.IsSupported(code)) return false;
        if (string.Equals(code, L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase)) return false;
        var updated = _shared.Current.Clone();
        updated.Language = code;
        _shared.Settings.Save(updated);
        L10n.SetLanguage(code);
        Logs.App.Info($"language switched to {code}");
        Raise(LanguageChanged);
        Raise(SettingsApplied);
        return true;
    }

    /// <summary>Cycles to the next language; kept for parity with the previous header button.</summary>
    public string? CycleLanguage()
    {
        if (L10n.Languages.Count == 0) return null;
        var index = 0;
        for (var i = 0; i < L10n.Languages.Count; i++)
        {
            if (L10n.Languages[i].Code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase))
            {
                index = i;
                break;
            }
        }
        var next = L10n.Languages[(index + 1) % L10n.Languages.Count];
        return SetLanguage(next.Code) ? next.Code : null;
    }

    private static void Raise(Action? handler)
    {
        try
        {
            handler?.Invoke();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"settings event handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }
}
