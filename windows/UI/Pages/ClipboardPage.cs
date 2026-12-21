using System.Drawing.Drawing2D;
using System.Globalization;
using LanClip.ClipboardModule;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>
/// W1 clipboard page. Real history only: text + image cards from HistoryStore, a real
/// "send current clipboard" action and a real paired-device / latest-record rail. The file
/// invitation strip and recent-file strip from the prototype are intentionally absent: in stage 07
/// there is no real transfer data, and fake files/devices/badges are not shown.
/// </summary>
public sealed class ClipboardPage : ShellPageControl
{
    private readonly PageContext _ctx;
    private readonly ClipboardHistoryView _list;
    private readonly RoundedButton _sendButton;
    private readonly LinkButton _clearLink;
    private readonly LinkButton _manageLink;
    private readonly LinkButton _pairLink;

    private List<Clip> _clips = new();
    private List<DeviceView> _devices = new();
    private bool _historyDirty = true;
    private bool _forceFullList;
    private bool _testMouseSeamDone;
    private string _deviceSignature = "";
    private int _tick;
    private int _pad;
    private int _headBottom;
    private int _histY;
    private int _listTop;
    private int _railW;
    private int _railX;
    private int _railTop;
    private int _railCard2Top;
    private Rectangle _listBounds;
    private Rectangle _railCard1;
    private Rectangle _railCard2;
    private string[] _railQuoteLines = Array.Empty<string>();
    private string _railQuoteMeta = "";
    private int _railQuoteHeight;

    public ClipboardPage(PageContext ctx)
    {
        _ctx = ctx;
        Name = "page-clipboard";
        _sendButton = new RoundedButton
        {
            Name = "btn-send-current",
            FitToText = true,
            HorizontalPadding = 16,
            MinTextWidth = 116,
            Height = 38,
            CornerRadius = 10,
            BackColor = Theme.Paper,
            FillColor = Theme.Vermilion,
            HoverColor = Theme.VermilionHover,
            PressedColor = Theme.VermilionPressed,
            TextColor = Color.FromArgb(255, 253, 248),
            Icon = IconKind.Send,
            IconSize = 15,
            IconGap = 7,
            Font = Theme.FontButton,
        };
        _sendButton.Click += (_, _) => _ctx.Host.Clipboard.SendCurrentClipboard();

        _list = new ClipboardHistoryView(
            clip => _ctx.Host.Clipboard.TryGetMedia(clip.Id, out var path) ? path : null,
            OnCopyRequested,
            OnOpenImageRequested);
        _list.Name = "clipboard-history";

        _clearLink = new LinkButton
        {
            Name = "link-clear-history",
            Text = "",
            TextColor = Theme.Muted,
            HoverColor = Theme.Danger,
            Font = Theme.FontSmallBold,
            Height = 26,
            BackColor = Theme.Paper,
        };
        _clearLink.Click += (_, _) => ClearHistory();

        _manageLink = new LinkButton
        {
            Name = "link-manage-devices",
            Text = "",
            TextColor = Theme.Muted,
            HoverColor = Theme.VermilionInk,
            Font = Theme.FontSmallBold,
            Height = 24,
            BackColor = Theme.Card,
        };
        _manageLink.Click += (_, _) => _ctx.Navigate(ShellPage.Devices);

        _pairLink = new LinkButton
        {
            Name = "link-pair-devices",
            Text = "",
            TextColor = Theme.TealDeep,
            HoverColor = Theme.TealDeep,
            Font = Theme.FontSmallBold,
            Height = 24,
            BackColor = Theme.Card,
        };
        _pairLink.Click += (_, _) => _ctx.Navigate(ShellPage.Devices);

        Controls.AddRange(new Control[] { _list, _sendButton, _clearLink, _manageLink, _pairLink });
        _ctx.Host.Clipboard.HistoryChanged += OnHistoryChanged;
        ApplyLocalization();
    }

    private void OnHistoryChanged()
    {
        if (IsDisposed) return;
        UiTelemetry.Event("history_changed");
        // Coalesce: only mark the model dirty. The shell's 500 ms timer (or OnActivated when the page
        // becomes visible again) performs one incremental list update for all clips that arrived since
        // the last frame. The HTTP/persistence path is untouched; this only merges UI paints.
        _historyDirty = true;
    }

