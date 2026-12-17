using System.Text.Json.Serialization;

namespace LanClip.Core;

public static class ClipSources
{
    public const string Pc = "pc";
    public const string Phone = "phone";
}

public static class ClipKinds
{
    public const string Text = "text";
    public const string Image = "image";
}

public sealed class Clip
{
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("seq")] public long Seq { get; set; }
    [JsonPropertyName("kind")] public string Kind { get; set; } = ClipKinds.Text;
    [JsonPropertyName("text")] public string? Text { get; set; }
    [JsonPropertyName("mime")] public string? Mime { get; set; }
    [JsonPropertyName("size")] public long Size { get; set; }
    [JsonPropertyName("chars")] public int? Chars { get; set; }
    [JsonPropertyName("width")] public int? Width { get; set; }
    [JsonPropertyName("height")] public int? Height { get; set; }
    [JsonPropertyName("createdAt")] public long CreatedAt { get; set; }
    [JsonPropertyName("source")] public string Source { get; set; } = ClipSources.Pc;
    [JsonPropertyName("sourceName")] public string SourceName { get; set; } = "";
    [JsonPropertyName("sha256")] public string Sha256 { get; set; } = "";
    [JsonPropertyName("clientId")] public string? ClientId { get; set; }
    [JsonPropertyName("deviceId")] public string? DeviceId { get; set; }

    [JsonIgnore] public bool IsImage => Kind == ClipKinds.Image;
    [JsonIgnore] public DateTimeOffset LocalTime => DateTimeOffset.FromUnixTimeMilliseconds(CreatedAt).ToLocalTime();
}

public sealed class HistoryFileModel
{
    public long NextSeq { get; set; } = 1;
    public List<Clip> Clips { get; set; } = new();
}

public sealed class DeviceRecord
{
    public string Id { get; set; } = "";
    public string Name { get; set; } = "";
    public string Platform { get; set; } = "android";
    public string TokenHash { get; set; } = "";
    public long PairedAt { get; set; }
    public long LastSeenAt { get; set; }
}

public sealed record DeviceView(string Id, string Name, string Platform, long PairedAt, long LastSeenAt, bool IsOnline);

public enum AddClipStatus
{
    Created,
    Duplicate,
    Empty,
    TooLarge,
    UnsupportedMedia,
    InvalidImage,
    Error,
}

public sealed record AddClipResult(AddClipStatus Status, Clip? Clip = null, string? Message = null);

public sealed record ClipQueryResult(IReadOnlyList<Clip> Clips, long Cursor, long LatestSeq);
