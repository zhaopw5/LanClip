using System.Drawing;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using LanClip.Core;

namespace LanClip.Services;

public sealed record ClipboardNotice(string Key, object?[] Args, bool IsError);

/// <summary>
/// Owns all Windows clipboard reads and writes. Public methods are thread-safe: work is marshalled
/// onto the UI/STA thread, as required by the Windows clipboard APIs.
/// </summary>
public sealed class ClipboardService : IDisposable
{
    private readonly Control _ui;
    private readonly HistoryStore _history;
    private readonly Func<string> _serverName;
    private bool _settingClipboard;
    private string? _lastAppliedTextFp;
    private long _lastAppliedTextAt;
    private string? _lastAppliedImageFp;
    private long _lastAppliedImageAt;
    private readonly System.Windows.Forms.Timer _emptyRetryTimer;
    private int _emptyRetryAttempts;

    public event Action<ClipboardNotice>? Notice;

    public ClipboardService(Control ui, HistoryStore history, Func<string> serverName)
    {
        _ui = ui;
        _history = history;
        _serverName = serverName;
        _emptyRetryTimer = new System.Windows.Forms.Timer { Interval = 120 };
        _emptyRetryTimer.Tick += (_, _) =>
        {
            _emptyRetryTimer.Stop();
            OnClipboardUpdateCore();
        };
    }

