using System.Drawing.Drawing2D;
using LanClip.Core;

namespace LanClip.UI;

public enum ShellPage
{
    Clipboard,
    Files,
    Devices,
}

public enum StatusTone
{
    On,
    Warn,
    Danger,
    Neutral,
}

/// <summary>
/// One entry in the dark left sidebar. A real <see cref="Button"/> (owner-drawn) so UI Automation
/// always exposes it as ControlType.Button with a stable AutomationId (the control Name, e.g.
/// "nav-clipboard") plus a non-zero native HWND and the localized text as Name/AccessibleName.
/// This stays stable when the history list is populated (custom-drawn controls used to be reported
/// as generic Pane once the scrollable list was visible). Mouse click and keyboard Enter/Space are
/// the standard Button behaviour.
/// </summary>
public sealed class NavItem : Button
{
    private bool _hover;
    private bool _focusFromPointer;

    /// <summary>Language-independent UI Automation id, exposed through Control.Name.</summary>
    public string AutomationId { get; }
    public IconKind Icon { get; set; } = IconKind.None;
    public bool Active { get; set; }
    public string Note { get; set; } = "";
    public bool ShowNote { get; set; }

    public NavItem(string text, IconKind icon, string automationId)
    {
        AutomationId = automationId;
        Name = automationId;
        Icon = icon;
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        UseVisualStyleBackColor = false;
        UseMnemonic = false;
        AutoSize = false;
        Text = text;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        TabStop = true;
        Cursor = Cursors.Hand;
        BackColor = Theme.Deep;
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = text;
        Margin = new Padding(0);
    }

    protected override void OnTextChanged(EventArgs e)
    {
        base.OnTextChanged(e);
        AccessibleName = Text;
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
        Invalidate();
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        // Like native Windows controls: clicking focuses the item but does not draw the keyboard
        // focus rectangle; Tab focus still does. Set the flag before ButtonBase handles the press
        // (it may focus the button itself).
        if (e.Button == MouseButtons.Left) _focusFromPointer = true;
        base.OnMouseDown(e);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        _focusFromPointer = false;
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
        _focusFromPointer = false;
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Deep);
        if (Width <= 4 || Height <= 4) return;
        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        if (Active)
        {
            using var path = Theme.RoundRect(rect, Theme.S(this, 11));
            using var fill = new SolidBrush(Theme.Paper);
            g.FillPath(fill, path);
        }
        else if (_hover)
        {
            using var path = Theme.RoundRect(rect, Theme.S(this, 11));
            using var fill = new SolidBrush(Theme.DeepRaised);
            g.FillPath(fill, path);
        }

