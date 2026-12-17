using System.Runtime.InteropServices;

namespace LanClip.Core;

/// <summary>
/// Reads the raw token integrity RIDs of this process and the process that owns Shell_TrayWnd.
/// Windows only accepts notification-area icons from processes whose integrity RID is not lower
/// than the taskbar owner's. A Low-labeled executable inherited from a Low directory runs at Low
/// and fails Shell_NotifyIcon on a Medium desktop; this class reports raw RIDs and query status
/// only — it never decides that elevation is the fix.
/// </summary>
public static class TraySupport
{
    private const int TokenIntegrityLevel = 25;
    private const uint TokenQuery = 0x0008;
    private const uint ProcessQueryLimitedInformation = 0x1000;

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr FindWindow(string? lpClassName, string? lpWindowName);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, uint processId);

    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr processHandle, uint desiredAccess, out IntPtr tokenHandle);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool GetTokenInformation(IntPtr tokenHandle, int tokenInformationClass, IntPtr tokenInformation, int tokenInformationLength, out int returnLength);

    [DllImport("advapi32.dll")]
    private static extern IntPtr GetSidSubAuthority(IntPtr sid, uint subAuthorityIndex);

    private static int GetIntegrityRid(IntPtr processHandle)
    {
        var token = IntPtr.Zero;
        var buffer = IntPtr.Zero;
        try
        {
            if (!OpenProcessToken(processHandle, TokenQuery, out token)) return -1;
            GetTokenInformation(token, TokenIntegrityLevel, IntPtr.Zero, 0, out var length);
            if (length <= 0) return -1;
            buffer = Marshal.AllocHGlobal(length);
            if (!GetTokenInformation(token, TokenIntegrityLevel, buffer, length, out length)) return -1;
            var sid = Marshal.ReadIntPtr(buffer);
            var count = Marshal.ReadByte(sid, 1);
            if (count <= 0) return -1;
            return Marshal.ReadInt32(GetSidSubAuthority(sid, (uint)(count - 1)));
        }
        catch
        {
            return -1;
        }
        finally
        {
            if (buffer != IntPtr.Zero) Marshal.FreeHGlobal(buffer);
            if (token != IntPtr.Zero) CloseHandle(token);
        }
    }

    /// <summary>Read both raw RIDs and return a report with explicit known/unknown status.</summary>
    public static TrayIntegrityReport Query()
    {
        int selfRid;
        try
        {
            selfRid = GetIntegrityRid(GetCurrentProcess());
        }
        catch (Exception ex)
        {
            return new TrayIntegrityReport(false, -1, false, -1, 0, "SelfQueryFailed", $"{ex.GetType().Name}: {ex.Message}");
        }
        if (selfRid < 0)
        {
            return new TrayIntegrityReport(false, -1, false, -1, 0, "SelfUnknown", "OpenProcessToken/GetTokenInformation failed");
        }

        IntPtr tray;
        try
        {
            tray = FindWindow("Shell_TrayWnd", null);
        }
        catch (Exception ex)
        {
            return new TrayIntegrityReport(true, selfRid, false, -1, 0, "TaskbarQueryFailed", $"{ex.GetType().Name}: {ex.Message}");
        }
        if (tray == IntPtr.Zero)
        {
            return new TrayIntegrityReport(true, selfRid, false, -1, 0, "TaskbarWindowMissing", "FindWindow(Shell_TrayWnd) returned 0");
        }
        GetWindowThreadProcessId(tray, out var trayPid);
        if (trayPid == 0)
        {
            return new TrayIntegrityReport(true, selfRid, false, -1, 0, "TaskbarPidUnknown", "GetWindowThreadProcessId returned 0");
        }

        var trayProcess = OpenProcess(ProcessQueryLimitedInformation, false, trayPid);
        if (trayProcess == IntPtr.Zero)
        {
            return new TrayIntegrityReport(true, selfRid, false, -1, trayPid, "TaskbarProcessOpenFailed", $"OpenProcess Win32={Marshal.GetLastWin32Error()}");
        }
        try
        {
            var trayRid = GetIntegrityRid(trayProcess);
            if (trayRid < 0)
            {
                return new TrayIntegrityReport(true, selfRid, false, -1, trayPid, "TaskbarTokenUnknown", "OpenProcessToken/GetTokenInformation failed");
            }
            return new TrayIntegrityReport(true, selfRid, true, trayRid, trayPid, "Ok");
        }
        finally
        {
            CloseHandle(trayProcess);
        }
    }
}
