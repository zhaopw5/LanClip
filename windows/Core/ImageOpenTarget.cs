namespace LanClip.Core;

public enum ImageOpenTargetStatus
{
    Ok,
    NotImage,
    Missing,
    OutsideMediaDirectory,
    InvalidPath,
}

/// <summary>
/// Resolves the on-disk image that a clipboard-history image card may open in the default viewer.
/// Pure and side-effect free: only resolves/validates an existing PNG/JPEG inside the app's own
/// media directory. The caller launches the viewer; this type never starts a process.
/// </summary>
public static class ImageOpenTarget
{
    public static ImageOpenTargetStatus Resolve(
        string mediaDirectory,
        bool isImage,
        string? mime,
        string? candidatePath,
        out string? resolvedPath)
    {
        resolvedPath = null;
        if (!isImage || mime is not ("image/png" or "image/jpeg"))
        {
            return ImageOpenTargetStatus.NotImage;
        }
        if (string.IsNullOrWhiteSpace(candidatePath))
        {
            return ImageOpenTargetStatus.Missing;
        }
        try
        {
            if (string.IsNullOrWhiteSpace(mediaDirectory))
            {
                return ImageOpenTargetStatus.InvalidPath;
            }
            var root = Path.GetFullPath(mediaDirectory).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                       + Path.DirectorySeparatorChar;
            var full = Path.GetFullPath(candidatePath);
            if (!full.StartsWith(root, StringComparison.OrdinalIgnoreCase))
            {
                return ImageOpenTargetStatus.OutsideMediaDirectory;
            }
            if (!File.Exists(full))
            {
                return ImageOpenTargetStatus.Missing;
            }
            resolvedPath = full;
            return ImageOpenTargetStatus.Ok;
        }
        catch
        {
            return ImageOpenTargetStatus.InvalidPath;
        }
    }
}
