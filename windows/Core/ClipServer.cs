using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Unicode;
using LanClip.Services;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace LanClip.Core;

/// <summary>LAN-only HTTP API (protocol v1) implemented with Kestrel minimal APIs.</summary>
public sealed class ClipServer
{
    public const string AppVersion = "0.2.0-preview.3";
    public const int ProtocolVersion = 1;
    public const int MaxRequestBytes = 16 * 1024 * 1024;
    private const int IdempotencySeconds = 600;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull,
        // Keep Chinese/emoji as UTF-8 instead of \uXXXX. This keeps max-size clip pages well under the
        // Android client's response cap (50 × 100k CJK chars ≈ 15 MB instead of ≈ 30 MB escaped).
        Encoder = JavaScriptEncoder.Create(UnicodeRanges.All),
    };

    private readonly DeviceStore _devices;
    private readonly HistoryStore _history;
    private readonly PairingService _pairing;
    private readonly ClipboardService _clipboard;
    private readonly Func<AppSettings> _settings;
    private readonly object _idemGate = new();
    private readonly Dictionary<(string DeviceId, string ClientId), (Clip Clip, DateTimeOffset StoredAt)> _idempotency = new();
    private WebApplication? _app;

    public bool IsRunning => _app is not null;
    public int BoundPort { get; private set; }

    public ClipServer(DeviceStore devices, HistoryStore history, PairingService pairing, ClipboardService clipboard, Func<AppSettings> settings)
    {
        _devices = devices;
        _history = history;
        _pairing = pairing;
        _clipboard = clipboard;
        _settings = settings;
        // Rebuild the idempotency window from persisted clip metadata so a retry after an app restart
        // still receives 200 + the original clip instead of creating a duplicate.
        var cutoff = DateTimeOffset.UtcNow.AddSeconds(-IdempotencySeconds);
        foreach (var clip in _history.GetAll())
        {
            if (string.IsNullOrWhiteSpace(clip.ClientId) || string.IsNullOrWhiteSpace(clip.DeviceId)) continue;
            var created = DateTimeOffset.FromUnixTimeMilliseconds(clip.CreatedAt);
            if (created < cutoff) continue;
            _idempotency[(clip.DeviceId, clip.ClientId)] = (clip, created);
        }
    }

    public async Task StartAsync(int port, CancellationToken cancellationToken = default)
    {
        if (_app is not null) return;
        Logs.Server.Info($"starting HTTP service on 0.0.0.0:{port} (LAN only)");

        var builder = WebApplication.CreateBuilder(new WebApplicationOptions
        {
            Args = Array.Empty<string>(),
            ApplicationName = typeof(ClipServer).Assembly.GetName().Name,
            ContentRootPath = AppContext.BaseDirectory,
            EnvironmentName = Environments.Production,
        });
        builder.Logging.ClearProviders();
        builder.WebHost.UseKestrel(options =>
        {
            options.AddServerHeader = false;
            options.Listen(IPAddress.Any, port);
            options.Limits.MaxRequestBodySize = MaxRequestBytes;
            options.Limits.MaxRequestHeadersTotalSize = 32 * 1024;
            options.Limits.KeepAliveTimeout = TimeSpan.FromMinutes(3);
        });

        var app = builder.Build();
        ConfigurePipeline(app);
        try
        {
            await app.StartAsync(cancellationToken).ConfigureAwait(false);
        }
        catch
        {
            try { await app.DisposeAsync().ConfigureAwait(false); } catch { /* best effort */ }
            throw;
        }

        _app = app;
        BoundPort = port;
        Logs.Server.Info($"HTTP service started on port {port}");
    }

    public async Task StopAsync()
    {
        var app = _app;
        _app = null;
        if (app is null) return;
        Logs.Server.Info("stopping HTTP service");
        try
        {
            using var cts = new CancellationTokenSource(3000);
            await app.StopAsync(cts.Token).ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            Logs.Server.Warn($"HTTP service stop: {ex.GetType().Name}: {ex.Message}");
        }
        try
        {
            await app.DisposeAsync().ConfigureAwait(false);
        }
        catch (Exception ex)
        {
            Logs.Server.Warn($"HTTP service dispose: {ex.GetType().Name}: {ex.Message}");
        }
        Logs.Server.Info("HTTP service stopped");
    }

    private void ConfigurePipeline(WebApplication app)
    {
        app.Use(async (ctx, next) =>
        {
            try
            {
                await next(ctx);
            }
            catch (BadHttpRequestException ex)
            {
                var status = ex.StatusCode == 413 ? 413 : 400;
                var code = status == 413 ? "too_large" : "bad_request";
                Logs.Server.Warn($"request rejected: {ctx.Request.Method} {Logs.SingleLine(ctx.Request.Path.ToString(), 100)} status={status} detail={ex.GetType().Name}");
                if (!ctx.Response.HasStarted) await WriteErrorAsync(ctx, status, code);
            }
            catch (OperationCanceledException) when (ctx.RequestAborted.IsCancellationRequested)
            {
                Logs.Server.Info($"{ctx.Request.Method} {Logs.SingleLine(ctx.Request.Path.ToString(), 100)} cancelled by client");
            }
            catch (Exception ex)
            {
                Logs.Server.Exception($"unhandled error: {ctx.Request.Method} {Logs.SingleLine(ctx.Request.Path.ToString(), 100)}", ex);
                if (!ctx.Response.HasStarted)
                {
                    await WriteErrorAsync(ctx, 500, "internal");
                }
                else
                {
                    try { ctx.Abort(); } catch { /* best effort */ }
                }
            }
        });

        app.Use(async (ctx, next) =>
        {
            var remote = ctx.Connection.RemoteIpAddress;
            if (remote is null || !NetworkGuard.IsLocalOrPrivate(remote))
            {
                var ip = remote?.ToString() ?? "unknown";
                Logs.Server.Warn($"blocked non-LAN request: {ctx.Request.Method} {Logs.SingleLine(ctx.Request.Path.ToString(), 100)} from {ip}");
                await WriteErrorAsync(ctx, 403, "forbidden_network");
                return;
            }
            await next(ctx);
        });

        app.Use(async (ctx, next) =>
        {
            var sw = Stopwatch.StartNew();
            try
            {
                await next(ctx);
            }
            finally
            {
                sw.Stop();
                var device = ctx.Items.TryGetValue("device", out var value) ? value as DeviceRecord : null;
                var ip = ctx.Connection.RemoteIpAddress?.MapToIPv4().ToString() ?? "?";
                var path = Logs.SingleLine(ctx.Request.Path.ToString(), 100);
                var level = ctx.Response.StatusCode >= 500 ? "ERROR" : "INFO";
                var line = $"{ctx.Request.Method} {path} -> {ctx.Response.StatusCode} in {sw.ElapsedMilliseconds}ms from {ip} device={Logs.SingleLine(device?.Name ?? "-", 32)}";
                if (level == "ERROR") Logs.Server.Error(line); else Logs.Server.Info(line);
                if (ctx.Request.ContentLength is long length && length > 0)
                {
                    Logs.Server.Info($"  request body bytes={length}");
                }
            }
        });

        app.UseStatusCodePages(async context =>
        {
            var response = context.HttpContext.Response;
            if (response.HasStarted || response.ContentLength > 0) return;
            if (response.StatusCode is < 400 or > 599) return;
            var code = response.StatusCode switch
            {
                401 => "unauthorized",
                403 => "forbidden_network",
                404 => "not_found",
                405 => "method_not_allowed",
                413 => "too_large",
                _ => "bad_request",
            };
            response.ContentType = "application/json; charset=utf-8";
            response.Headers.CacheControl = "no-store";
            await response.WriteAsync(JsonSerializer.Serialize(new { ok = false, error = code }));
        });

        // Explicit delegate types keep these on the minimal-API overload that actually writes IResult responses.
        app.MapGet("/api/ping", (Func<HttpContext, IResult>)Ping);
        app.MapPost("/api/pair", (Func<HttpContext, Task<IResult>>)PairAsync);
        app.MapGet("/api/info", (Func<HttpContext, IResult>)InfoAsync);
        app.MapGet("/api/clips", (Func<HttpContext, Task<IResult>>)GetClipsAsync);
        app.MapPost("/api/clips", (Func<HttpContext, Task<IResult>>)PostClipAsync);
        app.MapGet("/api/media/{id}", (Func<HttpContext, string, Task<IResult>>)GetMediaAsync);
    }

    private IResult Ping(HttpContext ctx)
    {
        var settings = _settings();
        return Results.Json(new
        {
            ok = true,
            app = "LanClip",
            protocol = ProtocolVersion,
            version = AppVersion,
            serverName = settings.ServerName,
        }, JsonOptions);
    }

    private async Task<IResult> PairAsync(HttpContext ctx)
    {
        using var doc = await TryReadJsonAsync(ctx).ConfigureAwait(false);
        if (doc is null || doc.RootElement.ValueKind != JsonValueKind.Object) return Error(400, "bad_request");
        var root = doc.RootElement;
        var code = GetString(root, "code");
        var deviceNameRaw = GetString(root, "deviceName");
        var platformRaw = GetString(root, "platform") ?? "android";
        if (code is null || deviceNameRaw is null) return Error(400, "bad_request");

        var deviceName = Logs.Clean(deviceNameRaw, 49);
        if (string.IsNullOrWhiteSpace(deviceName) || deviceName.Length > 48 || deviceNameRaw.Trim().Length > 48)
        {
            return Error(400, "bad_request");
        }
        var platform = Logs.Clean(platformRaw, 24).ToLowerInvariant();
        if (platform != "android") return Error(400, "bad_request");

        var ip = ClientIp(ctx);
        Logs.Server.Info($"pair attempt from {ip} device={Logs.SingleLine(deviceName, 48)} platform={platform}");
        var error = _pairing.ValidateAndConsume(code, ip);
        if (error == "rate_limited")
        {
            return Error(429, "rate_limited");
        }
        if (error is not null)
        {
            return Error(400, error);
        }

        var (device, token) = _devices.Create(deviceName, platform);
        Logs.Server.Info($"pair success: deviceId={device.Id} name={Logs.SingleLine(device.Name, 48)}");
        return Results.Json(new
        {
            ok = true,
            token,
            deviceId = device.Id,
            serverName = _settings().ServerName,
            version = AppVersion,
            protocol = ProtocolVersion,
        }, JsonOptions);
    }

    private IResult InfoAsync(HttpContext ctx)
    {
        var device = Authenticate(ctx);
        if (device is null) return Error(401, "unauthorized");
        var clips = _history.GetAll();
        var latest = clips.Count == 0 ? 0 : clips[^1].Seq;
        return Results.Json(new
        {
            ok = true,
            serverName = _settings().ServerName,
            version = AppVersion,
            protocol = ProtocolVersion,
            latestSeq = latest,
            deviceId = device.Id,
            deviceName = device.Name,
        }, JsonOptions);
    }

    private async Task<IResult> GetClipsAsync(HttpContext ctx)
    {
        var device = Authenticate(ctx);
        if (device is null) return Error(401, "unauthorized");

        long? after = null;
        var rawAfter = ctx.Request.Query["after"].ToString();
        if (!string.IsNullOrEmpty(rawAfter))
        {
            if (!long.TryParse(rawAfter, NumberStyles.None, CultureInfo.InvariantCulture, out var parsedAfter) || parsedAfter < 0)
            {
                return Error(400, "bad_request");
            }
            after = parsedAfter;
        }

        var limit = 50;
        var rawLimit = ctx.Request.Query["limit"].ToString();
        if (!string.IsNullOrEmpty(rawLimit))
        {
            if (!int.TryParse(rawLimit, NumberStyles.None, CultureInfo.InvariantCulture, out limit) || limit < 1 || limit > 100)
            {
                return Error(400, "bad_request");
            }
        }

        var wait = 0;
        var rawWait = ctx.Request.Query["wait"].ToString();
        if (!string.IsNullOrEmpty(rawWait))
        {
            if (!int.TryParse(rawWait, NumberStyles.None, CultureInfo.InvariantCulture, out wait) || wait < 0 || wait > 25)
            {
                return Error(400, "bad_request");
            }
        }

        var result = await _history.QueryAsync(after, limit, wait, ctx.RequestAborted).ConfigureAwait(false);
        return Results.Json(new
        {
            ok = true,
            clips = result.Clips,
            cursor = result.Cursor,
            latestSeq = result.LatestSeq,
        }, JsonOptions);
    }

    private async Task<IResult> PostClipAsync(HttpContext ctx)
    {
        var device = Authenticate(ctx);
        if (device is null) return Error(401, "unauthorized");

        using var doc = await TryReadJsonAsync(ctx).ConfigureAwait(false);
        if (doc is null || doc.RootElement.ValueKind != JsonValueKind.Object) return Error(400, "bad_request");
        var root = doc.RootElement;
        var kind = (GetString(root, "kind") ?? "").Trim().ToLowerInvariant();
        if (kind is not (ClipKinds.Text or ClipKinds.Image)) return Error(400, "bad_request");

        var clientId = GetString(root, "clientId");
        if (clientId is not null)
        {
            clientId = clientId.Trim();
            if (clientId.Length == 0) clientId = null;
            if (clientId is { Length: > 64 }) return Error(400, "bad_request");
        }

        var key = (device.Id, clientId ?? "");
        var now = DateTimeOffset.UtcNow;
        AddClipResult? result = null;
        Clip? replayed = null;
        string? earlyError = null;
        var earlyStatus = 0;

        lock (_idemGate)
        {
            if (clientId is not null && _idempotency.TryGetValue(key, out var existing))
            {
                if (now - existing.StoredAt <= TimeSpan.FromSeconds(IdempotencySeconds))
                {
                    replayed = existing.Clip;
                }
                else
                {
                    _idempotency.Remove(key);
                }
            }

            if (replayed is null)
            {
                if (kind == ClipKinds.Text)
                {
                    var text = GetString(root, "text");
                    if (text is null || text.Length == 0)
                    {
                        earlyStatus = 400;
                        earlyError = "bad_request";
                    }
                    else if (text.Length > ImageUtil.MaxTextChars)
                    {
                        earlyStatus = 413;
                        earlyError = "too_large";
                    }
                    else
                    {
                        result = _history.AddText(text, ClipSources.Phone, device.Name, dedupeLatest: false, clientId: clientId, deviceId: device.Id);
                    }
                }
                else
                {
                    var mime = (GetString(root, "mime") ?? "").Trim().ToLowerInvariant();
                    var base64 = GetString(root, "dataBase64");
                    if (mime.Length == 0 || base64 is null)
                    {
                        earlyStatus = 400;
                        earlyError = "bad_request";
                    }
                    else if (!ImageUtil.IsSupportedMime(mime))
                    {
                        earlyStatus = 400;
                        earlyError = "unsupported_media";
                    }
                    else
                    {
                        byte[] bytes;
                        try
                        {
                            bytes = Convert.FromBase64String(base64);
                        }
                        catch (FormatException)
                        {
                            earlyStatus = 400;
                            earlyError = "bad_request";
                            bytes = Array.Empty<byte>();
                        }

                        if (earlyError is null)
                        {
                            if (bytes.Length == 0)
                            {
                                earlyStatus = 400;
                                earlyError = "bad_request";
                            }
                            else if (bytes.Length > ImageUtil.MaxImageBytes)
                            {
                                earlyStatus = 413;
                                earlyError = "too_large";
                            }
                            else
                            {
                                result = _history.AddImage(bytes, mime, ClipSources.Phone, device.Name, dedupeLatest: false, clientId: clientId, deviceId: device.Id);
                            }
                        }
                    }
                }

                if (result is not null && earlyError is null)
                {
                    switch (result.Status)
                    {
                        case AddClipStatus.Created:
                        case AddClipStatus.Error when result.Clip is not null:
                            if (result.Status == AddClipStatus.Error)
                            {
                                Logs.Server.Warn($"phone clip stored in memory but history save failed: seq={result.Clip!.Seq}");
                            }
                            if (clientId is not null)
                            {
                                _idempotency[key] = (result.Clip!, now);
                            }
                            break;
                        case AddClipStatus.TooLarge:
                            earlyStatus = 413;
                            earlyError = "too_large";
                            break;
                        case AddClipStatus.UnsupportedMedia:
                            earlyStatus = 400;
                            earlyError = "unsupported_media";
                            break;
                        case AddClipStatus.Empty:
                        case AddClipStatus.InvalidImage:
                            earlyStatus = 400;
                            earlyError = "bad_request";
                            break;
                        case AddClipStatus.Duplicate:
                            // dedupeLatest is false for phone sends; treat defensively as a stored clip.
                            result = new AddClipResult(AddClipStatus.Created, result.Clip, result.Message);
                            if (clientId is not null && result.Clip is not null) _idempotency[key] = (result.Clip, now);
                            break;
                        default:
                            earlyStatus = 500;
                            earlyError = "internal";
                            break;
                    }
                }

                CleanupIdempotencyLocked(now);
            }
        }

        if (replayed is not null)
        {
            Logs.Server.Info($"clip idempotent replay: device={Logs.SingleLine(device.Name, 32)} clientId={Logs.SingleLine(clientId ?? "", 24)} seq={replayed.Seq}");
            return Results.Json(new { ok = true, clip = replayed }, JsonOptions, statusCode: 200);
        }

        if (earlyError is not null)
        {
            Logs.Server.Warn($"phone clip rejected: kind={kind} device={Logs.SingleLine(device.Name, 32)} error={earlyError} status={earlyStatus}");
            return Error(earlyStatus == 0 ? 400 : earlyStatus, earlyError);
        }

        var clip = result?.Clip;
        if (clip is null)
        {
            Logs.Server.Error($"phone clip not stored: kind={kind} device={Logs.SingleLine(device.Name, 32)} status={result?.Status}");
            return Error(500, "internal");
        }

        if (clip.Kind == ClipKinds.Image)
        {
            Logs.Server.Info($"phone clip received: seq={clip.Seq} kind=image mime={clip.Mime} bytes={clip.Size} {clip.Width}x{clip.Height} device={Logs.SingleLine(device.Name, 32)}");
        }
        else
        {
            Logs.Server.Info($"phone clip received: seq={clip.Seq} kind=text chars={clip.Chars} bytes={clip.Size} device={Logs.SingleLine(device.Name, 32)}");
        }

        var applied = await _clipboard.ApplyFromRemoteAsync(clip).ConfigureAwait(false);
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): OS clipboard write was skipped; the clip is in history and the UI path ran.
            Logs.Server.Info($"phone clip stored; OS clipboard apply suppressed by test seam: seq={clip.Seq} kind={clip.Kind} path_ok={applied}");
        }
        else
        {
            Logs.Server.Info(applied
                ? $"phone clip applied to PC clipboard: seq={clip.Seq} kind={clip.Kind}"
                : $"phone clip stored but NOT applied to PC clipboard: seq={clip.Seq} kind={clip.Kind}");
        }

        return Results.Json(new { ok = true, clip }, JsonOptions, statusCode: 201);
    }

    private async Task<IResult> GetMediaAsync(HttpContext ctx, string id)
    {
        var device = Authenticate(ctx);
        if (device is null) return Error(401, "unauthorized");
        if (!_history.TryGetMedia(id, out var path, out var clip) || clip is null)
        {
            return Error(404, "not_found");
        }

        var etag = $"\"{clip.Sha256}\"";
        var ifNoneMatch = ctx.Request.Headers.IfNoneMatch.ToString();
        if (!string.IsNullOrWhiteSpace(ifNoneMatch))
        {
            var tags = ifNoneMatch.Split(',').Select(t => t.Trim());
            if (tags.Any(t => t == "*" || t == etag || t == $"W/{etag}"))
            {
                ctx.Response.Headers["ETag"] = etag;
                ctx.Response.Headers["Cache-Control"] = "private, max-age=31536000, immutable";
                return Results.StatusCode(304);
            }
        }

        ctx.Response.Headers["ETag"] = etag;
        ctx.Response.Headers["Cache-Control"] = "private, max-age=31536000, immutable";
        await Task.CompletedTask.ConfigureAwait(false);
        return Results.File(path, clip.Mime ?? "application/octet-stream", enableRangeProcessing: false);
    }

    private DeviceRecord? Authenticate(HttpContext ctx)
    {
        var header = ctx.Request.Headers.Authorization.ToString();
        if (string.IsNullOrWhiteSpace(header) || !header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }
        var token = header["Bearer ".Length..].Trim();
        var device = _devices.Authenticate(token);
        if (device is not null)
        {
            ctx.Items["device"] = device;
        }
        return device;
    }

    private static async Task<JsonDocument?> TryReadJsonAsync(HttpContext ctx)
    {
        try
        {
            return await JsonDocument.ParseAsync(ctx.Request.Body, new JsonDocumentOptions
            {
                MaxDepth = 16,
                CommentHandling = JsonCommentHandling.Disallow,
            }, ctx.RequestAborted).ConfigureAwait(false);
        }
        catch (JsonException)
        {
            return null;
        }
    }

    private static string? GetString(JsonElement obj, string name)
    {
        if (!obj.TryGetProperty(name, out var value)) return null;
        return value.ValueKind == JsonValueKind.String ? value.GetString() : null;
    }

    private static string ClientIp(HttpContext ctx)
    {
        var ip = ctx.Connection.RemoteIpAddress;
        if (ip is null) return "unknown";
        if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
        return ip.ToString();
    }

    private static IResult Error(int status, string code) =>
        Results.Json(new { ok = false, error = code }, JsonOptions, statusCode: status);

    private static async Task WriteErrorAsync(HttpContext ctx, int status, string code)
    {
        if (ctx.Response.HasStarted) return;
        ctx.Response.StatusCode = status;
        ctx.Response.ContentType = "application/json; charset=utf-8";
        ctx.Response.Headers.CacheControl = "no-store";
        await ctx.Response.WriteAsync(JsonSerializer.Serialize(new { ok = false, error = code })).ConfigureAwait(false);
    }

    private void CleanupIdempotencyLocked(DateTimeOffset now)
    {
        if (_idempotency.Count < 128) return;
        foreach (var key in _idempotency.Where(kv => now - kv.Value.StoredAt > TimeSpan.FromSeconds(IdempotencySeconds * 2))
                     .Select(kv => kv.Key).ToList())
        {
            _idempotency.Remove(key);
        }
    }
}
