using System.Drawing.Drawing2D;
using System.Text;

namespace LanClip.UI;

/// <summary>
/// Signal Paper palette and typography for the Phase 07 Windows shell. Values mirror
/// docs/design/phase-06/ui (paper / ink / deep / vermilion / teal / warm cards).
/// Logical sizes are authored at 96 DPI and scaled through <see cref="S"/> for the current monitor.
/// </summary>
public static class Theme
{
    // ---- Signal Paper palette -------------------------------------------------------------
    public static readonly Color Paper = Color.FromArgb(246, 242, 234);
    public static readonly Color Paper2 = Color.FromArgb(251, 248, 242);
    public static readonly Color Paper3 = Color.FromArgb(242, 237, 227);
    public static readonly Color PaperDeep = Color.FromArgb(238, 231, 218);
    public static readonly Color Card = Color.FromArgb(255, 253, 248);
    public static readonly Color CardHover = Color.FromArgb(252, 249, 242);
    public static readonly Color Ink = Color.FromArgb(22, 38, 43);
    public static readonly Color Ink2 = Color.FromArgb(43, 61, 66);
    public static readonly Color Ink3 = Color.FromArgb(70, 88, 92);
    public static readonly Color Deep = Color.FromArgb(16, 39, 44);
    public static readonly Color Deep2 = Color.FromArgb(11, 30, 34);
    public static readonly Color DeepRaised = Color.FromArgb(29, 52, 57);
    public static readonly Color DeepBorder = Color.FromArgb(49, 73, 77);
    public static readonly Color SideText = Color.FromArgb(197, 209, 208);
    public static readonly Color SideMuted = Color.FromArgb(143, 166, 166);
    public static readonly Color SideDim = Color.FromArgb(124, 148, 149);

    public static readonly Color Vermilion = Color.FromArgb(228, 87, 59);
    public static readonly Color VermilionHover = Color.FromArgb(201, 72, 47);
    public static readonly Color VermilionPressed = Color.FromArgb(179, 62, 39);
    public static readonly Color VermilionInk = Color.FromArgb(177, 67, 42);
    public static readonly Color VermilionSoft = Color.FromArgb(251, 229, 221);
    public static readonly Color VermilionSoftHover = Color.FromArgb(247, 215, 203);
    public static readonly Color VermilionLine = Color.FromArgb(235, 199, 186);

    public static readonly Color Teal = Color.FromArgb(27, 127, 120);
    public static readonly Color TealDeep = Color.FromArgb(18, 92, 87);
    public static readonly Color TealSoft = Color.FromArgb(221, 240, 236);
    public static readonly Color TealLine = Color.FromArgb(185, 221, 214);

    public static readonly Color Success = Color.FromArgb(46, 139, 98);
    public static readonly Color SuccessInk = Color.FromArgb(36, 114, 79);
    public static readonly Color SuccessSoft = Color.FromArgb(227, 242, 234);
    public static readonly Color SuccessLine = Color.FromArgb(191, 224, 207);

    public static readonly Color Warning = Color.FromArgb(184, 115, 26);
    public static readonly Color WarningInk = Color.FromArgb(111, 74, 18);
    public static readonly Color WarningSoft = Color.FromArgb(251, 239, 217);
    public static readonly Color WarningLine = Color.FromArgb(238, 216, 174);

    public static readonly Color Danger = Color.FromArgb(192, 61, 50);
    public static readonly Color DangerHover = Color.FromArgb(170, 51, 41);
    public static readonly Color DangerSoft = Color.FromArgb(251, 230, 225);
    public static readonly Color DangerSoftHover = Color.FromArgb(247, 214, 207);
    public static readonly Color DangerLine = Color.FromArgb(239, 198, 189);

    public static readonly Color Border = Color.FromArgb(228, 220, 208);
    public static readonly Color Border2 = Color.FromArgb(214, 204, 188);
    public static readonly Color Muted = Color.FromArgb(94, 107, 110);
    public static readonly Color Muted2 = Color.FromArgb(139, 149, 151);

