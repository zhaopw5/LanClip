using System.Drawing.Drawing2D;
using System.Globalization;
using System.Net.NetworkInformation;
using LanClip.App;
using LanClip.Core;
using QRCoder;

namespace LanClip.UI;

/// <summary>Real pairing QR frame. Never draws a placeholder pattern: it either shows a QR generated from the live pairing code or an explanatory placeholder text when pairing is unavailable.</summary>
public sealed class PairingQrView : Control
{
    private QRCodeData? _data;
    private string _placeholder = "";
    private bool _disposed;

    public bool HasCode => _data is not null;

    public PairingQrView()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Card;
        TabStop = false;
        AccessibleRole = AccessibleRole.Graphic;
    }

    public void SetCode(QRCodeData? data, string placeholder)
    {
        if (_disposed)
        {
            data?.Dispose();
            return;
        }
        if (!ReferenceEquals(_data, data))
        {
            _data?.Dispose();
            _data = data;
        }
        _placeholder = placeholder ?? "";
        Invalidate();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _disposed = true;
            try { _data?.Dispose(); } catch { /* best effort */ }
            _data = null;
        }
        base.Dispose(disposing);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Card);
        if (Width <= 4 || Height <= 4) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        Theme.DrawRound(g, new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f), S(14), Color.FromArgb(255, 253, 248), Theme.Border2, 1f);
        if (_data is null)
        {
            var icon = S(28);
            IconPainter.Draw(g, IconKind.Qr, new RectangleF((Width - icon) / 2f, Height / 2f - S(34), icon, icon), Theme.Muted2, Theme.Card, 1.8f);
            var lines = TextLayout.WrapLines(_placeholder, Theme.FontSmall, Math.Max(S(60), Width - S(40)), 4);
            var lineH = TextRenderer.MeasureText("国Ag", Theme.FontSmall).Height + S(2);
            var y = Height / 2 + S(2);
            foreach (var line in lines)
            {
                TextRenderer.DrawText(g, line, Theme.FontSmall, new Rectangle(S(16), y, Math.Max(1, Width - S(32)), lineH), Theme.Muted,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                y += lineH;
            }
            return;
        }

        var matrix = _data.ModuleMatrix;
        var n = matrix.Count;
        if (n <= 0) return;
        static bool RowQuiet(System.Collections.BitArray row)
        {
            for (var i = 0; i < row.Length; i++) if (row[i]) return false;
            return true;
        }
        static bool ColQuiet(IReadOnlyList<System.Collections.BitArray> rows, int col)
        {
            foreach (var row in rows) if (row[col]) return false;
            return true;
        }
        var hasQuietZone = RowQuiet(matrix[0]) && RowQuiet(matrix[n - 1]) && ColQuiet(matrix, 0) && ColQuiet(matrix, n - 1);
        var quiet = hasQuietZone ? 0 : 4;
        var total = n + quiet * 2;
        var target = Math.Max(1, Math.Min(Width, Height) - S(26));
        var module = Math.Max(1, target / total);
        var size = module * total;
        var offsetX = (Width - size) / 2;
        var offsetY = (Height - size) / 2;
        using var dark = new SolidBrush(Theme.Ink);
        for (var y = 0; y < n; y++)
        {
            var row = matrix[y];
            for (var x = 0; x < n; x++)
            {
                if (!row[x]) continue;
                g.FillRectangle(dark, offsetX + (x + quiet) * module, offsetY + (y + quiet) * module, module, module);
            }
        }
    }
}

/// <summary>
/// W2 devices page: real pairing QR/code/address from the existing pairing logic, real paired-device
/// rows with online/offline state and a real unpair action, plus the closed file-capability note.
/// The prototype's "演示占位" QR and fake "重试连接" button are not reproduced: the PC cannot force a
/// phone to reconnect in v1, so the only truthful device action offered is unpairing (revoke).
/// </summary>
public sealed class DevicesPage : ShellPageControl
{
    private readonly PageContext _ctx;
    private readonly PairingQrView _qrView;
    private readonly RoundedButton _refreshButton;
    private readonly RoundedButton _copyAddressButton;
    private readonly ComboBox _addressCombo;
    private readonly ToolTip _toolTip = new() { AutoPopDelay = 9000, InitialDelay = 350, ReshowDelay = 150, ShowAlways = true };
    private readonly List<RoundedButton> _deviceButtons = new();

    private List<DeviceView> _devices = new();
    private string _deviceSignature = "";
    private List<NetworkAddressEntry> _addressList = new();
    private string? _selectedHost;
    private bool _addressesDirty = true;
    private bool _addressRefreshInFlight;
    private long _addressRefreshStartedAt;
    private string _addressesSignature = "";
    private string _addressTooltipText = "\u0000";
    private bool _updatingAddressCombo;
    private string _shownCode = "";
    private string _qrKey = "";
    private int _tick;

    private int _pad;
    private int _headBottom;
    private int _alertTop;
    private int _mainTop;
    private int _mainH;
    private int _leftW;
    private int _qrFrameSize;
    private int _qrX;
    private int _qrY;
    private int _sideX;
    private int _sideW;
    private int _bodyTop;
    private int _devicesX;
    private int _devicesY;
    private int _devicesW;
    private int _devicesH;
    private int _rowsTop;
    private int _rowH;
    private int _fileCapY;
    private int _tipsY;
    private int _tipsH;
    private int _tipTop;
    private bool _tipsVisible;

