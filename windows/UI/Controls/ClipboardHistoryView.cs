using System.Drawing.Drawing2D;
using System.Globalization;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>
/// Owner-drawn clipboard history list for the Signal Paper W1 page. It is a single scrollable,
/// keyboard-focusable control (Tab to focus; ↑/↓ select; Enter/Space or click a card to copy back
/// to the PC clipboard; the 复制 chip is the same action). Double-clicking an image card (or
/// Ctrl+Enter on a selected image) opens the full cached image in the default viewer instead.
/// Image thumbnails are decoded off the UI
/// thread and cached per clip id; rows are laid out manually so long text and long source names
/// ellipsize instead of clipping.
/// </summary>
public sealed class ClipboardHistoryView : ScrollableControl
{
    private sealed class CardLayout
    {
        public int Top;
        public int Height;
        public RectangleF CopyRect;
        public RectangleF ThumbRect;
        public string[]? Lines;
    }

    private readonly List<Clip> _clips = new(); // newest first
    private readonly List<CardLayout> _layouts = new();
    private readonly Dictionary<string, Image?> _thumbs = new();
    private readonly HashSet<string> _loading = new();
    private readonly Func<Clip, string?> _mediaPath;
    private readonly Action<Clip> _onCopy;
    private readonly Action<Clip> _onOpenImage;
    private int _hoverIndex = -1;
    private int _hoverAction = -1;
    private int _selected = -1;
    private int _cardWidth;
    private int _contentHeight;
    private bool _disposed;

    public int ClipCount => _clips.Count;

    public ClipboardHistoryView(Func<Clip, string?> mediaPath, Action<Clip> onCopy, Action<Clip> onOpenImage)
    {
        _mediaPath = mediaPath;
        _onCopy = onCopy;
        _onOpenImage = onOpenImage;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        DoubleBuffered = true;
        BackColor = Theme.Paper;
        AutoScroll = true;
        TabStop = true;
        AccessibleRole = AccessibleRole.List;
        Margin = new Padding(0);
        Padding = new Padding(0);
    }

