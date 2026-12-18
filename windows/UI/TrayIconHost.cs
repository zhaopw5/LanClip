using System.Runtime.InteropServices;
using LanClip.Core;

namespace LanClip.UI;

/// <summary>
/// Owns the notification-area icon through Shell_NotifyIconW directly so the application can
/// distinguish "Shell_NotifyIcon(NIM_ADD) returned true" from "the shell actually knows the icon".
/// A shell-owned icon is confirmed with Shell_NotifyIconGetRect (S_OK + rect). No WinForms
/// NotifyIcon is involved; its private registration state cannot be relied on.
///
/// Phase 05-R: the icon and its callback/TaskbarCreated messages are bound to a dedicated hidden
/// top-level message window (TrayMessageWindow), NOT to MainForm.Handle. HideToTray's
/// ShowInTaskbar=false recreates the WinForms main-window handle on every hide/restore; a tray icon
/// bound to that handle survives as a stale registration whose shell callbacks target a dead HWND.
/// The dedicated window's HWND stays stable for the whole process lifetime.
/// </summary>
internal sealed class TrayIconHost : IDisposable
{
    public const int CallbackMessage = 0x8000 + 0x51; // WM_APP + 0x51
    public const string MessageWindowTitle = "LanClip Tray Host";

    internal static readonly int TaskbarCreatedMessage =
        unchecked((int)RegisterWindowMessage("TaskbarCreated"));

    private const uint NIM_ADD = 0;
    private const uint NIM_MODIFY = 1;
    private const uint NIM_DELETE = 2;
    private const uint NIF_MESSAGE = 0x1;
    private const uint NIF_ICON = 0x2;
    private const uint NIF_TIP = 0x4;
    private const uint NIF_INFO = 0x10;
    private const uint NIIF_INFO = 1;
    private const uint NIIF_WARNING = 2;
    private const uint NIIF_ERROR = 3;
    private const uint IconId = 1;

    private TrayMessageWindow? _messageWindow;
    private IntPtr _hwnd;
    private readonly Icon _icon;
    private string _tooltip;
    private bool _everRegistered;
    private bool _disposed;

    public bool IsConfirmed { get; private set; }
    public string State { get; private set; } = "NotAttempted";
    public bool LastAddReturned { get; private set; }
    public bool LastDeleteReturned { get; private set; }
    public int LastDeleteError { get; private set; }
    public int LastHResult { get; private set; }
    public string LastDetail { get; private set; } = "";
    public IntPtr BoundHwnd => _hwnd;
    public bool IsBoundWindowAlive => _hwnd != IntPtr.Zero && IsWindow(_hwnd);

    /// <summary>Left click / double click on the real tray icon (delivered by the shell callback).</summary>
    public event Action? LeftClicked;
    /// <summary>Right click / context-menu request on the real tray icon.</summary>
    public event Action? ContextMenuRequested;
    /// <summary>Broadcast TaskbarCreated received by the dedicated tray window.</summary>
    public event Action? TaskbarRecreated;

    public TrayIconHost(Icon icon, string tooltip)
    {
        _icon = icon;
        _tooltip = tooltip ?? "";
        EnsureMessageWindow();
    }

    private void EnsureMessageWindow()
    {
        if (_messageWindow is not null && !_messageWindow.IsDisposed && IsWindow(_hwnd)) return;
        if (_hwnd != IntPtr.Zero && IsWindow(_hwnd))
        {
            // Recovering from an unexpectedly dead message window: remove the old registration
            // best-effort before binding a new HWND.
            TryDelete();
        }
        try { _messageWindow?.Dispose(); } catch { /* best effort */ }
        _messageWindow = new TrayMessageWindow(this);
        _hwnd = _messageWindow.Handle;
        Logs.App.Info($"tray message window ready: hwnd=0x{_hwnd.ToInt64():X}; IsWindow={IsWindow(_hwnd)}; title={MessageWindowTitle}");
    }

    internal void HandleCallbackMessage(IntPtr lParam)
    {
        var ev = (int)((long)lParam & 0xFFFF);
        switch (ev)
        {
            case 0x0202: // WM_LBUTTONUP
            case 0x0203: // WM_LBUTTONDBLCLK
                LeftClicked?.Invoke();
                break;
            case 0x0205: // WM_RBUTTONUP
            case 0x007B: // WM_CONTEXTMENU
                ContextMenuRequested?.Invoke();
                break;
        }
    }

    internal void HandleTaskbarCreated()
    {
        Logs.App.Info($"tray message window received TaskbarCreated: hwnd=0x{_hwnd.ToInt64():X}; IsWindow={IsWindow(_hwnd)}");
        TaskbarRecreated?.Invoke();
    }

