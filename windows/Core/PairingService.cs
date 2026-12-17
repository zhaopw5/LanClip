using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace LanClip.Core;

public sealed record PairingSnapshot(string Code, DateTimeOffset ExpiresAt);

public sealed class PairingService
{
    public const int CodeTtlSeconds = 600;
    private const int MaxFailures = 5;
    private const int FailureWindowSeconds = 60;
    private const int BlockSeconds = 60;

    private sealed class AttemptState
    {
        public int Failures;
        public DateTimeOffset WindowStart;
        public DateTimeOffset BlockedUntil;
        public DateTimeOffset LastFailure;
    }

    private readonly object _gate = new();
    private readonly Dictionary<string, AttemptState> _attempts = new();
    private string _code = "";
    private DateTimeOffset _expiresAt;

    public PairingSnapshot GetSnapshot()
    {
        lock (_gate)
        {
            EnsureFreshLocked();
            return new PairingSnapshot(_code, _expiresAt);
        }
    }

    public PairingSnapshot RefreshCode()
    {
        lock (_gate)
        {
            RotateLocked("manual");
            return new PairingSnapshot(_code, _expiresAt);
        }
    }

    /// <summary>
    /// Returns null when the code is valid (and rotates it), otherwise an error code:
    /// "invalid_code" or "rate_limited". Never logs the code itself.
    /// </summary>
    public string? ValidateAndConsume(string? supplied, string remoteIp)
    {
        var now = DateTimeOffset.UtcNow;
        var digits = new string((supplied ?? "").Where(c => c is >= '0' and <= '9').ToArray());

        lock (_gate)
        {
            if (!_attempts.TryGetValue(remoteIp, out var attempts))
            {
                attempts = new AttemptState { WindowStart = now, LastFailure = now };
                _attempts[remoteIp] = attempts;
            }

            if (attempts.BlockedUntil > now)
            {
                Logs.Server.Warn($"pair rejected: source={remoteIp} reason=rate_limited retryIn={(int)Math.Ceiling((attempts.BlockedUntil - now).TotalSeconds)}s");
                return "rate_limited";
            }

            if (now - attempts.WindowStart > TimeSpan.FromSeconds(FailureWindowSeconds))
            {
                attempts.Failures = 0;
                attempts.WindowStart = now;
                attempts.BlockedUntil = default;
            }

            EnsureFreshLocked();
            var valid = digits.Length == 6 && FixedEquals(digits, _code);
            if (!valid)
            {
                attempts.Failures++;
                attempts.LastFailure = now;
                if (attempts.Failures >= MaxFailures)
                {
                    attempts.BlockedUntil = now.AddSeconds(BlockSeconds);
                    attempts.Failures = 0;
                    attempts.WindowStart = now;
                    Logs.Server.Warn($"pair rejected: source={remoteIp} reason=invalid_code failures={MaxFailures}, blocked for {BlockSeconds}s");
                    return "rate_limited";
                }
                Logs.Server.Warn($"pair rejected: source={remoteIp} reason=invalid_code failures={attempts.Failures}/{MaxFailures}");
                return "invalid_code";
            }

            _attempts.Remove(remoteIp);
            RotateLocked("paired");
            CleanupAttemptsLocked(now);
            return null;
        }
    }

    private void EnsureFreshLocked()
    {
        if (string.IsNullOrEmpty(_code) || DateTimeOffset.UtcNow >= _expiresAt)
        {
            RotateLocked(string.IsNullOrEmpty(_code) ? "initial" : "expired");
        }
    }

    private void RotateLocked(string reason)
    {
        var previous = _code;
        var next = previous;
        for (var i = 0; i < 8 && next == previous; i++)
        {
            next = RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6", CultureInfo.InvariantCulture);
        }
        _code = next;
        _expiresAt = DateTimeOffset.UtcNow.AddSeconds(CodeTtlSeconds);
        Logs.Server.Info($"pairing code rotated: reason={reason} ttl={CodeTtlSeconds}s (code not logged)");
    }

    private static bool FixedEquals(string a, string b)
    {
        var ba = Encoding.ASCII.GetBytes(a);
        var bb = Encoding.ASCII.GetBytes(b);
        return ba.Length == bb.Length && CryptographicOperations.FixedTimeEquals(ba, bb);
    }

    private void CleanupAttemptsLocked(DateTimeOffset now)
    {
        if (_attempts.Count < 256) return;
        foreach (var key in _attempts.Where(kv => now - kv.Value.LastFailure > TimeSpan.FromMinutes(30) && kv.Value.BlockedUntil <= now)
                     .Select(kv => kv.Key).ToList())
        {
            _attempts.Remove(key);
        }
    }
}