    public override void ApplyLocalization()
    {
        _sendButton.Text = L10n.T("windows.clipboard.send_current");
        _sendButton.FitWidth();
        _sendButton.AccessibleName = _sendButton.Text;
        _clearLink.Text = L10n.T("windows.history.clear");
        _clearLink.FitWidth();
        _clearLink.AccessibleName = _clearLink.Text;
        _manageLink.Text = L10n.T("windows.clipboard.rail_manage") + " ›";
        _manageLink.FitWidth();
        _manageLink.AccessibleName = L10n.T("windows.clipboard.rail_manage");
        _pairLink.Text = L10n.T("windows.clipboard.rail_pair") + " ›";
        _pairLink.FitWidth();
        _pairLink.AccessibleName = L10n.T("windows.clipboard.rail_pair");
        _list.AccessibleName = L10n.T("windows.clipboard.history_title");
        AccessibleName = L10n.T("windows.clipboard.title");
        _historyDirty = true;
        _forceFullList = true;
        if (Visible) RefreshView();
        else UpdateLayout();
        Invalidate();
    }

    public override void OnActivated()
    {
        _historyDirty = true;
        _list.ClearHover();
        RefreshView();
    }

    public override void RefreshView()
    {
        if (IsDisposed || !Visible) return;
        _tick++;
        var telemetryStart = UiTelemetry.NowMs;
        var reloaded = false;
        var host = _ctx.Host.Host;
        var running = host.IsRunning;
        var views = _ctx.Host.Shared.GetDeviceViews(running);
        var sig = $"{running}|{host.State}|{L10n.CurrentLanguage}|" + string.Join("|", views.Select(v => $"{v.Id}:{v.IsOnline}:{v.LastSeenAt}:{v.Name}"));
        var changed = false;
        if (_historyDirty)
        {
            _historyDirty = false;
            reloaded = true;
            var getStart = UiTelemetry.NowMs;
            var all = _ctx.Host.Clipboard.GetClips();
            var getMs = UiTelemetry.NowMs - getStart;
            all.Reverse();
            _clips = all;
            var listStart = UiTelemetry.NowMs;
            var forceFull = _forceFullList;
            _forceFullList = false;
            if (forceFull || _clips.Count == 0)
            {
                _list.SetClips(_clips);
            }
            else
            {
                _list.UpdateClips(_clips);
            }
            var listMs = UiTelemetry.NowMs - listStart;
            _list.Visible = _clips.Count > 0;
            UiTelemetry.Event("history_reload", $"count={_clips.Count} get_ms={getMs} list_ms={listMs} mode={(forceFull ? "full" : "update")}");
            changed = true;
        }
        if (sig != _deviceSignature)
        {
            _deviceSignature = sig;
            _devices = views;
            changed = true;
        }
        if (changed)
        {
            UpdateLayout();
            Invalidate();
        }
        else if (_tick % 8 == 0)
        {
            Invalidate();
        }
        UiTelemetry.Event("page_refresh", $"page=clipboard reloaded={(reloaded ? 1 : 0)} count={_clips.Count} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
        if (reloaded && !_testMouseSeamDone && _clips.Count > 0 && TestSeams.SimulateDoubleClick.Length > 0)
        {
            _testMouseSeamDone = true;
            var runSeam = new Action(() =>
            {
                if (!IsDisposed) _list.RunTestMouseSeam();
            });
            var seamDelay = TestSeams.SimulateDoubleClickDelayMs;
            if (seamDelay > 0)
            {
                var seamTimer = new System.Windows.Forms.Timer { Interval = seamDelay };
                seamTimer.Tick += (_, _) =>
                {
                    seamTimer.Stop();
                    seamTimer.Dispose();
                    try { runSeam(); } catch { /* test seam must not affect normal UI */ }
                };
                seamTimer.Start();
            }
            else
            {
                BeginInvoke(runSeam);
            }
        }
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

    protected override void OnMouseClick(MouseEventArgs e)
    {
        base.OnMouseClick(e);
        if (e.Button == MouseButtons.Left && _railCard1.Contains(e.Location))
        {
            _ctx.Navigate(ShellPage.Devices);
        }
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
        _headBottom = S(92);
        _histY = _headBottom + S(2);
        var contentW = Math.Max(S(300), w - _pad * 2);
        var btnH = S(38);
        _sendButton.Height = btnH;
        _sendButton.FitWidth();
        _sendButton.Location = new Point(w - _pad - _sendButton.Width, _headBottom - btnH - S(4));

        _railW = Math.Clamp((int)Math.Round(contentW * 0.295), S(250), S(316));
        var listW = Math.Max(S(320), contentW - _railW - S(16));
        _railX = _pad + listW + S(16);
        _railTop = _histY;
        _listTop = _histY + S(30) + S(10);
        _listBounds = new Rectangle(_pad, _listTop, listW, Math.Max(S(80), h - _listTop - S(18)));
        _list.Bounds = _listBounds;
        _clearLink.Location = new Point(_pad + listW - _clearLink.Width, _histY + (S(30) - _clearLink.Height) / 2);
        _clearLink.Visible = _clips.Count > 0;

        var c1H = _devices.Count == 0 ? S(104) : S(12) + S(24) + S(4) + _devices.Count * S(30) + S(10);
        _railCard1 = new Rectangle(_railX, _railTop, _railW, c1H);
        _railCard2Top = _railTop + c1H + S(10);
        _manageLink.Location = new Point(_railX + _railW - S(12) - _manageLink.Width, _railTop + S(10));
        _pairLink.Visible = _devices.Count == 0;
        _pairLink.Location = new Point(_railX + S(14), _railTop + S(12) + S(24) + S(4) + S(20) + S(2));

        BuildRailQuote();
        var lineH = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + S(1);
        _railQuoteHeight = Math.Max(S(56), S(20) + Math.Max(1, _railQuoteLines.Length) * lineH);
        var c2H = S(12) + S(14) + S(7) + _railQuoteHeight + S(6) + S(16) + S(12);
        _railCard2 = new Rectangle(_railX, _railCard2Top, _railW, c2H);
    }

    private void BuildRailQuote()
    {
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var ci = CultureInfo.CurrentCulture;
        if (_clips.Count == 0)
        {
            _railQuoteLines = new[] { L10n.T("windows.clipboard.rail_no_clip") };
            _railQuoteMeta = "";
            return;
        }
        var clip = _clips[0];
        if (clip.IsImage)
        {
            _railQuoteLines = new[] { L10n.T("windows.clipboard.image_name") };
            _railQuoteMeta = clip.Width is > 0 && clip.Height is > 0
                ? L10n.F("windows.clipboard.rail_image_meta", clip.Width.Value.ToString("N0", ci), clip.Height.Value.ToString("N0", ci), UiFormat.FormatClipTime(clip.LocalTime))
                : L10n.F("windows.clipboard.rail_image_meta_no_dims", UiFormat.FormatClipTime(clip.LocalTime));
        }
        else
        {
            var maxW = Math.Max(S(80), _railW - S(48));
            _railQuoteLines = TextLayout.WrapLines(clip.Text, Theme.FontBody, maxW, 3).ToArray();
            if (_railQuoteLines.Length == 0) _railQuoteLines = new[] { L10n.T("windows.clipboard.rail_no_clip") };
            _railQuoteMeta = L10n.F("windows.clipboard.rail_text_meta", (clip.Text?.Length ?? 0).ToString("N0", ci), UiFormat.FormatClipTime(clip.LocalTime));
        }
    }

    private void PaintEmpty(Graphics g, Rectangle area)
    {
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var cx = area.X + area.Width / 2;
        var bodyW = Math.Min(S(430), Math.Max(S(160), area.Width - S(60)));
        var lines = TextLayout.WrapLines(L10n.T("windows.history.empty_body"), Theme.FontSmall, bodyW, 4);
        var lineH = TextRenderer.MeasureText("国Ag", Theme.FontSmall).Height + S(2);
        var tile = S(76);
        var titleH = S(30);
        var total = tile + S(18) + titleH + S(6) + lines.Count * lineH;
        var top = area.Y + Math.Max(S(14), (area.Height - total) / 2 - S(8));
        var tileRect = new RectangleF(cx - tile / 2f, top, tile, tile);
        Theme.DrawRound(g, tileRect, S(20), Theme.Card, Theme.Border, 1f);
        using (var inner = new Pen(Theme.Paper3, Math.Max(1f, S(1))))
        {
            g.DrawEllipse(inner, tileRect.X + S(12), tileRect.Y + S(12), tile - S(24), tile - S(24));
        }
        IconPainter.Draw(g, IconKind.Clipboard, new RectangleF(cx - S(16), top + S(22), S(32), S(32)), Theme.Vermilion, Theme.Card, 1.8f);
        var ty = top + tile + S(18);
        TextRenderer.DrawText(g, L10n.T("windows.history.empty_title"), Theme.FontH2, new Rectangle(area.X + S(20), ty, area.Width - S(40), titleH), Theme.Ink,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        var by = ty + titleH + S(6);
        foreach (var line in lines)
        {
            TextRenderer.DrawText(g, line, Theme.FontSmall, new Rectangle(area.X + (area.Width - bodyW) / 2, by, bodyW, lineH), Theme.Muted,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            by += lineH;
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Paper);
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var ci = CultureInfo.CurrentCulture;

        // ---- page head: kicker / title / subtitle
        using (var bar = new SolidBrush(Theme.Vermilion))
        {
            g.FillRectangle(bar, _pad, S(8), S(16), Math.Max(2, S(2)));
        }
        TextRenderer.DrawText(g, L10n.T("windows.clipboard.kicker"), Theme.FontKicker, new Rectangle(_pad + S(23), S(1), S(240), S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        TextRenderer.DrawText(g, L10n.T("windows.clipboard.title"), Theme.FontH1, new Rectangle(_pad, S(19), Math.Max(S(80), Width - _pad * 2 - _sendButton.Width - S(16)), S(38)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, L10n.T("windows.clipboard.subtitle"), Theme.FontSmall, new Rectangle(_pad, S(60), Math.Max(S(80), Width - _pad * 2), S(22)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        // ---- history header: title + count chip (+ clear link child at the right)
        var listW = _listBounds.Width;
        var titleText = L10n.T("windows.clipboard.history_title");
        TextRenderer.DrawText(g, titleText, Theme.FontH3, new Rectangle(_pad, _histY + S(2), Math.Max(S(80), listW), S(30)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        var titleW = TextLayout.Measure(titleText, Theme.FontH3);
        var countText = L10n.F("windows.clipboard.count", _clips.Count.ToString("N0", ci));
        var countW = TextLayout.Measure(countText, Theme.FontTinyBold) + S(14);
        var countRect = new RectangleF(_pad + titleW + S(9), _histY + S(6), countW, S(21));
        if (_clips.Count > 0)
        {
            Theme.FillRound(g, countRect, S(6), Theme.Paper3);
            TextRenderer.DrawText(g, countText, Theme.FontTinyBold, Rectangle.Round(countRect), Theme.Muted,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }

        if (_clips.Count == 0)
        {
            PaintEmpty(g, _listBounds);
        }

        // ---- right rail card 1: paired devices
        Theme.DrawRound(g, new RectangleF(_railCard1.X + 0.5f, _railCard1.Y + 0.5f, _railCard1.Width - 1f, _railCard1.Height - 1f), S(14), Theme.Card, Theme.Border, 1f);
        var railPadding = S(14);
        TextRenderer.DrawText(g, L10n.T("windows.clipboard.rail_devices"), Theme.FontH3, new Rectangle(_railCard1.X + railPadding, _railCard1.Y + S(12), Math.Max(S(40), _railCard1.Width - railPadding * 2 - _manageLink.Width - S(4)), S(24)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        var rowsTop = _railCard1.Y + S(12) + S(24) + S(4);
        if (_devices.Count == 0)
        {
            TextRenderer.DrawText(g, L10n.T("windows.clipboard.rail_none"), Theme.FontSmall, new Rectangle(_railCard1.X + railPadding, rowsTop, _railCard1.Width - railPadding * 2, S(22)), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
        else
        {
            for (var i = 0; i < _devices.Count; i++)
            {
                var device = _devices[i];
                var rowY = rowsTop + i * S(30);
                var cy = rowY + S(15);
                var dot = S(7);
                var online = device.IsOnline;
                using (var dotBrush = new SolidBrush(online ? Theme.Teal : Theme.Muted2))
                {
                    g.FillEllipse(dotBrush, _railCard1.X + railPadding, cy - dot / 2f, dot, dot);
                }
                var nameLeft = _railCard1.X + railPadding + S(12);
                var activity = UiFormat.FormatDeviceActivity(device.LastSeenAt);
                var activityW = TextLayout.Measure(activity, Theme.FontTiny);
                var stateText = L10n.T(online ? "windows.shell.online" : "windows.shell.offline");
                var stateW = TextLayout.Measure(stateText, Theme.FontTinyBold) + S(10);
                var right = _railCard1.Right - railPadding;
                var activityLeft = right - activityW;
                if (_railCard1.Width > S(260))
                {
                    TextRenderer.DrawText(g, activity, Theme.FontTiny, new Rectangle(activityLeft, rowY, activityW + S(2), S(30)), Theme.Muted,
                        TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                }
                else
                {
                    activityLeft = right;
                }
                var nameMax = Math.Max(S(24), activityLeft - S(8) - nameLeft - stateW - S(6));
                var name = device.Name;
                var nameW = Math.Min(TextLayout.Measure(name, Theme.FontSmallBold), nameMax);
                TextRenderer.DrawText(g, name, Theme.FontSmallBold, new Rectangle(nameLeft, rowY, nameMax, S(30)), Theme.Ink,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                var chip = new RectangleF(nameLeft + nameW + S(6), rowY + (S(30) - S(18)) / 2f, stateW, S(18));
                Theme.FillRound(g, chip, S(5), online ? Theme.TealSoft : Theme.Paper3);
                TextRenderer.DrawText(g, stateText, Theme.FontTinyBold, Rectangle.Round(chip), online ? Theme.TealDeep : Theme.Muted,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
            }
        }

        // ---- right rail card 2: latest record (real history, not a mock "current clipboard")
        Theme.DrawRound(g, new RectangleF(_railCard2.X + 0.5f, _railCard2.Y + 0.5f, _railCard2.Width - 1f, _railCard2.Height - 1f), S(14), Theme.Card, Theme.Border, 1f);
        var kickerX = _railCard2.X + railPadding;
        var kickerY = _railCard2.Y + S(12);
        IconPainter.Draw(g, IconKind.History, new RectangleF(kickerX, kickerY, S(12), S(12)), Theme.Muted, Theme.Card, 1.8f);
        TextRenderer.DrawText(g, L10n.T("windows.clipboard.rail_latest"), Theme.FontTinyBold, new Rectangle(kickerX + S(17), kickerY - S(2), _railCard2.Width - railPadding * 2 - S(17), S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        var quoteRect = new RectangleF(kickerX, kickerY + S(12) + S(7), _railCard2.Width - railPadding * 2, _railQuoteHeight);
        Theme.DrawRound(g, quoteRect, S(10), Color.FromArgb(250, 247, 240), Color.FromArgb(234, 226, 213), 1f);
        var quoteLineH = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + S(1);
        var textTotal = _railQuoteLines.Length * quoteLineH;
        var textY = quoteRect.Y + Math.Max(S(6), (quoteRect.Height - textTotal) / 2f);
        var quoteTextW = Math.Max(S(40), (int)quoteRect.Width - S(22));
        foreach (var line in _railQuoteLines)
        {
            TextRenderer.DrawText(g, line, Theme.FontBody, new Rectangle((int)quoteRect.X + S(11), (int)textY, quoteTextW, quoteLineH), _clips.Count == 0 ? Theme.Muted : Theme.Ink,
                TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            textY += quoteLineH;
        }
        if (!string.IsNullOrEmpty(_railQuoteMeta))
        {
            TextRenderer.DrawText(g, _railQuoteMeta, Theme.FontTiny, new Rectangle(kickerX, (int)quoteRect.Bottom + S(6), _railCard2.Width - railPadding * 2, S(16)), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
    }

    // --------------------------------------------------------------------- actions

    private void OnCopyRequested(Clip clip)
    {
        if (_ctx.Host.Clipboard.CopyClipFromHistory(clip))
        {
            _ctx.ShowStatus("windows.status.copied_history", Array.Empty<object?>(), false, 3500);
        }
    }

    private void OnOpenImageRequested(Clip clip)
    {
        var result = _ctx.Host.Clipboard.OpenImageFromHistory(clip, out _);
        switch (result)
        {
            case ImageOpenStatus.Opened:
                _ctx.ShowStatus("windows.status.image_opened", Array.Empty<object?>(), false, 3000);
                break;
            case ImageOpenStatus.Missing:
                _ctx.ShowStatus("windows.error.open_image_missing", Array.Empty<object?>(), true, 6500);
                break;
            case ImageOpenStatus.LaunchFailed:
                _ctx.ShowStatus("windows.error.open_image_failed", Array.Empty<object?>(), true, 6500);
                break;
        }
    }

    private void ClearHistory()
    {
        if (_clips.Count == 0) return;
        var confirmed = AppDialog.Confirm(FindForm(),
            L10n.T("windows.history.clear_confirm_title"),
            L10n.T("windows.history.clear_confirm_body"),
            "windows.history.clear",
            "common.cancel");
        if (!confirmed) return;
        if (_ctx.Host.Clipboard.ClearHistory())
        {
            _ctx.ShowStatus("windows.status.cleared", Array.Empty<object?>(), false, 3000);
        }
        else
        {
            _ctx.ShowStatus("windows.error.copy_failed", Array.Empty<object?>(), true, 6000);
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            try { _ctx.Host.Clipboard.HistoryChanged -= OnHistoryChanged; } catch { /* best effort */ }
        }
        base.Dispose(disposing);
    }
}
