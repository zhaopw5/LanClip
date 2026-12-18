using System.ComponentModel;
using System.Diagnostics;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using LanClip.Core;
using LanClip.Services;
using QRCoder;

namespace LanClip.UI;

public sealed class MainForm : Form
{
    private const int WmClipboardUpdate = 0x031D;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool AddClipboardFormatListener(IntPtr hwnd);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RemoveClipboardFormatListener(IntPtr hwnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint RegisterWindowMessage(string lpString);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    private static readonly int TaskbarCreatedMessage = unchecked((int)RegisterWindowMessage("TaskbarCreated"));

    private readonly LaunchOptions _options;
    private readonly SettingsStore _settingsStore;
    private readonly AppPaths _paths;
    private readonly DeviceStore _devices;
    private readonly HistoryStore _history;
    private readonly PairingService _pairing;
    private readonly ClipServer _server;
    private readonly ClipboardService _clipboard;
    private readonly Icon _formIcon;
    private readonly Icon _trayIcon;
    private readonly System.Windows.Forms.Timer _timer = new() { Interval = 500 };
    private readonly ToolTip _toolTip = new() { AutoPopDelay = 9000, InitialDelay = 350, ReshowDelay = 150, ShowAlways = true };

    private bool _uiReady;
    private bool _serverRunning;
    private bool _startingServer = true;
    private bool _exiting;
    private bool _balloonShown;
    private bool _addressesDirty = true;
    private bool _updatingAddressCombo;
    private bool _updatingLanguage;
    private string? _selectedHost;
    private string _shownCode = "";
    private string _qrKey = "";
    private string _devicesSignature = "";
    private string _addressesSignature = "";
    private readonly List<NetworkAddressEntry> _addressList = new();
    private bool _addressRefreshInFlight;
    private long _addressRefreshStartedAt;
    private string _addressTooltipText = "\u0000";
    private long _lastTickAt;
    private bool _closePromptOpen;
    private int _onlineCount;
    private int _tickCount;
    private long _overrideUntil;
    private string? _overrideKey;
    private object?[] _overrideArgs = Array.Empty<object?>();
    private bool _overrideIsError;
    private QRCodeData? _qrData;
    private readonly List<ClipCard> _cards = new();
    private readonly List<DeviceRow> _deviceRows = new();

    // Controls
    private BufferedPanel _header = null!;
    private BufferedPanel _footer = null!;
    private LogoMark _logo = null!;
    private Label _titleLabel = null!;
    private Label _taglineLabel = null!;
    private PillLabel _privacyBadge = null!;
    private RoundedButton _langButton = null!;
    private RoundedButton _settingsButton = null!;
    private RoundedButton _logsButton = null!;
    private StatusDot _statusDot = null!;
    private Label _statusLabel = null!;
    private Label _footerInfo = null!;
    private CardPanel _connectCard = null!;
    private CardPanel _historyCard = null!;
    private Label _connectTitle = null!;
    private Label _connectSubtitle = null!;
    private Label _addressLabel = null!;
    private ComboBox _addressCombo = null!;
    private RoundedButton _copyAddressButton = null!;
    private CardPanel _qrFrame = null!;
    private BufferedPanel _qrBox = null!;
    private Label _qrPlaceholder = null!;
    private Label _codeCaption = null!;
    private Label _codeValue = null!;
    private Label _codeHint = null!;
    private RoundedButton _refreshCodeButton = null!;
    private Panel _connectDivider = null!;
    private Label _devicesCaption = null!;
    private FlowLayoutPanel _devicesPanel = null!;
    private Label _noDevicesLabel = null!;
    private Label _historyTitle = null!;
    private Label _historyCount = null!;
    private Label _historySubtitle = null!;
    private RoundedButton _syncButton = null!;
    private LinkLabel _clearLink = null!;
    private FlowLayoutPanel _historyScroll = null!;
    private EmptyState _emptyState = null!;
    private TrayIconHost? _trayHost;
    private ContextMenuStrip? _trayMenu;
    private RegisteredWaitHandle? _showWait;
    private System.Windows.Forms.Timer? _trayInitTimer;

    public MainForm(LaunchOptions options, SettingsStore settingsStore, AppPaths paths, EventWaitHandle? showEvent = null)
    {
        _options = options;
        _settingsStore = settingsStore;
        _paths = paths;
        _devices = new DeviceStore(paths);
        _history = new HistoryStore(paths);
        _pairing = new PairingService();
        _clipboard = new ClipboardService(this, _history, () => _settingsStore.Current.ServerName);
        _server = new ClipServer(_devices, _history, _pairing, _clipboard, () => _settingsStore.Current);
        _formIcon = LoadAppIcon(new Size(32, 32));
        _trayIcon = LoadAppIcon(SystemInformation.SmallIconSize);

        SuspendLayout();
        AutoScaleMode = AutoScaleMode.None;
        Text = L10n.T("windows.window_title");
        Icon = _formIcon;
        BackColor = Theme.Background;
        ForeColor = Theme.Text;
        Font = Theme.FontBody;
        StartPosition = FormStartPosition.CenterScreen;
        DoubleBuffered = true;
        KeyPreview = true;
        // Force handle creation first so DeviceDpi (and therefore our manual scaling) is the real monitor DPI.
        CreateHandle();
        ClientSize = new Size(Theme.S(this, 1100), Theme.S(this, 600));
        try
        {
            var area = Screen.FromControl(this).WorkingArea;
            var target = new Point(area.Left + Math.Max(0, (area.Width - Width) / 2), area.Top + Math.Max(0, (area.Height - Height) / 2));
            StartPosition = FormStartPosition.Manual;
            Location = target;
            Logs.App.Info($"window placement: dpi={DeviceDpi} workingArea={area} outerSize={Size} target={target}");
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"window placement failed: {ex.GetType().Name}: {ex.Message}");
        }
        if (_options.Minimized)
        {
            ShowInTaskbar = false;
            Opacity = 0;
        }

        BuildUi();
        _uiReady = true;
        ResumeLayout(false);

        _history.ClipAdded += OnClipAdded;
        _history.Cleared += OnHistoryCleared;
        _history.PersistenceError += OnPersistenceError;
        _clipboard.Notice += OnClipboardNotice;
        NetworkChange.NetworkAddressChanged += OnNetworkChanged;
        _timer.Tick += OnTimerTick;

        ApplyLocalization();

        if (showEvent is not null)
        {
            _showWait = ThreadPool.RegisterWaitForSingleObject(showEvent, OnShowRequestedByAnotherInstance, null, Timeout.Infinite, executeOnlyOnce: false);
        }
    }

