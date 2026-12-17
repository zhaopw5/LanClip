using System.Runtime.InteropServices;

namespace LanClip.Core;

/// <summary>
/// Windows only shows notification-area icons from processes whose integrity level is not lower than
/// the taskbar's. When Explorer runs elevated (common on admin desktops and after some shell restarts),
/// a normal app cannot add a tray icon at all. We detect that case so the app can request an elevated
/// restart (UAC) and, if the user declines, avoid hiding the window into a tray that has no icon.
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

    /// <summary>True when Shell_TrayWnd belongs to a higher-integrity process than this one.</summary>
    public static bool IsTaskbarElevatedAboveCurrent()
    {
        try
        {
            var tray = FindWindow("Shell_TrayWnd", null);
            if (tray == IntPtr.Zero) return false;
            GetWindowThreadProcessId(tray, out var trayPid);
            if (trayPid == 0) return false;
            var trayProcess = OpenProcess(ProcessQueryLimitedInformation, false, trayPid);
            if (trayProcess == IntPtr.Zero) return false;
            try
            {
                var trayRid = GetIntegrityRid(trayProcess);
                var selfRid = GetIntegrityRid(GetCurrentProcess());
                return trayRid > 0 && selfRid > 0 && trayRid > selfRid;
            }
            finally
            {
                CloseHandle(trayProcess);
            }
        }
        catch
        {
            return false;
        }
    }
}