    // ---- legacy aliases kept for the dialogs and shared controls --------------------------
    public static readonly Color Background = Paper;
    public static readonly Color Header = Deep;
    public static readonly Color HeaderButton = DeepRaised;
    public static readonly Color HeaderButtonHover = Color.FromArgb(38, 64, 69);
    public static readonly Color HeaderButtonPressed = Color.FromArgb(22, 46, 51);
    public static readonly Color HeaderBorder = DeepBorder;
    public static readonly Color Surface = Card;
    public static readonly Color SurfaceSoft = Paper2;
    public static readonly Color SurfaceHover = CardHover;
    public static readonly Color BorderStrong = Border2;
    public static readonly Color Text = Ink;
    public static readonly Color TextSecondary = Ink2;
    public static readonly Color Accent = Vermilion;
    public static readonly Color AccentHover = VermilionHover;
    public static readonly Color AccentPressed = VermilionPressed;
    public static readonly Color AccentSoft = VermilionSoft;
    public static readonly Color AccentSoftHover = VermilionSoftHover;
    public static readonly Color TealText = TealDeep;
    public static readonly Color GrayDot = Muted2;
    public static readonly Color Neutral = Color.FromArgb(244, 238, 228);
    public static readonly Color NeutralHover = Color.FromArgb(238, 231, 219);
    public static readonly Color NeutralPressed = Color.FromArgb(229, 220, 204);

    // ---- typography -----------------------------------------------------------------------
    public const string UiFamily = "Microsoft YaHei UI";
    public const string DisplayFamily = "Segoe UI Semibold";
    public const string MonoFamily = "Cascadia Mono";

    public static Font FontWordmark { get; private set; } = null!;
    public static Font FontH1 { get; private set; } = null!;
    public static Font FontH2 { get; private set; } = null!;
    public static Font FontH3 { get; private set; } = null!;
    public static Font FontBody { get; private set; } = null!;
    public static Font FontBodyBold { get; private set; } = null!;
    public static Font FontSmall { get; private set; } = null!;
    public static Font FontSmallBold { get; private set; } = null!;
    public static Font FontTiny { get; private set; } = null!;
    public static Font FontTinyBold { get; private set; } = null!;
    public static Font FontMeta { get; private set; } = null!;
    public static Font FontMetaBold { get; private set; } = null!;
    public static Font FontKicker { get; private set; } = null!;
    public static Font FontButton { get; private set; } = null!;
    public static Font FontCode { get; private set; } = null!;
    public static Font FontMono { get; private set; } = null!;
    public static Font FontMonoSmall { get; private set; } = null!;
    public static Font FontBadge { get; private set; } = null!;
    public static Font FontDevice { get; private set; } = null!;

    private static readonly double? ScaleOverride;
    private static readonly double EffectiveScale;

    static Theme()
    {
        // Test/diagnostic seam: LANCLIP_UI_SCALE=1.0 / 1.25 / 1.5 lays the whole UI out at that
        // logical scale (fonts included) without changing the Windows display setting. Normal runs
        // leave the variable unset and use the real monitor DPI. See the Phase 07 evidence notes.
        double? overrideValue = null;
        var raw = Environment.GetEnvironmentVariable("LANCLIP_UI_SCALE");
        if (!string.IsNullOrWhiteSpace(raw) &&
            double.TryParse(raw.Trim(), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out var parsed) &&
            parsed is >= 0.75 and <= 3.0)
        {
            overrideValue = parsed;
        }
        ScaleOverride = overrideValue;
        EffectiveScale = overrideValue ?? SystemDpiScale();
        BuildFonts(EffectiveScale);
    }

    private static double SystemDpiScale()
    {
        try
        {
            using var g = Graphics.FromHwnd(IntPtr.Zero);
            return g.DpiY / 96.0;
        }
        catch
        {
            return 1.0;
        }
    }