    public bool Register()
    {
        if (_disposed) return false;
        EnsureMessageWindow();
        var wasEverRegistered = _everRegistered;
        // Fault-injection hooks used only by isolated tests; never set in normal use.
        var forceFail = Environment.GetEnvironmentVariable("LANCLIP_TEST_FAIL_TRAY_ADD") == "1";
        if (Environment.GetEnvironmentVariable("LANCLIP_TEST_FAIL_TRAY_READD") == "1" && _everRegistered) forceFail = true;
        if (forceFail)
        {
            LastAddReturned = false;
            IsConfirmed = false;
            State = "Failed";
            LastHResult = unchecked((int)0x80004005);
            LastDetail = $"test hook forced Shell_NotifyIcon failure; trayHwnd=0x{_hwnd.ToInt64():X}; IsWindow={IsWindow(_hwnd)}";
            Logs.App.Warn($"tray registration failed: {LastDetail}");
            return false;
        }

        try
        {
            if (_everRegistered)
            {
                // If the icon is still registered (e.g. the TaskbarCreated message was simulated
                // without an Explorer restart), GetRect succeeds and no duplicate NIM_ADD is needed.
                // After a real Explorer restart GetRect fails and we fall through to NIM_ADD below.
                var existingId = new NOTIFYICONIDENTIFIER
                {
                    cbSize = (uint)Marshal.SizeOf<NOTIFYICONIDENTIFIER>(),
                    hWnd = _hwnd,
                    uID = IconId,
                    guidItem = Guid.Empty,
                };
                RECT existingRect = default;
                var confirmReaddFail = Environment.GetEnvironmentVariable("LANCLIP_TEST_FAIL_TRAY_CONFIRM_READD") == "1";
                var existingHr = confirmReaddFail
                    ? unchecked((int)0x80070490)
                    : Shell_NotifyIconGetRect(ref existingId, out existingRect);
                LastHResult = existingHr;
                if (existingHr == 0)
                {
                    _everRegistered = true;
                    IsConfirmed = true;
                    State = "Confirmed";
                    LastAddReturned = true;
                    LastDetail = $"existing registration still confirmed: Shell_NotifyIconGetRect=0x00000000; rect=({existingRect.Left},{existingRect.Top},{existingRect.Right},{existingRect.Bottom}); trayHwnd=0x{_hwnd.ToInt64():X}; IsWindow={IsWindow(_hwnd)}; no NIM_ADD needed";
                    Logs.App.Info($"tray icon re-registration: {LastDetail}; systemRegistration=confirmed; userVisibility=unverified");
                    return true;
                }
                if (confirmReaddFail)
                {
                    // Test hook: the existing registration could not be confirmed; do not attempt a
                    // duplicate NIM_ADD. Report Unconfirmed so the caller restores a hidden window.
                    IsConfirmed = false;
                    State = "Unconfirmed";
                    LastDetail = $"existing registration not confirmed: Shell_NotifyIconGetRect=0x{existingHr:X8} (test hook); no duplicate NIM_ADD attempted";
                    Logs.App.Warn($"tray icon re-registration unconfirmed: {LastDetail}");
                    return false;
                }
                Logs.App.Info($"tray icon re-registration: existing registration not found (Shell_NotifyIconGetRect=0x{existingHr:X8}); attempting NIM_ADD");
            }

            var data = BuildData(NIF_MESSAGE | NIF_ICON | NIF_TIP);
            data.uCallbackMessage = CallbackMessage;
            data.hIcon = _icon.Handle;
            data.szTip = Truncate(_tooltip, 127);
            var added = Shell_NotifyIconW(NIM_ADD, ref data);
            var addError = Marshal.GetLastWin32Error();
            if (!added && _everRegistered)
            {
                // A real Explorer restart forgets the old icon, so the first NIM_ADD succeeds.
                // For a simulated TaskbarCreated (or a stale shell entry) the first add can fail
                // because the icon ID still exists; delete it, give the shell a moment, retry once.
                Logs.App.Warn($"tray icon NIM_ADD returned false (Win32={addError}) while an earlier registration existed; deleting a stale icon and retrying");
                for (var attempt = 1; attempt <= 3 && !added; attempt++)
                {
                    TryDelete();
                    Logs.App.Info($"tray icon stale delete attempt {attempt}: returned={LastDeleteReturned}; Win32={LastDeleteError}");
                    System.Threading.Thread.Sleep(150 * attempt);
                    // Use a fresh NOTIFYICONDATA for each retry (do not reuse the struct that a
                    // failed NIM_ADD was given).
                    var retryData = BuildData(NIF_MESSAGE | NIF_ICON | NIF_TIP);
                    retryData.uCallbackMessage = CallbackMessage;
                    retryData.hIcon = _icon.Handle;
                    retryData.szTip = Truncate(_tooltip, 127);
                    added = Shell_NotifyIconW(NIM_ADD, ref retryData);
                    addError = Marshal.GetLastWin32Error();
                    Logs.App.Info($"tray icon NIM_ADD retry {attempt}: returned={added}; Win32={addError}");
                }
            }
            LastAddReturned = added;
            if (!added)
            {
                IsConfirmed = false;
                State = "Failed";
                LastHResult = 0;
                LastDetail = $"Shell_NotifyIcon(NIM_ADD) returned false; Win32={addError}";
                Logs.App.Warn($"tray registration failed: {LastDetail}");
                return false;
            }
            _everRegistered = true;

            // NIM_ADD returning true is necessary but not sufficient for our purposes. Ask the
            // shell for the icon's rectangle: S_OK proves it is actually registered/known.
            var id = new NOTIFYICONIDENTIFIER
            {
                cbSize = (uint)Marshal.SizeOf<NOTIFYICONIDENTIFIER>(),
                hWnd = _hwnd,
                uID = IconId,
                guidItem = Guid.Empty,
            };
            RECT rect;
            int hr;
            var forceUnconfirmed = Environment.GetEnvironmentVariable("LANCLIP_TEST_FAIL_TRAY_CONFIRM") == "1"
                || (Environment.GetEnvironmentVariable("LANCLIP_TEST_FAIL_TRAY_CONFIRM_READD") == "1" && wasEverRegistered);
            if (forceUnconfirmed)
            {
                // NIM_ADD succeeded, but pretend the shell did not confirm the icon (test hook).
                rect = default;
                hr = unchecked((int)0x80070490); // ERROR_NOT_FOUND as HRESULT
            }
            else
            {
                hr = Shell_NotifyIconGetRect(ref id, out rect);
            }
            LastHResult = hr;
            if (hr == 0)
            {
                IsConfirmed = true;
                State = "Confirmed";
                LastDetail = $"NIM_ADD=true; Shell_NotifyIconGetRect=0x00000000; rect=({rect.Left},{rect.Top},{rect.Right},{rect.Bottom}); trayHwnd=0x{_hwnd.ToInt64():X}; IsWindow={IsWindow(_hwnd)}";
                Logs.App.Info($"tray icon registered: {LastDetail}; systemRegistration=confirmed; userVisibility=unverified");
                return true;
            }

            IsConfirmed = false;
            State = "Unconfirmed";
            LastDetail = $"NIM_ADD=true; Shell_NotifyIconGetRect=0x{hr:X8}; icon not confirmed by shell{(forceUnconfirmed ? " (test hook)" : "")}";
            Logs.App.Warn($"tray registration unconfirmed: {LastDetail}");
            return false;
        }
        catch (Exception ex)
        {
            LastAddReturned = false;
            IsConfirmed = false;
            State = "Failed";
            LastHResult = unchecked((int)0x80004005);
            LastDetail = $"{ex.GetType().Name}: {ex.Message}";
            Logs.App.Error($"tray registration exception: {LastDetail}");
            return false;
        }
    }

