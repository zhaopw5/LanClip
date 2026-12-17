using System.Buffers.Binary;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace LanClip.Services;

public sealed record EncodedImage(byte[] Bytes, string Mime, int Width, int Height);

public static class ImageUtil
{
    public const int MaxImageBytes = 10 * 1024 * 1024;
    public const int MaxTextChars = 100_000;
    private const int MaxDimension = 4096;
    private const long MaxPixels = 40_000_000;
    private const long MaxDecompressedBytes = 180L * 1024 * 1024;
    private static readonly uint[] Crc32Table = BuildCrc32Table();

    public static string? DetectMime(byte[] bytes)
    {
        if (bytes.Length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 &&
            bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A)
        {
            return "image/png";
        }
        if (bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF)
        {
            return "image/jpeg";
        }
        return null;
    }

    public static bool IsSupportedMime(string? mime) => mime is "image/png" or "image/jpeg";

    public static bool TryValidateImage(byte[] bytes, out string mime, out int width, out int height, out string? error)
    {
        mime = "";
        width = 0;
        height = 0;
        error = null;
        if (bytes.Length == 0)
        {
            error = "empty image";
            return false;
        }
        if (bytes.Length > MaxImageBytes)
        {
            error = "image exceeds 10 MiB";
            return false;
        }

        var detected = DetectMime(bytes);
        if (detected is null)
        {
            error = "unsupported image signature";
            return false;
        }

        try
        {
            using var stream = new MemoryStream(bytes, writable: false);
            using var image = Image.FromStream(stream, useEmbeddedColorManagement: false, validateImageData: true);
            width = image.Width;
            height = image.Height;
            if (width <= 0 || height <= 0 || (long)width * height > MaxPixels || width > 10000 || height > 10000)
            {
                error = "image dimensions out of range";
                return false;
            }

            // GDI+ is lenient about truncated PNG/JPEG data, so validate the container first:
            // PNG chunks + CRC32 + complete zlib scanline stream; JPEG must end with an EOI marker.
            if (detected == "image/png")
            {
                if (!ValidatePngStructure(bytes, width, height, out error)) return false;
            }
            else
            {
                if (!ValidateJpegStructure(bytes, out error)) return false;
            }

            // Force a real full-pixel decode so malformed payloads do not enter history.
            using var bitmap = new Bitmap(image);
            if (bitmap.Width != width || bitmap.Height != height)
            {
                error = "image decode mismatch";
                return false;
            }
            ForceFullDecode(bitmap);
            mime = detected;
            return true;
        }
        catch (Exception ex)
        {
            error = $"{ex.GetType().Name}: {ex.Message}";
            return false;
        }
    }