    private void OnShowRequestedByAnotherInstance(object? state, bool timedOut)
    {
        if (timedOut || IsDisposed) return;
        Logs.App.Info("activation request received from a second launch; restoring main window");
        try
        {
            if (IsHandleCreated)
            {
                BeginInvoke(new Action(() =>
                {
                    if (IsDisposed) return;
                    Logs.App.Info("showing main window on request from a second launch");
                    ShowFromTray(fromActivation: true);
                }));
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"could not handle activation request: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private static Icon LoadAppIcon(Size size)
    {
        try
        {
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("app.ico");
            if (stream is not null)
            {
                return new Icon(stream, size);
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"icon load failed: {ex.GetType().Name}: {ex.Message}");
        }
        return (Icon)SystemIcons.Application.Clone();
    }

    // --------------------------------------------------------------------- UI construction

    private void BuildUi()
    {
        _header = new BufferedPanel
        {
            BackColor = Theme.Header,
            Bounds = new Rectangle(0, 0, ClientSize.Width, Theme.S(this, 82)),
        };
        _header.Paint += Header_Paint;

        _logo = new LogoMark
        {
            BackColor = Color.Transparent,
            Bounds = new Rectangle(Theme.S(this, 24), Theme.S(this, 19), Theme.S(this, 44), Theme.S(this, 44)),
        };
        _titleLabel = new Label
        {
            AutoSize = true,
            Text = "LanClip",
            Font = Theme.FontTitle,
            ForeColor = Color.White,
            BackColor = Color.Transparent,
            UseMnemonic = false,
        };
        _taglineLabel = new Label
        {
            AutoSize = true,
            Font = Theme.FontSmall,
            ForeColor = Color.FromArgb(190, 207, 235),
            BackColor = Color.Transparent,
            UseMnemonic = false,
        };
        _privacyBadge = new PillLabel
        {
            BackColor = Theme.Header,
            FillColor = Color.FromArgb(35, 55, 94),
            TextColor = Color.FromArgb(204, 224, 255),
            DotColor = Color.FromArgb(45, 212, 191),
            Height = Theme.S(this, 28),
            CornerRadius = Theme.S(this, 14),
            Font = Theme.FontBadge,
        };

        _langButton = MakeHeaderButton();
        _langButton.Click += (_, _) => CycleLanguage();
        _settingsButton = MakeHeaderButton();
        _settingsButton.Click += (_, _) => OpenSettingsDialog();
        _logsButton = MakeHeaderButton();
        _logsButton.Click += (_, _) => OpenLogsDialog();
        _header.Controls.AddRange(new Control[] { _logo, _titleLabel, _taglineLabel, _privacyBadge, _langButton, _settingsButton, _logsButton });

        _footer = new BufferedPanel
        {
            BackColor = Theme.Surface,
            Bounds = new Rectangle(0, ClientSize.Height - Theme.S(this, 30), ClientSize.Width, Theme.S(this, 30)),
        };
        _footer.Paint += Footer_Paint;
        _statusDot = new StatusDot { Size = new Size(Theme.S(this, 9), Theme.S(this, 9)), DotColor = Theme.GrayDot };
        _statusLabel = new Label
        {
            AutoSize = false,
            AutoEllipsis = true,
            Font = Theme.FontSmall,
            ForeColor = Theme.TextSecondary,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            TextAlign = ContentAlignment.MiddleLeft,
        };
        _footerInfo = new Label
        {
            AutoSize = true,
            Font = Theme.FontTiny,
            ForeColor = Theme.Muted,
            BackColor = Theme.Surface,
            UseMnemonic = false,
        };
        _footer.Controls.AddRange(new Control[] { _statusDot, _statusLabel, _footerInfo });

        _connectCard = new CardPanel
        {
            BackColor = Theme.Surface,
            BorderColor = Theme.Border,
            CornerRadius = Theme.S(this, 18),
        };
        _connectTitle = MakeCardLabel(Theme.FontH1, Theme.Text);
        _connectSubtitle = MakeCardLabel(Theme.FontSmall, Theme.Muted);
        _addressLabel = MakeCardLabel(Theme.FontTiny, Theme.TextSecondary);
        _addressCombo = new ComboBox
        {
            DropDownStyle = ComboBoxStyle.DropDownList,
            FlatStyle = FlatStyle.Flat,
            DrawMode = DrawMode.OwnerDrawFixed,
            IntegralHeight = false,
            Font = Theme.FontSmall,
            BackColor = Theme.Surface,
            ForeColor = Theme.Text,
            ItemHeight = Theme.S(this, 24),
            DropDownHeight = Theme.S(this, 180),
            TabStop = false,
        };
        _addressCombo.DrawItem += AddressCombo_DrawItem;
        _addressCombo.SelectedIndexChanged += AddressCombo_SelectedIndexChanged;
        _copyAddressButton = new RoundedButton
        {
            FitToText = true,
            HorizontalPadding = 12,
            MinTextWidth = Theme.S(this, 68),
            Height = Theme.S(this, 34),
            CornerRadius = Theme.S(this, 9),
            BackColor = Theme.Surface,
            FillColor = Theme.AccentSoft,
            HoverColor = Theme.AccentSoftHover,
            PressedColor = Color.FromArgb(205, 224, 255),
            TextColor = Theme.Accent,
        };
        _copyAddressButton.Click += (_, _) => CopyAddress();

        _qrFrame = new CardPanel
        {
            BackColor = Color.White,
            BorderColor = Theme.Border,
            CornerRadius = Theme.S(this, 14),
        };
        _qrBox = new BufferedPanel
        {
            BackColor = Color.White,
            TabStop = false,
        };
        _qrBox.Paint += QrBox_Paint;
        _qrPlaceholder = new Label
        {
            AutoSize = false,
            BackColor = Color.White,
            ForeColor = Theme.Muted,
            Font = Theme.FontSmall,
            TextAlign = ContentAlignment.MiddleCenter,
            UseMnemonic = false,
            Visible = false,
        };
        _qrFrame.Controls.Add(_qrBox);
        _qrFrame.Controls.Add(_qrPlaceholder);

        _codeCaption = MakeCardLabel(Theme.FontTiny, Theme.TextSecondary);
        _codeValue = new Label
        {
            AutoSize = false,
            Font = Theme.FontCode,
            ForeColor = Theme.Text,
            BackColor = Theme.Surface,
            UseMnemonic = false,
            TextAlign = ContentAlignment.MiddleLeft,
        };
        _codeHint = MakeCardLabel(Theme.FontTiny, Theme.Muted);
        _refreshCodeButton = new RoundedButton
        {
            FitToText = true,
            HorizontalPadding = 12,
            MinTextWidth = Theme.S(this, 64),
            Height = Theme.S(this, 30),
            CornerRadius = Theme.S(this, 9),
            BackColor = Theme.Surface,
            FillColor = Theme.AccentSoft,
            HoverColor = Theme.AccentSoftHover,
            PressedColor = Color.FromArgb(205, 224, 255),
            TextColor = Theme.Accent,
        };
        _refreshCodeButton.Click += (_, _) => RefreshPairingCode();

        _connectDivider = new Panel { BackColor = Theme.Border, Height = Theme.S(this, 1) };
        _devicesCaption = MakeCardLabel(Theme.FontSmallBold, Theme.TextSecondary);
        _devicesPanel = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            AutoScroll = true,
            BackColor = Theme.Surface,
            Margin = new Padding(0),
            Padding = new Padding(0),
            TabStop = false,
        };
        _noDevicesLabel = new Label
        {
            AutoSize = false,
            Text = L10n.T("windows.connect.no_devices"),
            Font = Theme.FontSmall,
            ForeColor = Theme.Muted,
            BackColor = Theme.Surface,
            UseMnemonic = false,
        };
        _connectCard.Controls.AddRange(new Control[]
        {
            _connectTitle, _connectSubtitle, _addressLabel, _addressCombo, _copyAddressButton,
            _qrFrame, _codeCaption, _codeValue, _codeHint, _refreshCodeButton, _connectDivider,
            _devicesCaption, _devicesPanel, _noDevicesLabel,
        });

        _historyCard = new CardPanel
        {
            BackColor = Theme.SurfaceSoft,
            BorderColor = Theme.Border,
            CornerRadius = Theme.S(this, 18),
        };
        _historyTitle = new Label
        {
            AutoSize = true,
            Font = Theme.FontH1,
            ForeColor = Theme.Text,
            BackColor = Theme.SurfaceSoft,
            UseMnemonic = false,
        };
        _historyCount = new Label
        {
            AutoSize = true,
            Font = Theme.FontTiny,
            ForeColor = Theme.Muted,
            BackColor = Theme.SurfaceSoft,
            UseMnemonic = false,
            Visible = false,
        };
        _syncButton = new RoundedButton
        {
            FitToText = true,
            HorizontalPadding = 16,
            MinTextWidth = Theme.S(this, 112),
            Height = Theme.S(this, 34),
            CornerRadius = Theme.S(this, 9),
            BackColor = Theme.SurfaceSoft,
            FillColor = Theme.Accent,
            HoverColor = Theme.AccentHover,
            PressedColor = Theme.AccentPressed,
        };
        _syncButton.Click += (_, _) => _clipboard.CaptureCurrentClipboard(true);
        _clearLink = new LinkLabel
        {
            AutoSize = true,
            Font = Theme.FontSmall,
            LinkColor = Theme.TextSecondary,
            ActiveLinkColor = Theme.Accent,
            VisitedLinkColor = Theme.TextSecondary,
            LinkBehavior = LinkBehavior.HoverUnderline,
            BackColor = Theme.SurfaceSoft,
            UseMnemonic = false,
            TabStop = true,
        };
        _clearLink.LinkClicked += (_, _) => ClearHistory();
        _historySubtitle = new Label
        {
            AutoSize = false,
            AutoEllipsis = true,
            Font = Theme.FontSmall,
            ForeColor = Theme.Muted,
            BackColor = Theme.SurfaceSoft,
            UseMnemonic = false,
            TextAlign = ContentAlignment.MiddleLeft,
        };
        _historyScroll = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            AutoScroll = true,
            BackColor = Theme.SurfaceSoft,
            Padding = new Padding(Theme.S(this, 4), Theme.S(this, 2), Theme.S(this, 4), Theme.S(this, 6)),
            Margin = new Padding(0),
            TabStop = false,
        };
        _historyScroll.Resize += (_, _) => UpdateCardWidths();
        _emptyState = new EmptyState { BackColor = Theme.SurfaceSoft, Visible = false };
        _historyCard.Controls.AddRange(new Control[]
        {
            _historyTitle, _historyCount, _syncButton, _clearLink, _historySubtitle, _historyScroll, _emptyState,
        });

        Controls.AddRange(new Control[] { _header, _footer, _connectCard, _historyCard });
    }

    private RoundedButton MakeHeaderButton()
    {
        return new RoundedButton
        {
            FitToText = true,
            HorizontalPadding = 14,
            MinTextWidth = Theme.S(this, 64),
            Height = Theme.S(this, 34),
            CornerRadius = Theme.S(this, 9),
            BackColor = Theme.Header,
            FillColor = Theme.HeaderButton,
            HoverColor = Theme.HeaderButtonHover,
            PressedColor = Theme.HeaderButtonPressed,
            BorderColor = Theme.HeaderBorder,
            TextColor = Color.White,
        };
    }

    private static Label MakeCardLabel(Font font, Color color) => new()
    {
        AutoSize = false,
        Font = font,
        ForeColor = color,
        BackColor = Theme.Surface,
        UseMnemonic = false,
        TextAlign = ContentAlignment.TopLeft,
    };

    private void BuildTray()
    {
        if (_trayHost is null)
        {
            _trayHost = new TrayIconHost(Handle, _trayIcon, L10n.T("windows.tray_tooltip"));
        }
        BuildTrayMenu();
        var confirmed = _trayHost.Register();
        Logs.App.Info($"tray icon registration attempt finished: objectCreated=True; systemRegistration={_trayHost.State}; nimAddReturned={_trayHost.LastAddReturned}; getRectHr=0x{_trayHost.LastHResult:X8}; userVisibility=unverified; detail={_trayHost.LastDetail}");
        if (!confirmed)
        {
            Logs.App.Warn("tray icon is not confirmed by the shell; minimize-to-tray option will stay unavailable and the window will remain recoverable from the taskbar");
        }
    }

    private void RecreateTrayIcon()
    {
        try
        {
            if (_trayHost is null)
            {
                BuildTray();
            }
            else
            {
                _trayHost.Register();
            }
            var confirmed = _trayHost?.IsConfirmed == true;
            Logs.App.Info($"tray icon re-registration after taskbar recreation: state={_trayHost?.State}; nimAddReturned={_trayHost?.LastAddReturned}; getRectHr=0x{_trayHost?.LastHResult ?? 0:X8}; detail={_trayHost?.LastDetail}");
            if (!confirmed)
            {
                if (!Visible || !ShowInTaskbar)
                {
                    Logs.App.Warn("taskbar was recreated and tray registration failed while the window was hidden; restoring the main window and taskbar entry");
                    ShowFromTray();
                }
                else
                {
                    Logs.App.Warn("taskbar was recreated and tray registration failed; keeping the existing taskbar entry; close dialog will not offer minimize-to-tray");
                }
                ShowStatus("windows.status.tray_recovered", Array.Empty<object?>(), true, 12000);
            }
        }
        catch (Exception ex)
        {
            Logs.App.Error($"tray icon re-registration failed: {ex.GetType().Name}: {ex.Message}");
            if (!Visible || !ShowInTaskbar)
            {
                Logs.App.Warn("tray re-registration exception while hidden; restoring main window and taskbar entry");
                ShowFromTray();
            }
            ShowStatus("windows.status.tray_recovered", Array.Empty<object?>(), true, 12000);
        }
    }

    private void BuildTrayMenu()
    {
        var menu = new ContextMenuStrip { Font = Theme.FontSmall };
        var open = new ToolStripMenuItem(L10n.T("windows.tray.open"));
        open.Click += (_, _) => ShowFromTray();
        var sync = new ToolStripMenuItem(L10n.T("windows.tray.sync_current"));
        sync.Click += (_, _) =>
        {
            ShowFromTray();
            _clipboard.CaptureCurrentClipboard(true);
        };
        var logs = new ToolStripMenuItem(L10n.T("windows.tray.logs"));
        logs.Click += (_, _) => OpenLogsDialog();
        var quit = new ToolStripMenuItem(L10n.T("windows.tray.quit"));
        quit.Click += (_, _) => ExitApplication();
        menu.Items.Add(open);
        menu.Items.Add(sync);
        menu.Items.Add(logs);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(quit);
        var old = _trayMenu;
        _trayMenu = menu;
        old?.Dispose();
        _trayHost?.SetTooltip(L10n.T("windows.tray_tooltip"));
    }

    private void ShowTrayMenu()
    {
        if (_trayHost?.IsConfirmed != true) return;
        try
        {
            if (_trayMenu is null) BuildTrayMenu();
            SetForegroundWindow(Handle);
            _trayMenu?.Show(Cursor.Position);
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"show tray menu failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private void OnTrayCallback(Message m)
    {
        var ev = (int)((long)m.LParam & 0xFFFF);
        switch (ev)
        {
            case 0x0202: // WM_LBUTTONUP
            case 0x0203: // WM_LBUTTONDBLCLK
                if (_trayHost?.IsConfirmed == true) ShowFromTray();
                break;
            case 0x0205: // WM_RBUTTONUP
            case 0x007B: // WM_CONTEXTMENU
                ShowTrayMenu();
                break;
        }
    }

    // --------------------------------------------------------------------- layout

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        if (_uiReady) LayoutAll();
    }

    private void LayoutAll()
    {
        if (!_uiReady) return;
        SuspendLayout();
        var s = Theme.Scale(this);
        var w = ClientSize.Width;
        var h = ClientSize.Height;
        var headerH = Theme.S(this, 82);
        var footerH = Theme.S(this, 30);
        _header.Bounds = new Rectangle(0, 0, w, headerH);
        _footer.Bounds = new Rectangle(0, h - footerH, w, footerH);
        var top = headerH + Theme.S(this, 12);
        var bottom = h - footerH - Theme.S(this, 12);
        var cardH = Math.Max(Theme.S(this, 400), bottom - top);
        _connectCard.Bounds = new Rectangle(Theme.S(this, 20), top, Theme.S(this, 388), cardH);
        var hx = Theme.S(this, 20) + Theme.S(this, 388) + Theme.S(this, 16);
        _historyCard.Bounds = new Rectangle(hx, top, Math.Max(Theme.S(this, 400), w - hx - Theme.S(this, 20)), cardH);
        LayoutHeader();
        LayoutFooter();
        LayoutConnectCard();
        LayoutHistoryCard();
        ResumeLayout(false);
    }

    private void LayoutHeader()
    {
        var w = _header.ClientSize.Width;
        _logo.Bounds = new Rectangle(Theme.S(this, 24), Theme.S(this, 19), Theme.S(this, 44), Theme.S(this, 44));
        _titleLabel.Location = new Point(Theme.S(this, 78), Theme.S(this, 10));
        _taglineLabel.Location = new Point(Theme.S(this, 80), Theme.S(this, 47));
        _privacyBadge.Location = new Point(_titleLabel.Right + Theme.S(this, 14), Theme.S(this, 20));
        _logsButton.Location = new Point(w - Theme.S(this, 20) - _logsButton.Width, Theme.S(this, 24));
        _settingsButton.Location = new Point(_logsButton.Left - Theme.S(this, 8) - _settingsButton.Width, Theme.S(this, 24));
        _langButton.Location = new Point(_settingsButton.Left - Theme.S(this, 8) - _langButton.Width, Theme.S(this, 24));
    }

    private void LayoutFooter()
    {
        var w = _footer.ClientSize.Width;
        var h = _footer.ClientSize.Height;
        _footerInfo.Location = new Point(Math.Max(Theme.S(this, 20), w - Theme.S(this, 20) - _footerInfo.Width), (h - _footerInfo.Height) / 2);
        _statusDot.Bounds = new Rectangle(Theme.S(this, 22), (h - Theme.S(this, 9)) / 2, Theme.S(this, 9), Theme.S(this, 9));
        var left = _statusDot.Right + Theme.S(this, 8);
        _statusLabel.Bounds = new Rectangle(left, 0, Math.Max(Theme.S(this, 100), _footerInfo.Left - Theme.S(this, 14) - left), h);
    }

    private void LayoutConnectCard()
    {
        var cw = _connectCard.ClientSize.Width;
        var ch = _connectCard.ClientSize.Height;
        var pad = Theme.S(this, 22);
        _connectTitle.Bounds = new Rectangle(pad, Theme.S(this, 16), cw - pad * 2, Theme.S(this, 30));
        _connectSubtitle.Bounds = new Rectangle(pad, Theme.S(this, 48), cw - pad * 2, Theme.S(this, 34));
        _addressLabel.Bounds = new Rectangle(pad, Theme.S(this, 88), cw - pad * 2, Theme.S(this, 18));

        _copyAddressButton.Height = Theme.S(this, 34);
        _copyAddressButton.Location = new Point(cw - pad - _copyAddressButton.Width, Theme.S(this, 110));
        _addressCombo.Bounds = new Rectangle(pad, Theme.S(this, 110), Math.Max(Theme.S(this, 100), _copyAddressButton.Left - Theme.S(this, 8) - pad), Theme.S(this, 34));

        var frameSize = Theme.S(this, 166);
        _qrFrame.Bounds = new Rectangle(pad, Theme.S(this, 150), frameSize, frameSize);
        var inner = Theme.S(this, 10);
        _qrBox.Bounds = new Rectangle(inner, inner, frameSize - inner * 2, frameSize - inner * 2);
        _qrPlaceholder.Bounds = new Rectangle(inner + Theme.S(this, 2), inner + Theme.S(this, 2), frameSize - inner * 2 - Theme.S(this, 4), frameSize - inner * 2 - Theme.S(this, 4));

        var rx = pad + frameSize + Theme.S(this, 14);
        var rw = Math.Max(Theme.S(this, 80), cw - pad - rx);
        _codeCaption.Bounds = new Rectangle(rx, Theme.S(this, 150), rw, Theme.S(this, 18));
        _codeValue.Bounds = new Rectangle(rx, Theme.S(this, 168), rw, Theme.S(this, 56));
        _codeHint.Bounds = new Rectangle(rx, Theme.S(this, 226), rw, Theme.S(this, 44));
        _refreshCodeButton.Location = new Point(rx, Theme.S(this, 274));

        _connectDivider.Bounds = new Rectangle(pad, Theme.S(this, 324), cw - pad * 2, Math.Max(1, Theme.S(this, 1)));
        _devicesCaption.Bounds = new Rectangle(pad, Theme.S(this, 334), cw - pad * 2, Theme.S(this, 20));
        var panelTop = Theme.S(this, 356);
        _devicesPanel.Bounds = new Rectangle(pad - Theme.S(this, 4), panelTop, cw - pad * 2 + Theme.S(this, 8), Math.Max(Theme.S(this, 40), ch - panelTop - Theme.S(this, 10)));
        _noDevicesLabel.Bounds = new Rectangle(pad, panelTop + Theme.S(this, 7), cw - pad * 2, Theme.S(this, 24));
        UpdateDeviceRowWidths();
    }

    private void LayoutHistoryCard()
    {
        var cw = _historyCard.ClientSize.Width;
        var ch = _historyCard.ClientSize.Height;
        var pad = Theme.S(this, 22);
        _historyTitle.Location = new Point(pad, Theme.S(this, 15));
        _historyCount.Location = new Point(_historyTitle.Right + Theme.S(this, 10), Theme.S(this, 25));
        _clearLink.Location = new Point(cw - pad - _clearLink.Width, Theme.S(this, 23));
        _syncButton.Location = new Point(_clearLink.Left - Theme.S(this, 14) - _syncButton.Width, Theme.S(this, 15));
        _historySubtitle.Bounds = new Rectangle(pad, Theme.S(this, 48), Math.Max(Theme.S(this, 100), cw - pad * 2), Theme.S(this, 22));
        var scrollBounds = new Rectangle(Theme.S(this, 12), Theme.S(this, 78), Math.Max(Theme.S(this, 100), cw - Theme.S(this, 24)), Math.Max(Theme.S(this, 60), ch - Theme.S(this, 78) - Theme.S(this, 10)));
        _historyScroll.Bounds = scrollBounds;
        _emptyState.Bounds = scrollBounds;
        UpdateCardWidths();
    }

    private void UpdateCardWidths()
    {
        if (!_uiReady || _historyScroll is null) return;
        var reserve = SystemInformation.VerticalScrollBarWidth + Theme.S(this, 8);
        var width = Math.Max(Theme.S(this, 220), _historyScroll.ClientSize.Width - _historyScroll.Padding.Horizontal - reserve - Theme.S(this, 4));
        foreach (var card in _cards)
        {
            if (!card.IsDisposed && card.Width != width) card.Width = width;
        }
    }

    private void UpdateDeviceRowWidths()
    {
        if (_devicesPanel is null) return;
        var width = Math.Max(Theme.S(this, 120), _devicesPanel.ClientSize.Width - SystemInformation.VerticalScrollBarWidth - Theme.S(this, 4));
        foreach (var row in _deviceRows)
        {
            if (!row.IsDisposed)
            {
                row.Width = width;
                row.Height = Theme.S(this, 42);
            }
        }
    }

    // --------------------------------------------------------------------- localization

    private void ApplyLocalization()
    {
        _updatingLanguage = true;
        try
        {
            Text = L10n.T("windows.window_title");
            _titleLabel.Text = L10n.T("app.name");
            _taglineLabel.Text = L10n.T("windows.tagline");
            _privacyBadge.SetPill(L10n.T("windows.privacy_badge"), Color.FromArgb(35, 55, 94), Color.FromArgb(204, 224, 255), Color.FromArgb(45, 212, 191));
            _privacyBadge.Location = new Point(_titleLabel.Right + Theme.S(this, 14), Theme.S(this, 20));
            var currentLanguage = L10n.Languages.FirstOrDefault(l => l.Code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase));
            _langButton.Text = (currentLanguage?.Name ?? L10n.CurrentLanguage) + " ▾";
            _langButton.FitWidth();
            _settingsButton.Text = L10n.T("windows.connect.open_settings");
            _settingsButton.FitWidth();
            _logsButton.Text = L10n.T("windows.logs.title");
            _logsButton.FitWidth();
            _toolTip.SetToolTip(_langButton, L10n.T("windows.settings.language"));
            _toolTip.SetToolTip(_settingsButton, L10n.T("windows.settings.title"));
            _toolTip.SetToolTip(_logsButton, L10n.T("windows.logs.dialog_title"));
            _langButton.AccessibleName = L10n.T("windows.settings.language");
            _settingsButton.AccessibleName = L10n.T("windows.settings.title");
            _logsButton.AccessibleName = L10n.T("windows.logs.title");

            _connectTitle.Text = L10n.T("windows.connect.title");
            _connectSubtitle.Text = L10n.T("windows.connect.subtitle");
            _addressLabel.Text = L10n.T("windows.connect.address_selector");
            _copyAddressButton.Text = L10n.T("windows.connect.copy_address");
            _copyAddressButton.FitWidth();
            _codeCaption.Text = L10n.T("windows.connect.code_label");
            _codeHint.Text = L10n.T("windows.connect.code_hint");
            _refreshCodeButton.Text = L10n.T("windows.connect.refresh_code");
            _refreshCodeButton.FitWidth();
            _devicesCaption.Text = L10n.T("windows.connect.devices");
            _noDevicesLabel.Text = L10n.T("windows.connect.no_devices");
            _toolTip.SetToolTip(_copyAddressButton, L10n.T("windows.connect.address_hint"));
            _toolTip.SetToolTip(_refreshCodeButton, L10n.T("windows.connect.code_hint"));
            _toolTip.SetToolTip(_qrBox, L10n.T("windows.connect.qr_alt"));

            _historyTitle.Text = L10n.T("windows.history.title");
            _historySubtitle.Text = L10n.T("windows.history.subtitle");
            _syncButton.Text = L10n.T("windows.history.send_current");
            _syncButton.FitWidth();
            _clearLink.Text = L10n.T("windows.history.clear");
            _emptyState.Title = L10n.T("windows.history.empty_title");
            _emptyState.Body = L10n.T("windows.history.empty_body");
            _emptyState.Invalidate();
            _toolTip.SetToolTip(_syncButton, L10n.T("windows.history.send_current"));
            _toolTip.SetToolTip(_clearLink, L10n.T("windows.history.clear"));
            _footerInfo.Text = $"{L10n.T("windows.footer.data_local")} · {L10n.F("windows.footer.version", ClipServer.AppVersion)}";
            _devicesSignature = "";
            BuildTrayMenu();
            LayoutAll();
            ReloadHistory();
            if (_overrideKey is not null) RenderOverrideStatus(); else UpdateDefaultStatus();
        }
        finally
        {
            _updatingLanguage = false;
        }
    }

    private void CycleLanguage()
    {
        if (_updatingLanguage || L10n.Languages.Count == 0) return;
        var index = 0;
        for (var i = 0; i < L10n.Languages.Count; i++)
        {
            if (L10n.Languages[i].Code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase))
            {
                index = i;
                break;
            }
        }
        var next = L10n.Languages[(index + 1) % L10n.Languages.Count];
        _settingsStore.Current.Language = next.Code;
        _settingsStore.SaveCurrent();
        L10n.SetLanguage(next.Code);
        Logs.App.Info($"language switched to {next.Code}");
        ApplyLocalization();
        RefreshConnectionUi();
        ShowStatus("windows.settings.saved", Array.Empty<object?>(), false, 1900);
    }