    public void SetClips(IReadOnlyList<Clip> clips)
    {
        if (_disposed) return;
        var telemetryStart = UiTelemetry.NowMs;
        var scrollBefore = -AutoScrollPosition.Y;
        var selectedSeqBefore = SelectedSeq();
        var selectedId = _selected >= 0 && _selected < _clips.Count ? _clips[_selected].Id : null;
        _clips.Clear();
        _clips.AddRange(clips);
        var keep = new HashSet<string>(_clips.Select(c => c.Id));
        foreach (var key in _thumbs.Keys.Where(k => !keep.Contains(k)).ToList())
        {
            _thumbs[key]?.Dispose();
            _thumbs.Remove(key);
        }
        foreach (var key in _loading.Where(k => !keep.Contains(k)).ToList()) _loading.Remove(key);
        _hoverIndex = -1;
        _hoverAction = -1;
        if (selectedId is not null)
        {
            _selected = _clips.FindIndex(c => c.Id == selectedId);
        }
        else
        {
            _selected = _clips.Count > 0 ? 0 : -1;
        }
        if (_selected < 0 && _clips.Count > 0) _selected = 0;
        foreach (var clip in _clips) StartThumbLoad(clip);
        Relayout(resetScroll: true);
        UiTelemetry.Event("list_set", $"mode=full count={_clips.Count} scroll_before={scrollBefore} scroll_after={-AutoScrollPosition.Y} selected_seq_before={selectedSeqBefore} selected_seq_after={SelectedSeq()} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
    }

    private long SelectedSeq() => _selected >= 0 && _selected < _clips.Count ? _clips[_selected].Seq : -1;

    /// <summary>
    /// Incremental history update for the continuous-sync path. The common case (new clips prepended,
    /// optionally old clips pruned from the tail at MaxClips) keeps the layout, wrapped text lines and
    /// thumbnails of every unchanged clip and only shifts their Y offsets; anything else falls back to
    /// a full <see cref="SetClips"/>.
    ///
    /// Viewport behaviour: if the user is at the very top the list stays at the top so the newest clips
    /// are visible; if the user has scrolled down, the clip they were reading stays at the same screen
    /// position (scroll anchor) and the selected clip keeps its selection. Selection never forces a
    /// scroll and the selected clip is preserved by id.
    /// </summary>
    public void UpdateClips(IReadOnlyList<Clip> clips)
    {
        if (_disposed) return;
        var telemetryStart = UiTelemetry.NowMs;
        var scrollBefore = -AutoScrollPosition.Y;
        var selectedSeqBefore = SelectedSeq();
        var oldCount = _clips.Count;
        if (oldCount == 0 || clips.Count == 0)
        {
            SetClips(clips);
            return;
        }

        // Find a contiguous unchanged block: clips[added .. added+keep) == old[0 .. keep), where
        // added clips were prepended at the front and `removed` old clips were dropped from the tail.
        var added = -1;
        var removed = -1;
        var maxRemoved = Math.Min(oldCount, 16);
        var maxAdded = Math.Min(clips.Count, 32);
        for (var rm = 0; rm <= maxRemoved && added < 0; rm++)
        {
            var keep = oldCount - rm;
            var ad = clips.Count - keep;
            if (ad < 0 || ad > maxAdded) continue;
            var same = true;
            for (var i = 0; i < keep; i++)
            {
                if (!string.Equals(clips[ad + i].Id, _clips[i].Id, StringComparison.Ordinal))
                {
                    same = false;
                    break;
                }
            }
            if (same)
            {
                added = ad;
                removed = rm;
            }
        }
        if (added < 0)
        {
            SetClips(clips);
            return;
        }
        if (added == 0 && removed == 0)
        {
            UiTelemetry.Event("list_update", $"mode=noop added=0 removed=0 total={oldCount} scroll_before={scrollBefore} scroll_after={scrollBefore} selected_seq_before={selectedSeqBefore} selected_seq_after={selectedSeqBefore} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
            return;
        }

        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var cardW = Math.Max(S(220), ClientSize.Width - SystemInformation.VerticalScrollBarWidth - S(10));
        if (cardW != _cardWidth)
        {
            // The wrapped text depends on the card width; let a full relayout handle a resized viewport.
            SetClips(clips);
            return;
        }
        var lineH = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + S(1);
        var copyText = L10n.T("common.copy");
        var copyW = S(13) + S(4) + TextLayout.Measure(copyText, Theme.FontTinyBold) + S(18);
        var gap = S(9);

        // Measure only the new cards at the front; unchanged cards keep their layout objects.
        var newLayouts = new List<CardLayout>(Math.Max(0, added));
        var y = 0;
        for (var i = 0; i < added; i++)
        {
            var layout = MeasureLayout(clips[i], y, cardW, lineH, copyW, S);
            newLayouts.Add(layout);
            y += layout.Height + gap;
        }
        var shift = y; // total height added above the old first card, including gaps

        var keepCount = oldCount - removed;
        for (var i = 0; i < keepCount; i++)
        {
            var layout = _layouts[i];
            layout.Top += shift;
            layout.CopyRect = new RectangleF(layout.CopyRect.X, layout.CopyRect.Y + shift, layout.CopyRect.Width, layout.CopyRect.Height);
            if (layout.ThumbRect.Width > 0f || layout.ThumbRect.Height > 0f)
            {
                layout.ThumbRect = new RectangleF(layout.ThumbRect.X, layout.ThumbRect.Y + shift, layout.ThumbRect.Width, layout.ThumbRect.Height);
            }
        }

        var selectedId = _selected >= 0 && _selected < _clips.Count ? _clips[_selected].Id : null;
        var keepIds = new HashSet<string>(clips.Select(c => c.Id));
        foreach (var key in _thumbs.Keys.Where(k => !keepIds.Contains(k)).ToList())
        {
            _thumbs[key]?.Dispose();
            _thumbs.Remove(key);
        }
        foreach (var key in _loading.Where(k => !keepIds.Contains(k)).ToList()) _loading.Remove(key);

        _clips.Clear();
        _clips.AddRange(clips);
        _layouts.RemoveRange(keepCount, removed);
        _layouts.InsertRange(0, newLayouts);

        // Selection follows the same clip id; if the selected clip was pruned fall back to the newest.
        if (selectedId is not null)
        {
            _selected = _clips.FindIndex(c => c.Id == selectedId);
        }
        if (_selected < 0 && _clips.Count > 0) _selected = 0;
        _hoverIndex = -1;
        _hoverAction = -1;

        if (_layouts.Count > 0)
        {
            var last = _layouts[^1];
            _contentHeight = last.Top + last.Height;
        }
        else
        {
            _contentHeight = 0;
        }
        AutoScrollMinSize = new Size(0, Math.Max(0, _contentHeight + S(2)));

        // Scroll anchor: at the top -> stay at the top (show newest); scrolled down -> keep the clip the
        // user is reading at the same screen position by shifting the offset with the prepended height.
        var maxScroll = Math.Max(0, _contentHeight + S(2) - ClientSize.Height);
        var atTop = scrollBefore <= S(4);
        var target = atTop ? 0 : Math.Min(maxScroll, scrollBefore + shift);
        if (target != scrollBefore || (atTop && scrollBefore != 0))
        {
            AutoScrollPosition = new Point(0, target);
        }
        var scrollAfter = -AutoScrollPosition.Y;

        for (var i = 0; i < added; i++) StartThumbLoad(_clips[i]);
        Invalidate();
        UiTelemetry.Event("list_update", $"mode=incremental added={added} removed={removed} kept={keepCount} total={_clips.Count} shift_px={shift} scroll_before={scrollBefore} scroll_after={scrollAfter} anchor={(atTop ? "top" : "item")} selected_seq_before={selectedSeqBefore} selected_seq_after={SelectedSeq()} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
    }

    private CardLayout MeasureLayout(Clip clip, int top, int cardW, int lineH, int copyW, Func<int, int> S)
    {
        var layout = new CardLayout { Top = top };
        if (clip.IsImage)
        {
            layout.Height = S(12) + S(26) + S(8) + S(84) + S(13);
            layout.ThumbRect = new RectangleF(S(16), top + S(12) + S(26) + S(8), S(200), S(84));
        }
        else
        {
            var lines = TextLayout.WrapLines(clip.Text, Theme.FontBody, Math.Max(S(80), cardW - S(31)), 4);
            layout.Height = S(12) + S(26) + S(7) + Math.Max(1, lines.Count) * lineH + S(13);
            layout.Lines = lines.ToArray();
        }
        layout.CopyRect = new RectangleF(cardW - S(15) - copyW, top + S(11), copyW, S(27));
        return layout;
    }

    public void ClearHover()
    {
        if (_hoverIndex == -1 && _hoverAction == -1) return;
        _hoverIndex = -1;
        _hoverAction = -1;
        Cursor = Cursors.Default;
        Invalidate();
    }

    // --------------------------------------------------------------------- layout

    private void Relayout(bool resetScroll = false)
    {
        if (_disposed) return;
        var telemetryStart = UiTelemetry.NowMs;
        var scrollBefore = -AutoScrollPosition.Y;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var cardW = Math.Max(S(220), ClientSize.Width - SystemInformation.VerticalScrollBarWidth - S(10));
        _cardWidth = cardW;
        _layouts.Clear();
        var y = 0;
        var lineH = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + S(1);
        var copyText = L10n.T("common.copy");
        var copyW = S(13) + S(4) + TextLayout.Measure(copyText, Theme.FontTinyBold) + S(18);
        for (var i = 0; i < _clips.Count; i++)
        {
            var clip = _clips[i];
            var layout = MeasureLayout(clip, y, cardW, lineH, copyW, S);
            _layouts.Add(layout);
            y += layout.Height + (i < _clips.Count - 1 ? S(9) : 0);
        }
        _contentHeight = y;
        AutoScrollMinSize = new Size(0, Math.Max(0, _contentHeight + S(2)));
        if (resetScroll) AutoScrollPosition = Point.Empty;
        Invalidate();
        UiTelemetry.Event("list_relayout", $"count={_clips.Count} reset_scroll={(resetScroll ? 1 : 0)} scroll_before={scrollBefore} scroll_after={-AutoScrollPosition.Y} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        Relayout(resetScroll: false);
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Relayout(resetScroll: false);
    }

    protected override void OnScroll(ScrollEventArgs se)
    {
        base.OnScroll(se);
        _hoverIndex = -1;
        _hoverAction = -1;
        Invalidate();
        UiTelemetry.Event("list_scroll", $"y={-AutoScrollPosition.Y} via=scrollbar");
    }

    // --------------------------------------------------------------------- thumbnails (off UI thread)

    private void StartThumbLoad(Clip clip)
    {
        if (!clip.IsImage) return;
        if (_thumbs.ContainsKey(clip.Id) || _loading.Contains(clip.Id)) return;
        string? path;
        try
        {
            path = _mediaPath(clip);
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"thumbnail path lookup failed id={clip.Id}: {ex.GetType().Name}: {ex.Message}");
            path = null;
        }
        if (string.IsNullOrEmpty(path))
        {
            _thumbs[clip.Id] = null;
            return;
        }
        _loading.Add(clip.Id);
        var id = clip.Id;
        Task.Run(() =>
        {
            Image? image = null;
            try
            {
                image = LoadThumbnail(path);
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Warn($"thumbnail load failed id={id}: {ex.GetType().Name}: {ex.Message}");
            }
            try
            {
                if (IsDisposed || !IsHandleCreated)
                {
                    image?.Dispose();
                    return;
                }
                BeginInvoke(new Action(() => StoreThumb(id, image)));
            }
            catch
            {
                image?.Dispose();
            }
        });
    }

    private void StoreThumb(string id, Image? image)
    {
        if (_disposed || IsDisposed)
        {
            image?.Dispose();
            return;
        }
        _loading.Remove(id);
        if (_clips.Any(c => c.Id == id))
        {
            if (_thumbs.TryGetValue(id, out var old) && !ReferenceEquals(old, image)) old?.Dispose();
            _thumbs[id] = image;
            Invalidate();
        }
        else
        {
            image?.Dispose();
        }
    }

    private static Image? LoadThumbnail(string path)
    {
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            using var source = Image.FromStream(stream, useEmbeddedColorManagement: false, validateImageData: true);
            var max = 480;
            var scale = Math.Min(1.0, (double)max / Math.Max(source.Width, source.Height));
            var width = Math.Max(1, (int)Math.Round(source.Width * scale));
            var height = Math.Max(1, (int)Math.Round(source.Height * scale));
            var thumb = new Bitmap(width, height);
            using (var g = Graphics.FromImage(thumb))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(source, 0, 0, width, height);
            }
            return thumb;
        }
        catch
        {
            return null;
        }
    }

    // --------------------------------------------------------------------- painting

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Paper);
        if (_clips.Count == 0 || _layouts.Count != _clips.Count) return;

        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var oy = AutoScrollPosition.Y;
        var cardW = _cardWidth;
        var viewTop = -oy;
        var viewBottom = viewTop + ClientSize.Height;
        var lineH = TextRenderer.MeasureText("国Ag", Theme.FontBody).Height + S(1);
        var metaFont = Theme.FontMeta;
        var latestText = L10n.T("windows.clipboard.latest");
        var copyText = L10n.T("common.copy");
        var kindTextCache = new Dictionary<bool, (string Text, int Width, Color Fill, Color Fore, IconKind Icon)>
        {
            [false] = (L10n.T("common.text"), 0, Theme.PaperDeep, Theme.Ink2, IconKind.Text),
            [true] = (L10n.T("common.image"), 0, Theme.TealSoft, Theme.TealDeep, IconKind.Image),
        };
        foreach (var key in kindTextCache.Keys.ToList())
        {
            var v = kindTextCache[key];
            kindTextCache[key] = (v.Text, S(12) + S(4) + TextLayout.Measure(v.Text, Theme.FontTinyBold) + S(14), v.Fill, v.Fore, v.Icon);
        }