    /// <summary>Copies internal UI text (such as the PC address) without adding it to clipboard history.</summary>
    public bool CopyUiText(string text)
    {
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): no OS clipboard write; report success so UI flows stay exercisable.
            Logs.Clipboard.Info("decision: test seam suppressed internal UI text copy (OS clipboard write skipped)");
            return true;
        }
        if (_ui.InvokeRequired)
        {
            try
            {
                var result = _ui.Invoke(new Func<bool>(() => CopyUiText(text)));
                return result is bool copied && copied;
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Warn($"could not copy UI text: {ex.GetType().Name}: {ex.Message}");
                return false;
            }
        }
        try
        {
            _lastAppliedTextFp = TextFingerprint(text);
            _lastAppliedTextAt = Environment.TickCount64;
            _settingClipboard = true;
            try
            {
                Clipboard.SetText(text, TextDataFormat.UnicodeText);
            }
            finally
            {
                _settingClipboard = false;
            }
            Logs.Clipboard.Info("decision: copied internal UI text without adding it to history");
            return true;
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"copy UI text failed: {ex.GetType().Name}: {ex.Message}");
            return false;
        }
    }

    /// <summary>Called from the form's WM_CLIPBOARDUPDATE handler (UI thread).</summary>
    public void OnClipboardUpdate()
    {
        if (TestSeams.SuppressOsClipboard)
        {
            Logs.Clipboard.Info("decision: test seam ignored clipboard update (OS clipboard listener is not registered)");
            return;
        }
        _emptyRetryAttempts = 0;
        _emptyRetryTimer.Stop();
        OnClipboardUpdateCore();
    }

    private void OnClipboardUpdateCore()
    {
        if (TestSeams.SuppressOsClipboard)
        {
            Logs.Clipboard.Info("decision: test seam ignored clipboard update core (OS clipboard read skipped)");
            return;
        }
        try
        {
            if (_settingClipboard)
            {
                Logs.Clipboard.Info("decision: ignore clipboard event raised while writing programmatically");
                _emptyRetryAttempts = 0;
                return;
            }
            var now = Environment.TickCount64;

            if (IsSensitiveClipboard())
            {
                _emptyRetryAttempts = 0;
                Logs.Clipboard.Info("decision: skip sync — sensitive clipboard marker detected");
                Raise(new ClipboardNotice("windows.status.sensitive_skipped", Array.Empty<object?>(), false));
                return;
            }

            if (!TryReadClipboard(out var text, out var image, out var readError))
            {
                _emptyRetryAttempts = 0;
                Logs.Clipboard.Warn($"decision: could not read clipboard: {readError}");
                Raise(new ClipboardNotice("windows.error.clipboard_read", new object?[] { readError ?? "unknown" }, true));
                return;
            }

            if (!string.IsNullOrEmpty(text))
            {
                _emptyRetryAttempts = 0;
                var fp = TextFingerprint(text);
                if (now - _lastAppliedTextAt < 15_000 && fp == _lastAppliedTextFp)
                {
                    Logs.Clipboard.Info("decision: ignore text echo of our own clipboard write");
                    return;
                }
                ProcessText(text, dedupeLatest: true);
                return;
            }

            if (image is not null)
            {
                _emptyRetryAttempts = 0;
                using (image)
                {
                    var fp = ImageUtil.PixelFingerprint(image);
                    if (now - _lastAppliedImageAt < 15_000 && fp == _lastAppliedImageFp)
                    {
                        Logs.Clipboard.Info("decision: ignore image echo of our own clipboard write");
                        return;
                    }
                    var encoded = ImageUtil.PrepareClipboardImage(image);
                    if (encoded is null)
                    {
                        Logs.Clipboard.Warn("decision: clipboard image could not be encoded within 10 MiB; skipped");
                        Raise(new ClipboardNotice("windows.history.too_large", Array.Empty<object?>(), true));
                        return;
                    }
                    var result = _history.AddImage(encoded.Bytes, encoded.Mime, ClipSources.Pc, _serverName(), dedupeLatest: true);
                    HandleAddResult(result, "image");
                }
                return;
            }

            // Some writers (including raw Win32 clipboard code) can post WM_CLIPBOARDUPDATE slightly
            // before the formats are readable. Re-check a few times instead of dropping the copy.
            if (_emptyRetryAttempts < 4)
            {
                _emptyRetryAttempts++;
                Logs.Clipboard.Info($"decision: clipboard update has no readable text/image yet; retry {_emptyRetryAttempts}/4 in 120ms");
                _emptyRetryTimer.Stop();
                _emptyRetryTimer.Start();
            }
            else
            {
                _emptyRetryAttempts = 0;
                Logs.Clipboard.Info("decision: clipboard update contains neither text nor an image after retries; ignored");
            }
        }
        catch (Exception ex)
        {
            _emptyRetryAttempts = 0;
            Logs.Clipboard.Exception("clipboard update handling failed", ex);
            Raise(new ClipboardNotice("windows.error.clipboard_read", new object?[] { ex.Message }, true));
        }
    }

    public void Dispose()
    {
        try
        {
            _emptyRetryTimer.Stop();
            _emptyRetryTimer.Dispose();
        }
        catch
        {
            // Best effort.
        }
    }

    /// <summary>Explicit "Sync current clipboard" action (button or tray menu). Runs on the UI thread.</summary>
    public void CaptureCurrentClipboard(bool manual = true)
    {
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): never read the OS clipboard. Nothing is added to history.
            Logs.Clipboard.Info("decision: test seam suppressed manual clipboard capture (OS clipboard read skipped; no clip added)");
            return;
        }
        try
        {
            if (IsSensitiveClipboard())
            {
                Logs.Clipboard.Info("decision: manual capture skipped — sensitive clipboard marker detected");
                Raise(new ClipboardNotice("windows.status.sensitive_skipped", Array.Empty<object?>(), false));
                return;
            }

            if (!TryReadClipboard(out var text, out var image, out var readError))
            {
                Logs.Clipboard.Warn($"manual clipboard read failed: {readError}");
                Raise(new ClipboardNotice("windows.error.clipboard_read", new object?[] { readError ?? "unknown" }, true));
                return;
            }

            if (!string.IsNullOrEmpty(text))
            {
                Logs.Clipboard.Info($"decision: manual clipboard capture kind=text chars={text.Length}");
                ProcessText(text, dedupeLatest: !manual);
                return;
            }

            if (image is not null)
            {
                using (image)
                {
                    Logs.Clipboard.Info($"decision: manual clipboard capture kind=image {image.Width}x{image.Height}");
                    var encoded = ImageUtil.PrepareClipboardImage(image);
                    if (encoded is null)
                    {
                        Logs.Clipboard.Warn("manual clipboard image too large or could not be encoded; skipped");
                        Raise(new ClipboardNotice("windows.history.too_large", Array.Empty<object?>(), true));
                        return;
                    }
                    var result = _history.AddImage(encoded.Bytes, encoded.Mime, ClipSources.Pc, _serverName(), dedupeLatest: !manual);
                    HandleAddResult(result, "image");
                }
                return;
            }

            Logs.Clipboard.Info("decision: manual capture found no text or image");
            Raise(new ClipboardNotice("windows.history.empty_clipboard", Array.Empty<object?>(), false));
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Exception("manual clipboard capture failed", ex);
            Raise(new ClipboardNotice("windows.error.clipboard_read", new object?[] { ex.Message }, true));
        }
    }

    /// <summary>
    /// Server entry point: a phone clip has just been stored. Put it on the PC clipboard.
    /// Safe to call from a Kestrel worker thread.
    /// </summary>
    public Task<bool> ApplyFromRemoteAsync(Clip clip)
    {
        if (_ui.IsDisposed) return Task.FromResult(false);
        if (!_ui.InvokeRequired)
        {
            return Task.FromResult(ApplyFromRemoteOnUi(clip));
        }

        var tcs = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        try
        {
            _ui.BeginInvoke(new Action(() =>
            {
                try
                {
                    tcs.TrySetResult(ApplyFromRemoteOnUi(clip));
                }
                catch (Exception ex)
                {
                    Logs.Clipboard.Exception("remote clipboard apply failed on UI thread", ex);
                    tcs.TrySetResult(false);
                }
            }));
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"could not marshal remote clipboard write to UI thread: {ex.GetType().Name}: {ex.Message}");
            tcs.TrySetResult(false);
        }
        return tcs.Task;
    }

    private bool ApplyFromRemoteOnUi(Clip clip)
    {
        var ok = ApplyClipOnUi(clip, applyingRemote: true);
        return ok;
    }

    /// <summary>Put an existing history clip back on the PC clipboard. Must be called on the UI thread.</summary>
    public bool ApplyClipFromHistory(Clip clip) => ApplyClipOnUi(clip, applyingRemote: false);

    private bool ApplyClipOnUi(Clip clip, bool applyingRemote)
    {
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): never write the OS clipboard. The clip is already stored in history
            // and delivered to the UI; report success so the HTTP handler, caller and UI continue
            // through the normal path (no WM_CLIPBOARDUPDATE / echo can follow because no OS write).
            Logs.Clipboard.Info($"decision: test seam suppressed OS clipboard write id={clip.Id} seq={clip.Seq} kind={clip.Kind} (remote={applyingRemote})");
            return true;
        }
        var errors = new List<string>();
        try
        {
            if (clip.Kind == ClipKinds.Text)
            {
                if (clip.Text is null) return false;
                var fp = TextFingerprint(clip.Text);
                for (var attempt = 0; attempt < 3; attempt++)
                {
                    try
                    {
                        _lastAppliedTextFp = fp;
                        _lastAppliedTextAt = Environment.TickCount64;
                        _settingClipboard = true;
                        try
                        {
                            Clipboard.SetText(clip.Text, TextDataFormat.UnicodeText);
                        }
                        finally
                        {
                            _settingClipboard = false;
                        }
                        Logs.Clipboard.Info($"decision: wrote text to PC clipboard id={clip.Id} seq={clip.Seq} chars={clip.Text.Length} sha256={clip.Sha256[..Math.Min(12, clip.Sha256.Length)]}");
                        return true;
                    }
                    catch (Exception ex)
                    {
                        errors.Add($"{ex.GetType().Name}: {ex.Message}");
                        _settingClipboard = false;
                        if (attempt < 2) Thread.Sleep(40 * (attempt + 1));
                    }
                }
            }
            else if (clip.Kind == ClipKinds.Image)
            {
                if (!_history.TryGetMedia(clip.Id, out var path, out _))
                {
                    Logs.Clipboard.Error($"decision: cannot apply image clip id={clip.Id}; media file missing");
                    Raise(new ClipboardNotice("windows.history.image_failed", Array.Empty<object?>(), true));
                    return false;
                }
                byte[] bytes;
                try
                {
                    bytes = File.ReadAllBytes(path);
                }
                catch (Exception ex)
                {
                    Logs.Clipboard.Error($"decision: cannot read image clip id={clip.Id}: {ex.GetType().Name}: {ex.Message}");
                    Raise(new ClipboardNotice("windows.error.clipboard_write", new object?[] { ex.Message }, true));
                    return false;
                }

                using var bitmap = ImageUtil.LoadBitmap(bytes);
                if (bitmap is null)
                {
                    Logs.Clipboard.Error($"decision: cannot decode image clip id={clip.Id}");
                    Raise(new ClipboardNotice("windows.history.image_failed", Array.Empty<object?>(), true));
                    return false;
                }

                var fp = ImageUtil.PixelFingerprint(bitmap);
                for (var attempt = 0; attempt < 3; attempt++)
                {
                    try
                    {
                        _lastAppliedImageFp = fp;
                        _lastAppliedImageAt = Environment.TickCount64;
                        _settingClipboard = true;
                        try
                        {
                            using var copy = new Bitmap(bitmap);
                            Clipboard.SetImage(copy);
                        }
                        finally
                        {
                            _settingClipboard = false;
                        }
                        Logs.Clipboard.Info($"decision: wrote image to PC clipboard id={clip.Id} seq={clip.Seq} {bitmap.Width}x{bitmap.Height} bytes={bytes.Length}");
                        return true;
                    }
                    catch (Exception ex)
                    {
                        errors.Add($"{ex.GetType().Name}: {ex.Message}");
                        _settingClipboard = false;
                        if (attempt < 2) Thread.Sleep(40 * (attempt + 1));
                    }
                }
            }

            Logs.Clipboard.Error($"decision: clipboard write failed id={clip.Id}: {string.Join(" | ", errors)}");
            var busy = errors.Any(e => e.Contains("CLIPBRD_E_CANT_OPEN", StringComparison.OrdinalIgnoreCase) || e.Contains("ExternalException", StringComparison.OrdinalIgnoreCase));
            Raise(busy
                ? new ClipboardNotice("windows.history.clipboard_busy", Array.Empty<object?>(), true)
                : new ClipboardNotice("windows.error.clipboard_write", new object?[] { Logs.SingleLine(errors.LastOrDefault(), 120) }, true));
            return false;
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Exception($"clipboard write failed id={clip.Id}", ex);
            Raise(new ClipboardNotice("windows.error.clipboard_write", new object?[] { ex.Message }, true));
            return false;
        }
    }

    private void ProcessText(string text, bool dedupeLatest)
    {
        if (text.Length > ImageUtil.MaxTextChars)
        {
            Logs.Clipboard.Info($"decision: text skipped, chars={text.Length} exceeds {ImageUtil.MaxTextChars}");
            Raise(new ClipboardNotice("windows.history.too_large", Array.Empty<object?>(), true));
            return;
        }
        var result = _history.AddText(text, ClipSources.Pc, _serverName(), dedupeLatest);
        HandleAddResult(result, "text");
    }

    private void HandleAddResult(AddClipResult result, string kind)
    {
        switch (result.Status)
        {
            case AddClipStatus.Created:
                break;
            case AddClipStatus.Duplicate:
                Logs.Clipboard.Info($"decision: {kind} ignored — identical to newest history clip (seq={result.Clip?.Seq})");
                break;
            case AddClipStatus.TooLarge:
                Raise(new ClipboardNotice("windows.history.too_large", Array.Empty<object?>(), true));
                break;
            case AddClipStatus.Empty:
                break;
            case AddClipStatus.InvalidImage:
                Logs.Clipboard.Warn("decision: clipboard image invalid; skipped");
                Raise(new ClipboardNotice("windows.history.image_failed", Array.Empty<object?>(), true));
                break;
            case AddClipStatus.UnsupportedMedia:
            case AddClipStatus.Error:
                Logs.Clipboard.Error($"decision: clipboard {kind} not stored: {result.Message}");
                Raise(new ClipboardNotice("windows.history.too_large", Array.Empty<object?>(), true));
                break;
        }
    }

    private bool TryReadClipboard(out string? text, out Image? image, out string? error)
    {
        text = null;
        image = null;
        error = null;
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): no OS clipboard read; the callers above already short-circuit.
            return true;
        }
        Exception? last = null;
        for (var attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                if (Clipboard.ContainsText(TextDataFormat.UnicodeText))
                {
                    var value = Clipboard.GetText(TextDataFormat.UnicodeText);
                    if (!string.IsNullOrEmpty(value))
                    {
                        text = value;
                        return true;
                    }
                }
                else if (Clipboard.ContainsText(TextDataFormat.Text))
                {
                    var value = Clipboard.GetText(TextDataFormat.Text);
                    if (!string.IsNullOrEmpty(value))
                    {
                        text = value;
                        return true;
                    }
                }

                if (Clipboard.ContainsImage())
                {
                    var value = Clipboard.GetImage();
                    if (value is not null)
                    {
                        image = value;
                        return true;
                    }
                }
                return true;
            }
            catch (Exception ex)
            {
                last = ex;
                if (attempt < 2) Thread.Sleep(35 * (attempt + 1));
            }
        }
        error = last is null ? "clipboard unavailable" : $"{last.GetType().Name}: {last.Message}";
        return false;
    }

    /// <summary>Honours the markers password managers and Windows use to keep secrets out of clipboard monitors.</summary>
    private static bool IsSensitiveClipboard()
    {
        if (TestSeams.SuppressOsClipboard) return false;
        try
        {
            if (Clipboard.ContainsData("ExcludeClipboardContentFromMonitorProcessing")) return true;
            var historyFlag = Clipboard.GetData("CanIncludeInClipboardHistory");
            switch (historyFlag)
            {
                case int i when i == 0:
                    return true;
                case byte[] { Length: >= 4 } bytes when BitConverter.ToInt32(bytes, 0) == 0:
                    return true;
                case MemoryStream stream:
                {
                    stream.Position = 0;
                    if (stream.Length >= 4)
                    {
                        Span<byte> buffer = stackalloc byte[4];
                        var read = stream.Read(buffer);
                        if (read == 4 && BitConverter.ToInt32(buffer) == 0) return true;
                    }
                    break;
                }
            }
        }
        catch
        {
            // A failure to inspect optional privacy markers should not block normal clipboard use.
        }
        return false;
    }

    private static string TextFingerprint(string text)
    {
        var normalized = text.Replace("\r\n", "\n").Replace('\r', '\n');
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(normalized))).ToLowerInvariant();
    }

    private void Raise(ClipboardNotice notice)
    {
        try
        {
            Notice?.Invoke(notice);
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"Notice handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }
}
