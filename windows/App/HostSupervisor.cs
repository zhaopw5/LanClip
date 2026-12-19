using System.Net.Sockets;
using LanClip.Core;

namespace LanClip.App;

public enum HostState
{
    Stopped,
    Starting,
    Running,
    Failed,
}

/// <summary>Error/info notice produced by the host layer for the shell to surface to the user.</summary>
public sealed record HostNotice(string Key, object?[] Args, bool IsError);

/// <summary>
/// Single owner of the legacy clipboard host's lifecycle: start, stop, port change with rollback,
/// health state and error classification. The shell/page layer never starts or stops the host
/// directly and never sees ports/endpoints other than the configured clipboard port.
///
/// Phase 07 has exactly one host (legacy clipboard, HTTP); no secure transfer host exists here.
/// </summary>
public sealed class HostSupervisor : IDisposable
{
    private readonly LegacyClipboardHost _legacy;
    private readonly object _gate = new();
    private HostState _state = HostState.Stopped;
    private int _port;
    private string? _lastError;
    private bool _disposed;

    public event Action? StateChanged;
    public event Action<HostNotice>? Notice;

    public HostSupervisor(LegacyClipboardHost legacy)
    {
        _legacy = legacy;
    }

    public HostState State
    {
        get { lock (_gate) return _state; }
    }

    public int Port
    {
        get { lock (_gate) return _port; }
    }

    public string? LastError
    {
        get { lock (_gate) return _lastError; }
    }

    public bool IsRunning => State == HostState.Running;

    /// <summary>True when the underlying Kestrel listener is still active (health probe).</summary>
    public bool IsListenerAlive => _legacy.IsRunning;

    private void SetState(HostState state, int port, string? error)
    {
        lock (_gate)
        {
            _state = state;
            _port = port;
            _lastError = error;
        }

        try
        {
            StateChanged?.Invoke();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"host state handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    /// <summary>First start at application startup. Failures are reported as a notice (dialog/balloon).</summary>
    public async Task StartInitialAsync(int port)
    {
        if (_disposed) return;
        SetState(HostState.Starting, port, null);
        try
        {
            await _legacy.StartAsync(port);
            if (_disposed)
            {
                return;
            }
            SetState(HostState.Running, port, null);
            Logs.App.Info($"LAN service listening on port {port}");
        }
        catch (Exception ex)
        {
            Logs.App.Error($"LAN service failed to start on port {port}: {ex.GetType().Name}: {ex.Message}");
            SetState(HostState.Failed, port, ex.Message);
            var key = IsPortInUse(ex) ? "windows.error.port_in_use" : "windows.error.server_start";
            var args = IsPortInUse(ex) ? new object?[] { port } : new object?[] { ex.Message };
            RaiseNotice(new HostNotice(key, args, true));
        }
    }

    /// <summary>
    /// Restart on a new port after the user changed the setting. On failure the previous port is
    /// restored; the returned error is shown inline by the settings dialog.
    /// </summary>
    public async Task<(bool ok, string? error)> RestartAsync(int newPort, int oldPort)
    {
        if (_disposed) return (false, L10n.T("windows.error.copy_failed"));
        SetState(HostState.Starting, oldPort, null);
        try
        {
            await _legacy.StopAsync();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"legacy host stop before port change: {ex.GetType().Name}: {ex.Message}");
        }

        try
        {
            await _legacy.StartAsync(newPort);
            SetState(HostState.Running, newPort, null);
            Logs.App.Info($"port changed: {oldPort} -> {newPort}; LAN service restarted");
            return (true, null);
        }
        catch (Exception ex)
        {
            var portInUse = IsPortInUse(ex);
            Logs.App.Error($"port change to {newPort} failed: {ex.GetType().Name}: {ex.Message}");
            var error = portInUse
                ? L10n.F("windows.error.port_in_use", newPort)
                : L10n.F("windows.settings.restart_failed", ex.Message);
            try
            {
                await _legacy.StartAsync(oldPort);
                SetState(HostState.Running, oldPort, null);
                Logs.App.Info($"restored LAN service on old port {oldPort}");
            }
            catch (Exception revert)
            {
                Logs.App.Error($"could not restore old port {oldPort}: {revert.GetType().Name}: {revert.Message}");
                SetState(HostState.Failed, oldPort, revert.Message);
            }
            return (false, error);
        }
    }

    public async Task StopAsync()
    {
        try
        {
            await _legacy.StopAsync();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"legacy host stop: {ex.GetType().Name}: {ex.Message}");
        }
        SetState(HostState.Stopped, Port, null);
    }

    public void Dispose()
    {
        _disposed = true;
    }

    /// <summary>Recognises an "address already in use" failure across Kestrel/socket exception wrappers.</summary>
    public static bool IsPortInUse(Exception ex)
    {
        for (Exception? current = ex; current is not null; current = current.InnerException)
        {
            if (current.GetType().Name.Contains("AddressInUse", StringComparison.OrdinalIgnoreCase)) return true;
            if (current is SocketException socket && socket.SocketErrorCode == SocketError.AddressAlreadyInUse) return true;
            if (current.Message.Contains("address already in use", StringComparison.OrdinalIgnoreCase) ||
                current.Message.Contains("通常每个套接字地址", StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }
        return false;
    }

    private void RaiseNotice(HostNotice notice)
    {
        try
        {
            Notice?.Invoke(notice);
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"host notice handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }
}