        for (var i = 0; i < _clips.Count; i++)
        {
            var clip = _clips[i];
            var layout = _layouts[i];
            var top = layout.Top + oy;
            if (top + layout.Height < viewTop - 2 || top > viewBottom + 2) continue;

            var focused = Focused && i == _selected;
            var hovered = _hoverIndex == i;
            var cardRect = new RectangleF(0.5f, top + 0.5f, cardW - 1f, layout.Height - 1f);
            var border = focused ? Theme.Vermilion : (i == 0 ? Color.FromArgb(233, 211, 201) : Theme.Border);
            var borderWidth = focused ? Math.Max(1.5f, 1.4f * s) : 1f;
            Theme.DrawRound(g, cardRect, S(14), hovered ? Theme.CardHover : Theme.Card, border, borderWidth);

            // type chip
            var kind = kindTextCache[clip.IsImage];
            var chipH = S(22);
            var chipRect = new RectangleF(S(16), top + S(14), kind.Width, chipH);
            Theme.FillRound(g, chipRect, S(6), kind.Fill);
            var chipIcon = S(12);
            IconPainter.Draw(g, kind.Icon, new RectangleF(chipRect.X + S(7), chipRect.Y + (chipH - chipIcon) / 2f, chipIcon, chipIcon), kind.Fore, kind.Fill, 1.8f);
            TextRenderer.DrawText(g, kind.Text, Theme.FontTinyBold, new Rectangle((int)(chipRect.X + S(7) + chipIcon + S(4)), (int)chipRect.Y, kind.Width - S(18), chipH), kind.Fore,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

            // source + localized time (+ 最新 tag on the newest record)
            var source = string.IsNullOrWhiteSpace(clip.SourceName)
                ? L10n.T(clip.Source == ClipSources.Pc ? "windows.clipboard.source_this_pc" : "windows.clipboard.source_unknown_phone")
                : clip.SourceName;
            var meta = source + " · " + UiFormat.FormatClipTime(clip.LocalTime);
            var metaLeft = (int)chipRect.Right + S(8);
            var metaRightLimit = (int)layout.CopyRect.Left - S(8);
            var metaAvail = Math.Max(0, metaRightLimit - metaLeft);
            var tagW = TextLayout.Measure(latestText, Theme.FontTinyBold) + S(10);
            var metaW = TextLayout.Measure(meta, metaFont);
            if (i == 0 && metaAvail > tagW + S(70))
            {
                if (metaW + S(8) + tagW <= metaAvail)
                {
                    var tagRect = new RectangleF(metaLeft + metaW + S(8), top + S(16), tagW, S(18));
                    Theme.FillRound(g, tagRect, S(5), Theme.VermilionSoft);
                    TextRenderer.DrawText(g, latestText, Theme.FontTinyBold, Rectangle.Round(tagRect), Theme.VermilionInk,
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                    metaAvail = metaW;
                }
            }
            if (metaAvail > S(24))
            {
                TextRenderer.DrawText(g, meta, metaFont, new Rectangle(metaLeft, (int)(top + S(12)), metaAvail, S(26)), Theme.Muted,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
            }

            // copy chip
            var copyHover = hovered && _hoverAction == 0;
            var copyRect = layout.CopyRect;
            copyRect.Y += oy;
            var copyFill = copyHover ? Theme.VermilionSoft : Theme.Card;
            var copyBorder = copyHover ? Theme.VermilionLine : Theme.Border;
            var copyFore = copyHover ? Theme.VermilionInk : Theme.Ink2;
            Theme.DrawRound(g, copyRect, S(8), copyFill, copyBorder, 1f);
            var copyIcon = S(13);
            IconPainter.Draw(g, IconKind.Copy, new RectangleF(copyRect.X + S(9), copyRect.Y + (copyRect.Height - copyIcon) / 2f, copyIcon, copyIcon), copyFore, copyFill, 1.8f);
            var copyTextLeft = (int)copyRect.X + S(9) + copyIcon + S(4);
            TextRenderer.DrawText(g, copyText, Theme.FontTinyBold, new Rectangle(copyTextLeft, (int)copyRect.Y, Math.Max(1, (int)copyRect.Right - copyTextLeft - S(7)), (int)copyRect.Height), copyFore,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

            var contentTop = top + S(12) + S(26) + S(7);
            if (!clip.IsImage)
            {
                var textLeft = S(16);
                var textWidth = Math.Max(S(40), cardW - S(31));
                var y = contentTop;
                if (layout.Lines is not null)
                {
                    foreach (var line in layout.Lines)
                    {
                        TextRenderer.DrawText(g, line, Theme.FontBody, new Rectangle(textLeft, y, textWidth, lineH), Theme.Ink,
                            TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
                        y += lineH;
                    }
                }
            }
            else
            {
                var thumb = layout.ThumbRect;
                thumb.Y += oy;
                Theme.DrawRound(g, thumb, S(10), Color.FromArgb(18, 57, 62), Color.FromArgb(16, 39, 44), 1f);
                var hasThumb = _thumbs.TryGetValue(clip.Id, out var image);
                if (image is not null)
                {
                    var state = g.Save();
                    using (var clipPath = Theme.RoundRect(RectangleF.Inflate(thumb, -1.5f, -1.5f), S(9)))
                    {
                        g.SetClip(clipPath, CombineMode.Intersect);
                    }
                    var inner = RectangleF.Inflate(thumb, -S(4), -S(4));
                    var scale = Math.Min(inner.Width / image.Width, inner.Height / image.Height);
                    var dw = image.Width * scale;
                    var dh = image.Height * scale;
                    var dest = new RectangleF(inner.X + (inner.Width - dw) / 2f, inner.Y + (inner.Height - dh) / 2f, dw, dh);
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.DrawImage(image, dest);
                    g.Restore(state);
                }
                else
                {
                    var placeholder = !hasThumb || _loading.Contains(clip.Id)
                        ? L10n.T("windows.clipboard.image_loading")
                        : L10n.T("windows.clipboard.image_unavailable");
                    TextRenderer.DrawText(g, placeholder, Theme.FontTiny, Rectangle.Round(thumb), Color.FromArgb(220, 231, 229),
                        TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                }

                var infoLeft = (int)thumb.Right + S(14);
                var infoW = Math.Max(S(40), (int)(cardW - S(15)) - infoLeft);
                TextRenderer.DrawText(g, L10n.T("windows.clipboard.image_name"), Theme.FontBodyBold, new Rectangle(infoLeft, (int)thumb.Y + S(8), infoW, S(24)), Theme.Ink,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                var mime = clip.Mime == "image/png" ? "PNG" : "JPG";
                var sizeText = UiFormat.FormatBytes(clip.Size);
                var sub = clip.Width is > 0 && clip.Height is > 0
                    ? L10n.F("windows.clipboard.image_meta", mime, clip.Width.Value.ToString("N0", CultureInfo.CurrentCulture), clip.Height.Value.ToString("N0", CultureInfo.CurrentCulture), sizeText)
                    : L10n.F("windows.clipboard.image_meta_no_dims", mime, sizeText);
                sub += " · " + L10n.T("windows.clipboard.image_open_hint");
                TextRenderer.DrawText(g, sub, Theme.FontMeta, new Rectangle(infoLeft, (int)thumb.Y + S(36), infoW, S(22)), Theme.Muted,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            }
        }
    }

    // --------------------------------------------------------------------- interaction

    /// <summary>
    /// Arrow/Page/Home/End/Enter/Space are list-navigation input for this control; without this
    /// WinForms treats arrows/Enter as dialog keys and moves focus to the next button instead.
    /// </summary>
    protected override bool IsInputKey(Keys keyData)
    {
        var key = keyData & Keys.KeyCode;
        if (key is Keys.Up or Keys.Down or Keys.Home or Keys.End or Keys.PageUp or Keys.PageDown or Keys.Enter or Keys.Space)
        {
            return true;
        }
        return base.IsInputKey(keyData);
    }

    private int HitIndex(int contentY)
    {
        for (var i = 0; i < _layouts.Count; i++)
        {
            if (contentY >= _layouts[i].Top && contentY < _layouts[i].Top + _layouts[i].Height) return i;
        }
        return -1;
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var oy = AutoScrollPosition.Y;
        var contentY = e.Y - oy;
        var contentX = e.X - AutoScrollPosition.X;
        var index = HitIndex(contentY);
        var action = -1;
        if (index >= 0 && _layouts[index].CopyRect.Contains(contentX, contentY)) action = 0;
        if (index != _hoverIndex || action != _hoverAction)
        {
            _hoverIndex = index;
            _hoverAction = action;
            Cursor = index >= 0 ? Cursors.Hand : Cursors.Default;
            Invalidate();
        }
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        base.OnMouseLeave(e);
        ClearHover();
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left) Focus();
    }

    protected override void OnMouseClick(MouseEventArgs e)
    {
        base.OnMouseClick(e);
        if (e.Button != MouseButtons.Left) return;
        var oy = AutoScrollPosition.Y;
        var index = HitIndex(e.Y - oy);
        if (index < 0 || index >= _clips.Count) return;
        _selected = index;
        Invalidate();
        UiTelemetry.Event("list_select", $"index={index} seq={_clips[index].Seq} scroll_y={-AutoScrollPosition.Y} via=click");
        UiTelemetry.Event("list_copy", $"seq={_clips[index].Seq} via=click");
        _onCopy(_clips[index]);
    }

    protected override void OnMouseDoubleClick(MouseEventArgs e)
    {
        base.OnMouseDoubleClick(e);
        if (e.Button != MouseButtons.Left) return;
        var oy = AutoScrollPosition.Y;
        var contentY = e.Y - oy;
        var contentX = e.X - AutoScrollPosition.X;
        var index = HitIndex(contentY);
        if (index < 0 || index >= _clips.Count) return;
        // Double-clicking the 复制 chip is a copy gesture, not an open gesture.
        if (_layouts[index].CopyRect.Contains(contentX, contentY)) return;
        var clip = _clips[index];
        if (!clip.IsImage) return;
        _selected = index;
        Invalidate();
        UiTelemetry.Event("list_select", $"index={index} seq={clip.Seq} scroll_y={-AutoScrollPosition.Y} via=double_click");
        _onOpenImage(clip);
    }

    /// <summary>
    /// Test-only seam used when LANCLIP_TEST_SIMULATE_DOUBLE_CLICK is one of single/image/text/copy.
    /// Invokes the real mouse handlers at the laid-out card point so hit-testing, copy-chip exclusion
    /// and the open callback are exercised end to end without physical mouse input. Never active in
    /// normal runs (TestSeams value is empty then).
    /// </summary>
    internal void RunTestMouseSeam()
    {
        var mode = TestSeams.SimulateDoubleClick;
        if (mode.Length == 0 || _clips.Count == 0 || _layouts.Count != _clips.Count) return;
        int x = 80, y = 80;
        if (mode == "text")
        {
            var i = _clips.FindIndex(c => !c.IsImage);
            if (i < 0) return;
            y = (int)(_layouts[i].Top + _layouts[i].Height / 2f);
        }
        else if (mode == "copy")
        {
            var i = _clips.FindIndex(c => c.IsImage);
            if (i < 0) return;
            x = (int)(_layouts[i].CopyRect.X + _layouts[i].CopyRect.Width / 2f);
            y = (int)(_layouts[i].CopyRect.Y + _layouts[i].CopyRect.Height / 2f);
        }
        if (mode == "single")
        {
            OnMouseClick(new MouseEventArgs(MouseButtons.Left, 1, x, y, 0));
            return;
        }
        OnMouseDoubleClick(new MouseEventArgs(MouseButtons.Left, 2, x, y, 0));
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (_clips.Count == 0) return;
        if (e.KeyCode == Keys.Enter && e.Control)
        {
            if (_selected >= 0 && _selected < _clips.Count && _clips[_selected].IsImage)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                _onOpenImage(_clips[_selected]);
            }
            return;
        }
        switch (e.KeyCode)
        {
            case Keys.Up:
                _selected = Math.Max(0, (_selected < 0 ? 0 : _selected) - 1);
                EnsureVisible(_selected);
                e.Handled = true;
                Invalidate();
                UiTelemetry.Event("list_select", $"index={_selected} seq={SelectedSeq()} scroll_y={-AutoScrollPosition.Y} via=key");
                break;
            case Keys.Down:
                _selected = Math.Min(_clips.Count - 1, (_selected < 0 ? -1 : _selected) + 1);
                EnsureVisible(_selected);
                e.Handled = true;
                Invalidate();
                UiTelemetry.Event("list_select", $"index={_selected} seq={SelectedSeq()} scroll_y={-AutoScrollPosition.Y} via=key");
                break;
            case Keys.Home:
                _selected = 0;
                EnsureVisible(0);
                e.Handled = true;
                Invalidate();
                UiTelemetry.Event("list_select", $"index={_selected} seq={SelectedSeq()} scroll_y={-AutoScrollPosition.Y} via=key");
                break;
            case Keys.End:
                _selected = _clips.Count - 1;
                EnsureVisible(_selected);
                e.Handled = true;
                Invalidate();
                UiTelemetry.Event("list_select", $"index={_selected} seq={SelectedSeq()} scroll_y={-AutoScrollPosition.Y} via=key");
                break;
            case Keys.Enter:
            case Keys.Space:
                if (_selected >= 0 && _selected < _clips.Count)
                {
                    e.Handled = true;
                    e.SuppressKeyPress = true;
                    UiTelemetry.Event("list_copy", $"seq={_clips[_selected].Seq} via=key");
                    _onCopy(_clips[_selected]);
                }
                break;
            case Keys.PageDown:
                ScrollBy(ClientSize.Height - Theme.S(this, 60));
                e.Handled = true;
                break;
            case Keys.PageUp:
                ScrollBy(-(ClientSize.Height - Theme.S(this, 60)));
                e.Handled = true;
                break;
        }
    }

    private void ScrollBy(int delta)
    {
        var max = Math.Max(0, _contentHeight - ClientSize.Height + Theme.S(this, 8));
        var target = Math.Clamp(-AutoScrollPosition.Y + delta, 0, max);
        AutoScrollPosition = new Point(0, target);
        Invalidate();
        UiTelemetry.Event("list_scroll", $"y={-AutoScrollPosition.Y} via=key");
    }

    private void EnsureVisible(int index)
    {
        if (index < 0 || index >= _layouts.Count) return;
        var layout = _layouts[index];
        var view = ClientSize.Height;
        var offset = -AutoScrollPosition.Y;
        if (layout.Top < offset)
        {
            AutoScrollPosition = new Point(0, layout.Top);
            UiTelemetry.Event("list_scroll", $"y={-AutoScrollPosition.Y} via=ensure_visible");
        }
        else if (layout.Top + layout.Height > offset + view)
        {
            AutoScrollPosition = new Point(0, layout.Top + layout.Height - view + Theme.S(this, 4));
            UiTelemetry.Event("list_scroll", $"y={-AutoScrollPosition.Y} via=ensure_visible");
        }
    }

    protected override void OnGotFocus(EventArgs e)
    {
        base.OnGotFocus(e);
        if (_selected < 0 && _clips.Count > 0) _selected = 0;
        Invalidate();
    }

    protected override void OnLostFocus(EventArgs e)
    {
        base.OnLostFocus(e);
        Invalidate();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _disposed = true;
            foreach (var image in _thumbs.Values) image?.Dispose();
            _thumbs.Clear();
        }
        base.Dispose(disposing);
    }
}