    public DevicesPage(PageContext ctx)
    {
        _ctx = ctx;
        Name = "page-devices";
        _qrView = new PairingQrView { BackColor = Theme.Card, Name = "pairing-qr" };
        _refreshButton = new RoundedButton
        {
            Name = "btn-refresh-code",
            FitToText = true,
            HorizontalPadding = 12,
            MinTextWidth = 96,
            Height = 34,
            CornerRadius = 9,
            BackColor = Theme.Card,
            FillColor = Theme.Card,
            HoverColor = Theme.Paper3,
            PressedColor = Theme.PaperDeep,
            TextColor = Theme.Ink2,
            BorderColor = Theme.Border2,
            Icon = IconKind.Refresh,
            IconSize = 14,
            IconGap = 6,
            Font = Theme.FontSmallBold,
        };
        _refreshButton.Click += (_, _) => RefreshPairingCode();

        _copyAddressButton = new RoundedButton
        {
            Name = "btn-copy-address",
            FitToText = true,
            HorizontalPadding = 10,
            MinTextWidth = 84,
            Height = 32,
            CornerRadius = 8,
            BackColor = Theme.Card,
            FillColor = Theme.Card,
            HoverColor = Theme.Paper3,
            PressedColor = Theme.PaperDeep,
            TextColor = Theme.Ink2,
            BorderColor = Theme.Border,
            Icon = IconKind.Copy,
            IconSize = 13,
            IconGap = 5,
            Font = Theme.FontSmallBold,
        };
        _copyAddressButton.Click += (_, _) => CopyAddress();

        _addressCombo = new ComboBox
        {
            Name = "combo-address",
            DropDownStyle = ComboBoxStyle.DropDownList,
            FlatStyle = FlatStyle.Flat,
            DrawMode = DrawMode.OwnerDrawFixed,
            IntegralHeight = false,
            Font = Theme.FontMonoSmall,
            BackColor = Theme.Paper3,
            ForeColor = Theme.Ink,
            ItemHeight = 24,
            DropDownHeight = 170,
        };
        _addressCombo.DrawItem += AddressCombo_DrawItem;
        _addressCombo.SelectedIndexChanged += AddressCombo_SelectedIndexChanged;

        Controls.AddRange(new Control[] { _qrView, _refreshButton, _copyAddressButton, _addressCombo });
        NetworkChange.NetworkAddressChanged += OnNetworkChanged;
        ApplyLocalization();
    }

    public override void ApplyLocalization()
    {
        AccessibleName = L10n.T("windows.shell.devices.pair_title");
        _refreshButton.Text = L10n.T("windows.connect.refresh_code");
        _refreshButton.FitWidth();
        _refreshButton.AccessibleName = _refreshButton.Text;
        _copyAddressButton.Text = L10n.T("windows.connect.copy_address");
        _copyAddressButton.FitWidth();
        _copyAddressButton.AccessibleName = _copyAddressButton.Text;
        _addressCombo.AccessibleName = L10n.T("windows.connect.address_label");
        _qrView.AccessibleName = L10n.T("windows.connect.qr_alt");
        _toolTip.SetToolTip(_refreshButton, L10n.T("windows.connect.code_hint"));
        _toolTip.SetToolTip(_copyAddressButton, L10n.T("windows.connect.address_hint"));
        _toolTip.SetToolTip(_qrView, L10n.T("windows.connect.qr_alt"));
        _addressTooltipText = "\u0000";
        _qrKey = "";
        _addressesSignature = "";
        UpdateAddressTooltip(_addressList);
        foreach (var button in _deviceButtons)
        {
            button.Text = L10n.T("windows.shell.devices.unpair");
            button.FitWidth();
        }
        UpdateLayout();
        Invalidate();
    }

    public override void OnActivated()
    {
        _addressesDirty = true;
        RefreshView();
    }