    private static void BuildFonts(double scale)
    {
        Font F(string family, double logicalPx, FontStyle style) => new(family, (float)(logicalPx * scale), style, GraphicsUnit.Pixel);
        // Logical pixel sizes (at 100%): wordmark 24, H1 28, H2 16.7, H3/body 14, small 12, tiny 10.7,
        // meta 11, kicker 10, button 12.3, code 32, mono 12, mono-small 10.7, badge 10.7, device 12.7.
        FontWordmark = F(DisplayFamily, 24, FontStyle.Regular);
        FontH1 = F(UiFamily, 28, FontStyle.Bold);
        FontH2 = F(UiFamily, 16.67, FontStyle.Bold);
        FontH3 = F(UiFamily, 14, FontStyle.Bold);
        FontBody = F(UiFamily, 14, FontStyle.Regular);
        FontBodyBold = F(UiFamily, 14, FontStyle.Bold);
        FontSmall = F(UiFamily, 12, FontStyle.Regular);
        FontSmallBold = F(UiFamily, 12, FontStyle.Bold);
        FontTiny = F(UiFamily, 10.67, FontStyle.Regular);
        FontTinyBold = F(UiFamily, 10.67, FontStyle.Bold);
        FontMeta = F(UiFamily, 11, FontStyle.Regular);
        FontMetaBold = F(UiFamily, 11, FontStyle.Bold);
        FontKicker = F(DisplayFamily, 10, FontStyle.Regular);
        FontButton = F(UiFamily, 12.33, FontStyle.Bold);
        FontCode = F(MonoFamily, 32, FontStyle.Bold);
        FontMono = F(MonoFamily, 12, FontStyle.Regular);
        FontMonoSmall = F(MonoFamily, 10.67, FontStyle.Regular);
        FontBadge = F(UiFamily, 10.67, FontStyle.Bold);
        FontDevice = F(UiFamily, 12.67, FontStyle.Bold);
    }

    /// <summary>Current logical UI scale: the LANCLIP_UI_SCALE test override, else the monitor DPI / 96.</summary>
    public static float Scale(Control control) => (float)(ScaleOverride ?? control.DeviceDpi / 96.0);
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

    /// <summary>Fills a rounded rectangle.</summary>
    public static void FillRound(Graphics g, RectangleF rect, float radius, Color color)
    {
        using var path = RoundRect(rect, radius);
        using var brush = new SolidBrush(color);
        g.FillPath(brush, path);
    }

    /// <summary>Strokes a rounded rectangle.</summary>
    public static void StrokeRound(Graphics g, RectangleF rect, float radius, Color color, float width = 1f)
    {
        using var path = RoundRect(rect, radius);
        using var pen = new Pen(color, width);
        g.DrawPath(pen, path);
    }

    /// <summary>Fills + strokes a rounded rectangle in one call.</summary>
    public static void DrawRound(Graphics g, RectangleF rect, float radius, Color fill, Color border, float borderWidth = 1f)
    {
        using var path = RoundRect(rect, radius);
        using var brush = new SolidBrush(fill);
        g.FillPath(brush, path);
        if (!border.IsEmpty)
        {
            using var pen = new Pen(border, borderWidth);
            g.DrawPath(pen, path);
        }
    }

    /// <summary>
    /// Draws the approved F "双屏一线 / Screen Link" brand mark as an in-app vector mark.
    /// This is only the in-app brand mark; the formal app icon resources are untouched (stage 11).
    /// </summary>
    public static void DrawBrandMark(Graphics g, RectangleF rect, bool light)
    {
        var state = g.Save();
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        var bg = light ? Color.FromArgb(247, 242, 233) : Color.FromArgb(19, 40, 45);
        var fg = light ? Color.FromArgb(19, 40, 45) : Color.FromArgb(247, 242, 233);
        var vermilion = Color.FromArgb(228, 87, 59);
        var k = rect.Width / 512f;
        using var bgBrush = new SolidBrush(bg);
        using var fgBrush = new SolidBrush(fg);
        using var accentPen = new Pen(vermilion, 42f * k) { StartCap = LineCap.Round, EndCap = LineCap.Round };
        var dx = rect.X;
        var dy = rect.Y;

        using (var body = RoundRect(new RectangleF(dx, dy, rect.Width, rect.Height), 116f * k))
        {
            g.FillPath(bgBrush, body);
        }

        using var shapes = new GraphicsPath();
        Action<float, float, float, float, float> addRound = (x, y, w, h, r) =>
        {
            using var p = RoundRect(new RectangleF(dx + x * k, dy + y * k, w * k, h * k), r * k);
            shapes.AddPath(p, false);
        };
        // monitor, stand, phone
        addRound(88, 148, 244, 164, 38);
        shapes.AddRectangle(new RectangleF(dx + 192 * k, dy + 312 * k, 36 * k, 30 * k));
        addRound(152, 336, 116, 26, 13);
        addRound(358, 108, 98, 274, 34);
        g.FillPath(fgBrush, shapes);

        // cut-outs in the background colour
        using var cuts = new GraphicsPath();
        Action<float, float, float, float, float> cutRound = (x, y, w, h, r) =>
        {
            using var p = RoundRect(new RectangleF(dx + x * k, dy + y * k, w * k, h * k), r * k);
            cuts.AddPath(p, false);
        };
        cutRound(124, 188, 122, 26, 13);
        cutRound(124, 228, 74, 26, 13);
        cutRound(390, 128, 34, 10, 5);
        cutRound(376, 180, 62, 24, 12);
        g.FillPath(bgBrush, cuts);

        // the "link" line between the two screens
        g.DrawLine(accentPen, dx + 280 * k, dy + 250 * k, dx + 390 * k, dy + 250 * k);
        g.Restore(state);
    }

