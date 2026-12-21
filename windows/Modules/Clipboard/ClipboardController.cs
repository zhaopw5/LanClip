using LanClip.Core;
using LanClip.Services;
using System.Diagnostics;

namespace LanClip.ClipboardModule;

/// <summary>Result of trying to open a clipboard-history image in the system default viewer.</summary>
public enum ImageOpenStatus
{
    Opened,
    NotImage,
    Missing,
    LaunchFailed,
}

/// <summary>
/// Clipboard module controller: owns the clipboard listener lifecycle, history/sync events and the
/// user-facing clipboard actions (sync current clipboard, copy a history entry back, clear history).
/// The data layout (history.json / media\ / seq.txt) and the sync/echo rules are unchanged — this
/// class only wires the existing <see cref="ClipboardService"/> and <see cref="HistoryStore"/> to the
/// application lifecycle and pages.
///
/// Events are always raised on the UI thread. Subscriptions happen once when the app is composed;
/// switching pages never re-subscribes or restarts anything.
/// </summary>
public sealed class ClipboardController : IDisposable
{
    private readonly ClipboardMessageWindow _window;
    private readonly HistoryStore _history;
    private readonly ClipboardService _clipboard;
    private bool _disposed;

    /// <summary>A new clip was stored (local capture or remote phone clip). UI thread.</summary>
    public event Action<Clip>? ClipAdded;

    /// <summary>History content changed (a clip was added or history was cleared). UI thread.</summary>
    public event Action? HistoryChanged;

    /// <summary>Persisting history/media failed; message is safe to show. UI thread.</summary>
    public event Action<string>? PersistenceError;

    /// <summary>Clipboard decision/notice raised by the clipboard service. UI thread.</summary>
    public event Action<ClipboardNotice>? Notice;

    public ClipboardController(ClipboardMessageWindow window, HistoryStore history, ClipboardService clipboard)
    {
        _window = window;
        _history = history;
        _clipboard = clipboard;
        _window.ClipboardUpdated += OnClipboardUpdated;
        _history.ClipAdded += OnHistoryClipAdded;
        _history.Cleared += OnHistoryCleared;
        _history.PersistenceError += OnHistoryPersistenceError;
        _clipboard.Notice += OnClipboardNotice;
    }

    /// <summary>Explicit "send current clipboard" action. Runs on the UI thread.</summary>
    public void SendCurrentClipboard()
    {
        if (_disposed) return;
        if (_window.InvokeRequired)
        {
            try { _window.BeginInvoke(new Action(SendCurrentClipboard)); } catch { /* shutting down */ }
            return;
        }
        _clipboard.CaptureCurrentClipboard(manual: true);
    }

    /// <summary>Put an existing history clip back on the PC clipboard. Must be called on the UI thread.</summary>
    public bool CopyClipFromHistory(Clip clip)
    {
        if (_disposed) return false;
        return _clipboard.ApplyClipFromHistory(clip);
    }