        var textColor = Active ? Theme.Ink : Theme.SideText;
        var iconColor = Active ? Theme.Vermilion : Color.FromArgb(178, 194, 194);
        var iconPx = Theme.S(this, 19);
        IconPainter.Draw(g, Icon, new RectangleF(Theme.S(this, 11), (Height - iconPx) / 2f, iconPx, iconPx), iconColor, Active ? Theme.Paper : _hover ? Theme.DeepRaised : Theme.Deep);
        var font = Active ? Theme.FontH3 : Theme.FontBody;
        var noteWidth = 0;
        if (ShowNote && !string.IsNullOrEmpty(Note))
        {
            var noteW = TextLayout.Measure(Note, Theme.FontTiny);
            noteWidth = noteW + Theme.S(this, 4);
            var noteRect = new Rectangle(Width - Theme.S(this, 11) - noteW, 0, noteW, Height);
            TextRenderer.DrawText(g, Note, Theme.FontTiny, noteRect, Theme.SideDim,
                TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
        var textLeft = Theme.S(this, 40);
        var textRect = new Rectangle(textLeft, 0, Math.Max(1, Width - textLeft - Theme.S(this, 10) - noteWidth), Height);
        TextRenderer.DrawText(g, Text, font, textRect, textColor,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        if (Focused && ShowFocusCues && !_focusFromPointer)
        {
            ControlPaint.DrawFocusRectangle(g, Rectangle.Inflate(ClientRectangle, -Theme.S(this, 4), -Theme.S(this, 4)), Theme.Vermilion, Active ? Theme.Paper : Theme.DeepRaised);
        }
    }
}

/// <summary>
/// Full-height dark sidebar: F brand mark + LanClip wordmark, primary navigation
/// (剪贴板 / 文件传输 / 设备), secondary navigation (设置 / 日志) and the local-device card.
/// It reads no business data: the shell pushes the device name and host state into it.
/// </summary>
public sealed class Sidebar : Control
{
    public const int LogicalWidth = 228;

    public NavItem ClipboardItem { get; }
    public NavItem FilesItem { get; }
    public NavItem DevicesItem { get; }
    public NavItem SettingsItem { get; }
    public NavItem LogsItem { get; }

    private readonly NavItem[] _all;
    private string _deviceName = "";
    private string _statusKey = "windows.shell.service_running";
    private bool _serviceRunning;
    private bool _serviceFailed;
    private int _deviceCardTop;
    private int _versionTop;

    public Sidebar()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Deep;
        TabStop = false;
        // Stable, language-independent AutomationIds (Control.Name -> UI Automation AutomationId).
        ClipboardItem = new NavItem("剪贴板", IconKind.Clipboard, "nav-clipboard");
        FilesItem = new NavItem("文件传输", IconKind.Transfer, "nav-files");
        DevicesItem = new NavItem("设备", IconKind.Devices, "nav-devices");
        SettingsItem = new NavItem("设置", IconKind.Settings, "nav-settings");
        LogsItem = new NavItem("日志", IconKind.Logs, "nav-logs");
        _all = new[] { ClipboardItem, FilesItem, DevicesItem, SettingsItem, LogsItem };
        Controls.AddRange(_all);
        ApplyLocalization();
    }

    public void ApplyLocalization()
    {
        ClipboardItem.Text = L10n.T("windows.shell.nav.clipboard");
        FilesItem.Text = L10n.T("windows.shell.nav.files");
        DevicesItem.Text = L10n.T("windows.shell.nav.devices");
        SettingsItem.Text = L10n.T("windows.shell.nav.settings");
        LogsItem.Text = L10n.T("windows.shell.nav.logs");
        FilesItem.Note = L10n.T("windows.shell.nav.files_off");
        FilesItem.ShowNote = true;
        Invalidate();
    }

    public void SetActive(ShellPage page)
    {
        ClipboardItem.Active = page == ShellPage.Clipboard;
        FilesItem.Active = page == ShellPage.Files;
        DevicesItem.Active = page == ShellPage.Devices;
        foreach (var item in _all) item.Invalidate();
    }

    /// <summary>Pushes real local-device + host state. <paramref name="statusKey"/> is a locale key.</summary>
    public void UpdateState(string deviceName, string statusKey, bool running, bool failed)
    {
        var changed = _deviceName != deviceName || _statusKey != statusKey || _serviceRunning != running || _serviceFailed != failed;
        _deviceName = deviceName;
        _statusKey = statusKey;
        _serviceRunning = running;
        _serviceFailed = failed;
        if (changed) Invalidate();
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        LayoutItems();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        LayoutItems();
    }

    private void LayoutItems()
    {
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var h = S(42);
        var x = S(14);
        var w = Math.Max(S(60), Width - S(28));
        var y = S(88);
        ClipboardItem.Bounds = new Rectangle(x, y, w, h);
        FilesItem.Bounds = new Rectangle(x, y + h + S(4), w, h);
        DevicesItem.Bounds = new Rectangle(x, y + (h + S(4)) * 2, w, h);

        var versionH = S(13);
        _versionTop = Height - S(13) - versionH;
        var cardH = S(62);
        _deviceCardTop = _versionTop - S(9) - cardH;
        LogsItem.Bounds = new Rectangle(x, _deviceCardTop - S(10) - h, w, h);
        SettingsItem.Bounds = new Rectangle(x, LogsItem.Top - S(4) - h, w, h);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Deep);
        if (Width <= 0 || Height <= 0) return;

        // faint signal arcs in the lower-left corner (decorative, non-interactive)
        using (var arc = new Pen(Color.FromArgb(16, 246, 242, 234), Math.Max(1f, Theme.S(this, 1))))
        {
            g.DrawArc(arc, -Theme.S(this, 90), Height - Theme.S(this, 300), Theme.S(this, 320), Theme.S(this, 320), 280f, 66f);
            g.DrawArc(arc, -Theme.S(this, 114), Height - Theme.S(this, 282), Theme.S(this, 320), Theme.S(this, 320), 280f, 66f);
            using var accent = new Pen(Color.FromArgb(34, 228, 87, 59), Math.Max(1f, Theme.S(this, 1)));
            g.DrawArc(accent, -Theme.S(this, 66), Height - Theme.S(this, 322), Theme.S(this, 320), Theme.S(this, 320), 282f, 62f);
        }

        // brand mark + wordmark
        var mark = Theme.S(this, 36);
        var markRect = new RectangleF(Theme.S(this, 22), Theme.S(this, 20), mark, mark);
        Theme.DrawBrandMark(g, markRect, light: true);
        var wordH = Theme.FontWordmark.GetHeight(g);
        TextRenderer.DrawText(g, "LanClip", Theme.FontWordmark, new Rectangle(Theme.S(this, 69), (int)(markRect.Y + (mark - wordH) / 2f) - Theme.S(this, 1), Math.Max(1, Width - Theme.S(this, 69) - Theme.S(this, 12)), (int)Math.Ceiling(wordH)),
            Color.FromArgb(255, 253, 248), TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        // rule under the brand
        using (var rule = new Pen(Color.FromArgb(34, 246, 242, 234), Math.Max(1f, Theme.S(this, 1))))
        {
            g.DrawLine(rule, Theme.S(this, 22), Theme.S(this, 74), Width - Theme.S(this, 22), Theme.S(this, 74));
        }

        // local device card (real name + real host state)
        var card = new RectangleF(Theme.S(this, 16), _deviceCardTop, Width - Theme.S(this, 32), Theme.S(this, 62));
        using (var path = Theme.RoundRect(card, Theme.S(this, 12)))
        using (var fill = new SolidBrush(Color.FromArgb(30, 51, 56)))
        using (var border = new Pen(Color.FromArgb(46, 68, 72), 1f))
        {
            g.FillPath(fill, path);
            g.DrawPath(border, path);
        }
        var dotColor = _serviceRunning ? Color.FromArgb(45, 180, 166) : _serviceFailed ? Theme.Vermilion : Theme.SideDim;
        var dotSize = Theme.S(this, 7);
        using (var dot = new SolidBrush(dotColor))
        {
            g.FillEllipse(dot, card.X + Theme.S(this, 12), card.Y + Theme.S(this, 17), dotSize, dotSize);
        }
        var tagText = L10n.T("windows.shell.this_device");
        var tagW = TextLayout.Measure(tagText, Theme.FontTiny) + Theme.S(this, 12);
        var tagH = Theme.S(this, 17);
        var tagRect = new RectangleF(card.Right - Theme.S(this, 10) - tagW, card.Y + Theme.S(this, 10), tagW, tagH);
        using (var tagPath = Theme.RoundRect(tagRect, Theme.S(this, 5)))
        using (var tagFill = new SolidBrush(Color.FromArgb(36, 58, 63)))
        using (var tagBorder = new Pen(Color.FromArgb(64, 86, 90), 1f))
        {
            g.FillPath(tagFill, tagPath);
            g.DrawPath(tagBorder, tagPath);
            TextRenderer.DrawText(g, tagText, Theme.FontTiny, Rectangle.Round(tagRect), Theme.SideMuted,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
        var nameLeft = card.X + Theme.S(this, 25);
        var nameWidth = Math.Max(Theme.S(this, 30), card.Right - Theme.S(this, 10) - tagW - Theme.S(this, 6) - nameLeft);
        TextRenderer.DrawText(g, _deviceName, Theme.FontDevice, new Rectangle((int)nameLeft, (int)(card.Y + Theme.S(this, 9)), (int)nameWidth, Theme.S(this, 20)), Color.FromArgb(255, 253, 248),
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        TextRenderer.DrawText(g, L10n.T(_statusKey), Theme.FontTiny, new Rectangle((int)card.X + Theme.S(this, 12), (int)(card.Y + Theme.S(this, 34)), (int)card.Width - Theme.S(this, 24), Theme.S(this, 18)), Theme.SideMuted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        // preview version footnote
        var version = L10n.F("windows.shell.preview_version", ClipServer.AppVersion);
        TextRenderer.DrawText(g, version, Theme.FontTiny, new Rectangle(Theme.S(this, 22), _versionTop, Math.Max(1, Width - Theme.S(this, 32)), Theme.S(this, 14)), Theme.SideDim,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }
}

/// <summary>
/// Text link button with optional leading icon. A real <see cref="Button"/> (owner-drawn) so UI
/// Automation always sees a native Button with its localized Name/AccessibleName and stable HWND;
/// keyboard activation (Tab + Enter/Space) and pointer clicks are the standard Button behaviour.
/// </summary>
public sealed class LinkButton : Button
{
    private bool _hover;
    private bool _focusFromPointer;

    public IconKind? Icon { get; set; }
    public int IconSize { get; set; } = 13;
    public Color TextColor { get; set; } = Theme.Muted;
    public Color HoverColor { get; set; } = Theme.VermilionInk;
    public int IconGap { get; set; } = 4;

    public LinkButton()
    {
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        UseVisualStyleBackColor = false;
        UseMnemonic = false;
        AutoSize = false;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        TabStop = true;
        Cursor = Cursors.Hand;
        BackColor = Theme.Paper;
        Font = Theme.FontSmallBold;
        Height = 24;
        Margin = new Padding(0);
    }

    public void FitWidth()
    {
        var s = Theme.Scale(this);
        var iconW = Icon.HasValue ? (int)Math.Round((IconSize + IconGap) * s) : 0;
        var textW = TextLayout.Measure(Text, Font);
        Width = iconW + textW + (int)Math.Round(8 * s);
    }

    protected override void OnTextChanged(EventArgs e)
    {
        base.OnTextChanged(e);
        AccessibleName = Text;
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
        Invalidate();
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left) _focusFromPointer = true;
        base.OnMouseDown(e);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        _focusFromPointer = false;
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
        _focusFromPointer = false;
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(BackColor);
        if (Width <= 0 || Height <= 0) return;
        var color = _hover || Focused ? HoverColor : TextColor;
        var iconW = Icon.HasValue ? Theme.S(this, IconSize) : 0;
        var gap = Icon.HasValue ? Theme.S(this, IconGap) : 0;
        var textW = TextLayout.Measure(Text, Font);
        var total = iconW + gap + textW;
        var startX = Math.Max(Theme.S(this, 2), (Width - total) / 2);
        if (Icon.HasValue)
        {
            IconPainter.Draw(g, Icon.Value, new RectangleF(startX, (Height - iconW) / 2f, iconW, iconW), color, BackColor, 1.8f);
        }
        var textRect = new Rectangle(startX + iconW + gap, 0, Math.Max(1, Width - startX - iconW - gap - Theme.S(this, 2)), Height);
        TextRenderer.DrawText(g, Text, Font, textRect, color,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        if (Focused && ShowFocusCues && !_focusFromPointer)
        {
            ControlPaint.DrawFocusRectangle(g, Rectangle.Inflate(ClientRectangle, -Theme.S(this, 2), -Theme.S(this, 2)), color, BackColor);
        }
    }
}

/// <summary>
/// Top bar of the content area: real date/time, real connection-status pill (fed by the shell)
/// and the language button. Clicking the language button raises <see cref="LanguageClicked"/>.
/// </summary>
public sealed class TopBar : Control
{
    private readonly RoundedButton _languageButton;
    private string _statusText = "";
    private StatusTone _tone = StatusTone.Neutral;
    private string _dateText = "";
    private string _clockText = "";

    public event Action? LanguageClicked;
    public Control LanguageAnchor => _languageButton;

    public TopBar()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Paper;
        TabStop = false;
        _languageButton = new RoundedButton
        {
            Name = "btn-language",
            FitToText = true,
            HorizontalPadding = 9,
            Height = Theme.S(this, 30),
            CornerRadius = Theme.S(this, 8),
            BackColor = Theme.Paper,
            FillColor = Theme.Paper,
            HoverColor = Theme.Paper3,
            PressedColor = Theme.PaperDeep,
            TextColor = Theme.Ink2,
            BorderColor = Color.Empty,
            Icon = IconKind.Globe,
            IconSize = 14,
            IconGap = 5,
            Font = Theme.FontSmallBold,
        };
        _languageButton.Click += (_, _) => LanguageClicked?.Invoke();
        Controls.Add(_languageButton);
    }

    public void ApplyLocalization()
    {
        var current = L10n.Languages.FirstOrDefault(l => l.Code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase));
        _languageButton.Text = (current?.Name ?? L10n.CurrentLanguage) + " ▾";
        _languageButton.AccessibleName = L10n.T("windows.shell.language");
        _languageButton.FitWidth();
        LayoutBar();
        Invalidate();
    }

    public void SetClock(DateTime now)
    {
        var culture = L10n.CurrentLanguage.Equals("zh", StringComparison.OrdinalIgnoreCase) ? "zh-CN" : "en-US";
        var ci = System.Globalization.CultureInfo.GetCultureInfo(culture);
        var date = L10n.CurrentLanguage.Equals("zh", StringComparison.OrdinalIgnoreCase)
            ? $"{now.Month} 月 {now.Day} 日 · {now.ToString("ddd", ci)}"
            : now.ToString("MMM d · ddd", ci);
        var clock = now.ToString("HH:mm", ci);
        if (date == _dateText && clock == _clockText) return;
        _dateText = date;
        _clockText = clock;
        Invalidate();
    }

    public void SetStatus(string text, StatusTone tone)
    {
        if (_statusText == text && _tone == tone) return;
        _statusText = text;
        _tone = tone;
        Invalidate();
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        LayoutBar();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        LayoutBar();
    }

    private void LayoutBar()
    {
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        _languageButton.Location = new Point(Width - (int)Math.Round(22 * s) - _languageButton.Width, (Height - _languageButton.Height) / 2);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Paper);
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);

        // date + clock
        var left = S(30);
        var cy = Height / 2f;
        var sq = S(7);
        var state = g.Save();
        g.TranslateTransform(left + sq / 2f, cy);
        g.RotateTransform(45f);
        using (var sqBrush = new SolidBrush(Theme.Vermilion))
        {
            g.FillRectangle(sqBrush, -sq / 2f, -sq / 2f, sq, sq);
        }
        g.Restore(state);
        var dateX = left + S(14);
        var dateW = TextLayout.Measure(_dateText, Theme.FontSmall);
        TextRenderer.DrawText(g, _dateText, Theme.FontSmall, new Rectangle(dateX, 0, dateW + S(4), Height), Theme.Ink3,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        var sepX = dateX + dateW + S(10);
        using (var sep = new Pen(Theme.Border2, Math.Max(1f, s)))
        {
            g.DrawLine(sep, sepX, cy - S(5), sepX, cy + S(5));
        }
        TextRenderer.DrawText(g, _clockText, Theme.FontMonoSmall, new Rectangle(sepX + S(10), 0, S(80), Height), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        // connection status pill (real state)
        if (!string.IsNullOrEmpty(_statusText))
        {
            var dotColor = _tone switch
            {
                StatusTone.On => Theme.Teal,
                StatusTone.Warn => Theme.Warning,
                StatusTone.Danger => Theme.Danger,
                _ => Theme.Muted2,
            };
            var fill = _tone switch
            {
                StatusTone.On => Theme.TealSoft,
                StatusTone.Warn => Theme.WarningSoft,
                StatusTone.Danger => Theme.DangerSoft,
                _ => Theme.Paper3,
            };
            var border = _tone switch
            {
                StatusTone.On => Theme.TealLine,
                StatusTone.Warn => Theme.WarningLine,
                StatusTone.Danger => Theme.DangerLine,
                _ => Theme.Border,
            };
            var textColor = _tone switch
            {
                StatusTone.On => Theme.TealDeep,
                StatusTone.Warn => Theme.WarningInk,
                StatusTone.Danger => Theme.Danger,
                _ => Theme.Muted,
            };
            var textW = TextLayout.Measure(_statusText, Theme.FontBadge);
            var pillW = textW + S(32);
            var pillH = S(26);
            var pillX = _languageButton.Left - S(12) - pillW;
            var pillRect = new RectangleF(pillX, (Height - pillH) / 2f, pillW, pillH);
            Theme.DrawRound(g, pillRect, pillH / 2f, fill, border, 1f);
            var dot = S(6);
            using (var dotBrush = new SolidBrush(dotColor))
            {
                g.FillEllipse(dotBrush, pillX + S(11), (Height - dot) / 2f, dot, dot);
            }
            TextRenderer.DrawText(g, _statusText, Theme.FontBadge, new Rectangle(pillX + S(23), 0, Math.Max(1, pillW - S(23) - S(8)), Height), textColor,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
    }
}

/// <summary>Transient in-app toast. Replaces the old footer status line: feedback stays visible and errors are never silent.</summary>
public sealed class Toast : Control
{
    private readonly System.Windows.Forms.Timer _timer = new() { Interval = 120 };
    private string _text = "";
    private bool _isError;
    private long _until;

    public Toast()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Paper;
        TabStop = false;
        Visible = false;
        AccessibleRole = AccessibleRole.StatusBar;
        _timer.Tick += (_, _) =>
        {
            if (Environment.TickCount64 >= _until)
            {
                _timer.Stop();
                Visible = false;
            }
        };
    }

    public bool IsShowing => Visible && Environment.TickCount64 < _until;

    public string CurrentText => _text;

    public void ShowText(string text, bool isError, int holdMs)
    {
        _text = text ?? "";
        _isError = isError;
        _until = Environment.TickCount64 + Math.Max(900, holdMs);
        AccessibleName = _text;
        Visible = true;
        _timer.Stop();
        _timer.Start();
        Invalidate();
    }

    public void HideToast()
    {
        _timer.Stop();
        Visible = false;
    }

    /// <summary>Positions the toast at the bottom-centre of the content area.</summary>
    public void PositionIn(Rectangle mainArea)
    {
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var iconW = S(22);
        var textW = Math.Min(Math.Max(S(120), mainArea.Width - S(120)), TextLayout.Measure(_text, Theme.FontSmallBold) + S(4));
        var width = Math.Min(mainArea.Width - S(40), textW + iconW + S(40));
        var height = S(38);
        var x = mainArea.X + (mainArea.Width - width) / 2;
        var y = mainArea.Bottom - S(16) - height;
        Bounds = new Rectangle(x, Math.Max(mainArea.Y, y), Math.Max(S(80), width), height);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            try { _timer.Stop(); _timer.Dispose(); } catch { /* best effort */ }
        }
        base.Dispose(disposing);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Parent?.BackColor ?? Theme.Paper);
        if (Width <= 4 || Height <= 4) return;
        var s = Theme.Scale(this);
        var fill = _isError ? Theme.Danger : Theme.Deep;
        var rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
        Theme.DrawRound(g, rect, Theme.S(this, 19), fill, Color.Empty, 0f);
        var iconPx = Theme.S(this, 15);
        IconPainter.Draw(g, _isError ? IconKind.AlertCircle : IconKind.CheckCircle, new RectangleF(Theme.S(this, 15), (Height - iconPx) / 2f, iconPx, iconPx), Color.FromArgb(255, 253, 248), fill, 1.8f);
        var textRect = new Rectangle(Theme.S(this, 37), 0, Math.Max(1, Width - Theme.S(this, 37) - Theme.S(this, 16)), Height);
        TextRenderer.DrawText(g, _text, Theme.FontSmallBold, textRect, Color.FromArgb(255, 253, 248),
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }
}
