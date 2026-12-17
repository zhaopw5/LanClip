using System.Drawing.Drawing2D;
using System.Globalization;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>A single clipboard entry. Fully owner-drawn, keyboard accessible, and click-to-copy.</summary>
public sealed class ClipCard : Control
{
    private readonly Clip _clip;
    private readonly Action<Clip> _onCopy;
    private readonly Image? _thumb;
    private bool _hover;

    public Clip Clip => _clip;

    public ClipCard(Clip clip, string? imagePath, Action<Clip> onCopy)
    {
        _clip = clip;
        _onCopy = onCopy;
        if (clip.IsImage && !string.IsNullOrEmpty(imagePath))
        {
            _thumb = LoadThumbnail(imagePath);
        }
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        TabStop = true;
        Cursor = Cursors.Hand;
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = L10n.T("windows.history.copy_hint");
        BackColor = Theme.SurfaceSoft;
        Margin = new Padding(0, 0, 0, 1);
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Height = Theme.S(this, _clip.IsImage ? 132 : 108);
    }

    public void SetLocalizedAccessibility()
    {
        AccessibleName = L10n.T("windows.history.copy_hint");
    }

    private static Image? LoadThumbnail(string path)
    {
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            using var source = Image.FromStream(stream, useEmbeddedColorManagement: false, validateImageData: true);
            var max = 360;
            var scale = Math.Min(1.0, (double)max / Math.Max(source.Width, source.Height));
            var width = Math.Max(1, (int)Math.Round(source.Width * scale));
            var height = Math.Max(1, (int)Math.Round(source.Height * scale));
            var thumb = new Bitmap(width, height);
            using var g = Graphics.FromImage(thumb);
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.DrawImage(source, 0, 0, width, height);
            return thumb;
        }
        catch
        {
            return null;
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _thumb?.Dispose();
        }
        base.Dispose(disposing);
    }

    protected override void OnMouseEnter(EventArgs e)
    {
        base.OnMouseEnter(e);
        _hover = true;
        Invalidate();
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        base.OnMouseLeave(e);
        _hover = false;
        Invalidate();
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left) Focus();
    }

    protected override void OnMouseClick(MouseEventArgs e)
    {
        base.OnMouseClick(e);
        if (e.Button == MouseButtons.Left)
        {
            _onCopy(_clip);
        }
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyCode is Keys.Enter or Keys.Space)
        {
            e.Handled = true;
            e.SuppressKeyPress = true;
            _onCopy(_clip);
        }
    }

    protected override void OnGotFocus(EventArgs e)
    {
        base.OnGotFocus(e);
        Invalidate();
    }

    protected override void OnLostFocus(EventArgs e)
    {
        base.OnLostFocus(e);
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var s = Theme.Scale(this);
        var parentColor = Parent?.BackColor ?? Theme.SurfaceSoft;
        g.Clear(parentColor);
        if (Width <= 4 || Height <= 4) return;

        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        using var path = Theme.RoundRect(rect, Theme.S(this, 14));
        using (var fill = new SolidBrush(_hover ? Theme.SurfaceHover : Theme.Surface))
        {
            g.FillPath(fill, path);
        }
        var borderColor = _hover || Focused ? Color.FromArgb(147, 197, 253) : Theme.Border;
        using (var pen = new Pen(borderColor, Focused ? Math.Max(1.6f, 1.4f * s) : 1f))
        {
            g.DrawPath(pen, path);
        }

        var pad = Theme.S(this, 14);
        var top = Theme.S(this, 12);

        // Kind badge
        var kindText = L10n.T(_clip.IsImage ? "common.image" : "common.text");
        var kindFill = _clip.IsImage ? Theme.TealSoft : Theme.AccentSoft;
        var kindTextColor = _clip.IsImage ? Theme.TealText : Theme.Accent;
        var kindWidth = TextLayout.Measure(kindText, Theme.FontBadge) + Theme.S(this, 18);
        var badgeHeight = Theme.S(this, 23);
        var badgeRect = new RectangleF(pad, top, Math.Max(Theme.S(this, 36), kindWidth), badgeHeight);
        using (var badgePath = Theme.RoundRect(badgeRect, badgeHeight / 2f))
        using (var brush = new SolidBrush(kindFill))
        {
            g.FillPath(brush, badgePath);
        }
        TextRenderer.DrawText(g, kindText, Theme.FontBadge, Rectangle.Round(badgeRect), kindTextColor,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);

        // Copy chip
        var copyText = L10n.T("common.copy");
        var copyWidth = TextLayout.Measure(copyText, Theme.FontBadge) + Theme.S(this, 20);
        var copyHeight = Theme.S(this, 25);
        var copyRect = new RectangleF(Width - pad - copyWidth, top - Theme.S(this, 1), copyWidth, copyHeight);
        using (var copyPath = Theme.RoundRect(copyRect, Theme.S(this, 8)))
        using (var brush = new SolidBrush(_hover || Focused ? Theme.Accent : Theme.AccentSoft))
        {
            g.FillPath(brush, copyPath);
        }
        TextRenderer.DrawText(g, copyText, Theme.FontBadge, Rectangle.Round(copyRect), _hover || Focused ? Color.White : Theme.Accent,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);

        // Source + localized time
        var source = _clip.Source == ClipSources.Pc
            ? L10n.T("windows.history.source_pc")
            : L10n.F("windows.history.source_phone", string.IsNullOrWhiteSpace(_clip.SourceName) ? L10n.T("common.unknown") : _clip.SourceName);
        var time = FormatTime(_clip.LocalTime);
        var meta = $"{source} · {time}";
        var metaLeft = (int)Math.Round(badgeRect.Right) + Theme.S(this, 8);
        var metaWidth = Math.Max(0, (int)Math.Round(copyRect.Left) - Theme.S(this, 8) - metaLeft);
        if (metaWidth > Theme.S(this, 20))
        {
            TextRenderer.DrawText(g, meta, Theme.FontTiny, new Rectangle(metaLeft, top - Theme.S(this, 1), metaWidth, badgeHeight + Theme.S(this, 2)), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }

        var contentTop = top + badgeHeight + Theme.S(this, 10);
        if (!_clip.IsImage)
        {
            var textRect = new Rectangle(pad, contentTop, Width - pad * 2, Math.Max(1, Height - contentTop - Theme.S(this, 10)));
            var lines = TextLayout.WrapLines(_clip.Text, Theme.FontBody, textRect.Width, 4);
            var lineHeight = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + Theme.S(this, 1);
            var y = textRect.Y;
            foreach (var line in lines)
            {
                if (y + lineHeight > textRect.Bottom + Theme.S(this, 2)) break;
                TextRenderer.DrawText(g, line, Theme.FontBody, new Rectangle(textRect.X, y, textRect.Width, lineHeight), Theme.Text,
                    TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
                y += lineHeight;
            }
        }
        else
        {
            var thumbHeight = Math.Min(Theme.S(this, 82), Math.Max(Theme.S(this, 36), Height - contentTop - Theme.S(this, 12)));
            var thumbWidth = Theme.S(this, 104);
            var thumbRect = new RectangleF(pad, contentTop, thumbWidth, thumbHeight);
            using (var bgPath = Theme.RoundRect(thumbRect, Theme.S(this, 10)))
            using (var bgBrush = new SolidBrush(Color.FromArgb(241, 245, 249)))
            using (var bgPen = new Pen(Theme.Border, 1f))
            {
                g.FillPath(bgBrush, bgPath);
                g.DrawPath(bgPen, bgPath);
            }
            if (_thumb is not null)
            {
                var state = g.Save();
                using (var clipPath = Theme.RoundRect(RectangleF.Inflate(thumbRect, -1.5f, -1.5f), Theme.S(this, 9)))
                {
                    g.SetClip(clipPath, CombineMode.Intersect);
                }
                var scale = Math.Min(thumbRect.Width / _thumb.Width, thumbRect.Height / _thumb.Height);
                var drawWidth = _thumb.Width * scale;
                var drawHeight = _thumb.Height * scale;
                var dest = new RectangleF(thumbRect.X + (thumbRect.Width - drawWidth) / 2f, thumbRect.Y + (thumbRect.Height - drawHeight) / 2f, drawWidth, drawHeight);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(_thumb, dest);
                g.Restore(state);
            }
            else
            {
                TextRenderer.DrawText(g, L10n.T("windows.history.image_failed"), Theme.FontTiny, Rectangle.Round(thumbRect), Theme.Muted,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
            }

            var infoLeft = (int)Math.Round(thumbRect.Right) + Theme.S(this, 14);
            var infoWidth = Math.Max(Theme.S(this, 40), Width - pad - infoLeft);
            var widthText = ((_clip.Width ?? 0).ToString("N0", CultureInfo.CurrentCulture));
            var heightText = ((_clip.Height ?? 0).ToString("N0", CultureInfo.CurrentCulture));
            var info = L10n.F("windows.history.image_label", widthText, heightText);
            TextRenderer.DrawText(g, info, Theme.FontBodyBold, new Rectangle(infoLeft, contentTop + Theme.S(this, 2), infoWidth, Theme.S(this, 24)), Theme.Text,
                TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            var technical = $"{(_clip.Mime == "image/png" ? "PNG" : "JPG")} · {FormatBytes(_clip.Size)}";
            TextRenderer.DrawText(g, technical, Theme.FontTiny, new Rectangle(infoLeft, contentTop + Theme.S(this, 30), infoWidth, Theme.S(this, 20)), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
    }

    private static string FormatTime(DateTimeOffset time)
    {
        var local = time.ToLocalTime();
        var today = DateTimeOffset.Now.Date;
        return local.Date == today
            ? local.ToString("t", CultureInfo.CurrentCulture)
            : local.ToString("g", CultureInfo.CurrentCulture);
    }

    private static string FormatBytes(long bytes)
    {
        if (bytes >= 1024 * 1024)
        {
            return (bytes / (1024.0 * 1024.0)).ToString("0.0", CultureInfo.CurrentCulture) + " MB";
        }
        return Math.Max(1, (int)Math.Round(bytes / 1024.0)).ToString("N0", CultureInfo.CurrentCulture) + " KB";
    }
}
