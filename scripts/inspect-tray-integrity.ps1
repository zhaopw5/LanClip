# Run in an ordinary interactive Windows PowerShell / pwsh session.
# Reads process tokens and mandatory labels only. No clipboard or app data access.
# 4096 = Low, 8192 = Medium, 12288 = High (Microsoft Learn, event 4688).
[CmdletBinding()]
param([string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Run this on the Windows desktop hosting LanClip.' }

if (-not ('LanClipTrayProbeV1' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class LanClipTrayProbeV1
{
    private const int TokenIntegrityLevel = 25;
    private const uint TokenQuery = 0x0008;
    private const uint ProcessQueryLimitedInformation = 0x1000;

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr FindWindow(string lpClassName, string lpWindowName);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint desiredAccess, bool inheritHandle, uint processId);

    [DllImport("kernel32.dll")]
    private static extern bool CloseHandle(IntPtr handle);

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
            int length;
            GetTokenInformation(token, TokenIntegrityLevel, IntPtr.Zero, 0, out length);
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


    public static uint TaskbarPid()
    {
        uint id = 0;
        IntPtr window = FindWindow("Shell_TrayWnd", null);
        if (window != IntPtr.Zero) GetWindowThreadProcessId(window, out id);
        return id;
    }

    public static string ProcessLabel(uint id)
    {
        IntPtr h = OpenProcess(ProcessQueryLimitedInformation, false, id);
        if (h == IntPtr.Zero) return "unknown: OpenProcess " + Marshal.GetLastWin32Error();
        try
        {
            int rid = GetIntegrityRid(h);
            if (rid < 0) return "unknown: token unavailable";
            string level = rid >= 0x5000 ? "Protected+" : rid >= 0x4000 ? "System" :
                rid >= 0x3000 ? "High" : rid >= 0x2000 ? "Medium" :
                rid >= 0x1000 ? "Low" : "Untrusted";
            return level + " S-1-16-" + rid + " (0x" + rid.ToString("X") + ")";
        }
        finally { CloseHandle(h); }
    }

    [DllImport("advapi32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern uint GetNamedSecurityInfoW(string path, int kind, uint info,
        IntPtr owner, IntPtr group, IntPtr dacl, IntPtr sacl, out IntPtr descriptor);

    [DllImport("advapi32.dll", CharSet=CharSet.Unicode, ExactSpelling=true, SetLastError=true)]
    private static extern bool ConvertSecurityDescriptorToStringSecurityDescriptorW(
        IntPtr descriptor, uint revision, uint info, out IntPtr sddl, IntPtr length);

    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr memory);

    public static string FileLabel(string path)
    {
        // SE_FILE_OBJECT, LABEL_SECURITY_INFORMATION. No audit ACL requested.
        IntPtr descriptor;
        uint error = GetNamedSecurityInfoW(path, 1, 0x10, IntPtr.Zero, IntPtr.Zero,
            IntPtr.Zero, IntPtr.Zero, out descriptor);
        if (error != 0) return "unknown: Win32 " + error;
        IntPtr sddl = IntPtr.Zero;
        try
        {
            // Render the label-only SACL as SDDL. ML = mandatory label, LW = low,
            // ME = medium, ID = inherited, OI/CI = file/directory inheritance.
            // NOTE: ConvertSecurityDescriptorToStringSecurityDescriptorW expects
            // LABEL_SECURITY_INFORMATION (0x10), not SACL_SECURITY_INFORMATION (0x8),
            // otherwise the mandatory label is silently omitted from the SDDL.
            if (!ConvertSecurityDescriptorToStringSecurityDescriptorW(
                    descriptor, 1, 0x10, out sddl, IntPtr.Zero))
                return "unknown: conversion error " + Marshal.GetLastWin32Error();
            string value = Marshal.PtrToStringUni(sddl);
            return String.IsNullOrEmpty(value) || !value.Contains("(ML;") ?
                "no explicit or inherited label returned" : value;
        }
        finally
        {
            if (sddl != IntPtr.Zero) LocalFree(sddl);
            LocalFree(descriptor);
        }
    }
}
'@
}

function Show-LanClipProcessLabel([string]$Name, [uint32]$ProcessId) {
    $level = [LanClipTrayProbeV1]::ProcessLabel($ProcessId)
    "$Name PID=$ProcessId $level"
}
function Show-LanClipPathLabel([string]$Path) {
    "$Path => $([LanClipTrayProbeV1]::FileLabel($Path))"
}

Show-LanClipProcessLabel 'PowerShell' $PID
$taskbar = [LanClipTrayProbeV1]::TaskbarPid()
if ($taskbar) { Show-LanClipProcessLabel 'Shell_TrayWnd' $taskbar }
else { 'Shell_TrayWnd missing in this desktop' }

$session = (Get-Process -Id $PID).SessionId
$apps = @(Get-Process -Name 'LanClip','stand up' -ErrorAction SilentlyContinue |
    Where-Object { $_.SessionId -eq $session })
if (-not ($apps | Where-Object { $_.ProcessName -eq 'LanClip' })) {
    'LanClip is not running in this session. File checks still apply.'
}
foreach ($app in $apps) {
    Show-LanClipProcessLabel $app.ProcessName $app.Id
    try {
        if ($app.Path) { Show-LanClipPathLabel $app.Path }
        else { 'Running image path unavailable' }
    } catch { 'Running image path unavailable' }
}

$root = (Get-Item -LiteralPath $ProjectRoot).FullName
'--- Published exe and ancestors ---'
$itemPath = Join-Path $root 'dist\LanClip-win-x64\LanClip.exe'
while ($itemPath) {
    Show-LanClipPathLabel $itemPath
    $itemPath = [IO.Path]::GetDirectoryName($itemPath)
}
'--- Build locations (Win32 2/3 = missing file/path) ---'
foreach ($relative in 'windows','windows\obj','windows\bin','.tmp','scripts\build-windows.ps1') {
    Show-LanClipPathLabel (Join-Path $root $relative)
}
'Compare process RIDs and file labels. Do not change ACLs based on this report alone.'
