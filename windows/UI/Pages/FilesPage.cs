using System.Drawing.Drawing2D;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>
/// W8 files placeholder. Phase 07 keeps the transfer module closed: this page only shows the
/// unified "available in a later version" placeholder and links back to clipboard/devices.
/// There is no file picker, no drag-and-drop, no send/receive/progress/success action, no file
/// port and no badge. The Transfer module reports Enabled=false and PendingInvitationCount=0.
/// </summary>
public sealed class FilesPage : ShellPageControl
{
    private readonly PageContext _ctx;
    private readonly RoundedButton _backButton;
    private readonly RoundedButton _devicesButton;
    private int _blockTop;
    private int _buttonsY;
    private int _blockW;
    private int _contentW;
    private int _pad;

    public FilesPage(PageContext ctx)
    {
        _ctx = ctx;
        Name = "page-files";
        _backButton = new RoundedButton
        {
            Name = "btn-back-clipboard",
            FitToText = true,
            HorizontalPadding = 16,
            MinTextWidth = 110,
            Height = 38,
            CornerRadius = 10,
            BackColor = Theme.Paper,
            FillColor = Theme.Vermilion,
            HoverColor = Theme.VermilionHover,
            PressedColor = Theme.VermilionPressed,
            TextColor = Color.FromArgb(255, 253, 248),
            Icon = IconKind.ArrowLeft,
            IconSize = 15,
            IconGap = 7,
            Font = Theme.FontButton,
        };
        _backButton.Click += (_, _) => _ctx.Navigate(ShellPage.Clipboard);

        _devicesButton = new RoundedButton
        {
            Name = "btn-view-devices",
            FitToText = true,
            HorizontalPadding = 14,
            MinTextWidth = 96,
            Height = 38,
            CornerRadius = 10,
            BackColor = Theme.Paper,
            FillColor = Theme.Card,
            HoverColor = Theme.Paper3,
            PressedColor = Theme.PaperDeep,
            TextColor = Theme.Ink2,
            BorderColor = Theme.Border2,
            Icon = IconKind.Devices,
            IconSize = 15,
            IconGap = 7,
            Font = Theme.FontButton,
        };
        _devicesButton.Click += (_, _) => _ctx.Navigate(ShellPage.Devices);

        Controls.AddRange(new Control[] { _backButton, _devicesButton });
        ApplyLocalization();
    }

    public override void ApplyLocalization()
    {
        AccessibleName = L10n.T("windows.shell.files.placeholder_title");
        _backButton.Text = L10n.T("windows.shell.files.back_clipboard");
        _backButton.FitWidth();
        _backButton.AccessibleName = _backButton.Text;
        _devicesButton.Text = L10n.T("windows.shell.files.go_devices");
        _devicesButton.FitWidth();
        _devicesButton.AccessibleName = _devicesButton.Text;
        UpdateLayout();
        Invalidate();
    }

    public override void OnActivated()
    {
        Invalidate();
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        UpdateLayout();
        Invalidate();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        UpdateLayout();
    }

    private void UpdateLayout()
    {
        if (IsDisposed) return;
        var w = ClientSize.Width;
        var h = ClientSize.Height;
        if (w <= 0 || h <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        _pad = S(30);
        _contentW = Math.Max(S(360), w - _pad * 2);
        _blockW = Math.Min(S(680), _contentW - S(20));
        var areaTop = S(92);
        var areaH = Math.Max(S(240), h - areaTop - S(18));
        // block: icon 56 + gap 16 + kicker 16 + 8 + title 38 + 8 + body 24 + 16 + chips 28 + 20 + cap 48 + 10 + note 20 + 22 + buttons 38
        var blockH = S(56 + 16 + 16 + 8 + 38 + 8 + 24 + 16 + 28 + 20 + 48 + 10 + 20 + 22 + 38);
        _blockTop = areaTop + Math.Max(S(8), (areaH - blockH) / 2);
        _buttonsY = _blockTop + S(56 + 16 + 16 + 8 + 38 + 8 + 24 + 16 + 28 + 20 + 48 + 10 + 20 + 22);
        var gap = S(10);
        var total = _backButton.Width + gap + _devicesButton.Width;
        var startX = _pad + (_contentW - total) / 2;
        _backButton.Location = new Point(startX, _buttonsY);
        _devicesButton.Location = new Point(startX + _backButton.Width + gap, _buttonsY);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Paper);
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);