    /// <summary>Legacy entry point: draws the F mark in the dark-tile (app) tone.</summary>
    public static void DrawLogo(Graphics graphics, RectangleF rect) => DrawBrandMark(graphics, rect, light: false);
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

/// <summary>
/// Signal Paper push button: rounded fill, optional leading line icon, keyboard focus cue.
/// A real <see cref="Button"/> subclass so UI Automation exposes it as a button (the close dialog
/// tests rely on button names such as 最小化到托盘 / 退出程序).
/// </summary>
public sealed class RoundedButton : Button
{
    public int CornerRadius { get; set; } = 10;
    public Color FillColor { get; set; } = Theme.Accent;
    public Color HoverColor { get; set; } = Theme.AccentHover;
    public Color PressedColor { get; set; } = Theme.AccentPressed;
    public Color TextColor { get; set; } = Color.White;
    public Color BorderColor { get; set; } = Color.Empty;
    public Color DisabledFillColor { get; set; } = Theme.Neutral;
    public Color DisabledTextColor { get; set; } = Theme.Muted2;
    public bool FitToText { get; set; }
    public int HorizontalPadding { get; set; } = 20;
    public int MinTextWidth { get; set; }
    public IconKind? Icon { get; set; }
    public int IconSize { get; set; } = 15;
    public int IconGap { get; set; } = 6;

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
        BackColor = Theme.Card;
        TextAlign = ContentAlignment.MiddleCenter;
    }

    public void FitWidth()
    {
        if (!FitToText) return;
        var textWidth = TextRenderer.MeasureText(string.IsNullOrEmpty(Text) ? " " : Text, Font, new Size(int.MaxValue, int.MaxValue), TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine).Width;
        // Use the same scale as the manual layout (LANCLIP_UI_SCALE override or monitor DPI), not the
        // raw parent DPI: before a handle exists DeviceDpi is 96 and under the test scale override the
        // parent DPI stays at the physical monitor value.
        var scale = Theme.Scale(this);
        var padding = (int)Math.Round(HorizontalPadding * 2 * scale);
        var minWidth = (int)Math.Round(MinTextWidth * scale);
        var iconWidth = Icon.HasValue ? (int)Math.Round((IconSize + IconGap) * scale) : 0;
        Width = Math.Max(minWidth, textWidth + padding + iconWidth);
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
        if (Width <= 0 || Height <= 0) return;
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
        if (Icon.HasValue)
        {
            var iconPx = Theme.S(this, IconSize);
            var gap = Theme.S(this, IconGap);
            var textWidth = TextLayout.Measure(Text, Font);
            var total = iconPx + gap + textWidth;
            var startX = Math.Max(Theme.S(this, 6), (Width - total) / 2);
            var iconRect = new RectangleF(startX, (Height - iconPx) / 2f, iconPx, iconPx);
            IconPainter.Draw(g, Icon.Value, iconRect, color, fill, 1.8f);
            var textRect = new Rectangle(startX + iconPx + gap, 0, Math.Max(1, Width - (startX + iconPx + gap) - Theme.S(this, 6)), Height);
            TextRenderer.DrawText(g, Text, Font, textRect, color,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
        else
        {
            var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis |
                        TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
            var textRect = new Rectangle(Theme.S(this, 6), 0, Math.Max(1, Width - Theme.S(this, 12)), Height);
            TextRenderer.DrawText(g, Text, Font, textRect, color, flags);
        }
        if (Focused && ShowFocusCues)
        {
            var focus = Rectangle.Inflate(ClientRectangle, -Theme.S(this, 3), -Theme.S(this, 3));
            ControlPaint.DrawFocusRectangle(g, focus, color, fill);
        }
    }
}
