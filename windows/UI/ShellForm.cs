using System.Globalization;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using LanClip.App;
using LanClip.Core;
using LanClip.Services;

namespace LanClip.UI;

/// <summary>
/// The single application window: dark full-height sidebar + top bar + a page host with three
/// pages created once (clipboard / files / devices). It owns window behaviour only — navigation,
/// tray icon gating, hide/restore, close prompt, single-instance activation, --minimized, toasts and
/// the language menu. Business work lives in AppHost modules; pages read through controllers.
///
/// Switching pages only toggles page visibility: no service starts/stops, no host restart, no
/// clipboard listener re-registration and no event re-subscription happen here.
/// </summary>
public sealed class ShellForm : Form
{
    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    private readonly AppHost _host;
    private readonly LaunchOptions _options;
    private readonly AppPaths _paths;
    private readonly Icon _formIcon;
    private readonly Icon _trayIcon;
    private readonly System.Windows.Forms.Timer _timer = new() { Interval = 500 };
    private readonly ToolTip _toolTip = new() { AutoPopDelay = 9000, InitialDelay = 350, ReshowDelay = 150, ShowAlways = true };

    private Sidebar _sidebar = null!;
    private TopBar _topBar = null!;
    private Panel _pageHost = null!;
    private ClipboardPage _clipboardPage = null!;
    private FilesPage _filesPage = null!;
    private DevicesPage _devicesPage = null!;
    private Toast _toast = null!;
    private ContextMenuStrip? _languageMenu;

    private ShellPage _currentPage = ShellPage.Clipboard;
    private bool _uiReady;
    private bool _exiting;
    private bool _balloonShown;
    private bool _closePromptOpen;
    private bool _applyingSettings;
    private long _lastTickAt;
    private int _tickCount;

    private TrayIconHost? _trayHost;
    private ContextMenuStrip? _trayMenu;
    private RegisteredWaitHandle? _showWait;
    private System.Windows.Forms.Timer? _trayInitTimer;

