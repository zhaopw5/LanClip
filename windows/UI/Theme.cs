using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Text;
using LanClip.Core;

namespace LanClip.UI;

public static class Theme
{
    public static readonly Color Background = Color.FromArgb(239, 243, 249);
    public static readonly Color Header = Color.FromArgb(20, 33, 61);
    public static readonly Color HeaderButton = Color.FromArgb(35, 55, 94);
    public static readonly Color HeaderButtonHover = Color.FromArgb(45, 70, 118);
    public static readonly Color HeaderButtonPressed = Color.FromArgb(28, 45, 78);
    public static readonly Color HeaderBorder = Color.FromArgb(56, 79, 122);
    public static readonly Color Surface = Color.FromArgb(255, 255, 255);
    public static readonly Color SurfaceSoft = Color.FromArgb(247, 249, 253);
    public static readonly Color SurfaceHover = Color.FromArgb(240, 246, 255);
    public static readonly Color Border = Color.FromArgb(223, 230, 241);
    public static readonly Color BorderStrong = Color.FromArgb(196, 207, 225);
    public static readonly Color Text = Color.FromArgb(15, 23, 42);
    public static readonly Color TextSecondary = Color.FromArgb(78, 93, 117);
    public static readonly Color Muted = Color.FromArgb(108, 122, 143);
    public static readonly Color Accent = Color.FromArgb(37, 99, 235);
    public static readonly Color AccentHover = Color.FromArgb(29, 78, 216);
    public static readonly Color AccentPressed = Color.FromArgb(23, 64, 175);
    public static readonly Color AccentSoft = Color.FromArgb(234, 242, 255);
    public static readonly Color AccentSoftHover = Color.FromArgb(220, 233, 255);
    public static readonly Color Teal = Color.FromArgb(13, 148, 136);
    public static readonly Color TealSoft = Color.FromArgb(230, 251, 247);
    public static readonly Color TealText = Color.FromArgb(15, 118, 110);
    public static readonly Color Danger = Color.FromArgb(185, 28, 28);
    public static readonly Color DangerSoft = Color.FromArgb(254, 242, 242);
    public static readonly Color Success = Color.FromArgb(13, 148, 136);
    public static readonly Color GrayDot = Color.FromArgb(148, 163, 184);

    public const string UiFamily = "Microsoft YaHei UI";
    public const string MonoFamily = "Cascadia Mono";