        // page head
        using (var bar = new SolidBrush(Theme.Vermilion))
        {
            g.FillRectangle(bar, _pad, S(8), S(16), Math.Max(2, S(2)));
        }
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.kicker"), Theme.FontKicker, new Rectangle(_pad + S(23), S(1), S(240), S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.title"), Theme.FontH1, new Rectangle(_pad, S(19), Math.Max(S(80), Width - _pad * 2), S(38)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.subtitle"), Theme.FontSmall, new Rectangle(_pad, S(60), Math.Max(S(80), Width - _pad * 2), S(22)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        var cx = Width / 2;
        var y = _blockTop;

        // icon tile
        var tile = S(56);
        var tileRect = new RectangleF(cx - tile / 2f, y, tile, tile);
        Theme.DrawRound(g, tileRect, S(16), Theme.Card, Theme.Border, 1f);
        IconPainter.Draw(g, IconKind.Transfer, new RectangleF(cx - S(14), y + S(14), S(28), S(28)), Theme.Vermilion, Theme.Card, 1.8f);
        y += tile + S(16);

        // kicker
        var kickerText = L10n.T("windows.shell.files.placeholder_kicker");
        var kickerW = S(16) + S(7) + TextLayout.Measure(kickerText, Theme.FontKicker);
        var kickerX = cx - kickerW / 2;
        using (var bar = new SolidBrush(Theme.Vermilion))
        {
            g.FillRectangle(bar, kickerX, y + S(7), S(16), Math.Max(2, S(2)));
        }
        TextRenderer.DrawText(g, kickerText, Theme.FontKicker, new Rectangle(kickerX + S(23), y, Math.Max(S(60), kickerW - S(23)), S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        y += S(16) + S(8);

        // title
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.placeholder_title"), Theme.FontH1, new Rectangle(_pad + S(10), y, Math.Max(S(80), _contentW - S(20)), S(38)), Theme.Ink,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        y += S(38) + S(8);

        // body
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.placeholder_body"), Theme.FontSmall, new Rectangle(_pad + S(10), y, Math.Max(S(80), _contentW - S(20)), S(24)), Theme.Muted,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        y += S(24) + S(16);

        // capability chips
        var chips = new[]
        {
            (L10n.T("windows.shell.files.chip1"), true),
            (L10n.T("windows.shell.files.chip2"), false),
            (L10n.T("windows.shell.files.chip3"), false),
        };
        var chipH = S(28);
        var chipGap = S(7);
        var chipWidths = chips.Select(c => TextLayout.Measure(c.Item1, Theme.FontTinyBold) + S(18) + (c.Item2 ? S(16) : 0)).ToArray();
        var chipsTotal = chipWidths.Sum() + chipGap * (chips.Length - 1);
        var chipX = cx - chipsTotal / 2;
        for (var i = 0; i < chips.Length; i++)
        {
            var rect = new RectangleF(chipX, y, chipWidths[i], chipH);
            Theme.DrawRound(g, rect, chipH / 2f, Theme.Card, Theme.Border, 1f);
            var tx = chipX + S(9);
            if (chips[i].Item2)
            {
                IconPainter.Draw(g, IconKind.Check, new RectangleF(tx, y + (chipH - S(12)) / 2f, S(12), S(12)), Theme.Teal, Theme.Card, 2f);
                tx += S(16);
            }
            TextRenderer.DrawText(g, chips[i].Item1, Theme.FontTinyBold, new Rectangle(tx, (int)y, Math.Max(1, chipX + chipWidths[i] - tx - S(7)), chipH), Theme.Ink2,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
            chipX += chipWidths[i] + chipGap;
        }
        y += chipH + S(20);

        // capability summary row (real state: clipboard on, files off, devices clipboard-only)
        var caps = new[]
        {
            (L10n.T("windows.shell.files.cap_clipboard"), L10n.T("windows.shell.files.cap_clipboard_value"), true),
            (L10n.T("windows.shell.files.cap_files"), L10n.T("windows.shell.files.cap_files_value"), false),
            (L10n.T("windows.shell.files.cap_devices"), L10n.T("windows.shell.files.cap_devices_value"), false),
        };
        var capW = _blockW;
        var capLeft = cx - capW / 2;
        using (var rule = new Pen(Theme.Border, 1f))
        {
            g.DrawLine(rule, capLeft, y, capLeft + capW, y);
            g.DrawLine(rule, capLeft, y + S(48), capLeft + capW, y + S(48));
        }
        var colW = capW / 3;
        for (var i = 0; i < caps.Length; i++)
        {
            var c = capLeft + i * colW;
            var labelW = TextLayout.Measure(caps[i].Item1, Theme.FontTiny);
            var valueW = TextLayout.Measure(caps[i].Item2, Theme.FontTinyBold) + S(16);
            var itemW = Math.Max(labelW, valueW);
            var ix = c + (colW - itemW) / 2;
            TextRenderer.DrawText(g, caps[i].Item1, Theme.FontTiny, new Rectangle(ix, y + S(6), itemW + S(4), S(16)), Theme.Muted,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            var vy = y + S(24);
            if (caps[i].Item3)
            {
                IconPainter.Draw(g, IconKind.CheckCircle, new RectangleF(ix, vy + S(1), S(13), S(13)), Theme.TealDeep, Theme.Paper, 1.8f);
                TextRenderer.DrawText(g, caps[i].Item2, Theme.FontTinyBold, new Rectangle(ix + S(17), vy, Math.Max(1, itemW - S(17) + S(10)), S(18)), Theme.TealDeep,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            }
            else
            {
                var dot = S(5);
                using (var dotBrush = new SolidBrush(Theme.Muted2))
                {
                    g.FillEllipse(dotBrush, ix, vy + (S(18) - dot) / 2f, dot, dot);
                }
                TextRenderer.DrawText(g, caps[i].Item2, Theme.FontTinyBold, new Rectangle(ix + S(11), vy, Math.Max(1, itemW - S(11) + S(10)), S(18)), Theme.Muted,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            }
            if (i > 0)
            {
                using var sep = new Pen(Color.FromArgb(240, 234, 224), 1f);
                g.DrawLine(sep, c, y + S(11), c, y + S(37));
            }
        }
        y += S(48) + S(10);

        // note
        TextRenderer.DrawText(g, L10n.T("windows.shell.files.note"), Theme.FontTiny, new Rectangle(_pad + S(10), y, Math.Max(S(80), _contentW - S(20)), S(20)), Theme.Muted,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }
}