    /// <summary>
    /// Opens an image clip from history in the system default image viewer. This never writes to the
    /// clipboard and never reads the clipboard: it only validates the app-owned cached media file
    /// (existing PNG/JPEG inside the media directory) and asks the shell to open it. UI thread only.
    /// </summary>
    public ImageOpenStatus OpenImageFromHistory(Clip clip, out string? openedPath)
    {
        openedPath = null;
        if (_disposed) return ImageOpenStatus.LaunchFailed;
        if (clip is null || !clip.IsImage) return ImageOpenStatus.NotImage;
        string? candidate = null;
        if (_history.TryGetMedia(clip.Id, out var mediaPath, out _)) candidate = mediaPath;
        var resolved = ImageOpenTarget.Resolve(_history.MediaDirectory, clip.IsImage, clip.Mime, candidate, out var fullPath);
        if (resolved != ImageOpenTargetStatus.Ok || fullPath is null)
        {
            var result = resolved == ImageOpenTargetStatus.NotImage ? "not_image" : resolved == ImageOpenTargetStatus.Missing ? "missing" : "unsafe_path";
            if (result == "unsafe_path")
            {
                Logs.Clipboard.Warn("open image refused: resolved media path is not inside this app's media directory");
            }
            UiTelemetry.Event("list_open", $"seq={clip.Seq} result={result}");
            return resolved == ImageOpenTargetStatus.NotImage ? ImageOpenStatus.NotImage : ImageOpenStatus.Missing;
        }
        try
        {
            // Shell open of the app-owned cached file in the user's default image viewer (e.g. Photos).
            // FileName is the validated absolute path, not a command line; UseShellExecute lets Windows
            // choose the registered handler. No clipboard API is involved.
            Process.Start(new ProcessStartInfo
            {
                FileName = fullPath,
                UseShellExecute = true,
                Verb = "open",
            });
            openedPath = fullPath;
            UiTelemetry.Event("list_open", $"seq={clip.Seq} result=ok");
            return ImageOpenStatus.Opened;
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"open image failed: {ex.GetType().Name}: {ex.Message}");
            UiTelemetry.Event("list_open", $"seq={clip.Seq} result=launch_failed");
            return ImageOpenStatus.LaunchFailed;
        }
    }

    /// <summary>Copies internal UI text (e.g. the PC address) without adding it to history.</summary>
    public bool CopyUiText(string text)
    {
        if (_disposed) return false;
        return _clipboard.CopyUiText(text);
    }

    /// <summary>Clears history and cached images. Returns false when the disk write failed.</summary>
    public bool ClearHistory()
    {
        if (_disposed) return false;
        return _history.Clear();
    }

    /// <summary>A snapshot of all clips in ascending sequence order (oldest first).</summary>
    public List<Clip> GetClips() => _history.GetAll();

    public bool TryGetMedia(string clipId, out string? path)
    {
        if (_history.TryGetMedia(clipId, out var mediaPath, out _))
        {
            path = mediaPath;
            return true;
        }
        path = null;
        return false;
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        try { _history.ClipAdded -= OnHistoryClipAdded; } catch { /* best effort */ }
        try { _history.Cleared -= OnHistoryCleared; } catch { /* best effort */ }
        try { _history.PersistenceError -= OnHistoryPersistenceError; } catch { /* best effort */ }
        try { _clipboard.Notice -= OnClipboardNotice; } catch { /* best effort */ }
        try { _window.ClipboardUpdated -= OnClipboardUpdated; } catch { /* best effort */ }
        try { _clipboard.Dispose(); } catch (Exception ex) { Logs.Clipboard.Warn($"clipboard service dispose: {ex.GetType().Name}: {ex.Message}"); }
        try { _window.Dispose(); } catch (Exception ex) { Logs.Clipboard.Warn($"clipboard window dispose: {ex.GetType().Name}: {ex.Message}"); }
    }

    private void OnClipboardUpdated()
    {
        if (_disposed) return;
        try
        {
            _clipboard.OnClipboardUpdate();
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Exception("clipboard update dispatch failed", ex);
        }
    }

    private void OnHistoryClipAdded(Clip clip)
    {
        Post(() =>
        {
            if (_disposed) return;
            var ageMs = Math.Max(0, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() - clip.CreatedAt);
            UiTelemetry.Event("clip_ui", $"seq={clip.Seq} kind={clip.Kind} age_ms={ageMs}");
            Invoke(ClipAdded, clip, "ClipAdded");
            Invoke(HistoryChanged, "HistoryChanged");
        });
    }

    private void OnHistoryCleared()
    {
        Post(() =>
        {
            if (_disposed) return;
            UiTelemetry.Event("history_cleared");
            Invoke(HistoryChanged, "HistoryChanged");
        });
    }

    private void OnHistoryPersistenceError(string message)
    {
        Post(() =>
        {
            if (_disposed) return;
            try { PersistenceError?.Invoke(message); } catch (Exception ex) { Logs.App.Warn($"PersistenceError handler failed: {ex.GetType().Name}: {ex.Message}"); }
        });
    }

    private void OnClipboardNotice(ClipboardNotice notice)
    {
        Post(() =>
        {
            if (_disposed) return;
            UiTelemetry.Event("notice", $"key={notice.Key} is_error={(notice.IsError ? 1 : 0)}");
            try { Notice?.Invoke(notice); } catch (Exception ex) { Logs.Clipboard.Warn($"Notice handler failed: {ex.GetType().Name}: {ex.Message}"); }
        });
    }

    private static void Invoke(Action? handler, string name)
    {
        try
        {
            handler?.Invoke();
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"{name} handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private static void Invoke<T>(Action<T>? handler, T value, string name)
    {
        try
        {
            handler?.Invoke(value);
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"{name} handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    /// <summary>Marshals an event onto the UI thread using the dedicated clipboard window.</summary>
    private void Post(Action action)
    {
        if (_disposed) return;
        try
        {
            if (_window.IsDisposed) return;
            if (_window.InvokeRequired) _window.BeginInvoke(action);
            else action();
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"clipboard event marshal: {ex.GetType().Name}: {ex.Message}");
        }
    }
}