    public void SetTooltip(string tooltip)
    {
        _tooltip = tooltip ?? "";
        if (_disposed || !IsConfirmed) return;
        try
        {
            var data = BuildData(NIF_TIP);
            data.szTip = Truncate(_tooltip, 127);
            if (!Shell_NotifyIconW(NIM_MODIFY, ref data))
            {
                Logs.App.Warn($"tray tooltip update failed; Win32={Marshal.GetLastWin32Error()}");
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"tray tooltip update exception: {ex.GetType().Name}: {ex.Message}");
        }
    }

    public bool ShowBalloon(string title, string text, ToolTipIcon icon)
    {
        if (_disposed || !IsConfirmed) return false;
        try
        {
            var data = BuildData(NIF_INFO);
            data.szInfoTitle = Truncate(title ?? "", 63);
            data.szInfo = Truncate(text ?? "", 255);
            data.dwInfoFlags = icon switch
            {
                ToolTipIcon.Error => NIIF_ERROR,
                ToolTipIcon.Warning => NIIF_WARNING,
                ToolTipIcon.Info => NIIF_INFO,
                _ => 0,
            };
            var ok = Shell_NotifyIconW(NIM_MODIFY, ref data);
            if (!ok) Logs.App.Warn($"tray balloon failed; Win32={Marshal.GetLastWin32Error()}");
            return ok;
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"tray balloon exception: {ex.GetType().Name}: {ex.Message}");
            return false;
        }
    }

    public void Remove()
    {
        if (_disposed) return;
        TryDelete();
        IsConfirmed = false;
        State = "Removed";
    }

    public void Dispose()
    {
        if (_disposed) return;
        try { TryDelete(); } catch { /* best effort */ }
        IsConfirmed = false;
        State = "Removed";
        _disposed = true;
        try
        {
            if (_messageWindow is not null)
            {
                var old = _hwnd;
                _messageWindow.Dispose();
                _messageWindow = null;
                _hwnd = IntPtr.Zero;
                Logs.App.Info($"tray message window disposed: oldHwnd=0x{old.ToInt64():X}");
            }
        }
        catch (Exception ex)
        {
            Logs.App.Warn($"tray message window dispose failed: {ex.GetType().Name}: {ex.Message}");
        }
    }

    private bool TryDelete()
    {
        var ok = false;
        var error = 0;
        try
        {
            var data = BuildData(0);
            ok = Shell_NotifyIconW(NIM_DELETE, ref data);
            error = Marshal.GetLastWin32Error();
        }
        catch
        {
            // Best effort; the shell may already have discarded the icon.
        }
        LastDeleteReturned = ok;
        LastDeleteError = error;
        IsConfirmed = false;
        return ok;
    }

    private NOTIFYICONDATAW BuildData(uint flags)
    {
        return new NOTIFYICONDATAW
        {
            cbSize = (uint)Marshal.SizeOf<NOTIFYICONDATAW>(),
            hWnd = _hwnd,
            uID = IconId,
            uFlags = flags,
            szTip = "",
            szInfo = "",
            szInfoTitle = "",
            guidItem = Guid.Empty,
            hBalloonIcon = IntPtr.Zero,
        };
    }

    private static string Truncate(string value, int maxChars)
    {
        if (value.Length <= maxChars) return value;
        return value.Substring(0, maxChars);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NOTIFYICONDATAW
    {
        public uint cbSize;
        public IntPtr hWnd;
        public uint uID;
        public uint uFlags;
        public uint uCallbackMessage;
        public IntPtr hIcon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szTip;
        public uint dwState;
        public uint dwStateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szInfo;
        public uint uVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string szInfoTitle;
        public uint dwInfoFlags;
        public Guid guidItem;
        public IntPtr hBalloonIcon;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NOTIFYICONIDENTIFIER
    {
        public uint cbSize;
        public IntPtr hWnd;
        public uint uID;
        public Guid guidItem;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true, ExactSpelling = true)]
    private static extern bool Shell_NotifyIconW(uint dwMessage, ref NOTIFYICONDATAW lpData);

    [DllImport("shell32.dll", SetLastError = true)]
    private static extern int Shell_NotifyIconGetRect(ref NOTIFYICONIDENTIFIER identifier, out RECT iconLocation);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint RegisterWindowMessage(string lpString);

    [DllImport("user32.dll")]
    private static extern bool IsWindow(IntPtr hWnd);
}

