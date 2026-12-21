using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Globalization;
using LanClip.Services;

namespace LanClip.Core;

/// <summary>
/// In-memory clipboard history + atomic JSON/media persistence.
/// Sequence numbers are monotonic high-water marks and never move backwards, even after clearing history.
/// </summary>
public sealed class HistoryStore
{
    public const int MaxClips = 200;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = false,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
        DefaultIgnoreCondition = System.Text.Json.Serialization.JsonIgnoreCondition.WhenWritingNull,
    };

    private readonly AppPaths _paths;
    private readonly object _gate = new();
    private readonly List<Clip> _clips = new(); // ascending seq
    private long _nextSeq = 1;
    private TaskCompletionSource _change = NewSignal();

    public event Action<Clip>? ClipAdded;
    public event Action? Cleared;
    public event Action<string>? PersistenceError;

    public HistoryStore(AppPaths paths)
    {
        _paths = paths;
        Load();
    }

    private static TaskCompletionSource NewSignal() => new(TaskCreationOptions.RunContinuationsAsynchronously);

    private void Load()
    {
        var persistedNextSeq = ReadPersistedNextSeq();
        try
        {
            if (!File.Exists(_paths.HistoryFile))
            {
                _nextSeq = Math.Max(1, persistedNextSeq);
                SaveSeqStateLocked();
                Logs.App.Info($"history: starting empty, nextSeq={_nextSeq}");
                return;
            }

            var json = File.ReadAllText(_paths.HistoryFile);
            var model = JsonSerializer.Deserialize<HistoryFileModel>(json, JsonOptions);
            if (model is null)
            {
                _nextSeq = Math.Max(1, persistedNextSeq);
                SaveSeqStateLocked();
                return;
            }

            var loaded = new List<Clip>();
            long maxSeq = 0;
            foreach (var clip in model.Clips.OrderBy(c => c.Seq))
            {
                if (string.IsNullOrWhiteSpace(clip.Id) || clip.Seq <= 0) continue;
                if (!IsSafeClipId(clip.Id)) continue;
                if (clip.Kind == ClipKinds.Image)
                {
                    clip.Mime = ImageUtil.IsSupportedMime(clip.Mime) ? clip.Mime : null;
                    if (clip.Mime is null || !File.Exists(MediaPathFor(clip.Id, clip.Mime))) continue;
                }
                else if (clip.Kind == ClipKinds.Text && string.IsNullOrEmpty(clip.Text))
                {
                    continue;
                }
                else if (clip.Kind == ClipKinds.Text)
                {
                    clip.Kind = ClipKinds.Text;
                }
                else
                {
                    continue;
                }

                loaded.Add(clip);
                if (clip.Seq > maxSeq) maxSeq = clip.Seq;
            }

            if (loaded.Count > MaxClips)
            {
                loaded = loaded.Skip(loaded.Count - MaxClips).ToList();
            }

            _clips.AddRange(loaded);
            _nextSeq = Math.Max(model.NextSeq, maxSeq + 1);
            if (persistedNextSeq > _nextSeq) _nextSeq = persistedNextSeq;
            if (_nextSeq < 1) _nextSeq = 1;
            SaveSeqStateLocked();
            Logs.App.Info($"history: loaded {_clips.Count} clips, nextSeq={_nextSeq}");
        }
        catch (Exception ex)
        {
            Logs.App.Error($"history: load failed, starting empty but preserving sequence high-water mark: {ex.GetType().Name}: {ex.Message}");
            try
            {
                File.Copy(_paths.HistoryFile, _paths.HistoryFile + ".broken", overwrite: true);
            }
            catch
            {
                // Best effort.
            }
            _clips.Clear();
            _nextSeq = Math.Max(1, persistedNextSeq);
            SaveSeqStateLocked();
            Logs.App.Info($"history: sequence high-water mark preserved, nextSeq={_nextSeq}");
        }
    }

    private long ReadPersistedNextSeq()
    {
        try
        {
            if (!File.Exists(_paths.SeqFile)) return 0;
            var raw = File.ReadAllText(_paths.SeqFile).Trim();
            if (long.TryParse(raw, NumberStyles.None, CultureInfo.InvariantCulture, out var value) && value >= 1)
            {
                return value;
            }
            Logs.App.Warn("history: seq state file invalid; ignoring it");
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"history: could not read seq state: {ex.GetType().Name}: {ex.Message}");
        }
        return 0;
    }

    public AddClipResult AddText(string text, string source, string sourceName, bool dedupeLatest, string? clientId = null, string? deviceId = null)
    {
        if (string.IsNullOrEmpty(text)) return new AddClipResult(AddClipStatus.Empty, Message: "empty text");
        if (text.Length > ImageUtil.MaxTextChars) return new AddClipResult(AddClipStatus.TooLarge, Message: "text too long");

        var bytes = Encoding.UTF8.GetBytes(text);
        var sha = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
        Clip? created;
        AddClipResult? duplicate = null;
        List<string>? filesToDelete = null;

        lock (_gate)
        {
            if (dedupeLatest && _clips.Count > 0 && _clips[^1].Kind == ClipKinds.Text && _clips[^1].Sha256 == sha)
            {
                return new AddClipResult(AddClipStatus.Duplicate, _clips[^1]);
            }

            var clip = new Clip
            {
                Id = NewClipId(),
                Seq = _nextSeq++,
                Kind = ClipKinds.Text,
                Text = text,
                Size = bytes.Length,
                Chars = text.Length,
                CreatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                Source = source,
                SourceName = Logs.Clean(sourceName, 48),
                Sha256 = sha,
                ClientId = string.IsNullOrWhiteSpace(clientId) ? null : clientId,
                DeviceId = string.IsNullOrWhiteSpace(deviceId) ? null : deviceId,
            };
            _clips.Add(clip);
            filesToDelete = PruneLocked();
            var saved = SaveLocked();
            created = clip;
            if (!saved)
            {
                duplicate = new AddClipResult(AddClipStatus.Error, clip, "history save failed");
            }
        }

        DeleteFiles(filesToDelete);
        if (duplicate is not null)
        {
            NotifyPersistenceError(duplicate.Message ?? "history save failed");
            return duplicate;
        }

        NotifyAdded(created!);
        Logs.Clipboard.Info($"clip added: seq={created!.Seq} kind=text source={source} chars={created.Chars} sha256={created.Sha256[..12]}");
        return new AddClipResult(AddClipStatus.Created, created);
    }

    public AddClipResult AddImage(byte[] bytes, string? declaredMime, string source, string sourceName, bool dedupeLatest, string? clientId = null, string? deviceId = null)
    {
        if (bytes.Length == 0) return new AddClipResult(AddClipStatus.Empty, Message: "empty image");
        if (bytes.Length > ImageUtil.MaxImageBytes) return new AddClipResult(AddClipStatus.TooLarge, Message: "image exceeds 10 MiB");
        if (!ImageUtil.IsSupportedMime(declaredMime)) return new AddClipResult(AddClipStatus.UnsupportedMedia, Message: "unsupported image mime");
        if (!ImageUtil.TryValidateImage(bytes, out var actualMime, out var width, out var height, out var error))
        {
            return new AddClipResult(AddClipStatus.InvalidImage, Message: error);
        }

        var sha = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant();
        Clip? created = null;
        AddClipResult? failure = null;
        bool persisted = true;
        List<string>? filesToDelete = null;

        lock (_gate)
        {
            if (dedupeLatest && _clips.Count > 0 && _clips[^1].Kind == ClipKinds.Image && _clips[^1].Sha256 == sha)
            {
                return new AddClipResult(AddClipStatus.Duplicate, _clips[^1]);
            }

            var id = NewClipId();
            var path = MediaPathFor(id, actualMime);
            try
            {
                File.WriteAllBytes(path, bytes);
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Error($"clip image write failed: {ex.GetType().Name}: {ex.Message}");
                return new AddClipResult(AddClipStatus.Error, Message: "could not save image");
            }

            var clip = new Clip
            {
                Id = id,
                Seq = _nextSeq++,
                Kind = ClipKinds.Image,
                Mime = actualMime,
                Size = bytes.Length,
                Width = width,
                Height = height,
                CreatedAt = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                Source = source,
                SourceName = Logs.Clean(sourceName, 48),
                Sha256 = sha,
                ClientId = string.IsNullOrWhiteSpace(clientId) ? null : clientId,
                DeviceId = string.IsNullOrWhiteSpace(deviceId) ? null : deviceId,
            };
            _clips.Add(clip);
            filesToDelete = PruneLocked();
            persisted = SaveLocked();
            created = clip;
            if (!persisted) failure = new AddClipResult(AddClipStatus.Error, clip, "history save failed");
        }

        DeleteFiles(filesToDelete);
        if (failure is not null)
        {
            NotifyPersistenceError(failure.Message ?? "history save failed");
            return failure;
        }

        NotifyAdded(created!);
        Logs.Clipboard.Info($"clip added: seq={created!.Seq} kind=image mime={created.Mime} bytes={created.Size} {created.Width}x{created.Height} source={source} sha256={created.Sha256[..12]}");
        return new AddClipResult(AddClipStatus.Created, created);
    }

    public async Task<ClipQueryResult> QueryAsync(long? after, int limit, int waitSeconds, CancellationToken cancellationToken)
    {
        limit = Math.Clamp(limit, 1, 100);
        if (after is null)
        {
            lock (_gate)
            {
                return SnapshotLatestLocked(limit);
            }
        }

        Task? signal = null;
        ClipQueryResult snapshot;
        lock (_gate)
        {
            snapshot = SnapshotAfterLocked(after.Value, limit, out var hasNewer);
            if (!hasNewer && waitSeconds > 0)
            {
                signal = _change.Task;
            }
        }

        if (signal is not null)
        {
            try
            {
                await signal.WaitAsync(TimeSpan.FromSeconds(Math.Clamp(waitSeconds, 0, 25)), cancellationToken).ConfigureAwait(false);
            }
            catch (TimeoutException)
            {
                // Normal long-poll timeout; return the empty snapshot below.
            }

            lock (_gate)
            {
                snapshot = SnapshotAfterLocked(after.Value, limit, out _);
            }
        }

        return snapshot;
    }

    private ClipQueryResult SnapshotLatestLocked(int limit)
    {
        var take = Math.Min(limit, _clips.Count);
        var result = _clips.Skip(_clips.Count - take).ToList();
        var latest = _clips.Count == 0 ? 0 : _clips[^1].Seq;
        var cursor = result.Count == 0 ? 0 : result[^1].Seq;
        return new ClipQueryResult(result, cursor, latest);
    }

    private ClipQueryResult SnapshotAfterLocked(long after, int limit, out bool hasNewer)
    {
        var newer = _clips.Where(c => c.Seq > after).Take(limit).ToList();
        hasNewer = _clips.Count > 0 && _clips[^1].Seq > after;
        var latest = _clips.Count == 0 ? 0 : _clips[^1].Seq;
        var cursor = newer.Count == 0 ? after : newer[^1].Seq;
        return new ClipQueryResult(newer, cursor, latest);
    }

    public List<Clip> GetAll()
    {
        lock (_gate)
        {
            return _clips.ToList();
        }
    }

    /// <summary>Absolute directory that owns cached clipboard images (used only to validate open targets).</summary>
    public string MediaDirectory => _paths.MediaDir;

    public bool TryGetMedia(string id, out string path, out Clip? clip)
    {
        path = "";
        clip = null;
        if (!IsSafeClipId(id)) return false;
        lock (_gate)
        {
            clip = _clips.FirstOrDefault(c => c.Id == id && c.Kind == ClipKinds.Image);
            if (clip?.Mime is null || !ImageUtil.IsSupportedMime(clip.Mime)) return false;
            path = MediaPathFor(clip.Id, clip.Mime);
            return File.Exists(path);
        }
    }

    public bool Clear()
    {
        try
        {
            lock (_gate)
            {
                _clips.Clear();
                var changed = SaveLocked();
                if (!changed) return false;
            }

            try
            {
                if (Directory.Exists(_paths.MediaDir))
                {
                    foreach (var file in Directory.EnumerateFiles(_paths.MediaDir))
                    {
                        try { File.Delete(file); } catch { /* best effort */ }
                    }
                }
            }
            catch (Exception ex)
            {
                Logs.App.Warn($"clear media files: {ex.GetType().Name}: {ex.Message}");
            }

            try { Cleared?.Invoke(); } catch (Exception ex) { Logs.App.Warn($"Cleared handler: {ex.Message}"); }
            Logs.Clipboard.Info("clip history cleared");
            return true;
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Error($"clear history failed: {ex.GetType().Name}: {ex.Message}");
            return false;
        }
    }

    private bool SaveLocked()
    {
        SaveSeqStateLocked();
        try
        {
            var model = new HistoryFileModel { NextSeq = _nextSeq, Clips = _clips };
            var json = JsonSerializer.Serialize(model, JsonOptions);
            var temp = _paths.HistoryFile + ".tmp";
            File.WriteAllText(temp, json, new UTF8Encoding(false));
            File.Move(temp, _paths.HistoryFile, overwrite: true);
            return true;
        }
        catch (Exception ex)
        {
            Logs.App.Error($"history save failed: {ex.GetType().Name}: {ex.Message}");
            return false;
        }
    }

    private void SaveSeqStateLocked()
    {
        try
        {
            var temp = _paths.SeqFile + ".tmp";
            File.WriteAllText(temp, _nextSeq.ToString(CultureInfo.InvariantCulture), new UTF8Encoding(false));
            File.Move(temp, _paths.SeqFile, overwrite: true);
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"history: seq state save failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private List<string> PruneLocked()
    {
        var files = new List<string>();
        while (_clips.Count > MaxClips)
        {
            var oldest = _clips[0];
            _clips.RemoveAt(0);
            if (oldest.Kind == ClipKinds.Image && oldest.Mime is not null)
            {
                files.Add(MediaPathFor(oldest.Id, oldest.Mime));
            }
        }
        return files;
    }

    private void DeleteFiles(List<string>? files)
    {
        if (files is null) return;
        foreach (var file in files)
        {
            try
            {
                var full = Path.GetFullPath(file);
                if (full.StartsWith(Path.GetFullPath(_paths.MediaDir) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                {
                    File.Delete(full);
                }
            }
            catch
            {
                // Best effort.
            }
        }
    }

    private void NotifyAdded(Clip clip)
    {
        TaskCompletionSource signal;
        lock (_gate)
        {
            signal = _change;
            _change = NewSignal();
        }
        signal.TrySetResult();
        try
        {
            ClipAdded?.Invoke(clip);
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"ClipAdded handler failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private void NotifyPersistenceError(string message)
    {
        try { PersistenceError?.Invoke(message); } catch { /* ignore */ }
    }

    private string MediaPathFor(string id, string mime)
    {
        var ext = mime == "image/png" ? ".png" : ".jpg";
        return Path.Combine(_paths.MediaDir, id + ext);
    }

    private static bool IsSafeClipId(string id) =>
        id.Length == 18 && id.StartsWith("c_", StringComparison.Ordinal) && id.Skip(2).All(Uri.IsHexDigit);

    private static string NewClipId() => "c_" + Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant();
}
