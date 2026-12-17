using System.Drawing.Drawing2D;
using System.Globalization;
using LanClip.Core;

namespace LanClip.UI;

public sealed class DeviceRow : Control
{
    private readonly DeviceView _device;

    public DeviceRow(DeviceView device)
    {
        _device = device;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        TabStop = false;
        Margin = new Padding(0);
        BackColor = Theme.Surface;
        AccessibleName = device.Name;
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Height = Theme.S(this, 42);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Parent?.BackColor ?? Theme.Surface);
        if (Width < 20 || Height < 10) return;
        var s = Theme.Scale(this);
        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        using var path = Theme.RoundRect(rect, Theme.S(this, 10));
        var online = _device.IsOnline;
        using (var brush = new SolidBrush(online ? Color.FromArgb(240, 253, 250) : Color.FromArgb(248, 250, 252)))
        {
            g.FillPath(brush, path);
        }
        using (var pen = new Pen(online ? Color.FromArgb(153, 246, 228) : Theme.Border, 1f))
        {
            g.DrawPath(pen, path);
        }

        var statusText = L10n.T(online ? "windows.connect.device_online" : "windows.connect.device_offline");
        var statusWidth = TextLayout.Measure(statusText, Theme.FontBadge);
        var statusLeft = Width - Theme.S(this, 12) - statusWidth;
        var dotR = Theme.S(this, 3);
        var dotX = statusLeft - Theme.S(this, 11);
        var centerY = Height / 2f;
        using (var dotBrush = new SolidBrush(online ? Theme.Teal : Theme.GrayDot))
        {
            g.FillEllipse(dotBrush, dotX, centerY - dotR, dotR * 2, dotR * 2);
        }
        TextRenderer.DrawText(g, statusText, Theme.FontBadge, new Rectangle(statusLeft, 0, statusWidth + Theme.S(this, 2), Height),
            online ? Theme.TealText : Theme.Muted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        var textLeft = Theme.S(this, 12);
        var nameWidth = Math.Max(Theme.S(this, 20), dotX - Theme.S(this, 8) - textLeft);
        TextRenderer.DrawText(g, _device.Name, Theme.FontSmallBold, new Rectangle(textLeft, Theme.S(this, 4), nameWidth, Theme.S(this, 18)),
            Theme.Text, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        string timeText;
        if (_device.LastSeenAt <= 0)
        {
            timeText = L10n.T("windows.connect.device_never_seen");
        }
        else
        {
            var local = DateTimeOffset.FromUnixTimeMilliseconds(_device.LastSeenAt).ToLocalTime();
            var pattern = local.Date == DateTimeOffset.Now.Date ? "t" : "g";
            timeText = L10n.F("windows.connect.device_last_seen", local.ToString(pattern, CultureInfo.CurrentCulture));
        }
        TextRenderer.DrawText(g, timeText, Theme.FontTiny, new Rectangle(textLeft, Theme.S(this, 22), nameWidth, Theme.S(this, 16)),
            Theme.Muted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }
}
