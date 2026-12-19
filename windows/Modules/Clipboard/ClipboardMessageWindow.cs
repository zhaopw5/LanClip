using System.Runtime.InteropServices;
using LanClip.Core;

namespace LanClip.ClipboardModule;

/// <summary>
/// Hidden top-level window that owns the Windows clipboard format listener and the UI-thread
/// marshalling target for <see cref="LanClip.Services.ClipboardService"/>.
///
/// It is intentionally independent of the shell window handle: page navigation never touches it,
/// and the shell's hide/restore (ShowInTaskbar toggling) recreates the main HWND. The listener is
/// registered once for the application lifetime and removed when the clipboard module is disposed.
/// </summary>
public sealed class ClipboardMessageWindow : Form
{
    private const int WmClipboardUpdate = 0x031D;
    private const int WsExToolWindow = 0x00000080;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool AddClipboardFormatListener(IntPtr hwnd);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RemoveClipboardFormatListener(IntPtr hwnd);

    /// <summary>Raised on the UI thread when Windows reports a clipboard content change.</summary>
    public event Action? ClipboardUpdated;

    public ClipboardMessageWindow()
    {
        Text = "LanClip Clipboard Host";
        ShowInTaskbar = false;
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.Manual;
        Location = new Point(-32000, -32000);
        Size = new Size(1, 1);
        MinimizeBox = false;
        MaximizeBox = false;
        ControlBox = false;
        // Accessing Handle creates the window without showing it.
        var h = Handle;
        if (TestSeams.SuppressOsClipboard)
        {
            // SAFETY (test seam): never register the OS clipboard format listener when the test host
            // asked for a zero-OS-clipboard run. The window still exists for UI-thread marshalling.
            Logs.Clipboard.Info($"clipboard format listener skipped: OS clipboard suppressed by test seam ({TestSeams.SuppressOsClipboardVariable}=1); host=dedicated-window hwnd=0x{h.ToInt64():X}");
        }
        else
        {
            try
            {
                var ok = AddClipboardFormatListener(h);
                Logs.Clipboard.Info($"clipboard format listener registered={ok} lastError={Marshal.GetLastWin32Error()}; host=dedicated-window hwnd=0x{h.ToInt64():X}");
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Error($"AddClipboardFormatListener failed: {ex.GetType().Name}: {ex.Message}");
            }
        }
        Logs.App.Info($"clipboard message window created: hwnd=0x{h.ToInt64():X}; visible={Visible}; independent of main window handle; osClipboardSuppressed={TestSeams.SuppressOsClipboard}");
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= WsExToolWindow; // never shown in taskbar / Alt+Tab
            return cp;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WmClipboardUpdate && !TestSeams.SuppressOsClipboard)
        {
            try
            {
                ClipboardUpdated?.Invoke();
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Exception("clipboard update dispatch failed", ex);
            }
            return;
        }
        base.WndProc(ref m);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            if (TestSeams.SuppressOsClipboard)
            {
                // SAFETY (test seam): no listener was registered, so do not call the OS either.
                Logs.Clipboard.Info("clipboard format listener removal skipped: OS clipboard suppressed by test seam");
                base.Dispose(disposing);
                return;
            }
            try
            {
                if (IsHandleCreated)
                {
                    RemoveClipboardFormatListener(Handle);
                    Logs.Clipboard.Info("clipboard format listener removed");
                }
            }
            catch (Exception ex)
            {
                Logs.Clipboard.Warn($"RemoveClipboardFormatListener failed: {ex.GetType().Name}: {ex.Message}");
            }
        }
        base.Dispose(disposing);
    }
}