/// <summary>
/// Hidden top-level window dedicated to the tray icon. It is intentionally independent of the
/// main form handle: WinForms recreates MainForm.Handle on ShowInTaskbar changes, while this window
/// is never shown/hidden and its HWND stays stable. Being a top-level (not message-only) window lets
/// it receive the TaskbarCreated broadcast; it has WS_EX_TOOLWINDOW and is never visible, so it
/// cannot appear in Alt+Tab or the taskbar.
/// </summary>
internal sealed class TrayMessageWindow : Form
{
    private readonly TrayIconHost _host;

    public TrayMessageWindow(TrayIconHost host)
    {
        _host = host;
        Text = TrayIconHost.MessageWindowTitle;
        ShowInTaskbar = false;
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        Location = new Point(-32000, -32000);
        Size = new Size(1, 1);
        MinimizeBox = false;
        MaximizeBox = false;
        ControlBox = false;
        // Accessing Handle creates the top-level HWND without showing the window.
        var h = Handle;
        Logs.App.Info($"tray message window created: hwnd=0x{h.ToInt64():X}; visible={Visible}");
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= 0x00000080; // WS_EX_TOOLWINDOW (no taskbar / Alt+Tab entry)
            return cp;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == TrayIconHost.CallbackMessage)
        {
            _host.HandleCallbackMessage(m.LParam);
            return;
        }
        if (TrayIconHost.TaskbarCreatedMessage != 0 && m.Msg == TrayIconHost.TaskbarCreatedMessage)
        {
            _host.HandleTaskbarCreated();
            return;
        }
        base.WndProc(ref m);
    }
}