    public override void RefreshView()
    {
        if (IsDisposed || !Visible) return;
        _tick++;
        var host = _ctx.Host.Host;
        var running = host.IsRunning;
        if (_addressesDirty || _tick % 4 == 0) RequestAddressRefresh();

        var views = _ctx.Host.Shared.GetDeviceViews(running);
        var sig = $"{running}|{L10n.CurrentLanguage}|" + string.Join("|", views.Select(v => $"{v.Id}:{v.IsOnline}:{v.LastSeenAt}:{v.Name}"));
        if (sig != _deviceSignature)
        {
            _deviceSignature = sig;
            _devices = views;
            RebuildDeviceButtons();
            UpdateLayout();
        }

        if (running)
        {
            var snapshot = _ctx.Host.Shared.Pairing.GetSnapshot();
            if (_shownCode != snapshot.Code)
            {
                _shownCode = snapshot.Code;
                _qrKey = "";
            }
        }
        else
        {
            _shownCode = "";
            _qrKey = "";
        }
        UpdateQrState();
        UpdateActionStates();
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

    // --------------------------------------------------------------------- layout

    private void UpdateLayout()
    {
        if (IsDisposed) return;
        var w = ClientSize.Width;
        var h = ClientSize.Height;
        if (w <= 0 || h <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        _pad = S(30);
        _headBottom = S(90);
        var contentW = Math.Max(S(360), w - _pad * 2);
        _alertTop = _headBottom + S(2);
        _mainTop = _alertTop + S(42) + S(12);

        var rightW = Math.Clamp((int)Math.Round(contentW * 0.37), S(320), S(400));
        _leftW = Math.Max(S(360), contentW - rightW - S(16));
        // Keep the pairing/devices/tips block at the prototype's height (about 430 logical px) instead
        // of stretching it over the whole tall viewport; extra height stays as paper below, as in W2.
        _mainH = Math.Clamp(h - _mainTop - S(18), S(300), S(430));
        _devicesX = _pad + _leftW + S(16);
        _devicesW = rightW;
        _devicesY = _mainTop;

        var padIn = S(18);
        _qrFrameSize = Math.Clamp(Math.Min(S(208), _mainH - S(70) - S(30) - S(26)), S(132), S(208));
        // Vertically centre the pairing body inside the tall card so extra height does not collect as one blank block at the bottom.
        var bodyContentH = Math.Max(_qrFrameSize + S(26), S(250));
        _bodyTop = _mainTop + Math.Max(padIn + S(40) + S(8), (_mainH - bodyContentH) / 2);
        _qrX = _pad + padIn;
        _qrY = _bodyTop;
        _sideX = _qrX + _qrFrameSize + S(26);
        _sideW = Math.Max(S(200), _pad + _leftW - padIn - _sideX);
        _qrView.Bounds = new Rectangle(_qrX, _qrY, _qrFrameSize, _qrFrameSize);

        var refreshH = S(34);
        _refreshButton.Height = refreshH;
        _refreshButton.Location = new Point(_sideX, _bodyTop + S(88));

        var copyW = _copyAddressButton.Width;
        _copyAddressButton.Height = S(32);
        var addressY = _bodyTop + S(168);
        var comboMax = Math.Min(S(250), Math.Max(S(120), _sideW - copyW - S(8)));
        _addressCombo.Location = new Point(_sideX, addressY);
        _addressCombo.Size = new Size(comboMax, S(30));
        _copyAddressButton.Location = new Point(_sideX + comboMax + S(8), addressY);
        _addressCombo.ItemHeight = Math.Max(S(22), S(24));

        // right column: paired devices card
        _rowsTop = _devicesY + S(14) + S(24) + S(8);
        _rowH = S(56);
        var rowsCount = Math.Max(1, _devices.Count);
        var rowsHeight = _devices.Count == 0 ? S(42) : _devices.Count * _rowH;
        _fileCapY = _rowsTop + rowsHeight + S(6);
        _devicesH = (_fileCapY - _devicesY) + S(34) + S(8) + S(20) + S(12);
        var mainH = _mainH;
        _tipsY = _devicesY + _devicesH + S(10);
        _tipsH = mainH - _devicesH - S(10);
        _tipsVisible = _tipsH >= S(123);
        _tipTop = _tipsY + S(12) + S(32) + Math.Max(0, (_tipsH - S(12) - S(32) - S(67) - S(12)) / 2);

        for (var i = 0; i < _deviceButtons.Count && i < _devices.Count; i++)
        {
            var button = _deviceButtons[i];
            button.Height = S(28);
            button.FitWidth();
            button.Location = new Point(_devicesX + _devicesW - S(14) - button.Width, _rowsTop + i * _rowH + (_rowH - button.Height) / 2);
        }
    }

    private void UpdateActionStates()
    {
        var running = _ctx.Host.Host.IsRunning;
        _refreshButton.Enabled = running;
        _addressCombo.Enabled = running && _addressCombo.Items.Count > 0;
        _copyAddressButton.Enabled = running && _selectedHost is not null;
    }

    private void UpdateQrState()
    {
        var running = _ctx.Host.Host.IsRunning;
        var host = _selectedHost;
        var canShow = running && host is not null && _shownCode.Length == 6;
        if (!canShow)
        {
            _qrKey = "";
            _qrView.SetCode(null, !running ? L10n.T("windows.connect.server_down") : L10n.T("windows.connect.no_network"));
            return;
        }
        var key = $"{host}|{_ctx.Host.Shared.Current.Port}|{_shownCode}|{_ctx.Host.Shared.Current.ServerName}|{L10n.CurrentLanguage}";
        if (key == _qrKey && _qrView.HasCode) return;
        _qrKey = key;
        GenerateQr(host!, _ctx.Host.Shared.Current.Port, _shownCode, _ctx.Host.Shared.Current.ServerName);
    }

    private void GenerateQr(string host, int port, string code, string serverName)
    {
        try
        {
            var payload = $"lanclip://pair?host={Uri.EscapeDataString(host)}&port={port.ToString(CultureInfo.InvariantCulture)}&code={code}&name={Uri.EscapeDataString(serverName)}";
            var data = QRCodeGenerator.GenerateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            _qrView.SetCode(data, "");
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"QR generation failed: {ex.GetType().Name}: {ex.Message}");
            _qrView.SetCode(null, L10n.T("windows.connect.qr_error"));
        }
    }

    // --------------------------------------------------------------------- pairing actions

    private static string FormatPairingCode(string code) => code.Length == 6 ? code[..3] + " " + code[3..] : code;

    private void RefreshPairingCode()
    {
        if (!_ctx.Host.Host.IsRunning) return;
        var snapshot = _ctx.Host.Shared.Pairing.RefreshCode();
        _shownCode = snapshot.Code;
        _qrKey = "";
        Logs.App.Info("pairing code refreshed from UI (code not logged)");
        RefreshView();
    }

    private void CopyAddress()
    {
        if (_selectedHost is null || !_ctx.Host.Host.IsRunning) return;
        var text = $"{_selectedHost}:{_ctx.Host.Shared.Current.Port}";
        if (_ctx.Host.Clipboard.CopyUiText(text))
        {
            _ctx.ShowStatus("windows.connect.address_copied", Array.Empty<object?>(), false, 3500);
            try
            {
                _toolTip.Show(L10n.T("windows.connect.address_copied_hint"), _copyAddressButton, 0, _copyAddressButton.Height + Theme.S(this, 4), 4200);
            }
            catch
            {
                // Tooltip is optional.
            }
        }
        else
        {
            _ctx.ShowStatus("windows.error.clipboard_write", new object?[] { "" }, true, 5000);
        }
    }

    // --------------------------------------------------------------------- devices

    private void RebuildDeviceButtons()
    {
        foreach (var button in _deviceButtons)
        {
            Controls.Remove(button);
            button.Dispose();
        }
        _deviceButtons.Clear();
        var s = Theme.Scale(this);
        foreach (var device in _devices)
        {
            var id = device.Id;
            var name = device.Name;
            var button = new RoundedButton
            {
                Name = "btn-unpair-" + id,
                FitToText = true,
                HorizontalPadding = 11,
                MinTextWidth = 66,
                Height = (int)Math.Round(28 * s),
                CornerRadius = (int)Math.Round(8 * s),
                BackColor = Theme.Card,
                FillColor = Theme.Card,
                HoverColor = Theme.DangerSoft,
                PressedColor = Theme.DangerSoftHover,
                TextColor = Theme.Ink2,
                BorderColor = Theme.Border2,
                Font = Theme.FontTinyBold,
                Text = L10n.T("windows.shell.devices.unpair"),
            };
            button.Click += (_, _) => Unpair(id);
            button.AccessibleName = L10n.T("windows.shell.devices.unpair") + " " + name;
            _deviceButtons.Add(button);
            Controls.Add(button);
        }
    }

    private void Unpair(string deviceId)
    {
        var device = _devices.FirstOrDefault(d => d.Id == deviceId);
        if (device is null) return;
        var confirmed = AppDialog.Confirm(FindForm(),
            L10n.T("windows.shell.devices.unpair_confirm_title"),
            L10n.F("windows.shell.devices.unpair_confirm_body", device.Name),
            "windows.shell.devices.unpair",
            "common.cancel");
        if (!confirmed) return;
        var removed = _ctx.Host.Shared.Devices.Remove(deviceId);
        if (!removed)
        {
            _ctx.ShowStatus("windows.error.copy_failed", Array.Empty<object?>(), true, 5000);
            return;
        }
        Logs.App.Info($"device unpaired from UI: id={deviceId} name={Logs.SingleLine(device.Name, 48)}");
        _deviceSignature = "";
        _ctx.ShowStatus("windows.shell.devices.unpaired", new object?[] { device.Name }, false, 4000);
        RefreshView();
    }

    // --------------------------------------------------------------------- network addresses

    private void RequestAddressRefresh()
    {
        if (IsDisposed || _addressRefreshInFlight) return;
        var now = Environment.TickCount64;
        if (_addressList.Count > 0 && now - _addressRefreshStartedAt < 1000) return;
        _addressesDirty = false;
        _addressRefreshInFlight = true;
        _addressRefreshStartedAt = now;
        Task.Run(() =>
        {
            List<NetworkAddressEntry> list;
            var sw = System.Diagnostics.Stopwatch.StartNew();
            try
            {
                list = NetworkAddresses.GetCandidates();
            }
            catch (Exception ex)
            {
                Logs.App.Warn($"network address refresh failed: {ex.GetType().Name}: {ex.Message}");
                list = new List<NetworkAddressEntry>();
            }
            sw.Stop();
            if (sw.ElapsedMilliseconds > 150)
            {
                Logs.App.Info($"network address enumeration took {sw.ElapsedMilliseconds}ms off the UI thread");
            }
            try
            {
                if (IsDisposed || !IsHandleCreated)
                {
                    _addressRefreshInFlight = false;
                    return;
                }
                BeginInvoke(new Action(() => ApplyAddresses(list)));
            }
            catch
            {
                _addressRefreshInFlight = false;
            }
        });
    }

    private void ApplyAddresses(List<NetworkAddressEntry> list)
    {
        _addressRefreshInFlight = false;
        if (IsDisposed) return;
        _addressList.Clear();
        _addressList.AddRange(list);
        var current = _selectedHost;
        var desired = current is not null && list.Any(a => a.Address == current)
            ? current
            : !string.IsNullOrWhiteSpace(_ctx.Host.Shared.Current.SelectedHost) && list.Any(a => a.Address == _ctx.Host.Shared.Current.SelectedHost)
                ? _ctx.Host.Shared.Current.SelectedHost
                : list.FirstOrDefault()?.Address;
        var signature = string.Join(",", list.Select(a => a.Address + "=" + a.AdapterName)) + "|" + desired + "|" + list.Count + "|" + L10n.CurrentLanguage;
        _selectedHost = desired;
        if (signature != _addressesSignature || _addressCombo.Items.Count != list.Count)
        {
            _addressesSignature = signature;
            _updatingAddressCombo = true;
            try
            {
                _addressCombo.BeginUpdate();
                _addressCombo.Items.Clear();
                foreach (var entry in list)
                {
                    _addressCombo.Items.Add($"{entry.Address}  ·  {entry.AdapterName}");
                }
                var index = desired is null ? -1 : list.FindIndex(a => a.Address == desired);
                if (index >= 0) _addressCombo.SelectedIndex = index;
                _addressCombo.EndUpdate();
            }
            finally
            {
                _updatingAddressCombo = false;
            }
        }
        UpdateAddressTooltip(list);
        if (!string.Equals(_ctx.Host.Shared.Current.SelectedHost, desired, StringComparison.Ordinal))
        {
            _ctx.Host.Shared.Current.SelectedHost = desired;
            _ctx.Host.Shared.Settings.SaveCurrent();
        }
        _qrKey = "";
        UpdateActionStates();
        UpdateQrState();
        Invalidate();
    }

    private void UpdateAddressTooltip(List<NetworkAddressEntry> list)
    {
        var entry = list.FirstOrDefault(a => a.Address == _selectedHost);
        var text = entry is null ? "" : $"{entry.AdapterName} — {entry.AdapterDescription}";
        if (text == _addressTooltipText) return;
        _addressTooltipText = text;
        _toolTip.SetToolTip(_addressCombo, text);
    }

    private void AddressCombo_SelectedIndexChanged(object? sender, EventArgs e)
    {
        if (_updatingAddressCombo) return;
        var index = _addressCombo.SelectedIndex;
        if (index < 0 || index >= _addressList.Count) return;
        var host = _addressList[index].Address;
        _selectedHost = host;
        _ctx.Host.Shared.Current.SelectedHost = host;
        _ctx.Host.Shared.Settings.SaveCurrent();
        _qrKey = "";
        UpdateAddressTooltip(_addressList);
        UpdateQrState();
        Invalidate();
    }

    private void AddressCombo_DrawItem(object? sender, DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= _addressCombo.Items.Count) return;
        var text = _addressCombo.Items[e.Index]?.ToString() ?? "";
        var selected = (e.State & DrawItemState.Selected) != 0;
        using (var brush = new SolidBrush(selected ? Theme.VermilionSoft : Theme.Paper3))
        {
            e.Graphics.FillRectangle(brush, e.Bounds);
        }
        TextRenderer.DrawText(e.Graphics, text, _addressCombo.Font,
            new Rectangle(e.Bounds.X + Theme.S(this, 8), e.Bounds.Y, Math.Max(1, e.Bounds.Width - Theme.S(this, 14)), e.Bounds.Height),
            Theme.Ink, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }

    private void OnNetworkChanged(object? sender, EventArgs e)
    {
        if (IsDisposed) return;
        try
        {
            if (IsHandleCreated) BeginInvoke(new Action(() => { _addressesDirty = true; if (Visible) RefreshView(); }));
        }
        catch
        {
            // The app may be shutting down.
        }
    }

    // --------------------------------------------------------------------- painting

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Theme.Paper);
        if (Width <= 0 || Height <= 0) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var ci = CultureInfo.CurrentCulture;
        var host = _ctx.Host.Host;
        var running = host.IsRunning;
        var online = _devices.Count(v => v.IsOnline);