    // --------------------------------------------------------------------- status bar

    private void ShowStatus(string key, object?[]? args = null, bool isError = false, int holdMs = 4000)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(() => ShowStatus(key, args, isError, holdMs))); } catch { /* shutting down */ }
            return;
        }
        _overrideKey = key;
        _overrideArgs = args ?? Array.Empty<object?>();
        _overrideIsError = isError;
        _overrideUntil = Environment.TickCount64 + holdMs;
        RenderOverrideStatus();
    }

    private void RenderOverrideStatus()
    {
        if (_overrideKey is null) return;
        var text = L10n.F(_overrideKey, _overrideArgs);
        ApplyStatusVisual(text, _overrideIsError ? Theme.Danger : Theme.Text, _overrideIsError ? Theme.Danger : Theme.Accent);
    }

    private void UpdateDefaultStatus()
    {
        if (_overrideKey is not null) return;
        string text;
        Color dot;
        Color color = Theme.TextSecondary;
        if (_startingServer)
        {
            text = L10n.T("windows.status.starting");
            dot = Theme.GrayDot;
        }
        else if (!_serverRunning)
        {
            text = L10n.T("windows.status.service_down");
            dot = Theme.Danger;
            color = Theme.Danger;
        }
        else if (_onlineCount > 0)
        {
            text = _onlineCount == 1
                ? L10n.T("windows.status.connected_one")
                : L10n.F("windows.status.connected_many", _onlineCount.ToString("N0", CultureInfo.CurrentCulture));
            dot = Theme.Teal;
        }
        else
        {
            text = L10n.T("windows.status.listening");
            dot = Theme.GrayDot;
        }
        ApplyStatusVisual(text, color, dot);
    }

    private void ApplyStatusVisual(string text, Color textColor, Color dotColor)
    {
        if (IsDisposed) return;
        if (_statusLabel.Text != text) _statusLabel.Text = text;
        if (_statusLabel.ForeColor != textColor) _statusLabel.ForeColor = textColor;
        if (_statusDot.DotColor != dotColor) _statusDot.DotColor = dotColor;
        if (_statusLabel.AccessibleName != text) _statusLabel.AccessibleName = text;
    }

    // --------------------------------------------------------------------- server lifecycle

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        try
        {
            var nonClientW = Width - ClientSize.Width;
            var nonClientH = Height - ClientSize.Height;
            MinimumSize = new Size(Theme.S(this, 1040) + nonClientW, Theme.S(this, 590) + nonClientH);
        }
        catch
        {
            // DPI/non-client metrics are best effort.
        }
        Logs.App.Info($"main window loaded; dataDir={_paths.DataDir}; port={_settingsStore.Current.Port}; version={ClipServer.AppVersion}");
        _timer.Start();
        _ = StartServerAsync();
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        if (!_options.Minimized)
        {
            Opacity = 1;
            Activate();
        }
        var initialIntegrity = TraySupport.Query();
        Logs.App.Info($"tray integrity at startup: {initialIntegrity.Summary}");

        // The native tray host is created after the form is shown and the message loop has started.
        // Registration is confirmed with Shell_NotifyIconGetRect; only a confirmed icon allows
        // hiding to the tray or offering minimize-to-tray in the close dialog.
        _trayInitTimer = new System.Windows.Forms.Timer { Interval = 350 };
        _trayInitTimer.Tick += (_, _) =>
        {
            _trayInitTimer?.Stop();
            _trayInitTimer?.Dispose();
            _trayInitTimer = null;
            var trayConfirmed = false;
            var trayState = "NotAttempted";
            bool? nimAddReturned = null;
            var getRectHr = 0;
            try
            {
                if (_trayHost is null) BuildTray();
                trayConfirmed = _trayHost?.IsConfirmed == true;
                trayState = _trayHost?.State ?? "Failed";
                nimAddReturned = _trayHost?.LastAddReturned;
                getRectHr = _trayHost?.LastHResult ?? 0;
            }
            catch (Exception ex)
            {
                Logs.App.Error($"tray icon setup failed: {ex.GetType().Name}: {ex.Message}");
                trayState = "Exception";
                try
                {
                    _trayHost?.Dispose();
                    _trayHost = null;
                    _trayMenu?.Dispose();
                    _trayMenu = null;
                }
                catch
                {
                    // Best effort; fall back to a taskbar entry when no tray icon is confirmed.
                }
            }

            Logs.App.Info($"tray initialization finished: objectCreated={_trayHost is not null}; systemRegistration={trayState}; nimAddReturned={nimAddReturned}; getRectHr=0x{getRectHr:X8}; userVisibility=unverified");
            var integrity = TraySupport.Query();
            Logs.App.Info($"tray integrity after init: {integrity.Summary}");

            if (_options.Minimized)
            {
                if (trayConfirmed)
                {
                    Logs.App.Info("starting minimized: tray registration confirmed; hiding to tray");
                    HideToTray(showBalloon: false);
                }
                else
                {
                    // Registration failed or could not be confirmed: keep a taskbar button so
                    // --minimized / autostart can never strand the window behind a missing icon.
                    Logs.App.Info("starting minimized: tray registration not confirmed; keeping a taskbar button (recoverable)");
                    Opacity = 1;
                    ShowInTaskbar = true;
                    WindowState = FormWindowState.Minimized;
                    if (!Visible) Show();
                }
            }

            if (!trayConfirmed)
            {
                Logs.App.Warn("tray registration is not confirmed; keeping taskbar entry and close-to-taskbar option available");
                ShowStatus("windows.status.tray_unavailable", Array.Empty<object?>(), false, 12000);
            }
            else if (!integrity.PermissionSufficient)
            {
                Logs.App.Warn("tray registration reported confirmed although integrity query is below/unknown; keeping diagnostics visible");
            }
        };
        _trayInitTimer.Start();
    }

    private async Task StartServerAsync()
    {
        _startingServer = true;
        UpdateDefaultStatus();
        try
        {
            await _server.StartAsync(_settingsStore.Current.Port);
            _serverRunning = true;
            _shownCode = "";
            _qrKey = "";
            Logs.App.Info($"LAN service listening on port {_settingsStore.Current.Port}");
        }
        catch (Exception ex)
        {
            _serverRunning = false;
            Logs.App.Error($"LAN service failed to start on port {_settingsStore.Current.Port}: {ex.GetType().Name}: {ex.Message}");
            var portInUse = IsPortInUse(ex);
            var message = portInUse
                ? L10n.F("windows.error.port_in_use", _settingsStore.Current.Port)
                : L10n.F("windows.error.server_start", ex.Message);
            try
            {
                if (!_options.Minimized)
                {
                    BeginInvoke(new Action(() =>
                    {
                        if (IsDisposed) return;
                        if (Visible) AppDialog.ShowInfo(this, L10n.T("windows.error.title"), message);
                        else _trayHost?.ShowBalloon(L10n.T("windows.error.title"), message, ToolTipIcon.Error);
                    }));
                }
                else
                {
                    _trayHost?.ShowBalloon(L10n.T("windows.error.title"), message, ToolTipIcon.Error);
                }
            }
            catch
            {
                // Notification is best effort; the status bar and logs still show the failure.
            }
        }
        finally
        {
            _startingServer = false;
            _shownCode = "";
            _qrKey = "";
            RefreshConnectionUi();
            UpdateDefaultStatus();
        }
    }

    private static bool IsPortInUse(Exception ex)
    {
        for (Exception? current = ex; current is not null; current = current.InnerException)
        {
            if (current.GetType().Name.Contains("AddressInUse", StringComparison.OrdinalIgnoreCase)) return true;
            if (current is SocketException socket && socket.SocketErrorCode == SocketError.AddressAlreadyInUse) return true;
            if (current.Message.Contains("address already in use", StringComparison.OrdinalIgnoreCase) ||
                current.Message.Contains("通常每个套接字地址", StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }
        return false;
    }

    // --------------------------------------------------------------------- refresh logic

    private void OnTimerTick(object? sender, EventArgs e)
    {
        if (IsDisposed) return;
        var now = Environment.TickCount64;
        if (_lastTickAt > 0 && now - _lastTickAt > 1500)
        {
            Logs.App.Warn($"UI timer stalled for {now - _lastTickAt}ms");
        }
        _lastTickAt = now;
        _tickCount++;
        if (_overrideKey is not null && Environment.TickCount64 >= _overrideUntil)
        {
            _overrideKey = null;
            _overrideArgs = Array.Empty<object?>();
            _overrideIsError = false;
            UpdateDefaultStatus();
        }
        RefreshConnectionUi();
    }

    private void RefreshConnectionUi()
    {
        if (IsDisposed || !_uiReady) return;
        if (_addressesDirty || _tickCount % 4 == 0)
        {
            // Enumerating network interfaces can take hundreds of milliseconds (61 adapters on
            // this machine, plus Wi-Fi Direct/hotspot churn). Never do it on the UI thread.
            RequestAddressRefresh();
        }

        var views = _devices.GetViews(TimeSpan.FromSeconds(35));
        if (!_serverRunning)
        {
            views = views.Select(v => v with { IsOnline = false }).ToList();
        }
        _onlineCount = views.Count(v => v.IsOnline);
        var signature = string.Join("|", views.Select(v => $"{v.Id}:{v.IsOnline}:{v.LastSeenAt}:{v.Name}")) + "|" + L10n.CurrentLanguage;
        if (signature != _devicesSignature)
        {
            _devicesSignature = signature;
            RebuildDevices(views);
        }
        _noDevicesLabel.Visible = views.Count == 0;
        _devicesPanel.Visible = views.Count > 0;

        if (_serverRunning)
        {
            var snapshot = _pairing.GetSnapshot();
            if (_shownCode != snapshot.Code)
            {
                _shownCode = snapshot.Code;
                _qrKey = "";
            }
            var formattedCode = FormatPairingCode(_shownCode);
            if (_codeValue.Text != formattedCode) _codeValue.Text = formattedCode;
        }
        else
        {
            _shownCode = "";
            _codeValue.Text = "— — —";
            _qrKey = "";
        }

        UpdateQrState();
        _refreshCodeButton.Enabled = _serverRunning;
        _copyAddressButton.Enabled = _serverRunning && _selectedHost is not null;
        _addressCombo.Enabled = _serverRunning && _addressCombo.Items.Count > 0;
        if (_overrideKey is not null) RenderOverrideStatus(); else UpdateDefaultStatus();
    }

    private static string FormatPairingCode(string code)
    {
        return code.Length == 6 ? code[..3] + " " + code[3..] : code;
    }

    /// <summary>Starts a background network-interface enumeration; results are applied on the UI thread.</summary>
    private void RequestAddressRefresh()
    {
        if (IsDisposed || _addressRefreshInFlight) return;
        var now = Environment.TickCount64;
        // Throttle bursts of NetworkAddressChanged events; the first refresh always runs.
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
                BeginInvoke(new Action(() => ApplyAddresses(list)));
            }
            catch
            {
                _addressRefreshInFlight = false;
                // The app may be shutting down.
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
            : !string.IsNullOrWhiteSpace(_settingsStore.Current.SelectedHost) && list.Any(a => a.Address == _settingsStore.Current.SelectedHost)
                ? _settingsStore.Current.SelectedHost
                : list.FirstOrDefault()?.Address;
        var signature = string.Join(",", list.Select(a => a.Address + "=" + a.AdapterName)) + "|" + desired + "|" + list.Count;
        _selectedHost = desired;
        if (signature == _addressesSignature && _addressCombo.Items.Count == list.Count)
        {
            UpdateAddressTooltip(list);
            return;
        }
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
        _addressCombo.Enabled = _serverRunning && list.Count > 0;
        _copyAddressButton.Enabled = _serverRunning && desired is not null;
        UpdateAddressTooltip(list);
        if (!string.Equals(_settingsStore.Current.SelectedHost, desired, StringComparison.Ordinal))
        {
            _settingsStore.Current.SelectedHost = desired;
            _settingsStore.SaveCurrent();
        }
        _qrKey = "";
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
        _settingsStore.Current.SelectedHost = host;
        _settingsStore.SaveCurrent();
        _qrKey = "";
        UpdateAddressTooltip(_addressList);
        RefreshConnectionUi();
    }

    private void AddressCombo_DrawItem(object? sender, DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= _addressCombo.Items.Count) return;
        var text = _addressCombo.Items[e.Index]?.ToString() ?? "";
        var selected = (e.State & DrawItemState.Selected) != 0;
        using (var brush = new SolidBrush(selected ? Theme.AccentSoft : Theme.Surface))
        {
            e.Graphics.FillRectangle(brush, e.Bounds);
        }
        TextRenderer.DrawText(e.Graphics, text, _addressCombo.Font,
            new Rectangle(e.Bounds.X + Theme.S(this, 8), e.Bounds.Y, Math.Max(1, e.Bounds.Width - Theme.S(this, 12)), e.Bounds.Height),
            Theme.Text, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }

    private void UpdateQrState()
    {
        var canShow = _serverRunning && _selectedHost is not null && _shownCode.Length == 6;
        if (!canShow)
        {
            _qrBox.Visible = false;
            _qrPlaceholder.Visible = true;
            _qrPlaceholder.Text = !_serverRunning
                ? L10n.T("windows.connect.server_down")
                : L10n.T("windows.connect.no_network");
            _qrKey = "";
            return;
        }
        var key = $"{_selectedHost}|{_settingsStore.Current.Port}|{_shownCode}|{_settingsStore.Current.ServerName}|{L10n.CurrentLanguage}";
        if (key != _qrKey || _qrData is null)
        {
            _qrKey = key;
            GenerateQr(key, _selectedHost!, _settingsStore.Current.Port, _shownCode, _settingsStore.Current.ServerName);
        }
        else
        {
            _qrBox.Visible = true;
            _qrPlaceholder.Visible = false;
        }
    }

    private void GenerateQr(string key, string host, int port, string code, string serverName)
    {
        try
        {
            var payload = $"lanclip://pair?host={Uri.EscapeDataString(host)}&port={port.ToString(CultureInfo.InvariantCulture)}&code={code}&name={Uri.EscapeDataString(serverName)}";
            var data = QRCodeGenerator.GenerateQrCode(payload, QRCodeGenerator.ECCLevel.M);
            _qrData?.Dispose();
            _qrData = data;
            _qrBox.Visible = true;
            _qrPlaceholder.Visible = false;
            _qrBox.Invalidate();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"QR generation failed: {ex.GetType().Name}: {ex.Message}");
            _qrData?.Dispose();
            _qrData = null;
            _qrBox.Visible = false;
            _qrPlaceholder.Visible = true;
            _qrPlaceholder.Text = L10n.T("windows.connect.qr_error");
        }
    }

    private void QrBox_Paint(object? sender, PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(Color.White);
        if (_qrData is null) return;
        var matrix = _qrData.ModuleMatrix;
        var n = matrix.Count;
        if (n <= 0) return;
        static bool RowQuiet(System.Collections.BitArray row)
        {
            for (var i = 0; i < row.Length; i++)
            {
                if (row[i]) return false;
            }
            return true;
        }
        static bool ColQuiet(System.Collections.Generic.List<System.Collections.BitArray> rows, int col)
        {
            foreach (var row in rows)
            {
                if (row[col]) return false;
            }
            return true;
        }
        var hasQuietZone = RowQuiet(matrix[0]) && RowQuiet(matrix[n - 1]) && ColQuiet(matrix, 0) && ColQuiet(matrix, n - 1);
        var quiet = hasQuietZone ? 0 : 4;
        var total = n + quiet * 2;
        var target = Math.Max(1, Math.Min(_qrBox.ClientSize.Width, _qrBox.ClientSize.Height) - Theme.S(this, 6));
        var module = Math.Max(1, target / total);
        var size = module * total;
        var offsetX = (_qrBox.ClientSize.Width - size) / 2;
        var offsetY = (_qrBox.ClientSize.Height - size) / 2;
        using var dark = new SolidBrush(Color.FromArgb(15, 23, 42));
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

    private void RebuildDevices(List<DeviceView> views)
    {
        _devicesPanel.SuspendLayout();
        try
        {
            foreach (var row in _deviceRows) row.Dispose();
            _deviceRows.Clear();
            _devicesPanel.Controls.Clear();
            foreach (var view in views)
            {
                var row = new DeviceRow(view) { Margin = new Padding(0, 0, 0, Theme.S(this, 6)) };
                _deviceRows.Add(row);
                _devicesPanel.Controls.Add(row);
            }
        }
        finally
        {
            _devicesPanel.ResumeLayout(true);
        }
        UpdateDeviceRowWidths();
    }

    private void RefreshPairingCode()
    {
        if (!_serverRunning) return;
        var snapshot = _pairing.RefreshCode();
        _shownCode = snapshot.Code;
        _qrKey = "";
        Logs.App.Info("pairing code refreshed from UI (code not logged)");
        RefreshConnectionUi();
    }

    // --------------------------------------------------------------------- clipboard & history

    private void OnClipAdded(Clip clip)
    {
        if (IsDisposed || !IsHandleCreated) return;
        try
        {
            BeginInvoke(new Action(() => HandleClipAddedOnUi(clip)));
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"ClipAdded marshal: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private void HandleClipAddedOnUi(Clip clip)
    {
        if (IsDisposed) return;
        ReloadHistory();
        var kind = L10n.T(clip.Kind == ClipKinds.Image ? "common.image" : "common.text");
        if (clip.Source == ClipSources.Phone)
        {
            var name = string.IsNullOrWhiteSpace(clip.SourceName) ? L10n.T("common.unknown") : clip.SourceName;
            ShowStatus("windows.status.clip_from_phone", new object?[] { name, kind }, false, 5000);
            if (!Visible) _trayHost?.ShowBalloon(L10n.T("app.name"), L10n.F("windows.status.clip_from_phone", name, kind), ToolTipIcon.Info);
        }
        else
        {
            if (_onlineCount > 0)
            {
                ShowStatus("windows.status.clip_from_pc", new object?[] { kind }, false, 3500);
                if (!Visible) _trayHost?.ShowBalloon(L10n.T("app.name"), L10n.F("windows.status.clip_from_pc", kind), ToolTipIcon.Info);
            }
            else
            {
                ShowStatus("windows.status.clip_saved_only", new object?[] { kind }, false, 3500);
            }
        }
    }

    private void OnHistoryCleared()
    {
        if (IsDisposed || !IsHandleCreated) return;
        try
        {
            if (InvokeRequired) BeginInvoke(new Action(ReloadHistory));
            else ReloadHistory();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"history cleared refresh: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private void OnPersistenceError(string message)
    {
        ShowStatus("windows.error.save_failed", new object?[] { Logs.SingleLine(message, 120) }, true, 8000);
    }

    private void OnClipboardNotice(ClipboardNotice notice)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(() => OnClipboardNotice(notice))); } catch { /* shutting down */ }
            return;
        }
        ShowStatus(notice.Key, notice.Args, notice.IsError, notice.IsError ? 7500 : 4500);
        if (notice.IsError && !Visible)
        {
            try { _trayHost?.ShowBalloon(L10n.T("app.name"), L10n.F(notice.Key, notice.Args), ToolTipIcon.Warning); } catch { /* best effort */ }
        }
    }

    private void ReloadHistory()
    {
        if (!_uiReady || IsDisposed) return;
        var clips = _history.GetAll();
        _historyScroll.SuspendLayout();
        try
        {
            foreach (var card in _cards)
            {
                _historyScroll.Controls.Remove(card);
                card.Dispose();
            }
            _cards.Clear();
            _historyScroll.Controls.Clear();
            for (var i = clips.Count - 1; i >= 0; i--)
            {
                var clip = clips[i];
                string? mediaPath = null;
                if (clip.IsImage) _history.TryGetMedia(clip.Id, out mediaPath, out _);
                var card = new ClipCard(clip, mediaPath, OnClipCopyRequested)
                {
                    Margin = new Padding(0, 0, 0, Theme.S(this, 10)),
                };
                card.SetLocalizedAccessibility();
                _cards.Add(card);
                _historyScroll.Controls.Add(card);
                card.Height = Theme.S(card, clip.IsImage ? 132 : 108);
            }
        }
        finally
        {
            _historyScroll.ResumeLayout(true);
        }
        var hasClips = clips.Count > 0;
        _emptyState.Visible = !hasClips;
        _historyScroll.Visible = hasClips;
        _emptyState.Title = L10n.T("windows.history.empty_title");
        _emptyState.Body = L10n.T("windows.history.empty_body");
        _emptyState.Invalidate();
        _historyCount.Text = hasClips ? L10n.F("windows.history.count", clips.Count.ToString("N0", CultureInfo.CurrentCulture)) : "";
        _historyCount.Visible = hasClips;
        _clearLink.Visible = hasClips;
        UpdateCardWidths();
        LayoutHistoryCard();
        _historyScroll.AutoScrollPosition = Point.Empty;
    }

    private void OnClipCopyRequested(Clip clip)
    {
        if (_clipboard.ApplyClipFromHistory(clip))
        {
            ShowStatus("windows.status.copied_history", Array.Empty<object?>(), false, 3500);
        }
    }

    private void CopyAddress()
    {
        if (_selectedHost is null || !_serverRunning) return;
        var text = $"{_selectedHost}:{_settingsStore.Current.Port}";
        if (_clipboard.CopyUiText(text))
        {
            ShowStatus("windows.connect.address_copied", Array.Empty<object?>(), false, 3500);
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
            ShowStatus("windows.error.clipboard_write", new object?[] { "" }, true, 5000);
        }
    }

    private void ClearHistory()
    {
        if (_history.GetAll().Count == 0) return;
        var confirmed = AppDialog.Confirm(this,
            L10n.T("windows.history.clear_confirm_title"),
            L10n.T("windows.history.clear_confirm_body"),
            "windows.history.clear",
            "common.cancel");
        if (!confirmed) return;
        if (_history.Clear())
        {
            ShowStatus("windows.status.cleared", Array.Empty<object?>(), false, 3000);
        }
        else
        {
            ShowStatus("windows.error.copy_failed", Array.Empty<object?>(), true, 6000);
        }
    }

    // --------------------------------------------------------------------- dialogs & settings

    private void OpenSettingsDialog()
    {
        if (!Visible) ShowFromTray();
        using var dialog = new SettingsDialog(_settingsStore.Current.Clone(), _paths, ApplySettingsAsync);
        dialog.ShowDialog(this);
        if (dialog.ExitRequested)
        {
            ExitApplication();
        }
    }

    private void OpenLogsDialog()
    {
        if (!Visible) ShowFromTray();
        using var dialog = new LogsDialog(_paths);
        dialog.ShowDialog(this);
    }

    private async Task<(bool ok, string? error)> ApplySettingsAsync(AppSettings draft)
    {
        var old = _settingsStore.Current.Clone();
        var autostartChanged = draft.AutoStart != old.AutoStart;
        if (autostartChanged)
        {
            try
            {
                AutoStart.SetEnabled(draft.AutoStart);
            }
            catch (Exception ex)
            {
                Logs.App.Error($"autostart update failed: {ex.GetType().Name}: {ex.Message}");
                return (false, L10n.F("windows.settings.autostart_failed", ex.Message));
            }
        }

        var portChanged = draft.Port != old.Port;
        if (portChanged)
        {
            _serverRunning = false;
            await _server.StopAsync();
            try
            {
                await _server.StartAsync(draft.Port);
                _serverRunning = true;
                Logs.App.Info($"port changed: {old.Port} -> {draft.Port}; LAN service restarted");
            }
            catch (Exception ex)
            {
                _serverRunning = false;
                Logs.App.Error($"port change to {draft.Port} failed: {ex.GetType().Name}: {ex.Message}");
                var error = IsPortInUse(ex)
                    ? L10n.F("windows.error.port_in_use", draft.Port)
                    : L10n.F("windows.settings.restart_failed", ex.Message);
                try
                {
                    await _server.StartAsync(old.Port);
                    _serverRunning = true;
                    Logs.App.Info($"restored LAN service on old port {old.Port}");
                }
                catch (Exception revert)
                {
                    _serverRunning = false;
                    Logs.App.Error($"could not restore old port {old.Port}: {revert.GetType().Name}: {revert.Message}");
                }
                if (autostartChanged)
                {
                    try { AutoStart.SetEnabled(old.AutoStart); } catch { /* best effort */ }
                }
                _shownCode = "";
                _qrKey = "";
                RefreshConnectionUi();
                return (false, error);
            }
        }

        var languageChanged = !string.Equals(draft.Language, L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase);
        _settingsStore.Save(draft);
        if (languageChanged) L10n.SetLanguage(draft.Language);
        Logs.App.Info($"settings applied: port={draft.Port} language={draft.Language} autostart={draft.AutoStart} nameChanged={draft.ServerName != old.ServerName}");
        _shownCode = "";
        _qrKey = "";
        ApplyLocalization();
        RefreshConnectionUi();
        ShowStatus(portChanged ? "windows.settings.port_changed" : "windows.settings.saved", Array.Empty<object?>(), false, 4500);
        return (true, null);
    }

    // --------------------------------------------------------------------- tray / lifecycle

    private void ShowFromTray(bool fromActivation = false)
    {
        if (IsDisposed) return;
        try
        {
            if (!Visible) Show();
            ShowInTaskbar = true;
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            Opacity = 1;
            if (fromActivation)
            {
                // The second launch called AllowSetForegroundWindow; a brief topmost toggle makes sure
                // the restored window actually comes to the front instead of only flashing in the taskbar.
                TopMost = true;
                TopMost = false;
            }
            Activate();
            BringToFront();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"show window failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private void HideToTray(bool showBalloon)
    {
        if (_trayHost?.IsConfirmed != true)
        {
            // Never hide without an actual, shell-confirmed icon; restore a recoverable window.
            Logs.App.Warn("refusing to hide window: tray registration is not confirmed; showing main window instead");
            ShowFromTray();
            return;
        }
        Hide();
        ShowInTaskbar = false;
        Logs.App.Info("window hidden to tray");
        if (showBalloon && !_balloonShown)
        {
            _balloonShown = true;
            try
            {
                _trayHost?.ShowBalloon(L10n.T("windows.tray.balloon_title"), L10n.T("windows.tray.balloon_text"), ToolTipIcon.Info);
            }
            catch
            {
                // Balloon is optional.
            }
        }
    }

    private void ExitApplication()
    {
        _exiting = true;
        Close();
    }

    private enum CloseDecision
    {
        Cancel,
        MinimizeToTray,
        MinimizeToTaskbar,
        Exit,
    }

    private CloseDecision PromptCloseDecision()
    {
        // Closing from the taskbar while minimized should still show a visible prompt.
        if (!Visible || WindowState == FormWindowState.Minimized)
        {
            ShowInTaskbar = true;
            WindowState = FormWindowState.Normal;
            Show();
            Activate();
        }

        // Minimize-to-tray is offered only when the shell-confirmed registration exists; a
        // permission comparison or a non-null object is not enough.
        var trayOptionAvailable = _trayHost?.IsConfirmed == true;
        var integrity = TraySupport.Query();
        Logs.App.Info($"close prompt: trayOptionAvailable={trayOptionAvailable}; trayState={_trayHost?.State ?? "none"}; nimAddReturned={_trayHost?.LastAddReturned}; getRectHr=0x{_trayHost?.LastHResult ?? 0:X8}; integrity={integrity.Summary}");
        if (trayOptionAvailable)
        {
            // "Minimize to taskbar" is the default and always leaves a visible taskbar entry.
            // "Minimize to tray" is offered too, but Windows registration cannot be confirmed by
            // WinForms; a second launch restores the window in any case.
            var index = ChoiceDialog.Show(
                this,
                L10n.T("windows.close.title"),
                L10n.T("windows.close.body_tray"),
                new[]
                {
                    L10n.T("windows.close.minimize_taskbar"),
                    L10n.T("windows.close.minimize_tray"),
                    L10n.T("windows.close.exit"),
                    L10n.T("windows.close.cancel"),
                },
                defaultIndex: 0,
                cancelIndex: 3);
            return index switch
            {
                0 => CloseDecision.MinimizeToTaskbar,
                1 => CloseDecision.MinimizeToTray,
                2 => CloseDecision.Exit,
                _ => CloseDecision.Cancel,
            };
        }

        var choice = ChoiceDialog.Show(
            this,
            L10n.T("windows.close.title"),
            L10n.T("windows.close.body_no_tray"),
            new[]
            {
                L10n.T("windows.close.minimize_taskbar"),
                L10n.T("windows.close.exit"),
                L10n.T("windows.close.cancel"),
            },
            defaultIndex: 0,
            cancelIndex: 2);
        return choice switch
        {
            0 => CloseDecision.MinimizeToTaskbar,
            1 => CloseDecision.Exit,
            _ => CloseDecision.Cancel,
        };
    }

    private void MinimizeToTaskbar()
    {
        ShowInTaskbar = true;
        WindowState = FormWindowState.Minimized;
        Logs.App.Info("close prompt: user chose minimize to taskbar");
        ShowStatus("windows.status.tray_minimized", Array.Empty<object?>(), false, 15000);
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        Logs.App.Info($"form closing requested: reason={e.CloseReason}, exiting={_exiting}");
        if (e.CloseReason == CloseReason.UserClosing && !_exiting)
        {
            // Cancel the close first and ask afterwards on the normal message loop. Showing a
            // modal choice dialog from inside FormClosing can make WinForms finish the close before
            // the user answers, which looked like "X silently closes the app".
            e.Cancel = true;
            if (_closePromptOpen) return;
            _closePromptOpen = true;
            try
            {
                BeginInvoke(new Action(HandleClosePrompt));
            }
            catch
            {
                _closePromptOpen = false;
            }
            return;
        }
        _timer.Stop();
        base.OnFormClosing(e);
    }

    private void HandleClosePrompt()
    {
        try
        {
            if (IsDisposed || _exiting) return;
            var decision = PromptCloseDecision();
            switch (decision)
            {
                case CloseDecision.Exit:
                    Logs.App.Info("close prompt: user chose exit");
                    _exiting = true;
                    Close();
                    break;
                case CloseDecision.MinimizeToTray:
                    Logs.App.Info("close prompt: user chose minimize to tray");
                    HideToTray(showBalloon: true);
                    break;
                case CloseDecision.MinimizeToTaskbar:
                    MinimizeToTaskbar();
                    break;
                default:
                    Logs.App.Info("close prompt: cancelled");
                    break;
            }
        }
        finally
        {
            _closePromptOpen = false;
        }
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        Logs.App.Info("main window closed; cleaning up services");
        _uiReady = false;
        _timer.Stop();
        _timer.Dispose();
        try
        {
            _trayInitTimer?.Stop();
            _trayInitTimer?.Dispose();
            _trayInitTimer = null;
        }
        catch
        {
            // Best effort.
        }
        NetworkChange.NetworkAddressChanged -= OnNetworkChanged;
        _history.ClipAdded -= OnClipAdded;
        _history.Cleared -= OnHistoryCleared;
        _history.PersistenceError -= OnPersistenceError;
        _clipboard.Notice -= OnClipboardNotice;
        _clipboard.Dispose();
        try
        {
            _showWait?.Unregister(null);
            _showWait = null;
        }
        catch
        {
            // Best effort.
        }
        try { _qrData?.Dispose(); } catch { /* ignore */ }
        _qrData = null;
        try
        {
            _trayHost?.Dispose();
            _trayHost = null;
            _trayMenu?.Dispose();
            _trayMenu = null;
            _trayIcon.Dispose();
            _formIcon.Dispose();
            _toolTip.Dispose();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"tray cleanup: {ex.GetType().Name}: {ex.Message}");
        }
        try
        {
            // Never block the UI thread indefinitely on Kestrel graceful shutdown: an old phone
            // long-poll connection could keep StopAsync waiting for minutes (the window stayed as a
            // hidden zombie process, holding the single-instance mutex). Wait briefly, then exit.
            var stopTask = Task.Run(() => _server.StopAsync());
            if (!stopTask.Wait(TimeSpan.FromMilliseconds(1000)))
            {
                Logs.App.Warn("server shutdown did not finish within 1000ms; continuing exit without waiting for open connections");
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"server shutdown: {ex.GetType().Name}: {ex.Message}");
        }
        try { _devices.Save(); } catch { /* best effort */ }
        Logs.App.Info("LanClip exit");
        base.OnFormClosed(e);
        // Make sure the WinForms message loop terminates on the close path (normal quit, tray
        // unavailable exit, or elevated restart). Program.Main then finishes cleanup and exits.
        Application.ExitThread();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        try
        {
            var ok = AddClipboardFormatListener(Handle);
            Logs.Clipboard.Info($"clipboard format listener registered={ok} lastError={Marshal.GetLastWin32Error()}");
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Error($"AddClipboardFormatListener failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    protected override void OnHandleDestroyed(EventArgs e)
    {
        try
        {
            if (!RecreatingHandle)
            {
                RemoveClipboardFormatListener(Handle);
                Logs.Clipboard.Info("clipboard format listener removed");
                _trayHost?.Dispose();
                Logs.App.Info("tray icon removed on handle destroy");
            }
        }
        catch (Exception ex)
        {
            Logs.Clipboard.Warn($"RemoveClipboardFormatListener failed: {ex.GetType().Name}: {ex.Message}");
        }
        base.OnHandleDestroyed(e);
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WmClipboardUpdate && !IsDisposed)
        {
            try
            {
                _clipboard?.OnClipboardUpdate();
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Exception("clipboard update dispatch failed", ex);
            }
        }
        if (TaskbarCreatedMessage != 0 && m.Msg == TaskbarCreatedMessage && _uiReady && !IsDisposed)
        {
            Logs.App.Info("taskbar recreated (Explorer restarted); re-registering tray icon");
            // Run the Shell_NotifyIcon re-registration after returning from WndProc (posted to the
            // normal message loop) so it is not executed re-entrantly inside the broadcast handler.
            try
            {
                BeginInvoke(new Action(RecreateTrayIcon));
            }
            catch
            {
                RecreateTrayIcon();
            }
        }
        if (m.Msg == TrayIconHost.CallbackMessage && !IsDisposed)
        {
            OnTrayCallback(m);
        }
        base.WndProc(ref m);
    }

    private void Header_Paint(object? sender, PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var w = _header.Width;
        var h = _header.Height;
        using (var glow = new SolidBrush(Color.FromArgb(18, 70, 130, 220)))
        {
            g.FillEllipse(glow, w - Theme.S(this, 240), -Theme.S(this, 140), Theme.S(this, 340), Theme.S(this, 260));
        }
        var lineHeight = Math.Max(2, Theme.S(this, 3));
        using var brush = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, w), Math.Max(1, lineHeight)), Theme.Accent, Theme.Teal, 0f);
        g.FillRectangle(brush, 0, h - lineHeight, w, lineHeight);
    }

    private void Footer_Paint(object? sender, PaintEventArgs e)
    {
        using var pen = new Pen(Theme.Border, 1f);
        e.Graphics.DrawLine(pen, 0, 0, _footer.Width, 0);
    }

    private void OnNetworkChanged(object? sender, EventArgs e)
    {
        if (IsDisposed || !IsHandleCreated) return;
        try
        {
            BeginInvoke(new Action(() =>
            {
                _addressesDirty = true;
                RefreshConnectionUi();
            }));
        }
        catch
        {
            // The app may be shutting down.
        }
    }
}
