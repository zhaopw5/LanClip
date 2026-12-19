using LanClip.Core;

namespace LanClip.App;

/// <summary>
/// Owns the existing v1 clipboard host (<see cref="ClipServer"/>): the single Kestrel listener on
/// the configured clipboard port (default 8765), HTTP only, protocol v1 routes
/// (/api/ping, /api/pair, /api/info, /api/clips, /api/media/{id}).
///
/// Phase 07 deliberately has no secure transfer host: this class never creates a second
/// WebApplication, never listens on 8766 and maps no file routes.
/// </summary>
public sealed class LegacyClipboardHost
{
    private readonly ClipServer _server;

    public LegacyClipboardHost(ClipServer server)
    {
        _server = server;
    }

    public bool IsRunning => _server.IsRunning;
    public int BoundPort => _server.BoundPort;

    internal Task StartAsync(int port, CancellationToken cancellationToken = default) =>
        _server.StartAsync(port, cancellationToken);

    internal Task StopAsync() => _server.StopAsync();
}