        // ---- page head
        using (var bar = new SolidBrush(Theme.Vermilion))
        {
            g.FillRectangle(bar, _pad, S(8), S(16), Math.Max(2, S(2)));
        }
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.kicker"), Theme.FontKicker, new Rectangle(_pad + S(23), S(1), S(240), S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.title"), Theme.FontH1, new Rectangle(_pad, S(19), Math.Max(S(80), Width - _pad * 2), S(38)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.subtitle"), Theme.FontSmall, new Rectangle(_pad, S(60), Math.Max(S(80), Width - _pad * 2), S(22)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        // ---- status alert band (real host + online state)
        var alertRect = new RectangleF(_pad + 0.5f, _alertTop + 0.5f, Width - _pad * 2 - 1f, S(42) - 1f);
        Color alertFill, alertBorder, alertText, alertIcon;
        string alertMain;
        string alertTail;
        if (!running)
        {
            alertFill = Theme.DangerSoft;
            alertBorder = Theme.DangerLine;
            alertText = Theme.Danger;
            alertIcon = Theme.Danger;
            alertMain = host.State == HostState.Starting ? L10n.T("windows.status.starting") : L10n.T("windows.shell.devices.alert_service_down");
            alertTail = host.State == HostState.Starting ? "" : " · " + L10n.T("windows.shell.devices.alert_check_port");
        }
        else if (online == 0)
        {
            alertFill = Theme.WarningSoft;
            alertBorder = Theme.WarningLine;
            alertText = Theme.WarningInk;
            alertIcon = Theme.Warning;
            alertMain = L10n.T("windows.shell.devices.alert_disconnected_title");
            alertTail = " · " + L10n.T("windows.shell.devices.alert_sync_paused");
        }
        else
        {
            alertFill = Theme.SuccessSoft;
            alertBorder = Theme.SuccessLine;
            alertText = Theme.SuccessInk;
            alertIcon = Theme.Success;
            alertMain = L10n.F("windows.shell.devices.alert_connected", online.ToString("N0", ci));
            alertTail = "";
        }
        Theme.DrawRound(g, alertRect, S(11), alertFill, alertBorder, 1f);
        IconPainter.Draw(g, running && online > 0 ? IconKind.Wifi : IconKind.WifiOff, new RectangleF(alertRect.X + S(14), alertRect.Y + (alertRect.Height - S(17)) / 2f, S(17), S(17)), alertIcon, alertFill, 1.8f);
        var alertTextLeft = (int)alertRect.X + S(40);
        var rightText = L10n.T("windows.shell.devices.history_available");
        var rightW = TextLayout.Measure(rightText, Theme.FontTiny) + S(16);
        var rightLeft = (int)alertRect.Right - S(14) - rightW;
        var mainW = TextLayout.Measure(alertMain, Theme.FontSmallBold);
        TextRenderer.DrawText(g, alertMain, Theme.FontSmallBold, new Rectangle(alertTextLeft, (int)alertRect.Y, Math.Min(mainW + S(4), Math.Max(S(20), rightLeft - alertTextLeft - S(8))), (int)alertRect.Height), alertText,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        if (!string.IsNullOrEmpty(alertTail) && alertTextLeft + mainW + S(4) < rightLeft - S(40))
        {
            TextRenderer.DrawText(g, alertTail, Theme.FontSmall, new Rectangle(alertTextLeft + mainW + S(2), (int)alertRect.Y, Math.Max(1, rightLeft - alertTextLeft - mainW - S(12)), (int)alertRect.Height), alertText,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }
        var rdot = S(6);
        using (var dot = new SolidBrush(Theme.Teal))
        {
            g.FillEllipse(dot, rightLeft, alertRect.Y + (alertRect.Height - rdot) / 2f, rdot, rdot);
        }
        TextRenderer.DrawText(g, rightText, Theme.FontTiny, new Rectangle(rightLeft + S(10), (int)alertRect.Y, rightW - S(10), (int)alertRect.Height), Theme.Ink3,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);

        // ---- pairing card
        var pairRect = new RectangleF(_pad + 0.5f, _mainTop + 0.5f, _leftW - 1f, _mainH - 1f);
        Theme.DrawRound(g, pairRect, S(14), Theme.Card, Theme.Border, 1f);
        var padIn = S(18);
        var tile = S(38);
        var tileRect = new RectangleF(pairRect.X + padIn, pairRect.Y + S(18), tile, tile);
        Theme.DrawRound(g, tileRect, S(11), Theme.VermilionSoft, Color.FromArgb(243, 210, 199), 1f);
        IconPainter.Draw(g, IconKind.Qr, new RectangleF(tileRect.X + (tile - S(20)) / 2f, tileRect.Y + (tile - S(20)) / 2f, S(20), S(20)), Theme.Vermilion, Theme.VermilionSoft, 1.8f);
        var headX = (int)tileRect.Right + S(11);
        var headW = Math.Max(S(120), (int)pairRect.Right - padIn - headX);
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.pair_title"), Theme.FontH2, new Rectangle(headX, (int)tileRect.Y - S(1), headW, S(24)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.pair_subtitle"), Theme.FontSmall, new Rectangle(headX, (int)tileRect.Y + S(22), headW, S(20)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        // QR caption under the live QR
        if (running && _selectedHost is not null && _shownCode.Length == 6)
        {
            var caption = L10n.T("windows.shell.devices.qr_caption");
            var capW = TextLayout.Measure(caption, Theme.FontTiny) + S(18);
            var capX = _qrX + (_qrFrameSize - capW) / 2;
            var capY = _qrY + _qrFrameSize + S(8);
            IconPainter.Draw(g, IconKind.Info, new RectangleF(capX, capY + S(1), S(12), S(12)), Theme.Muted, Theme.Card, 1.8f);
            TextRenderer.DrawText(g, caption, Theme.FontTiny, new Rectangle(capX + S(17), capY, Math.Max(S(60), capW), S(16)), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        }

        // pairing side: label / code / hint / rule / address label / tip
        var sx = _sideX;
        var sy = _bodyTop;
        TextRenderer.DrawText(g, L10n.T("windows.connect.code_label"), Theme.FontTinyBold, new Rectangle(sx, sy + S(2), _sideW, S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
        var codeText = running && _shownCode.Length == 6 ? FormatPairingCode(_shownCode) : "— — —";
        TextRenderer.DrawText(g, codeText, Theme.FontCode, new Rectangle(sx - S(2), sy + S(18), Math.Max(S(150), _sideW), S(48)), running ? Theme.Ink : Theme.Muted2,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        IconPainter.Draw(g, IconKind.Clock, new RectangleF(sx, sy + S(70), S(12), S(12)), Theme.Muted, Theme.Card, 1.8f);
        TextRenderer.DrawText(g, L10n.T("windows.connect.code_hint"), Theme.FontTiny, new Rectangle(sx + S(17), sy + S(66), Math.Max(S(80), _sideW - S(17)), S(18)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        using (var rule = new Pen(Theme.Border, 1f))
        {
            g.DrawLine(rule, sx, sy + S(134), sx + _sideW, sy + S(134));
        }
        TextRenderer.DrawText(g, L10n.T("windows.connect.address_label"), Theme.FontTinyBold, new Rectangle(sx, sy + S(148), _sideW, S(16)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
        var tip = L10n.T("windows.shell.devices.pair_tip");
        var tipLines = TextLayout.WrapLines(tip, Theme.FontTiny, _sideW, 3);
        var tipY = sy + S(210);
        var tipLineH = TextRenderer.MeasureText("国Ag", Theme.FontTiny).Height + S(2);
        foreach (var line in tipLines)
        {
            TextRenderer.DrawText(g, line, Theme.FontTiny, new Rectangle(sx, tipY, _sideW, tipLineH), Theme.Muted,
                TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
            tipY += tipLineH;
        }

        // ---- paired devices card
        var devCard = new RectangleF(_devicesX + 0.5f, _devicesY + 0.5f, _devicesW - 1f, _devicesH - 1f);
        Theme.DrawRound(g, devCard, S(14), Theme.Card, Theme.Border, 1f);
        var dPad = S(14);
        var devTitle = L10n.T("windows.connect.devices");
        var devTitleW = TextLayout.Measure(devTitle, Theme.FontH3);
        TextRenderer.DrawText(g, devTitle, Theme.FontH3, new Rectangle(_devicesX + dPad, _devicesY + S(12), devTitleW + S(6), S(26)), Theme.Ink,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
        var countText = L10n.F("windows.shell.devices.count", _devices.Count.ToString("N0", ci));
        var countW = TextLayout.Measure(countText, Theme.FontTinyBold) + S(14);
        var countRect = new RectangleF(_devicesX + dPad + devTitleW + S(8), _devicesY + S(15), countW, S(21));
        Theme.FillRound(g, countRect, S(6), Theme.Paper3);
        TextRenderer.DrawText(g, countText, Theme.FontTinyBold, Rectangle.Round(countRect), Theme.Muted,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
        var onlineText = L10n.F("windows.shell.devices.online_count", online.ToString("N0", ci));
        TextRenderer.DrawText(g, onlineText, Theme.FontTiny, new Rectangle(_devicesX + dPad, _devicesY + S(14), _devicesW - dPad * 2, S(22)), Theme.Muted,
            TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

        if (_devices.Count == 0)
        {
            var empty = L10n.T("windows.shell.devices.empty");
            var emptyLines = TextLayout.WrapLines(empty, Theme.FontSmall, Math.Max(S(80), _devicesW - dPad * 2), 2);
            var ey = _rowsTop + S(4);
            foreach (var line in emptyLines)
            {
                TextRenderer.DrawText(g, line, Theme.FontSmall, new Rectangle(_devicesX + dPad, ey, Math.Max(S(80), _devicesW - dPad * 2), S(20)), Theme.Muted,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                ey += S(20);
            }
        }
        else
        {
            for (var i = 0; i < _devices.Count; i++)
            {
                var device = _devices[i];
                var rowY = _rowsTop + i * _rowH;
                using (var sep = new Pen(Color.FromArgb(240, 234, 224), 1f))
                {
                    g.DrawLine(sep, _devicesX + dPad, rowY, _devicesX + _devicesW - dPad, rowY);
                }
                var iconRect = new RectangleF(_devicesX + dPad, rowY + (_rowH - S(36)) / 2f, S(36), S(36));
                Theme.FillRound(g, iconRect, S(10), Color.FromArgb(244, 238, 228));
                IconPainter.Draw(g, IconKind.Phone, new RectangleF(iconRect.X + (iconRect.Width - S(20)) / 2f, iconRect.Y + (iconRect.Height - S(20)) / 2f, S(20), S(20)), Theme.Ink2, Color.FromArgb(244, 238, 228), 1.8f);
                var nameLeft = (int)iconRect.Right + S(10);
                var actionLeft = _deviceButtons.Count > i ? _deviceButtons[i].Left : _devicesX + _devicesW - dPad;
                var maxRight = actionLeft - S(8);
                var stateText = L10n.T(device.IsOnline ? "windows.shell.online" : "windows.shell.offline");
                var stateW = TextLayout.Measure(stateText, Theme.FontTinyBold) + S(10);
                var nameMax = Math.Max(S(30), maxRight - nameLeft - stateW - S(6));
                var nameW = Math.Min(TextLayout.Measure(device.Name, Theme.FontSmallBold), nameMax);
                TextRenderer.DrawText(g, device.Name, Theme.FontSmallBold, new Rectangle(nameLeft, rowY + S(8), nameMax, S(22)), Theme.Ink,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
                var chip = new RectangleF(nameLeft + nameW + S(6), rowY + S(10), stateW, S(18));
                Theme.FillRound(g, chip, S(5), device.IsOnline ? Theme.TealSoft : Theme.Paper3);
                TextRenderer.DrawText(g, stateText, Theme.FontTinyBold, Rectangle.Round(chip), device.IsOnline ? Theme.TealDeep : Theme.Muted,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                TextRenderer.DrawText(g, UiFormat.FormatDeviceActivity(device.LastSeenAt), Theme.FontTiny, new Rectangle(nameLeft, rowY + S(29), Math.Max(S(40), maxRight - nameLeft), S(18)), Theme.Muted,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            }
        }

        // file capability row (closed state, real feature switch)
        using (var sep = new Pen(Color.FromArgb(240, 234, 224), 1f))
        {
            g.DrawLine(sep, _devicesX + dPad, _fileCapY - S(4), _devicesX + _devicesW - dPad, _fileCapY - S(4));
        }
        IconPainter.Draw(g, IconKind.Transfer, new RectangleF(_devicesX + dPad, _fileCapY + S(10), S(13), S(13)), Theme.Muted, Theme.Card, 1.8f);
        var capLabel = L10n.T("windows.shell.devices.file_cap");
        var capLabelW = TextLayout.Measure(capLabel, Theme.FontTinyBold);
        TextRenderer.DrawText(g, capLabel, Theme.FontTinyBold, new Rectangle(_devicesX + dPad + S(19), _fileCapY, capLabelW + S(4), S(32)), Theme.Ink2,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
        var capValue = L10n.T("windows.shell.devices.file_cap_off");
        var capValueW = TextLayout.Measure(capValue, Theme.FontTinyBold);
        TextRenderer.DrawText(g, capValue, Theme.FontTinyBold, new Rectangle(_devicesX + dPad + S(19) + capLabelW + S(8), _fileCapY, capValueW + S(4), S(32)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix);
        var capNote = L10n.T("windows.shell.devices.file_cap_note");
        var capNoteLeft = _devicesX + dPad + S(19) + capLabelW + S(8) + capValueW + S(10);
        var capNoteW = _devicesX + _devicesW - S(14) - capNoteLeft;
        if (capNoteW > S(60))
        {
            TextRenderer.DrawText(g, capNote, Theme.FontTiny, new Rectangle(capNoteLeft, _fileCapY, capNoteW, S(32)), Theme.Muted,
                TextFormatFlags.Right | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }

        // offline note footer
        IconPainter.Draw(g, IconKind.Info, new RectangleF(_devicesX + dPad, _fileCapY + S(44), S(12), S(12)), Theme.Muted, Theme.Card, 1.8f);
        TextRenderer.DrawText(g, L10n.T("windows.shell.devices.offline_note"), Theme.FontTiny, new Rectangle(_devicesX + dPad + S(18), _fileCapY + S(40), Math.Max(S(80), _devicesW - dPad * 2 - S(18)), S(22)), Theme.Muted,
            TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);

        // ---- help tips card
        if (_tipsVisible)
        {
            var tipsRect = new RectangleF(_devicesX + 0.5f, _tipsY + 0.5f, _devicesW - 1f, _tipsH - 1f);
            Theme.DrawRound(g, tipsRect, S(14), Theme.Card, Theme.Border, 1f);
            IconPainter.Draw(g, IconKind.Help, new RectangleF(_devicesX + dPad, _tipsY + S(17), S(15), S(15)), Theme.Vermilion, Theme.Card, 1.8f);
            TextRenderer.DrawText(g, L10n.T("windows.shell.devices.tips_title"), Theme.FontSmallBold, new Rectangle(_devicesX + dPad + S(21), _tipsY + S(13), _devicesW - dPad * 2 - S(21), S(22)), Theme.Ink,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
            var cols = new[]
            {
                ("01", L10n.T("windows.shell.devices.tip1_title"), L10n.T("windows.shell.devices.tip1_body")),
                ("02", L10n.T("windows.shell.devices.tip2_title"), L10n.T("windows.shell.devices.tip2_body")),
                ("03", L10n.T("windows.shell.devices.tip3_title"), L10n.T("windows.shell.devices.tip3_body")),
            };
            var colGap = S(12);
            var colW = (_devicesW - dPad * 2 - colGap * 2) / 3;
            var tipTop = _tipTop;
            for (var i = 0; i < cols.Length; i++)
            {
                var x = _devicesX + dPad + i * (colW + colGap);
                var noW = S(22);
                Theme.FillRound(g, new RectangleF(x, tipTop, noW, S(17)), S(5), Theme.VermilionSoft);
                TextRenderer.DrawText(g, cols[i].Item1, Theme.FontMonoSmall, new Rectangle(x, tipTop, noW, S(17)), Theme.VermilionInk,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                var tx = x + noW + S(7);
                var tw = Math.Max(S(30), colW - noW - S(7));
                TextRenderer.DrawText(g, cols[i].Item2, Theme.FontTinyBold, new Rectangle(tx, tipTop - S(1), tw, S(18)), Theme.Ink,
                    TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                var bodyLines = TextLayout.WrapLines(cols[i].Item3, Theme.FontTiny, tw, 3);
                var by = tipTop + S(19);
                foreach (var line in bodyLines)
                {
                    TextRenderer.DrawText(g, line, Theme.FontTiny, new Rectangle(tx, by, tw, S(16)), Theme.Muted,
                        TextFormatFlags.Left | TextFormatFlags.Top | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
                    by += S(16);
                }
            }
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            try { NetworkChange.NetworkAddressChanged -= OnNetworkChanged; } catch { /* best effort */ }
            try { _toolTip.Dispose(); } catch { /* best effort */ }
        }
        base.Dispose(disposing);
    }
}