    public ShellForm(AppHost host, LaunchOptions options, EventWaitHandle? showEvent)
    {
        _host = host;
        _options = options;
        _paths = host.Shared.Paths;
        _formIcon = LoadAppIcon(new Size(32, 32));
        _trayIcon = LoadAppIcon(SystemInformation.SmallIconSize);

        SuspendLayout();
        AutoScaleMode = AutoScaleMode.None;
        Text = L10n.T("windows.window_title");
        Icon = _formIcon;
        BackColor = Theme.Paper;
        ForeColor = Theme.Ink;
        Font = Theme.FontBody;
        StartPosition = FormStartPosition.CenterScreen;
        DoubleBuffered = true;
        KeyPreview = true;
        // Force handle creation first so DeviceDpi (and therefore our manual scaling) is the real monitor DPI.
        CreateHandle();

        try
        {
            // Start on the primary display. (Screen.FromControl on a just-created handle can pick a
            // secondary display depending on the desktop layout; the primary is the predictable home.)
            var area = (Screen.PrimaryScreen ?? Screen.AllScreens[0]).WorkingArea;
            var s = Theme.Scale(this);
            var nonClientW = Width - ClientSize.Width;
            var nonClientH = Height - ClientSize.Height;
            var desiredW = (int)Math.Round(1360 * s);
            var desiredH = (int)Math.Round(824 * s);
            var maxW = Math.Max((int)Math.Round(1000 * s), area.Width - nonClientW - (int)Math.Round(20 * s));
            var maxH = Math.Max((int)Math.Round(640 * s), area.Height - nonClientH - (int)Math.Round(20 * s));
            ClientSize = new Size(Math.Min(desiredW, maxW), Math.Min(desiredH, maxH));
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

        _host.Clipboard.ClipAdded += OnClipAdded;
        _host.Clipboard.Notice += OnClipboardNotice;
        _host.Clipboard.PersistenceError += OnPersistenceError;
        _host.Host.StateChanged += OnHostStateChanged;
        _host.Host.Notice += OnHostNotice;
        _host.Settings.LanguageChanged += OnLanguageChanged;
        _host.Settings.SettingsApplied += OnSettingsApplied;
        _timer.Tick += OnTimerTick;

        ApplyLocalization();
        Navigate(ShellPage.Clipboard, logNavigation: false);

        if (showEvent is not null)
        {
            _showWait = ThreadPool.RegisterWaitForSingleObject(showEvent, OnShowRequestedByAnotherInstance, null, Timeout.Infinite, executeOnlyOnce: false);
        }
    }

    // --------------------------------------------------------------------- UI construction

    private void BuildUi()
    {
        var ctx = new PageContext(_host, page => Navigate(page), ShowStatus);
        _sidebar = new Sidebar();
        _topBar = new TopBar();
        _pageHost = new Panel { BackColor = Theme.Paper };
        _clipboardPage = new ClipboardPage(ctx);
        _filesPage = new FilesPage(ctx);
        _devicesPage = new DevicesPage(ctx);
        _toast = new Toast();

        _pageHost.Controls.Add(_clipboardPage);
        _pageHost.Controls.Add(_filesPage);
        _pageHost.Controls.Add(_devicesPage);

        _sidebar.ClipboardItem.Click += (_, _) => Navigate(ShellPage.Clipboard);
        _sidebar.FilesItem.Click += (_, _) => Navigate(ShellPage.Files);
        _sidebar.DevicesItem.Click += (_, _) => Navigate(ShellPage.Devices);
        _sidebar.SettingsItem.Click += (_, _) => OpenSettingsDialog();
        _sidebar.LogsItem.Click += (_, _) => OpenLogsDialog();
        _topBar.LanguageClicked += ShowLanguageMenu;

        Controls.AddRange(new Control[] { _pageHost, _topBar, _sidebar, _toast });
        _sidebar.SetActive(ShellPage.Clipboard);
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

    // --------------------------------------------------------------------- navigation & window layout

    /// <summary>Switches the visible page. Page visibility only: services and listeners stay untouched.</summary>
    public void Navigate(ShellPage page, bool logNavigation = true)
    {
        if (_exiting || IsDisposed) return;
        var telemetryStart = UiTelemetry.NowMs;
        _currentPage = page;
        _clipboardPage.Visible = page == ShellPage.Clipboard;
        _filesPage.Visible = page == ShellPage.Files;
        _devicesPage.Visible = page == ShellPage.Devices;
        _sidebar.SetActive(page);
        switch (page)
        {
            case ShellPage.Clipboard:
                _clipboardPage.OnActivated();
                break;
            case ShellPage.Files:
                _filesPage.OnActivated();
                break;
            case ShellPage.Devices:
                _devicesPage.OnActivated();
                break;
        }
        if (logNavigation)
        {
            Logs.App.Info($"navigate: page={page.ToString().ToLowerInvariant()}; hostState={_host.Host.State}; hostPort={_host.Host.Port}; services untouched");
            UiTelemetry.Event("navigate", $"page={page.ToString().ToLowerInvariant()} elapsed_ms={UiTelemetry.NowMs - telemetryStart}");
        }
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        if (_uiReady) LayoutAll();
    }

    private void LayoutAll()
    {
        if (!_uiReady) return;
        var s = Theme.Scale(this);
        int S(int n) => (int)Math.Round(n * s);
        var w = ClientSize.Width;
        var h = Math.Max(0, ClientSize.Height);
        SuspendLayout();
        var sideW = S(Sidebar.LogicalWidth);
        _sidebar.Bounds = new Rectangle(0, 0, sideW, h);
        var mainX = sideW;
        var mainW = Math.Max(0, w - sideW);
        var topH = S(54);
        _topBar.Bounds = new Rectangle(mainX, 0, mainW, topH);
        _pageHost.Bounds = new Rectangle(mainX, topH, mainW, Math.Max(0, h - topH));
        if (_toast.Visible)
        {
            _toast.PositionIn(new Rectangle(mainX, topH, mainW, Math.Max(0, h - topH)));
        }
        ResumeLayout(false);
    }

    // --------------------------------------------------------------------- localization

    private void ApplyLocalization()
    {
        if (!_uiReady) return;
        Text = L10n.T("windows.window_title");
        _sidebar.ApplyLocalization();
        _topBar.ApplyLocalization();
        _clipboardPage.ApplyLocalization();
        _filesPage.ApplyLocalization();
        _devicesPage.ApplyLocalization();
        _toolTip.SetToolTip(_topBar.LanguageAnchor, L10n.T("windows.settings.language"));
        BuildTrayMenu();
        RefreshShellState();
        LayoutAll();
        Invalidate();
    }

    private void OnLanguageChanged()
    {
        if (IsDisposed || !IsHandleCreated) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(OnLanguageChanged)); } catch { /* shutting down */ }
            return;
        }
        try
        {
            ApplyLocalization();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"language refresh failed: {ex.GetType().Name}: {ex.Message}");
        }
        if (!_applyingSettings)
        {
            ShowStatus("windows.settings.saved", Array.Empty<object?>(), false, 1900);
        }
    }

    private void OnSettingsApplied()
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(OnSettingsApplied)); } catch { /* shutting down */ }
            return;
        }
        RefreshShellState();
    }

    private void ShowLanguageMenu()
    {
        if (IsDisposed) return;
        try
        {
            _languageMenu?.Dispose();
            var menu = new ContextMenuStrip { Font = Theme.FontSmall };
            foreach (var lang in L10n.Languages)
            {
                var code = lang.Code;
                var item = new ToolStripMenuItem(lang.Name)
                {
                    Checked = code.Equals(L10n.CurrentLanguage, StringComparison.OrdinalIgnoreCase),
                };
                item.Click += (_, _) =>
                {
                    try { _host.Settings.SetLanguage(code); } catch (Exception ex) { Logs.App.Warn($"language menu: {ex.GetType().Name}: {ex.Message}"); }
                };
                menu.Items.Add(item);
            }
            _languageMenu = menu;
            menu.Show(_topBar.LanguageAnchor, new Point(0, _topBar.LanguageAnchor.Height + Theme.S(this, 4)));
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"show language menu failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    // --------------------------------------------------------------------- shell state & status

    private void RefreshShellState()
    {
        if (IsDisposed || !_uiReady) return;
        var host = _host.Host;
        var running = host.IsRunning;
        var views = _host.Shared.GetDeviceViews(running);
        var online = views.Count(v => v.IsOnline);
        var ci = CultureInfo.CurrentCulture;

        string statusText;
        StatusTone tone;
        if (host.State == HostState.Starting)
        {
            statusText = L10n.T("windows.status.starting");
            tone = StatusTone.Neutral;
        }
        else if (host.State == HostState.Failed || !running)
        {
            statusText = L10n.T("windows.status.service_down");
            tone = StatusTone.Danger;
        }
        else if (online > 0)
        {
            var names = views.Where(v => v.IsOnline).Select(v => v.Name).ToList();
            statusText = online == 1
                ? L10n.F("windows.shell.connected_one", names[0])
                : L10n.F("windows.shell.connected_many", online.ToString("N0", ci));
            tone = StatusTone.On;
        }
        else
        {
            statusText = L10n.T("windows.shell.connected_none");
            tone = StatusTone.Warn;
        }
        _topBar.SetStatus(statusText, tone);
        _topBar.SetClock(DateTime.Now);

        var statusKey = host.State == HostState.Starting
            ? "windows.shell.service_starting"
            : host.State == HostState.Failed
                ? "windows.shell.service_failed"
                : running
                    ? "windows.shell.service_running"
                    : "windows.shell.service_stopped";
        _sidebar.UpdateState(_host.Shared.Current.ServerName, statusKey, running, host.State == HostState.Failed);
    }

    private void ShowStatus(string key, object?[]? args = null, bool isError = false, int holdMs = 4000)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(() => ShowStatus(key, args, isError, holdMs))); } catch { /* shutting down */ }
            return;
        }
        if (_toast is null || _sidebar is null || _topBar is null) return;
        var text = L10n.F(key, args ?? Array.Empty<object?>());
        _toast.ShowText(text, isError, holdMs);
        var mainX = _sidebar.Right;
        var topH = _topBar.Bottom;
        _toast.PositionIn(new Rectangle(mainX, topH, Math.Max(0, ClientSize.Width - mainX), Math.Max(0, ClientSize.Height - topH)));
        _toast.BringToFront();
    }

    private void OnTimerTick(object? sender, EventArgs e)
    {
        if (IsDisposed || !_uiReady) return;
        var now = Environment.TickCount64;
        var gap = _lastTickAt > 0 ? now - _lastTickAt : 0;
        if (gap > 1500)
        {
            Logs.App.Warn($"UI timer stalled for {gap}ms");
        }
        _lastTickAt = now;
        _tickCount++;
        UiTelemetry.Event("tick", $"gap_ms={gap} page={_currentPage.ToString().ToLowerInvariant()}");
        try
        {
            RefreshShellState();
            switch (_currentPage)
            {
                case ShellPage.Clipboard:
                    _clipboardPage.RefreshView();
                    break;
                case ShellPage.Files:
                    _filesPage.RefreshView();
                    break;
                case ShellPage.Devices:
                    _devicesPage.RefreshView();
                    break;
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"shell timer refresh failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    // --------------------------------------------------------------------- clipboard event presentation (app-level, page independent)

    private void OnClipAdded(Clip clip)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(() => OnClipAdded(clip))); } catch { /* shutting down */ }
            return;
        }
        var running = _host.Host.IsRunning;
        var onlineCount = _host.Shared.GetDeviceViews(running).Count(v => v.IsOnline);
        var kind = L10n.T(clip.Kind == ClipKinds.Image ? "common.image" : "common.text");
        if (clip.Source == ClipSources.Phone)
        {
            var name = string.IsNullOrWhiteSpace(clip.SourceName) ? L10n.T("common.unknown") : clip.SourceName;
            ShowStatus("windows.status.clip_from_phone", new object?[] { name, kind }, false, 5000);
            if (!Visible)
            {
                try { _trayHost?.ShowBalloon(L10n.T("app.name"), L10n.F("windows.status.clip_from_phone", name, kind), ToolTipIcon.Info); } catch { /* best effort */ }
            }
        }
        else
        {
            if (onlineCount > 0)
            {
                ShowStatus("windows.status.clip_from_pc", new object?[] { kind }, false, 3500);
                if (!Visible)
                {
                    try { _trayHost?.ShowBalloon(L10n.T("app.name"), L10n.F("windows.status.clip_from_pc", kind), ToolTipIcon.Info); } catch { /* best effort */ }
                }
            }
            else
            {
                ShowStatus("windows.status.clip_saved_only", new object?[] { kind }, false, 3500);
            }
        }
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

    private void OnPersistenceError(string message)
    {
        ShowStatus("windows.error.save_failed", new object?[] { Logs.SingleLine(message, 120) }, true, 8000);
    }

    private void OnHostStateChanged()
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(OnHostStateChanged)); } catch { /* shutting down */ }
            return;
        }
        RefreshShellState();
        if (Visible)
        {
            try
            {
                if (_currentPage == ShellPage.Clipboard) _clipboardPage.RefreshView();
                else if (_currentPage == ShellPage.Devices) _devicesPage.RefreshView();
            }
            catch (Exception ex)
            {
                Logs.App.Warn($"page refresh after host state change failed: {ex.GetType().Name}: {ex.Message}");
            }
        }
    }

    private void OnHostNotice(HostNotice notice)
    {
        if (IsDisposed) return;
        if (InvokeRequired)
        {
            try { BeginInvoke(new Action(() => OnHostNotice(notice))); } catch { /* shutting down */ }
            return;
        }
        if (_exiting) return;
        var message = L10n.F(notice.Key, notice.Args);
        try
        {
            if (!_options.Minimized && Visible)
            {
                AppDialog.ShowInfo(this, L10n.T("windows.error.title"), message);
            }
            else
            {
                _trayHost?.ShowBalloon(L10n.T("windows.error.title"), message, ToolTipIcon.Error);
            }
        }
        catch
        {
            // Notification is best effort; the top-bar status and logs still show the failure.
        }
    }

    // --------------------------------------------------------------------- tray (window behaviour; gating preserved from Phase 05)

    private void BuildTray()
    {
        if (_trayHost is null)
        {
            // TrayIconHost owns a dedicated hidden message window (stable HWND). The icon is NOT bound
            // to the shell handle, which WinForms recreates on HideToTray/ShowInTaskbar changes.
            _trayHost = new TrayIconHost(_trayIcon, L10n.T("windows.tray_tooltip"));
            _trayHost.LeftClicked += () => ShowFromTray();
            _trayHost.ContextMenuRequested += ShowTrayMenu;
            _trayHost.TaskbarRecreated += RecreateTrayIcon;
        }
        BuildTrayMenu();
        var confirmed = _trayHost.Register();
        Logs.App.Info($"tray icon registration attempt finished: objectCreated=True; trayHwnd=0x{_trayHost.BoundHwnd.ToInt64():X}; trayHwndAlive={_trayHost.IsBoundWindowAlive}; mainHwnd=0x{Handle.ToInt64():X}; systemRegistration={_trayHost.State}; nimAddReturned={_trayHost.LastAddReturned}; getRectHr=0x{_trayHost.LastHResult:X8}; userVisibility=unverified; detail={_trayHost.LastDetail}");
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
            Logs.App.Info($"tray icon re-registration after taskbar recreation: state={_trayHost?.State}; trayHwnd=0x{_trayHost?.BoundHwnd.ToInt64() ?? 0:X}; trayHwndAlive={_trayHost?.IsBoundWindowAlive}; mainHwnd=0x{Handle.ToInt64():X}; nimAddReturned={_trayHost?.LastAddReturned}; getRectHr=0x{_trayHost?.LastHResult ?? 0:X8}; detail={_trayHost?.LastDetail}");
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
        if (!_uiReady) return;
        var menu = new ContextMenuStrip { Font = Theme.FontSmall };
        var open = new ToolStripMenuItem(L10n.T("windows.tray.open"));
        open.Click += (_, _) => ShowFromTray();
        var sync = new ToolStripMenuItem(L10n.T("windows.tray.sync_current"));
        sync.Click += (_, _) =>
        {
            ShowFromTray();
            _host.Clipboard.SendCurrentClipboard();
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

    // --------------------------------------------------------------------- lifecycle

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        try
        {
            var area = (Screen.PrimaryScreen ?? Screen.AllScreens[0]).WorkingArea;
            var s = Theme.Scale(this);
            var nonClientW = Width - ClientSize.Width;
            var nonClientH = Height - ClientSize.Height;
            var minW = Math.Min(area.Width, (int)Math.Round(1040 * s) + nonClientW);
            var minH = Math.Min(area.Height, (int)Math.Round(640 * s) + nonClientH);
            MinimumSize = new Size(minW, minH);
        }
        catch
        {
            // DPI/non-client metrics are best effort.
        }
        Logs.App.Info($"main window loaded; dataDir={_paths.DataDir}; port={_host.Shared.Current.Port}; version={ClipServer.AppVersion}; host=legacy");
        _timer.Start();
        _ = _host.StartAsync();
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
            // "Minimize to tray" is offered too; a second launch restores the window in any case.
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
        try { _host.Clipboard.ClipAdded -= OnClipAdded; } catch { /* best effort */ }
        try { _host.Clipboard.Notice -= OnClipboardNotice; } catch { /* best effort */ }
        try { _host.Clipboard.PersistenceError -= OnPersistenceError; } catch { /* best effort */ }
        try { _host.Host.StateChanged -= OnHostStateChanged; } catch { /* best effort */ }
        try { _host.Host.Notice -= OnHostNotice; } catch { /* best effort */ }
        try { _host.Settings.LanguageChanged -= OnLanguageChanged; } catch { /* best effort */ }
        try { _host.Settings.SettingsApplied -= OnSettingsApplied; } catch { /* best effort */ }
        try
        {
            _showWait?.Unregister(null);
            _showWait = null;
        }
        catch
        {
            // Best effort.
        }
        try
        {
            _trayHost?.Dispose();
            _trayHost = null;
            _trayMenu?.Dispose();
            _trayMenu = null;
            _languageMenu?.Dispose();
            _languageMenu = null;
            _trayIcon.Dispose();
            _formIcon.Dispose();
            _toolTip.Dispose();
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"tray cleanup: {ex.GetType().Name}: {ex.Message}");
        }
        // Unified, idempotent shutdown: clipboard listener -> legacy host (<=1s wait) -> devices -> exit log.
        _host.Shutdown();
        base.OnFormClosed(e);
        // Make sure the WinForms message loop terminates on the close path (normal quit, tray
        // unavailable exit). Program.Main then finishes cleanup and exits.
        Application.ExitThread();
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Logs.App.Info($"main window handle created: mainHwnd=0x{Handle.ToInt64():X}; clipboard listener and tray host use their own hidden windows");
    }

    // --------------------------------------------------------------------- dialogs

    private void OpenSettingsDialog()
    {
        if (!Visible) ShowFromTray();
        using var dialog = new SettingsDialog(_host.Shared.Settings.Current.Clone(), _host.Shared.Paths, ApplySettingsAsync);
        dialog.ShowDialog(this);
        if (dialog.ExitRequested)
        {
            ExitApplication();
        }
    }

    private void OpenLogsDialog()
    {
        if (!Visible) ShowFromTray();
        using var dialog = new LogsDialog(_host.Shared.Paths);
        dialog.ShowDialog(this);
    }

    private async Task<(bool ok, string? error)> ApplySettingsAsync(AppSettings draft)
    {
        _applyingSettings = true;
        try
        {
            var result = await _host.Settings.ApplyAsync(draft);
            if (result.Ok)
            {
                ApplyLocalization();
                RefreshShellState();
                ShowStatus(result.PortChanged ? "windows.settings.port_changed" : "windows.settings.saved", Array.Empty<object?>(), false, 4500);
            }
            return (result.Ok, result.Error);
        }
        finally
        {
            _applyingSettings = false;
        }
    }
}
