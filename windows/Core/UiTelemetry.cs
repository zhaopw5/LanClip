using System.Diagnostics;
using System.Text;

namespace LanClip.Core;

/// <summary>
/// Test-only UI telemetry for the Phase 07-R1 continuous-sync responsiveness measurements. Enabled only
/// when <see cref="TestSeams.UiTelemetry"/> is true; otherwise every method is a cheap no-op.
///
/// Output: <c>&lt;dataDir&gt;\logs\ui-telemetry.log</c>, one event per line:
/// <c>HH:mm:ss.fff t=&lt;ms since process telemetry start&gt; event=&lt;name&gt; key=value ...</c>.
/// Only timings, counts, sequence numbers, states and page/mode names are written — never clipboard
/// text, image data, device names, tokens or other user content.
/// </summary>
public static class UiTelemetry
{
    private static readonly object Gate = new();
    private static StreamWriter? _writer;
    private static Stopwatch? _clock;

    public static bool Enabled { get; private set; }

    /// <summary>Milliseconds since telemetry start (monotonic), or 0 when disabled.</summary>
    public static long NowMs => _clock?.ElapsedMilliseconds ?? 0;

    public static void Init(string logsDir)
    {
        if (!TestSeams.UiTelemetry || Enabled) return;
        try
        {
            Directory.CreateDirectory(logsDir);
            var path = Path.Combine(logsDir, "ui-telemetry.log");
            var stream = new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite);
            _writer = new StreamWriter(stream, new UTF8Encoding(false)) { AutoFlush = true };
            _clock = Stopwatch.StartNew();
            Enabled = true;
            Event("telemetry_start", $"pid={Environment.ProcessId}");
        }
        catch
        {
            Enabled = false;
            _writer = null;
            _clock = null;
        }
    }

    public static void Event(string name, string fields = "")
    {
        if (!Enabled) return;
        lock (Gate)
        {
            if (!Enabled || _writer is null || _clock is null) return;
            try
            {
                _writer.WriteLine($"{DateTimeOffset.Now:HH:mm:ss.fff} t={_clock.ElapsedMilliseconds} event={name}{(fields.Length > 0 ? " " + fields : "")}");
            }
            catch
            {
                // Telemetry must never affect the app.
            }
        }
    }

    public static void Shutdown()
    {
        lock (Gate)
        {
            try
            {
                if (_writer is not null)
                {
                    EventNoLock("telemetry_stop", $"pid={Environment.ProcessId}");
                    _writer.Flush();
                    _writer.Dispose();
                }
            }
            catch
            {
                // Best effort.
            }
            _writer = null;
            _clock = null;
            Enabled = false;
        }
    }

    private static void EventNoLock(string name, string fields)
    {
        try
        {
            if (_writer is null || _clock is null) return;
            _writer.WriteLine($"{DateTimeOffset.Now:HH:mm:ss.fff} t={_clock.ElapsedMilliseconds} event={name} {fields}");
        }
        catch
        {
            // ignore
        }
    }
}
