using System.Text;

namespace LanClip.Core;

public sealed class FileLog
{
    private const long MaxBytes = 2 * 1024 * 1024;
    private readonly object _sync = new();
    private readonly string _path;

    public string Path => _path;

    public FileLog(string path)
    {
        _path = path;
    }

    public void Info(string message) => Write("INFO", message);
    public void Warn(string message) => Write("WARN", message);
    public void Error(string message) => Write("ERROR", message);

    public void Exception(string context, Exception ex)
    {
        Error($"{context}: {ex.GetType().Name}: {ex.Message}{Environment.NewLine}{ex}");
    }

    private void Write(string level, string message)
    {
        try
        {
            var line = $"{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff} [{level}] {message}{Environment.NewLine}";
            var bytes = Encoding.UTF8.GetBytes(line);
            lock (_sync)
            {
                Directory.CreateDirectory(System.IO.Path.GetDirectoryName(_path)!);
                if (File.Exists(_path) && new FileInfo(_path).Length + bytes.Length > MaxBytes)
                {
                    Rotate();
                }

                using var stream = new FileStream(_path, FileMode.Append, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete);
                stream.Write(bytes, 0, bytes.Length);
                stream.Flush();
            }
        }
        catch
        {
            // Logging must never break the main flow.
        }
    }

    private void Rotate()
    {
        var backup = _path + ".1";
        if (File.Exists(backup)) File.Delete(backup);
        File.Move(_path, backup);
    }
}

public static class Logs
{
    public static FileLog App { get; private set; } = null!;
    public static FileLog Server { get; private set; } = null!;
    public static FileLog Clipboard { get; private set; } = null!;
    public static string LogsDir { get; private set; } = "";

    public static void Init(AppPaths paths)
    {
        LogsDir = paths.LogsDir;
        App = new FileLog(Path.Combine(paths.LogsDir, "app.log"));
        Server = new FileLog(Path.Combine(paths.LogsDir, "server.log"));
        Clipboard = new FileLog(Path.Combine(paths.LogsDir, "clipboard.log"));
    }

    /// <summary>Strips control characters and limits a value before it reaches logs or UI.</summary>
    public static string Clean(string? value, int maxLength = 64)
    {
        if (string.IsNullOrEmpty(value)) return "";
        var chars = value.Where(c => !char.IsControl(c) || c == '\n' || c == '\t').ToArray();
        var cleaned = new string(chars).Trim();
        return cleaned.Length <= maxLength ? cleaned : cleaned[..maxLength];
    }

    public static string SingleLine(string? value, int maxLength = 160)
    {
        if (string.IsNullOrEmpty(value)) return "";
        var chars = value.Select(c => char.IsControl(c) ? ' ' : c).ToArray();
        var cleaned = new string(chars).Trim();
        return cleaned.Length <= maxLength ? cleaned : cleaned[..maxLength] + "…";
    }

    public static string ReadTail(string path, int maxBytes = 96 * 1024)
    {
        try
        {
            if (!File.Exists(path)) return "";
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            var length = (int)Math.Min(stream.Length, maxBytes);
            stream.Seek(-length, SeekOrigin.End);
            var buffer = new byte[length];
            var read = 0;
            while (read < length)
            {
                var n = stream.Read(buffer, read, length - read);
                if (n <= 0) break;
                read += n;
            }
            var text = Encoding.UTF8.GetString(buffer, 0, read);
            if (stream.Length > maxBytes)
            {
                var firstBreak = text.IndexOf('\n');
                if (firstBreak >= 0) text = text[(firstBreak + 1)..];
                text = "… (仅显示末尾内容 / showing the end only) …\n" + text;
            }
            return text;
        }
        catch (Exception ex)
        {
            return $"Failed to read log: {ex.GetType().Name}: {ex.Message}";
        }
    }
}
