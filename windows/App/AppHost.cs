using LanClip.ClipboardModule;
using LanClip.Core;
using LanClip.Services;
using LanClip.Transfer;
using LanClip.UI;

namespace LanClip.App;

/// <summary>
/// Composition root for the Windows app. Creates shared services, the clipboard module and the
/// single legacy clipboard host, then the shell. Owns the unified shutdown path: clipboard
/// listener, host (short timeout), device persistence and logs are released exactly once even if
/// both the shell's close path and the process finally block call <see cref="Dispose"/>.
///
/// Phase 07: no secure transfer host, no file routes, no transfer credentials are created here.
/// </summary>
public sealed class AppHost : IDisposable
{
    private readonly object _shutdownGate = new();
    private bool _shutdownStarted;
    private bool _disposed;

    public LaunchOptions Options { get; }
    public SharedServices Shared { get; }
    public SettingsController Settings { get; }
    public HostSupervisor Host { get; }
    public ClipboardController Clipboard { get; }
    public TransferModule Transfer { get; }
    public ShellForm Shell { get; }

    public AppHost(LaunchOptions options, AppPaths paths, SettingsStore settingsStore, EventWaitHandle? showEvent)
    {
        Options = options;
        Shared = new SharedServices(options, paths, settingsStore);
        UiTelemetry.Init(Shared.Paths.LogsDir);
        if (TestSeams.SuppressOsClipboard || TestSeams.UiTelemetry)
        {
            Logs.App.Info($"test seams active: suppressOsClipboard={TestSeams.SuppressOsClipboard}; uiTelemetry={TestSeams.UiTelemetry} (test-only; normal runs leave both unset)");
        }

        // The clipboard listener and UI marshalling live on a dedicated, stable hidden window that
        // is owned by the app lifecycle, independent of page visibility and main-window handle
        // recreation (ShowInTaskbar changes on hide/restore).
        var clipboardWindow = new ClipboardMessageWindow();
        var clipboardService = new ClipboardService(clipboardWindow, Shared.History, () => Shared.Current.ServerName);
        Clipboard = new ClipboardController(clipboardWindow, Shared.History, clipboardService);

        var server = new ClipServer(Shared.Devices, Shared.History, Shared.Pairing, clipboardService, () => Shared.Current);
        Host = new HostSupervisor(new LegacyClipboardHost(server));
        Settings = new SettingsController(Shared, Host);
        Transfer = new TransferModule();

        Shell = new ShellForm(this, options, showEvent);
    }

    /// <summary>Starts the legacy v1 clipboard host. Called once when the shell has loaded.</summary>
    public Task StartAsync() => Host.StartInitialAsync(Shared.Current.Port);

    /// <summary>
    /// Idempotent shutdown. Stops the clipboard listener (so no new events touch a closed shell),
    /// stops the legacy host with a short wait so a long-poll cannot keep a hidden zombie process
    /// alive, saves devices and writes the exit log line.
    /// </summary>
    public void Shutdown()
    {
        lock (_shutdownGate)
        {
            if (_shutdownStarted) return;
            _shutdownStarted = true;
        }

        Logs.App.Info("AppHost shutdown started");
        try
        {
            Clipboard.Dispose();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"clipboard shutdown: {ex.GetType().Name}: {ex.Message}");
        }

        try
        {
            // Never block the UI thread indefinitely on Kestrel graceful shutdown: an old phone
            // long-poll connection could keep StopAsync waiting for minutes (the window stayed as a
            // hidden zombie process, holding the single-instance mutex). Wait briefly, then exit.
            var stopTask = Task.Run(() => Host.StopAsync());
            if (!stopTask.Wait(TimeSpan.FromMilliseconds(1000)))
            {
                Logs.App.Warn("server shutdown did not finish within 1000ms; continuing exit without waiting for open connections");
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"server shutdown: {ex.GetType().Name}: {ex.Message}");
        }

        try
        {
            Shared.Devices.Save();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"device save on exit: {ex.GetType().Name}: {ex.Message}");
        }

        try
        {
            UiTelemetry.Event("app_exit");
            UiTelemetry.Shutdown();
        }
        catch
        {
            // Telemetry must never affect shutdown.
        }
        Logs.App.Info("LanClip exit");
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        try
        {
            Shutdown();
        }
        catch (Exception ex)
        {
            try { Logs.App.Warn($"AppHost dispose: {ex.GetType().Name}: {ex.Message}"); } catch { /* ignore */ }
        }
        try { Host.Dispose(); } catch { /* best effort */ }
    }
}