    public static readonly Font FontTitle = new(UiFamily, 19.5f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontH1 = new(UiFamily, 15.5f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontH2 = new(UiFamily, 11.5f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontBody = new(UiFamily, 10f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font FontBodyBold = new(UiFamily, 10f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontSmall = new(UiFamily, 9f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font FontSmallBold = new(UiFamily, 9f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontTiny = new(UiFamily, 8.25f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font FontButton = new(UiFamily, 9.25f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontCode = new(MonoFamily, 24f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font FontMono = new(MonoFamily, 8.75f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font FontBadge = new(UiFamily, 8.25f, FontStyle.Bold, GraphicsUnit.Point);

    public static float Scale(Control control) => control.DeviceDpi / 96f;
    public static int S(Control control, int logicalPixels) => (int)Math.Round(logicalPixels * Scale(control));

    public static GraphicsPath RoundRect(RectangleF rect, float radius)
    {
        var path = new GraphicsPath();
        var diameter = Math.Min(radius * 2f, Math.Min(rect.Width, rect.Height));
        if (diameter <= 0.5f)
        {
            path.AddRectangle(rect);
            return path;
        }
        var arc = new RectangleF(rect.X, rect.Y, diameter, diameter);
        path.AddArc(arc, 180, 90);
        arc.X = rect.Right - diameter;
        path.AddArc(arc, 270, 90);
        arc.Y = rect.Bottom - diameter;
        path.AddArc(arc, 0, 90);
        arc.X = rect.X;
        path.AddArc(arc, 90, 90);
        path.CloseFigure();
        return path;
    }

    public static void DrawLogo(Graphics graphics, RectangleF rect)
    {
        var state = graphics.Save();
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
        var radius = rect.Width * 0.24f;
        using (var path = RoundRect(rect, radius))
        using (var brush = new LinearGradientBrush(rect, Color.FromArgb(46, 111, 245), Color.FromArgb(13, 148, 136), 48f))
        {
            graphics.FillPath(brush, path);
        }

        // Back card
        var back = new RectangleF(rect.X + rect.Width * 0.40f, rect.Y + rect.Height * 0.24f, rect.Width * 0.40f, rect.Height * 0.46f);
        using (var path = RoundRect(back, rect.Width * 0.08f))
        using (var brush = new SolidBrush(Color.FromArgb(105, 255, 255, 255)))
        {
            graphics.FillPath(brush, path);
        }

        // Front clipboard
        var front = new RectangleF(rect.X + rect.Width * 0.22f, rect.Y + rect.Height * 0.28f, rect.Width * 0.46f, rect.Height * 0.54f);
        using (var path = RoundRect(front, rect.Width * 0.09f))
        using (var brush = new SolidBrush(Color.White))
        {
            graphics.FillPath(brush, path);
        }

        var clip = new RectangleF(front.X + front.Width * 0.28f, front.Y - rect.Height * 0.075f, front.Width * 0.44f, rect.Height * 0.15f);
        using (var path = RoundRect(clip, rect.Width * 0.055f))
        using (var brush = new SolidBrush(Color.FromArgb(13, 148, 136)))
        {
            graphics.FillPath(brush, path);
        }

        var lineColor = Color.FromArgb(20, 33, 61);
        var line1 = new RectangleF(front.X + front.Width * 0.2f, front.Y + front.Height * 0.32f, front.Width * 0.6f, Math.Max(2f, rect.Height * 0.045f));
        var line2 = new RectangleF(front.X + front.Width * 0.2f, front.Y + front.Height * 0.52f, front.Width * 0.45f, Math.Max(2f, rect.Height * 0.04f));
        using (var brush = new SolidBrush(lineColor))
        {
            using var p1 = RoundRect(line1, line1.Height / 2f);
            graphics.FillPath(brush, p1);
        }
        using (var brush = new SolidBrush(Color.FromArgb(148, 163, 184)))
        {
            using var p2 = RoundRect(line2, line2.Height / 2f);
            graphics.FillPath(brush, p2);
        }

        var dot = new RectangleF(front.Right - rect.Width * 0.16f, front.Bottom - rect.Height * 0.16f, rect.Width * 0.12f, rect.Width * 0.12f);
        using (var brush = new SolidBrush(Color.FromArgb(13, 148, 136)))
        {
            graphics.FillEllipse(brush, dot);
        }
        using (var brush = new SolidBrush(Color.White))
        {
            var inner = RectangleF.Inflate(dot, -dot.Width * 0.3f, -dot.Height * 0.3f);
            graphics.FillEllipse(brush, inner);
        }

        graphics.Restore(state);
    }
}

public static class TextLayout
{
    public static List<string> WrapLines(string? text, Font font, int maxWidth, int maxLines)
    {
        var result = new List<string>();
        if (string.IsNullOrEmpty(text)) return result;
        maxWidth = Math.Max(8, maxWidth);
        maxLines = Math.Max(1, maxLines);

        var normalized = text.Replace("\r\n", "\n").Replace('\r', '\n').Replace("\t", "    ");
        foreach (var paragraph in normalized.Split('\n'))
        {
            if (paragraph.Length == 0)
            {
                result.Add("");
                continue;
            }

            var current = new StringBuilder();
            foreach (var token in Tokenize(paragraph))
            {
                var candidate = current.ToString() + token;
                if (current.Length > 0 && Measure(candidate, font) > maxWidth)
                {
                    result.Add(current.ToString().TrimEnd());
                    current.Clear();
                    var trimmed = token.TrimStart();
                    if (Measure(trimmed, font) > maxWidth)
                    {
                        // A single very long word: break by text element.
                        foreach (var element in Elements(trimmed))
                        {
                            if (current.Length > 0 && Measure(current + element, font) > maxWidth)
                            {
                                result.Add(current.ToString());
                                current.Clear();
                            }
                            current.Append(element);
                        }
                    }
                    else
                    {
                        current.Append(trimmed);
                    }
                }
                else
                {
                    current.Append(token);
                }
            }
            if (current.Length > 0) result.Add(current.ToString().TrimEnd());
        }

        while (result.Count > 0 && result[^1].Length == 0) result.RemoveAt(result.Count - 1);
        if (result.Count > maxLines)
        {
            result = result.Take(maxLines).ToList();
            var last = result[^1].TrimEnd();
            while (last.Length > 0 && Measure(last + "…", font) > maxWidth) last = last[..^1];
            result[^1] = last.TrimEnd() + "…";
        }
        return result;
    }

    public static int Measure(string text, Font font) =>
        string.IsNullOrEmpty(text) ? 0 : TextRenderer.MeasureText(text, font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine).Width;

    private static IEnumerable<string> Tokenize(string paragraph)
    {
        var word = new StringBuilder();
        var spaces = new StringBuilder();
        foreach (var element in Elements(paragraph))
        {
            if (string.IsNullOrWhiteSpace(element))
            {
                if (word.Length > 0) { yield return word.ToString(); word.Clear(); }
                spaces.Append(element);
                continue;
            }
            if (spaces.Length > 0) { yield return spaces.ToString(); spaces.Clear(); }
            if (IsWide(element[0]))
            {
                if (word.Length > 0) { yield return word.ToString(); word.Clear(); }
                yield return element;
            }
            else
            {
                word.Append(element);
            }
        }
        if (spaces.Length > 0) yield return spaces.ToString();
        if (word.Length > 0) yield return word.ToString();
    }

    private static IEnumerable<string> Elements(string text)
    {
        var enumerator = System.Globalization.StringInfo.GetTextElementEnumerator(text);
        while (enumerator.MoveNext())
        {
            yield return enumerator.GetTextElement();
        }
    }

    private static bool IsWide(char c) => c >= 0x2E80;
}

public sealed class BufferedPanel : Panel
{
    public BufferedPanel()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
    }
}

public sealed class CardPanel : Panel
{
    private int _radius = 18;
    private Color _border = Color.Empty;

    public int CornerRadius
    {
        get => _radius;
        set { _radius = value; UpdateRegion(); Invalidate(); }
    }

    public Color BorderColor
    {
        get => _border;
        set { _border = value; Invalidate(); }
    }

    public CardPanel()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Surface;
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        UpdateRegion();
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        UpdateRegion();
        Invalidate();
    }

    private void UpdateRegion()
    {
        if (Width <= 0 || Height <= 0) return;
        var radius = Math.Min(_radius, Math.Min(Width, Height) / 2);
        using var path = Theme.RoundRect(new RectangleF(0, 0, Width, Height), radius);
        var old = Region;
        Region = new Region(path);
        old?.Dispose();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        if (_border.IsEmpty) return;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        using var path = Theme.RoundRect(rect, Math.Min(_radius, Math.Min(Width, Height) / 2));
        using var pen = new Pen(_border, 1f);
        e.Graphics.DrawPath(pen, path);
    }
}

public sealed class RoundedButton : Button
{
    public int CornerRadius { get; set; } = 10;
    public Color FillColor { get; set; } = Theme.Accent;
    public Color HoverColor { get; set; } = Theme.AccentHover;
    public Color PressedColor { get; set; } = Theme.AccentPressed;
    public Color TextColor { get; set; } = Color.White;
    public Color BorderColor { get; set; } = Color.Empty;
    public Color DisabledFillColor { get; set; } = Color.FromArgb(226, 232, 240);
    public Color DisabledTextColor { get; set; } = Color.FromArgb(148, 163, 184);
    public bool FitToText { get; set; }
    public int HorizontalPadding { get; set; } = 20;
    public int MinTextWidth { get; set; }

    private bool _hover;
    private bool _pressed;

    public RoundedButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        UseVisualStyleBackColor = false;
        Font = Theme.FontButton;
        Height = 34;
        Cursor = Cursors.Hand;
        TabStop = true;
        UseMnemonic = false;
        BackColor = Theme.Surface;
        TextAlign = ContentAlignment.MiddleCenter;
    }

    public void FitWidth()
    {
        if (!FitToText) return;
        var textWidth = TextRenderer.MeasureText(string.IsNullOrEmpty(Text) ? " " : Text, Font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine).Width;
        var dpi = Parent?.DeviceDpi ?? DeviceDpi;
        var padding = (int)Math.Round(HorizontalPadding * 2 * dpi / 96.0);
        var minWidth = (int)Math.Round(MinTextWidth * dpi / 96.0);
        Width = Math.Max(minWidth, textWidth + padding);
    }

    protected override void OnParentChanged(EventArgs e)
    {
        base.OnParentChanged(e);
        if (FitToText) FitWidth();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        if (FitToText) FitWidth();
    }

    protected override void OnTextChanged(EventArgs e)
    {
        base.OnTextChanged(e);
        if (FitToText) FitWidth();
        Invalidate();
    }

    protected override void OnEnabledChanged(EventArgs e)
    {
        base.OnEnabledChanged(e);
        Invalidate();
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
        _pressed = false;
        Invalidate();
    }

    protected override void OnMouseDown(MouseEventArgs mevent)
    {
        base.OnMouseDown(mevent);
        if (mevent.Button == MouseButtons.Left)
        {
            _pressed = true;
            Invalidate();
        }
    }

    protected override void OnMouseUp(MouseEventArgs mevent)
    {
        base.OnMouseUp(mevent);
        _pressed = false;
        Invalidate();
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

    protected override void OnPaint(PaintEventArgs pevent)
    {
        var g = pevent.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BackColor);
        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        using var path = Theme.RoundRect(rect, CornerRadius);
        var fill = !Enabled ? DisabledFillColor : _pressed ? PressedColor : _hover ? HoverColor : FillColor;
        using (var brush = new SolidBrush(fill))
        {
            g.FillPath(brush, path);
        }
        if (!BorderColor.IsEmpty)
        {
            using var pen = new Pen(BorderColor, 1f);
            g.DrawPath(pen, path);
        }
        var color = !Enabled ? DisabledTextColor : TextColor;
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis |
                    TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
        var textRect = new Rectangle(Theme.S(this, 6), 0, Width - Theme.S(this, 12), Height);
        TextRenderer.DrawText(g, Text, Font, textRect, color, flags);
        if (Focused && ShowFocusCues)
        {
            var focus = Rectangle.Inflate(ClientRectangle, -Theme.S(this, 4), -Theme.S(this, 4));
            ControlPaint.DrawFocusRectangle(g, focus, color, fill);
        }
    }
}

public sealed class PillLabel : Control
{
    public Color FillColor { get; set; } = Theme.AccentSoft;
    public Color TextColor { get; set; } = Theme.Accent;
    public Color DotColor { get; set; } = Color.Empty;
    public int CornerRadius { get; set; } = 12;
    public int HorizontalPadding { get; set; } = 10;

    public PillLabel()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Font = Theme.FontBadge;
        Height = 26;
        TabStop = false;
    }

    public void SetPill(string text, Color fill, Color textColor, Color? dot = null)
    {
        Text = text;
        FillColor = fill;
        TextColor = textColor;
        DotColor = dot ?? Color.Empty;
        var textWidth = TextRenderer.MeasureText(string.IsNullOrEmpty(text) ? " " : text, Font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine).Width;
        Width = textWidth + Theme.S(this, HorizontalPadding * 2) + (DotColor.IsEmpty ? 0 : Theme.S(this, 12));
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BackColor);
        if (Width <= 0 || Height <= 0) return;
        using var path = Theme.RoundRect(new RectangleF(0, 0, Width, Height), Math.Min(CornerRadius, Height / 2f));
        using (var brush = new SolidBrush(FillColor))
        {
            g.FillPath(brush, path);
        }
        var textLeft = Theme.S(this, HorizontalPadding);
        if (!DotColor.IsEmpty)
        {
            var r = Theme.S(this, 3);
            var cy = Height / 2f;
            using var dotBrush = new SolidBrush(DotColor);
            g.FillEllipse(dotBrush, textLeft, cy - r, r * 2, r * 2);
            textLeft += Theme.S(this, 12);
        }
        var rect = new Rectangle(textLeft, 0, Width - textLeft - Theme.S(this, HorizontalPadding), Height);
        TextRenderer.DrawText(g, Text, Font, rect, TextColor, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }
}

public sealed class LogoMark : Control
{
    public LogoMark()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
        TabStop = false;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Theme.DrawLogo(e.Graphics, new RectangleF(0, 0, Width, Height));
    }
}

public sealed class StatusDot : Control
{
    private Color _color = Theme.GrayDot;
    public Color DotColor
    {
        get => _color;
        set { if (_color != value) { _color = value; Invalidate(); } }
    }

    public StatusDot()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Surface;
        TabStop = false;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BackColor);
        using var brush = new SolidBrush(DotColor);
        var pad = Math.Max(1, Math.Min(Width, Height) / 5);
        g.FillEllipse(brush, pad, pad, Width - pad * 2, Height - pad * 2);
    }
}

public sealed class EmptyState : Control
{
    public string Title { get; set; } = "";
    public string Body { get; set; } = "";

    public EmptyState()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.SurfaceSoft;
        TabStop = false;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BackColor);
        var s = Theme.Scale(this);
        var cx = Width / 2;
        var iconTop = Math.Max(Theme.S(this, 30), Height / 2 - Theme.S(this, 130));

        // Illustration: stacked cards + sync arrows.
        var cardW = Theme.S(this, 76);
        var cardH = Theme.S(this, 86);
        var rectBack = new RectangleF(cx - cardW / 2f + Theme.S(this, 16), iconTop + Theme.S(this, 4), cardW, cardH);
        using (var p = Theme.RoundRect(rectBack, Theme.S(this, 16)))
        using (var b = new SolidBrush(Color.FromArgb(226, 236, 252)))
        {
            g.FillPath(b, p);
        }
        var rectFront = new RectangleF(cx - cardW / 2f - Theme.S(this, 10), iconTop, cardW, cardH);
        using (var p = Theme.RoundRect(rectFront, Theme.S(this, 16)))
        using (var b = new SolidBrush(Color.White))
        using (var pen = new Pen(Color.FromArgb(199, 213, 234), Math.Max(1f, s)))
        {
            g.FillPath(b, p);
            g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(Color.FromArgb(13, 148, 136)))
        {
            g.FillEllipse(b, cx - Theme.S(this, 34), iconTop - Theme.S(this, 8), Theme.S(this, 22), Theme.S(this, 22));
        }
        using (var pen = new Pen(Color.FromArgb(190, 205, 228), Math.Max(2f, 2.2f * s)) { StartCap = LineCap.Round, EndCap = LineCap.Round })
        {
            var lx = rectFront.X + Theme.S(this, 18);
            var lw = Theme.S(this, 40);
            g.DrawLine(pen, lx, rectFront.Y + Theme.S(this, 34), lx + lw, rectFront.Y + Theme.S(this, 34));
            g.DrawLine(pen, lx, rectFront.Y + Theme.S(this, 48), lx + lw - Theme.S(this, 12), rectFront.Y + Theme.S(this, 48));
            g.DrawLine(pen, lx, rectFront.Y + Theme.S(this, 62), lx + lw - Theme.S(this, 22), rectFront.Y + Theme.S(this, 62));
        }
        using (var pen = new Pen(Theme.Teal, Math.Max(2f, 2.2f * s)) { StartCap = LineCap.Round, EndCap = LineCap.Round })
        {
            var ax = cx + Theme.S(this, 34);
            var ay = iconTop + Theme.S(this, 96);
            g.DrawArc(pen, ax - Theme.S(this, 12), ay - Theme.S(this, 10), Theme.S(this, 24), Theme.S(this, 24), 300, 150);
            g.FillPolygon(new SolidBrush(Theme.Teal), new[]
            {
                new PointF(ax + Theme.S(this, 1), ay - Theme.S(this, 10)),
                new PointF(ax + Theme.S(this, 12), ay - Theme.S(this, 4)),
                new PointF(ax + Theme.S(this, 2), ay + Theme.S(this, 3)),
            });
        }

        var titleTop = iconTop + cardH + Theme.S(this, 28);
        var titleHeight = Theme.S(this, 28);
        var titleRect = new Rectangle(Theme.S(this, 24), titleTop, Width - Theme.S(this, 48), titleHeight);
        TextRenderer.DrawText(g, Title, Theme.FontH2, titleRect, Theme.Text, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis);

        var bodyTop = titleTop + titleHeight + Theme.S(this, 4);
        var bodyWidth = Math.Min(Width - Theme.S(this, 80), Theme.S(this, 430));
        var bodyHeight = Math.Max(0, Height - bodyTop - Theme.S(this, 20));
        var lines = TextLayout.WrapLines(Body, Theme.FontSmall, bodyWidth, 6);
        var lineHeight = TextRenderer.MeasureText("国Ag", Theme.FontSmall).Height + Theme.S(this, 2);
        var totalHeight = lines.Count * lineHeight;
        var y = bodyTop + Math.Max(0, (bodyHeight - totalHeight) / 2);
        foreach (var line in lines)
        {
            var lineRect = new Rectangle((Width - bodyWidth) / 2, y, bodyWidth, lineHeight);
            TextRenderer.DrawText(g, line, Theme.FontSmall, lineRect, Theme.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.NoPrefix);
            y += lineHeight;
        }
    }
}