    private static void ForceFullDecode(Bitmap bitmap)
    {
        var rect = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        var data = bitmap.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            var row = new byte[bitmap.Width * 4];
            for (var y = 0; y < bitmap.Height; y++)
            {
                Marshal.Copy(IntPtr.Add(data.Scan0, y * data.Stride), row, 0, row.Length);
            }
        }
        finally
        {
            bitmap.UnlockBits(data);
        }
    }

    private static bool ValidateJpegStructure(byte[] bytes, out string? error)
    {
        error = null;
        if (bytes.Length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8 || bytes[2] != 0xFF)
        {
            error = "JPEG signature invalid";
            return false;
        }
        // A complete JPEG ends with the EOI marker FF D9 (allow a little trailing zero padding).
        var start = Math.Max(0, bytes.Length - 64);
        var hasEoi = false;
        for (var i = bytes.Length - 2; i >= start; i--)
        {
            if (bytes[i] == 0xFF && bytes[i + 1] == 0xD9)
            {
                hasEoi = true;
                break;
            }
        }
        if (!hasEoi)
        {
            error = "JPEG missing EOI marker (truncated)";
            return false;
        }
        return true;
    }

    private static bool ValidatePngStructure(byte[] bytes, int decodedWidth, int decodedHeight, out string? error)
    {
        error = null;
        ReadOnlySpan<byte> span = bytes;
        if (span.Length < 8 + 25 + 12 || !span[..8].SequenceEqual(new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A }))
        {
            error = "PNG signature invalid";
            return false;
        }

        var pos = 8;
        var seenIhdr = false;
        var seenIdat = false;
        var seenIend = false;
        var seenPlte = false;
        var width = 0;
        var height = 0;
        int bitDepth = 0, colorType = 0, interlace = 0;
        using var idatData = new MemoryStream();

        while (pos + 12 <= span.Length)
        {
            var chunkLength = BinaryPrimitives.ReadInt32BigEndian(span.Slice(pos, 4));
            if (chunkLength < 0 || chunkLength > span.Length - pos - 12)
            {
                error = "PNG chunk length invalid or truncated";
                return false;
            }
            var type = Encoding.ASCII.GetString(span.Slice(pos + 4, 4));
            var expectedCrc = BinaryPrimitives.ReadUInt32BigEndian(span.Slice(pos + 8 + chunkLength, 4));
            var actualCrc = Crc32(span.Slice(pos + 4, 4 + chunkLength));
            if (expectedCrc != actualCrc)
            {
                error = $"PNG CRC mismatch in {type} chunk";
                return false;
            }

            var data = span.Slice(pos + 8, chunkLength);
            if (!seenIhdr)
            {
                if (type != "IHDR" || chunkLength != 13)
                {
                    error = "PNG missing IHDR chunk";
                    return false;
                }
                width = BinaryPrimitives.ReadInt32BigEndian(data.Slice(0, 4));
                height = BinaryPrimitives.ReadInt32BigEndian(data.Slice(4, 4));
                bitDepth = data[8];
                colorType = data[9];
                var compression = data[10];
                var filter = data[11];
                interlace = data[12];
                if (width <= 0 || height <= 0 || compression != 0 || filter != 0 || interlace is not (0 or 1))
                {
                    error = "PNG IHDR fields invalid";
                    return false;
                }
                var depthValid = colorType switch
                {
                    0 => bitDepth is 1 or 2 or 4 or 8 or 16,
                    2 => bitDepth is 8 or 16,
                    3 => bitDepth is 1 or 2 or 4 or 8,
                    4 => bitDepth is 8 or 16,
                    6 => bitDepth is 8 or 16,
                    _ => false,
                };
                if (!depthValid)
                {
                    error = "PNG color type / bit depth invalid";
                    return false;
                }
                seenIhdr = true;
            }
            else if (type == "PLTE")
            {
                seenPlte = true;
            }
            else if (type == "IDAT")
            {
                seenIdat = true;
                idatData.Write(data);
            }
            else if (type == "IEND")
            {
                if (chunkLength != 0)
                {
                    error = "PNG IEND chunk invalid";
                    return false;
                }
                seenIend = true;
                pos += 12 + chunkLength;
                break;
            }
            pos += 12 + chunkLength;
        }

        if (!seenIhdr || !seenIdat || !seenIend || (colorType == 3 && !seenPlte))
        {
            error = "PNG is missing required chunks (IHDR/IDAT/IEND/PLTE)";
            return false;
        }
        if (width != decodedWidth || height != decodedHeight)
        {
            error = "PNG header dimensions disagree with decoded image";
            return false;
        }

        var channels = colorType switch { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4, _ => 0 };
        long expected;
        if (interlace == 0)
        {
            var rowBytes = ((long)width * channels * bitDepth + 7) / 8;
            expected = (rowBytes + 1) * height;
        }
        else
        {
            int[] xStart = { 0, 4, 0, 2, 0, 1, 0 };
            int[] yStart = { 0, 0, 4, 0, 2, 0, 1 };
            int[] xStep = { 8, 8, 4, 4, 2, 2, 1 };
            int[] yStep = { 8, 8, 8, 4, 4, 2, 2 };
            expected = 0;
            for (var pass = 0; pass < 7; pass++)
            {
                var pw = width <= xStart[pass] ? 0 : (width - xStart[pass] + xStep[pass] - 1) / xStep[pass];
                var ph = height <= yStart[pass] ? 0 : (height - yStart[pass] + yStep[pass] - 1) / yStep[pass];
                if (pw <= 0 || ph <= 0) continue;
                var rowBytes = ((long)pw * channels * bitDepth + 7) / 8;
                expected += (rowBytes + 1) * ph;
            }
        }
        if (expected <= 0 || expected > MaxDecompressedBytes)
        {
            error = "PNG decompressed size out of allowed range";
            return false;
        }

        idatData.Position = 0;
        try
        {
            using var zlib = new ZLibStream(idatData, CompressionMode.Decompress, leaveOpen: false);
            var buffer = new byte[64 * 1024];
            long total = 0;
            int read;
            while ((read = zlib.Read(buffer, 0, buffer.Length)) > 0)
            {
                total += read;
                if (total > MaxDecompressedBytes)
                {
                    error = "PNG decompressed data exceeds limit";
                    return false;
                }
                if (total > expected)
                {
                    error = "PNG scanline data larger than expected";
                    return false;
                }
            }
            if (total != expected)
            {
                error = $"PNG pixel data truncated or incomplete ({total} of {expected} bytes)";
                return false;
            }
        }
        catch (Exception ex)
        {
            error = $"PNG compressed pixel data is invalid: {ex.GetType().Name}";
            return false;
        }

        return true;
    }

    private static uint Crc32(ReadOnlySpan<byte> data)
    {
        var crc = 0xFFFFFFFFu;
        foreach (var b in data)
        {
            crc = Crc32Table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        }
        return crc ^ 0xFFFFFFFFu;
    }

    private static uint[] BuildCrc32Table()
    {
        var table = new uint[256];
        for (uint n = 0; n < 256; n++)
        {
            var c = n;
            for (var k = 0; k < 8; k++)
            {
                c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            }
            table[n] = c;
        }
        return table;
    }

    public static Bitmap? LoadBitmap(byte[] bytes)
    {
        try
        {
            using var stream = new MemoryStream(bytes, writable: false);
            using var image = Image.FromStream(stream, useEmbeddedColorManagement: false, validateImageData: true);
            return new Bitmap(image);
        }
        catch
        {
            return null;
        }
    }

    /// <summary>
    /// Turns whatever was on the Windows clipboard into a PNG (preferred, keeps alpha) or JPEG (for huge photos),
    /// always within the 10 MiB protocol limit.
    /// </summary>
    public static EncodedImage? PrepareClipboardImage(Image source)
    {
        try
        {
            using var original = Normalize(source);
            if (original.Width <= 0 || original.Height <= 0) return null;

            using var png = EncodePng(original);
            if (png.Length <= MaxImageBytes)
            {
                return new EncodedImage(png.ToArray(), "image/png", original.Width, original.Height);
            }

            var scaled = original;
            var ownScaled = false;
            if (Math.Max(original.Width, original.Height) > 2560)
            {
                scaled = Resize(original, 2560);
                ownScaled = true;
            }

            try
            {
                foreach (var quality in new long[] { 90, 82, 72 })
                {
                    using var jpeg = EncodeJpeg(scaled, quality);
                    if (jpeg.Length <= MaxImageBytes)
                    {
                        return new EncodedImage(jpeg.ToArray(), "image/jpeg", scaled.Width, scaled.Height);
                    }
                }
            }
            finally
            {
                if (ownScaled) scaled.Dispose();
            }

            return null;
        }
        catch (Exception ex)
        {
            Core.Logs.Clipboard.Warn($"clipboard image encode failed: {ex.GetType().Name}: {ex.Message}");
            return null;
        }
    }

    private static Bitmap Normalize(Image source)
    {
        var width = source.Width;
        var height = source.Height;
        if (width <= 0 || height <= 0) throw new ArgumentException("image has no area");

        if (Math.Max(width, height) > MaxDimension)
        {
            var scale = (double)MaxDimension / Math.Max(width, height);
            width = Math.Max(1, (int)Math.Round(width * scale));
            height = Math.Max(1, (int)Math.Round(height * scale));
        }

        var bitmap = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        using var graphics = Graphics.FromImage(bitmap);
        graphics.Clear(Color.Transparent);
        graphics.CompositingMode = CompositingMode.SourceCopy;
        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
        graphics.DrawImage(source, new Rectangle(0, 0, width, height), 0, 0, source.Width, source.Height, GraphicsUnit.Pixel);
        return bitmap;
    }

    private static Bitmap Resize(Image source, int maxDimension)
    {
        var scale = (double)maxDimension / Math.Max(source.Width, source.Height);
        var width = Math.Max(1, (int)Math.Round(source.Width * scale));
        var height = Math.Max(1, (int)Math.Round(source.Height * scale));
        var result = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        using var graphics = Graphics.FromImage(result);
        graphics.Clear(Color.White);
        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
        graphics.DrawImage(source, new Rectangle(0, 0, width, height));
        return result;
    }

    private static MemoryStream EncodePng(Bitmap image)
    {
        var stream = new MemoryStream();
        image.Save(stream, ImageFormat.Png);
        stream.Position = 0;
        return stream;
    }

    private static MemoryStream EncodeJpeg(Bitmap image, long quality)
    {
        using var flattened = new Bitmap(image.Width, image.Height, PixelFormat.Format24bppRgb);
        using (var graphics = Graphics.FromImage(flattened))
        {
            graphics.Clear(Color.White);
            graphics.DrawImage(image, 0, 0, image.Width, image.Height);
        }
        var codec = ImageCodecInfo.GetImageEncoders().First(c => c.FormatID == ImageFormat.Jpeg.Guid);
        using var parameters = new EncoderParameters(1);
        parameters.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
        var stream = new MemoryStream();
        flattened.Save(stream, codec, parameters);
        stream.Position = 0;
        return stream;
    }

    /// <summary>Hash of decoded pixels, used only to recognize echoes of our own clipboard writes.</summary>
    public static string PixelFingerprint(Image image)
    {
        using var normalized = Normalize(image);
        using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        var rect = new Rectangle(0, 0, normalized.Width, normalized.Height);
        var data = normalized.LockBits(rect, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            var row = new byte[normalized.Width * 4];
            for (var y = 0; y < normalized.Height; y++)
            {
                Marshal.Copy(IntPtr.Add(data.Scan0, y * data.Stride), row, 0, row.Length);
                hash.AppendData(row);
            }
            var prefix = System.Text.Encoding.UTF8.GetBytes($"{normalized.Width}x{normalized.Height}:");
            hash.AppendData(prefix);
            return Convert.ToHexString(hash.GetHashAndReset()).ToLowerInvariant();
        }
        finally
        {
            normalized.UnlockBits(data);
        }
    }
}
