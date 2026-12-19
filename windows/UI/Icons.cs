using System.Drawing.Drawing2D;

namespace LanClip.UI;

/// <summary>Line-icon set used across the Signal Paper shell. Drawn as vectors so they stay crisp at 100/125/150% DPI.</summary>
public enum IconKind
{
    None,
    Clipboard,
    Transfer,
    Devices,
    Settings,
    Logs,
    History,
    Send,
    Copy,
    Text,
    Image,
    Shield,
    Check,
    CheckCircle,
    AlertCircle,
    Clock,
    Refresh,
    Phone,
    Qr,
    FolderOpen,
    ChevronRight,
    ChevronDown,
    Globe,
    Info,
    Help,
    WifiOff,
    Wifi,
    ArrowLeft,
    Lock,
    Stop,
    Download,
    Upload,
    Monitor,
}

/// <summary>
/// Vector icon painter. All coordinates are authored on the 24×24 grid of the Phase 06 prototype
/// line-icon set and scaled into the target box, so the stroke weight scales with the icon size.
/// </summary>
public static class IconPainter
{
    public static void Draw(Graphics g, IconKind kind, RectangleF box, Color color, Color? background = null, float stroke = 1.7f)
    {
        if (kind == IconKind.None || box.Width <= 0 || box.Height <= 0) return;
        var size = Math.Min(box.Width, box.Height);
        var scale = size / 24f;
        var state = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.TranslateTransform(box.X + (box.Width - 24f * scale) / 2f, box.Y + (box.Height - 24f * scale) / 2f);
        g.ScaleTransform(scale, scale);
        using var pen = new Pen(color, stroke) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
        using var brush = new SolidBrush(color);
        using var bgBrush = new SolidBrush(background ?? Color.Transparent);

        void L(float x1, float y1, float x2, float y2) => g.DrawLine(pen, x1, y1, x2, y2);
        void Circle(float cx, float cy, float r)
        {
            g.DrawEllipse(pen, cx - r, cy - r, r * 2, r * 2);
        }
        void Dot(float cx, float cy, float r) => g.FillEllipse(brush, cx - r, cy - r, r * 2, r * 2);
        void RR(float x, float y, float w, float h, float r)
        {
            using var p = Theme.RoundRect(new RectangleF(x, y, w, h), r);
            g.DrawPath(pen, p);
        }
        void Poly(bool close, params float[] xy)
        {
            using var p = new GraphicsPath();
            for (var i = 0; i + 1 < xy.Length; i += 2)
            {
                if (i == 0) p.AddLine(xy[i], xy[i + 1], xy[i], xy[i + 1]);
                else p.AddLine(xy[i - 2], xy[i - 1], xy[i], xy[i + 1]);
            }
            if (close) p.CloseFigure();
            g.DrawPath(pen, p);
        }
        void Arc(float x, float y, float w, float h, float start, float sweep) => g.DrawArc(pen, x, y, w, h, start, sweep);

        switch (kind)
        {
            case IconKind.Clipboard:
                RR(8f, 2.6f, 8f, 4.2f, 1.6f);
                RR(4f, 6.8f, 16f, 14.3f, 2.6f);
                L(8.4f, 11.2f, 15.6f, 11.2f);
                L(8.4f, 15.4f, 13f, 15.4f);
                break;

            case IconKind.Transfer:
                L(4f, 8.2f, 17.4f, 8.2f);
                Poly(false, 13.4f, 4.2f, 17.4f, 8.2f, 13.4f, 12.2f);
                L(20f, 15.8f, 6.6f, 15.8f);
                Poly(false, 10.6f, 11.8f, 6.6f, 15.8f, 10.6f, 19.8f);
                break;

            case IconKind.Devices:
                RR(2.6f, 4.2f, 13f, 9.8f, 1.8f);
                L(6f, 18.4f, 11.6f, 18.4f);
                L(8.8f, 14f, 8.8f, 18.4f);
                RR(16.6f, 9.2f, 4.8f, 9.8f, 1.5f);
                L(18.5f, 16.4f, 19.5f, 16.4f);
                break;

            case IconKind.Settings:
                {
                    Circle(12f, 12f, 3.1f);
                    Circle(12f, 12f, 7.1f);
                    for (var i = 0; i < 8; i++)
                    {
                        var a = i * Math.PI / 4.0;
                        var c = (float)Math.Cos(a);
                        var s = (float)Math.Sin(a);
                        L(12f + c * 7.1f, 12f + s * 7.1f, 12f + c * 9.6f, 12f + s * 9.6f);
                    }
                    break;
                }

            case IconKind.Logs:
                RR(5f, 3.4f, 14f, 17.6f, 2.2f);
                L(8.8f, 8f, 15.2f, 8f);
                L(8.8f, 12f, 15.2f, 12f);
                L(8.8f, 16f, 12.4f, 16f);
                break;

            case IconKind.History:
                Circle(12f, 12f, 8.4f);
                Poly(false, 3.6f, 4.4f, 3.6f, 8.4f, 7.6f, 8.4f);
                Poly(false, 12f, 7.6f, 12f, 12.2f, 15f, 14f);
                break;

            case IconKind.Send:
                Poly(false, 21f, 3f, 10.6f, 13.4f);
                Poly(true, 21f, 3f, 14.4f, 21f, 10.6f, 13.4f, 3f, 9.6f);
                break;

            case IconKind.Copy:
                {
                    using var back = new GraphicsPath();
                    back.AddLine(15.6f, 8.4f, 15.6f, 6.6f);
                    back.AddArc(13.4f, 4.4f, 4.4f, 4.4f, 270f, 90f);
                    back.AddLine(13.4f, 4.4f, 6.6f, 4.4f);
                    back.AddArc(4.4f, 4.4f, 4.4f, 4.4f, 180f, 90f);
                    back.AddLine(4.4f, 6.6f, 4.4f, 13.4f);
                    back.AddArc(4.4f, 11.2f, 4.4f, 4.4f, 90f, 90f);
                    back.AddLine(6.6f, 15.6f, 8.4f, 15.6f);
                    g.DrawPath(pen, back);
                    using var front = Theme.RoundRect(new RectangleF(8.4f, 8.4f, 11.2f, 11.2f), 2.2f);
                    g.FillPath(bgBrush, front);
                    g.DrawPath(pen, front);
                    break;
                }

            case IconKind.Text:
                L(5f, 6.2f, 19f, 6.2f);
                L(5f, 10.2f, 19f, 10.2f);
                L(5f, 14.2f, 14.6f, 14.2f);
                L(5f, 18.2f, 11.2f, 18.2f);
                break;

            case IconKind.Image:
                RR(3f, 4.6f, 18f, 14.8f, 2.2f);
                Circle(8.4f, 9.6f, 1.7f);
                Poly(false, 3.6f, 17f, 8.5f, 12.5f, 12.1f, 15.6f, 15.1f, 13.1f, 20.4f, 17.6f);
                break;

            case IconKind.Shield:
                Poly(true, 12f, 3f, 4.6f, 6f, 4.6f, 11.3f, 5.4f, 14.3f, 7.2f, 16.8f, 9.6f, 18.6f, 12f, 20f, 14.4f, 18.6f, 16.8f, 16.8f, 18.6f, 14.3f, 19.4f, 11.3f, 19.4f, 6f);
                Poly(false, 8.9f, 12f, 11.1f, 14.2f, 15.1f, 9.9f);
                break;

            case IconKind.Check:
                Poly(false, 4.6f, 12.6f, 9f, 17f, 19.4f, 6.8f);
                break;

            case IconKind.CheckCircle:
                Circle(12f, 12f, 9f);
                Poly(false, 8f, 12.3f, 10.8f, 15.1f, 16f, 9.6f);
                break;

            case IconKind.AlertCircle:
                Circle(12f, 12f, 9f);
                L(12f, 7.4f, 12f, 13f);
                Dot(12f, 16.4f, 1f);
                break;

            case IconKind.Clock:
                Circle(12f, 12f, 9f);
                Poly(false, 12f, 6.8f, 12f, 12.2f, 15.4f, 14.2f);
                break;

            case IconKind.Refresh:
                Arc(4f, 4f, 16f, 16f, 200f, 135f);
                Poly(false, 19.2f, 4.8f, 19.1f, 8.4f, 15.5f, 8.1f);
                Arc(4f, 4f, 16f, 16f, 20f, 135f);
                Poly(false, 4.8f, 19.2f, 4.9f, 15.6f, 8.5f, 15.9f);
                break;

            case IconKind.Phone:
                RR(7.2f, 2.5f, 9.6f, 19f, 2.4f);
                L(10.8f, 5.5f, 13.2f, 5.5f);
                Dot(12f, 18.2f, 0.9f);
                break;

            case IconKind.Qr:
                RR(3.4f, 3.4f, 6.6f, 6.6f, 1.1f);
                RR(14f, 3.4f, 6.6f, 6.6f, 1.1f);
                RR(3.4f, 14f, 6.6f, 6.6f, 1.1f);
                g.FillRectangle(brush, 14.2f, 14.2f, 2.8f, 2.8f);
                g.FillRectangle(brush, 18.4f, 14.2f, 2.2f, 2.2f);
                g.FillRectangle(brush, 14.2f, 18.4f, 2.8f, 2.8f);
                g.FillRectangle(brush, 18.6f, 18.6f, 2.2f, 2.2f);
                break;

            case IconKind.FolderOpen:
                Poly(false, 3.2f, 8.2f, 3.2f, 6.4f, 5.2f, 4.6f, 8.8f, 4.6f, 10.8f, 6.7f, 16.6f, 6.7f, 18.6f, 8.2f);
                Poly(true, 3f, 9.8f, 21.1f, 9.8f, 19.2f, 20.4f, 5.3f, 20.4f);
                break;

            case IconKind.ChevronRight:
                Poly(false, 9f, 5.6f, 15.4f, 12f, 9f, 18.4f);
                break;

            case IconKind.ChevronDown:
                Poly(false, 5.6f, 9f, 12f, 15.4f, 18.4f, 9f);
                break;

            case IconKind.Globe:
                Circle(12f, 12f, 9f);
                g.DrawEllipse(pen, 7.4f, 3f, 9.2f, 18f);
                L(3.2f, 12f, 20.8f, 12f);
                break;

            case IconKind.Info:
                Circle(12f, 12f, 9f);
                L(12f, 11f, 12f, 16.2f);
                Dot(12f, 7.8f, 1f);
                break;

            case IconKind.Help:
                Circle(12f, 12f, 9f);
                Arc(9.2f, 6.4f, 5.8f, 5.8f, 170f, 250f);
                Poly(false, 12.2f, 12.2f, 12f, 14.2f);
                Dot(12f, 16.9f, 1f);
                break;

            case IconKind.Wifi:
            case IconKind.WifiOff:
                Arc(-1.5f, 6.5f, 27f, 27f, 205f, 130f);
                Arc(3.5f, 11.5f, 17f, 17f, 210f, 120f);
                Arc(7.6f, 15.4f, 8.8f, 8.8f, 215f, 110f);
                Dot(12f, 19.5f, 1f);
                if (kind == IconKind.WifiOff) L(3f, 3f, 21f, 21f);
                break;

            case IconKind.ArrowLeft:
                L(20f, 12f, 4f, 12f);
                Poly(false, 10f, 6f, 4f, 12f, 10f, 18f);
                break;

            case IconKind.Lock:
                RR(5f, 10.4f, 14f, 10.2f, 2.2f);
                Arc(8.2f, 3.8f, 7.6f, 7.6f, 180f, 180f);
                L(8.2f, 7.7f, 8.2f, 10.4f);
                L(15.8f, 7.7f, 15.8f, 10.4f);
                Dot(12f, 15.5f, 1f);
                break;

            case IconKind.Stop:
                Circle(12f, 12f, 9f);
                RR(8.6f, 8.6f, 6.8f, 6.8f, 1.4f);
                break;

            case IconKind.Download:
                L(12f, 3.6f, 12f, 14.8f);
                Poly(false, 7.6f, 10.4f, 12f, 14.8f, 16.4f, 10.4f);
                L(4.2f, 20f, 19.8f, 20f);
                break;

            case IconKind.Upload:
                L(12f, 15.6f, 12f, 4.4f);
                Poly(false, 7.6f, 8.8f, 12f, 4.4f, 16.4f, 8.8f);
                L(4.2f, 20f, 19.8f, 20f);
                break;

            case IconKind.Monitor:
                RR(2.6f, 4f, 18.8f, 12.6f, 2f);
                L(8f, 20f, 16f, 20f);
                L(12f, 16.6f, 12f, 20f);
                break;
        }

        g.Restore(state);
    }
}
