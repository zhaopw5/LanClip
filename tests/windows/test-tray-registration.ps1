# Isolated tray-registration / recovery tests for phase 05 (run with PowerShell 7/pwsh for UIA).
# Uses only a copied artifact + synthetic data under %LOCALAPPDATA%\LanClipTrayAB\traytest, free
# ports, and only stops the PIDs it launched. Never reads/writes production data or the installed
# %LOCALAPPDATA%\Programs\LanClip copy.
[CmdletBinding()]
param(
    [string]$SourceDir,
    [string]$WorkRoot
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $SourceDir) { $SourceDir = Join-Path $root 'dist\LanClip-win-x64' }
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\traytest' }
$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $sourceFull 'LanClip.exe'))) { throw "SourceDir missing LanClip.exe: $SourceDir" }

$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\traytest')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$winSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class LanClipWinTest {
    private delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern uint RegisterWindowMessage(string name);
    [DllImport("user32.dll")] private static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] private static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    private static string Title(IntPtr h) { var sb = new StringBuilder(512); GetWindowText(h, sb, sb.Capacity); return sb.ToString(); }
    public static string[] VisibleTitles(int pid) {
        var list = new List<string>();
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid && IsWindowVisible(h)) { var t = Title(h); if (t.Length > 0) list.Add(t); } return true; }, IntPtr.Zero);
        return list.ToArray();
    }
    public static bool HasVisibleMain(int pid) {
        bool found = false;
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid && IsWindowVisible(h)) { var t = Title(h); if (t.Contains("LanClip") && !t.Contains("关闭")) found = true; } return true; }, IntPtr.Zero);
        return found;
    }
    public static bool PostMainClose(int pid) {
        bool posted = false;
        // Send WM_SYSCOMMAND/SC_CLOSE (like clicking the title-bar X) so WinForms reports
        // CloseReason.UserClosing and the close-choice dialog is shown. A raw WM_CLOSE is reported
        // as TaskManagerClosing and bypasses the prompt.
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid && IsWindowVisible(h)) { var t = Title(h); if (t.Contains("LanClip") && !t.Contains("关闭")) { posted = PostMessage(h, 0x0112, (IntPtr)0xF060, IntPtr.Zero) || posted; } } return true; }, IntPtr.Zero);
        return posted;
    }
    public static int PostTaskbarCreated(int pid) {
        uint msg = RegisterWindowMessage("TaskbarCreated"); int n = 0;
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid) { if (PostMessage(h, msg, IntPtr.Zero, IntPtr.Zero)) n++; } return true; }, IntPtr.Zero);
        return n;
    }
    public static int PostTrayCallback(int pid, int ev) {
        int n = 0;
        // The main window is hidden when testing left/right tray callbacks; title matching must not
        // require IsWindowVisible.
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid) { var t = Title(h); if (t.Contains("LanClip") && !t.Contains("关闭")) { if (PostMessage(h, 0x8051, IntPtr.Zero, (IntPtr)(ev & 0xFFFF))) n++; } } return true; }, IntPtr.Zero);
        return n;
    }
    public static void RealLeftClick(int x, int y) {
        SetCursorPos(x, y); System.Threading.Thread.Sleep(140);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(70);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
    }
    public static void RealRightClick(int x, int y) {
        SetCursorPos(x, y); System.Threading.Thread.Sleep(140);
        mouse_event(0x0008, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(70);
        mouse_event(0x0010, 0, 0, 0, UIntPtr.Zero);
    }
}
'@
Add-Type -TypeDefinition $winSource -ErrorAction Stop
$uiaRoot = [System.Windows.Automation.AutomationElement]::RootElement

$script:passed = 0
$script:failed = 0
$script:appExe = Join-Path $workFull 'app\LanClip.exe'
$script:launched = New-Object System.Collections.ArrayList

function Assert([string]$Name, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { $script:passed++; Write-Host "PASS $Name" }
    else { $script:failed++; Write-Host "FAIL $Name $Detail" }
}

function Wait-Until([scriptblock]$Condition, [int]$TimeoutMs = 10000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        try { if (& $Condition) { return $true } } catch { }
        Start-Sleep -Milliseconds 200
    }
    try { return [bool](& $Condition) } catch { return $false }
}

function Get-FreePort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop(); return $port
}

function Start-TestApp([string]$DataDir, [int]$Port, [string[]]$ExtraArgs = @(), [hashtable]$EnvOverrides = @{}) {
    $saved = @{}
    foreach ($k in $EnvOverrides.Keys) {
        $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
        [Environment]::SetEnvironmentVariable($k, [string]$EnvOverrides[$k], 'Process')
    }
    try {
        $argLine = "--data-dir `"$DataDir`" --port $Port " + ($ExtraArgs -join ' ')
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $script:appExe
        $psi.Arguments = $argLine
        $psi.WorkingDirectory = (Split-Path -Parent $script:appExe)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        [void]$script:launched.Add($p.Id)
        return $p
    }
    finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
    }
}

function Stop-TestPid([int]$targetPid) {
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$targetPid" -ErrorAction SilentlyContinue
    if ($proc -and ($proc.ExecutablePath -eq $script:appExe)) {
        Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue
        try { Wait-Process -Id $targetPid -Timeout 5 -ErrorAction SilentlyContinue } catch { }
    }
}

function Test-PidAlive([int]$targetPid) {
    return [bool](Get-CimInstance Win32_Process -Filter "ProcessId=$targetPid" -ErrorAction SilentlyContinue)
}

function Get-AppLog([string]$DataDir) {
    $p = Join-Path $DataDir 'logs\app.log'
    if (Test-Path -LiteralPath $p) { return (Get-Content -LiteralPath $p -Raw -ErrorAction SilentlyContinue) }
    return ''
}

function Get-UiaButtons([int]$targetPid) {
    $names = @()
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
        if ($w.Current.ProcessId -eq $targetPid) {
            $els = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($e in $els) {
                if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name) { $names += $e.Current.Name }
            }
        }
    }
    return $names
}

function Get-UiaMenuItems([int]$targetPid) {
    $names = @()
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
        if ($w.Current.ProcessId -eq $targetPid) {
            $els = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($e in $els) {
                if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.MenuItem' -and $e.Current.Name) { $names += $e.Current.Name }
            }
        }
    }
    return $names
}

function Invoke-UiaMenuItem([int]$targetPid, [string]$name) {
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
        if ($w.Current.ProcessId -eq $targetPid) {
            $els = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($e in $els) {
                if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.MenuItem' -and $e.Current.Name -eq $name) {
                    try { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch { }
                    try { $e.GetCurrentPattern([System.Windows.Automation.LegacyIAccessiblePattern]::Pattern).DoDefaultAction(); return $true } catch { }
                }
            }
        }
    }
    return $false
}

function Click-UiaButton([int]$targetPid, [string]$name) {
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
        if ($w.Current.ProcessId -eq $targetPid) {
            $els = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($e in $els) {
                if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name -eq $name) {
                    $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                    return $true
                }
            }
        }
    }
    return $false
}

function Close-MainAndWaitDialog([int]$targetPid, [int]$TimeoutMs = 7000) {
    # SC_CLOSE can race with a just-restored window or a still-closing modal dialog; retry the X
    # until the close-choice dialog (has 退出程序) is actually present.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
        if ((Get-UiaButtons $targetPid) -contains '退出程序') { return $true }
        [void][LanClipWinTest]::PostMainClose($targetPid)
        Start-Sleep -Milliseconds 350
    }
    return ((Get-UiaButtons $targetPid) -contains '退出程序')
}

function Get-OverflowNames {
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    $ov = $wins | Where-Object { $_.Current.ClassName -eq 'TopLevelWindowForOverflowXamlIsland' } | Select-Object -First 1
    $names = @()
    if ($ov) {
        $els = $ov.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        foreach ($e in $els) {
            if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name) { $names += (($e.Current.Name -split "`n")[0]) }
        }
    }
    return $names
}

function Open-OverflowIfNeeded {
    if ((Get-OverflowNames) -contains 'LanClip · 局域网剪贴板') { return }
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    $tray = $wins | Where-Object { $_.Current.ClassName -eq 'Shell_TrayWnd' } | Select-Object -First 1
    if ($tray) {
        $els = $tray.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        foreach ($e in $els) {
            if ($e.Current.Name -eq '显示隐藏的图标') {
                try { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { }
                break
            }
        }
    }
    Start-Sleep -Milliseconds 800
}

function Get-OverflowIconElement([string]$name = 'LanClip · 局域网剪贴板') {
    $wins = $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
        if ($w.Current.ClassName -eq 'TopLevelWindowForOverflowXamlIsland') {
            $els = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            foreach ($e in $els) {
                if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name -and ((($e.Current.Name -split "`n")[0]) -eq $name)) {
                    return $e
                }
            }
        }
    }
    return $null
}

try {
    Copy-Item -LiteralPath $sourceFull -Destination (Join-Path $workFull 'app') -Recurse -Force
    Write-Host "Isolated app: $script:appExe"
    $port1 = Get-FreePort

    # T1: normal registration is actually confirmed, tray icon exists, close->tray->restore->exit works.
    Write-Host "`n=== T1 normal registration + close/minimize-to-tray/restore/exit ==="
    $d1 = Join-Path $workFull 'data1'
    $p1 = Start-TestApp -DataDir $d1 -Port $port1
    $ok1 = Wait-Until { (Get-AppLog $d1) -match 'tray initialization finished' } 15000
    Start-Sleep -Milliseconds 800
    $log1 = Get-AppLog $d1
    Assert 'T1 startup reaches tray initialization' $ok1 $log1
    Assert 'T1 registration confirmed by Shell_NotifyIconGetRect (hr=0)' (($log1 -match 'tray icon registered: NIM_ADD=true; Shell_NotifyIconGetRect=0x00000000') -and ($log1 -match 'systemRegistration=confirmed'))
    Open-OverflowIfNeeded
    $ov1 = Get-OverflowNames
    Assert 'T1 tray icon present in UIA overflow area' ($ov1 -contains 'LanClip · 局域网剪贴板') ("overflow=" + ($ov1 -join ' | '))
    $closed1 = Close-MainAndWaitDialog $p1.Id
    $dlg1 = Wait-Until { (Get-UiaButtons $p1.Id) -contains '最小化到托盘' } 5000
    $btns1 = Get-UiaButtons $p1.Id
    Assert 'T1 close dialog offers minimize-to-tray when confirmed' ($closed1 -and $dlg1 -and ($btns1 -contains '最小化到任务栏') -and ($btns1 -contains '退出程序'))
    [void](Click-UiaButton $p1.Id '最小化到托盘')
    $hidden1 = Wait-Until { ((Get-AppLog $d1) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p1.Id)) } 7000
    Assert 'T1 window hidden to tray' ($hidden1 -and (Test-PidAlive $p1.Id))
    $p1b = Start-TestApp -DataDir $d1 -Port $port1
    $restored1 = Wait-Until { [LanClipWinTest]::HasVisibleMain($p1.Id) } 8000
    Assert 'T1 second launch restores window from tray' ($restored1 -and ((Get-AppLog $d1) -match 'showing main window on request from a second launch'))
    [void](Close-MainAndWaitDialog $p1.Id)
    [void](Click-UiaButton $p1.Id '退出程序')
    $exited1 = Wait-Until { -not (Test-PidAlive $p1.Id) } 8000
    Assert 'T1 exit via close dialog releases process' $exited1

    # T2: Explorer rebuild while hidden; re-add fails -> restore window, remove tray option.
    Write-Host "`n=== T2 Explorer rebuild registration failure while hidden ==="
    $d2 = Join-Path $workFull 'data2'; $port2 = Get-FreePort
    $p2 = Start-TestApp -DataDir $d2 -Port $port2 -EnvOverrides @{ LANCLIP_TEST_FAIL_TRAY_READD = '1' }
    $ok2 = Wait-Until { (Get-AppLog $d2) -match 'tray initialization finished' } 15000
    $log2 = Get-AppLog $d2
    Assert 'T2 initial registration confirmed before rebuild' (($log2 -match 'systemRegistration=confirmed') -and ($log2 -match 'tray icon registered:'))
    [void](Close-MainAndWaitDialog $p2.Id)
    [void](Wait-Until { (Get-UiaButtons $p2.Id) -contains '最小化到托盘' } 5000)
    [void](Click-UiaButton $p2.Id '最小化到托盘')
    $hidden2 = Wait-Until { ((Get-AppLog $d2) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p2.Id)) } 7000
    Assert 'T2 window hidden to tray before rebuild' $hidden2
    Start-Sleep -Milliseconds 300
    $posted2 = [LanClipWinTest]::PostTaskbarCreated($p2.Id)
    $recovered2 = Wait-Until { [LanClipWinTest]::HasVisibleMain($p2.Id) } 8000
    Start-Sleep -Milliseconds 500
    $log2b = Get-AppLog $d2
    Assert 'T2 TaskbarCreated delivered while hidden' ($posted2 -ge 1)
    Assert 'T2 re-registration failure logged with API evidence' (($log2b -match 'tray icon re-registration after taskbar recreation: state=Failed') -and ($log2b -match 'test hook forced Shell_NotifyIcon failure'))
    Assert 'T2 hidden window restored after rebuild failure' ($recovered2 -and ((Get-AppLog $d2) -match 'taskbar was recreated and tray registration failed while the window was hidden; restoring the main window and taskbar entry'))
    [void](Close-MainAndWaitDialog $p2.Id)
    $btns2 = Get-UiaButtons $p2.Id
    Assert 'T2 close dialog no longer offers minimize-to-tray' ((-not ($btns2 -contains '最小化到托盘')) -and ($btns2 -contains '最小化到任务栏') -and ($btns2 -contains '退出程序'))
    [void](Click-UiaButton $p2.Id '退出程序')
    Assert 'T2 process exits cleanly' (Wait-Until { -not (Test-PidAlive $p2.Id) } 8000)

    # T2b: re-add returns NIM_ADD=true but shell confirmation fails -> same recovery/availability rules.
    Write-Host "`n=== T2b Explorer rebuild unconfirmed (NIM_ADD true, GetRect fails) ==="
    $d2b = Join-Path $workFull 'data2b'; $port2b = Get-FreePort
    $p2b = Start-TestApp -DataDir $d2b -Port $port2b -EnvOverrides @{ LANCLIP_TEST_FAIL_TRAY_CONFIRM_READD = '1' }
    [void](Wait-Until { (Get-AppLog $d2b) -match 'tray initialization finished' } 15000)
    Assert 'T2b initial registration confirmed' ((Get-AppLog $d2b) -match 'systemRegistration=confirmed')
    [void](Close-MainAndWaitDialog $p2b.Id)
    [void](Wait-Until { (Get-UiaButtons $p2b.Id) -contains '最小化到托盘' } 5000)
    [void](Click-UiaButton $p2b.Id '最小化到托盘')
    $hidden2b = Wait-Until { ((Get-AppLog $d2b) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p2b.Id)) } 7000
    Assert 'T2b window hidden to tray before rebuild' $hidden2b
    Start-Sleep -Milliseconds 300
    [void][LanClipWinTest]::PostTaskbarCreated($p2b.Id)
    $recovered2b = Wait-Until { [LanClipWinTest]::HasVisibleMain($p2b.Id) } 8000
    Start-Sleep -Milliseconds 400
    $log2b2 = Get-AppLog $d2b
    Assert 'T2b rebuild unconfirmed state logged (GetRect failed; no duplicate add)' (($log2b2 -match 'tray icon re-registration after taskbar recreation: state=Unconfirmed') -and ($log2b2 -match 'getRectHr=0x80070490') -and ($log2b2 -match 'no duplicate NIM_ADD attempted'))
    Assert 'T2b window restored when registration is unconfirmed' $recovered2b
    [void](Close-MainAndWaitDialog $p2b.Id)
    Assert 'T2b close dialog excludes minimize-to-tray' (-not ((Get-UiaButtons $p2b.Id) -contains '最小化到托盘'))
    [void](Click-UiaButton $p2b.Id '退出程序')
    Assert 'T2b process exits cleanly' (Wait-Until { -not (Test-PidAlive $p2b.Id) } 8000)

    # T2c: Explorer rebuild succeeds while hidden -> registration confirmed again, window stays hidden.
    Write-Host "`n=== T2c Explorer rebuild succeeds while hidden ==="
    $d2c = Join-Path $workFull 'data2c'; $port2c = Get-FreePort
    $p2c = Start-TestApp -DataDir $d2c -Port $port2c
    [void](Wait-Until { (Get-AppLog $d2c) -match 'tray initialization finished' } 15000)
    [void](Close-MainAndWaitDialog $p2c.Id)
    [void](Wait-Until { (Get-UiaButtons $p2c.Id) -contains '最小化到托盘' } 5000)
    [void](Click-UiaButton $p2c.Id '最小化到托盘')
    $hidden2c = Wait-Until { ((Get-AppLog $d2c) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p2c.Id)) } 7000
    Assert 'T2c window hidden to tray before rebuild' $hidden2c
    Start-Sleep -Milliseconds 300
    [void][LanClipWinTest]::PostTaskbarCreated($p2c.Id)
    $readd2c = Wait-Until { (Get-AppLog $d2c) -match 'tray icon re-registration after taskbar recreation: state=Confirmed' } 8000
    Assert 'T2c successful rebuild re-registration confirmed' $readd2c (Get-AppLog $d2c)
    Assert 'T2c window remains hidden when re-registration succeeds' (-not ([LanClipWinTest]::HasVisibleMain($p2c.Id)))
    $p2cSecond = Start-TestApp -DataDir $d2c -Port $port2c
    Assert 'T2c second launch restores window after rebuild' (Wait-Until { [LanClipWinTest]::HasVisibleMain($p2c.Id) } 8000)
    [void](Close-MainAndWaitDialog $p2c.Id)
    [void](Click-UiaButton $p2c.Id '退出程序')
    Assert 'T2c process exits cleanly' (Wait-Until { -not (Test-PidAlive $p2c.Id) } 8000)

    # T3: initial NIM_ADD failure -> no tray option, main window and taskbar entry stay.
    Write-Host "`n=== T3 initial registration failure ==="
    $d3 = Join-Path $workFull 'data3'; $port3 = Get-FreePort
    $p3 = Start-TestApp -DataDir $d3 -Port $port3 -EnvOverrides @{ LANCLIP_TEST_FAIL_TRAY_ADD = '1' }
    [void](Wait-Until { (Get-AppLog $d3) -match 'tray initialization finished' } 15000)
    Start-Sleep -Milliseconds 600
    $log3 = Get-AppLog $d3
    Assert 'T3 initial registration failure logged' (($log3 -match 'tray registration failed: test hook forced Shell_NotifyIcon failure') -and ($log3 -match 'systemRegistration=Failed'))
    Assert 'T3 main window remains visible/recoverable' ([LanClipWinTest]::HasVisibleMain($p3.Id))
    [void](Close-MainAndWaitDialog $p3.Id)
    $btns3 = Get-UiaButtons $p3.Id
    Assert 'T3 close dialog offers taskbar/exit but not minimize-to-tray' ((-not ($btns3 -contains '最小化到托盘')) -and ($btns3 -contains '最小化到任务栏') -and ($btns3 -contains '退出程序'))
    [void](Click-UiaButton $p3.Id '退出程序')
    Assert 'T3 process exits cleanly' (Wait-Until { -not (Test-PidAlive $p3.Id) } 8000)

    # T4: --minimized with confirmed registration hides to tray; second launch restores.
    Write-Host "`n=== T4 --minimized with confirmed tray registration ==="
    $d4 = Join-Path $workFull 'data4'; $port4 = Get-FreePort
    $p4 = Start-TestApp -DataDir $d4 -Port $port4 -ExtraArgs @('--minimized')
    [void](Wait-Until { (Get-AppLog $d4) -match 'tray initialization finished' } 15000)
    $startedHidden4 = Wait-Until { ((Get-AppLog $d4) -match 'starting minimized: tray registration confirmed; hiding to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p4.Id)) } 6000
    Assert 'T4 confirmed --minimized hides to tray' $startedHidden4
    $p4b = Start-TestApp -DataDir $d4 -Port $port4
    $restored4 = Wait-Until { [LanClipWinTest]::HasVisibleMain($p4.Id) } 8000
    Assert 'T4 second launch restores minimized-to-tray window' $restored4
    [void](Close-MainAndWaitDialog $p4.Id)
    [void](Click-UiaButton $p4.Id '退出程序')
    Assert 'T4 process exits cleanly' (Wait-Until { -not (Test-PidAlive $p4.Id) } 8000)

    # T5: --minimized with unconfirmed registration keeps a visible taskbar button and no tray option.
    Write-Host "`n=== T5 --minimized with unconfirmed registration ==="
    $d5 = Join-Path $workFull 'data5'; $port5 = Get-FreePort
    $p5 = Start-TestApp -DataDir $d5 -Port $port5 -ExtraArgs @('--minimized') -EnvOverrides @{ LANCLIP_TEST_FAIL_TRAY_CONFIRM = '1' }
    [void](Wait-Until { (Get-AppLog $d5) -match 'tray initialization finished' } 15000)
    $kept5 = Wait-Until { ((Get-AppLog $d5) -match 'starting minimized: tray registration not confirmed; keeping a taskbar button') -and [LanClipWinTest]::HasVisibleMain($p5.Id) } 6000
    $log5 = Get-AppLog $d5
    Assert 'T5 unconfirmed registration logged (NIM_ADD true, GetRect failed)' (($log5 -match 'systemRegistration=Unconfirmed') -and ($log5 -match 'NIM_ADD=true; Shell_NotifyIconGetRect=0x80070490'))
    Assert 'T5 --minimized keeps a visible taskbar window instead of hiding' $kept5
    [void](Close-MainAndWaitDialog $p5.Id)
    Assert 'T5 close dialog excludes minimize-to-tray when unconfirmed' (-not ((Get-UiaButtons $p5.Id) -contains '最小化到托盘'))
    [void](Click-UiaButton $p5.Id '退出程序')
    Assert 'T5 process exits cleanly' (Wait-Until { -not (Test-PidAlive $p5.Id) } 8000)

    # T6 (Phase 05-R): REAL shell tray callback chain while the window is hidden:
    # - UIA Invoke on the actual overflow icon -> shell callback to the dedicated tray window -> restore.
    # - right-click with real mouse at the actual icon -> context menu -> quit.
    Write-Host "`n=== T6 real Shell tray interaction while hidden (icon UIA Invoke + real right-click) ==="
    $d6 = Join-Path $workFull 'data6'; $port6 = Get-FreePort
    $p6 = Start-TestApp -DataDir $d6 -Port $port6
    [void](Wait-Until { (Get-AppLog $d6) -match 'tray initialization finished' } 15000)
    [void](Close-MainAndWaitDialog $p6.Id)
    [void](Wait-Until { (Get-UiaButtons $p6.Id) -contains '最小化到托盘' } 5000)
    [void](Click-UiaButton $p6.Id '最小化到托盘')
    $hidden6 = Wait-Until { ((Get-AppLog $d6) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p6.Id)) } 7000
    Assert 'T6 window hidden before real tray interaction' $hidden6
    Open-OverflowIfNeeded
    $icon6 = Get-OverflowIconElement
    $iconFound6 = $null -ne $icon6
    $logBeforeClick6 = Get-AppLog $d6
    Assert 'T6 real tray icon exists in overflow while window hidden' $iconFound6
    if ($iconFound6) {
        try { $icon6.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { }
    }
    $leftRestored = Wait-Until { [LanClipWinTest]::HasVisibleMain($p6.Id) } 6000
    Assert 'T6 real tray icon activation (Shell callback) restores hidden window' $leftRestored
    [void](Close-MainAndWaitDialog $p6.Id)
    [void](Wait-Until { (Get-UiaButtons $p6.Id) -contains '最小化到托盘' } 5000)
    [void](Click-UiaButton $p6.Id '最小化到托盘')
    [void](Wait-Until { ((Get-AppLog $d6) -match 'window hidden to tray') -and -not ([LanClipWinTest]::HasVisibleMain($p6.Id)) } 7000)
    Open-OverflowIfNeeded
    $icon6b = Get-OverflowIconElement
    $br6 = if ($icon6b) { $icon6b.Current.BoundingRectangle } else { $null }
    if ($br6 -and $br6.Width -gt 0) {
        [LanClipWinTest]::RealRightClick([int]($br6.Left + $br6.Width / 2), [int]($br6.Top + $br6.Height / 2))
    }
    $menuItems = @()
    $menuShown = Wait-Until { $script:lastMenuItems = @(Get-UiaMenuItems $p6.Id); return ($script:lastMenuItems -contains '退出') } 6000
    $menuItems = @($script:lastMenuItems)
    Assert 'T6 real right-click on tray icon opens menu (打开/同步/日志/退出)' (($null -ne $icon6b) -and $menuShown -and ($menuItems -contains '打开 LanClip') -and ($menuItems -contains '同步当前剪贴板') -and ($menuItems -contains '查看日志')) ("items=" + ($menuItems -join ' | '))
    [void](Invoke-UiaMenuItem $p6.Id '退出')
    $quit6 = Wait-Until { -not (Test-PidAlive $p6.Id) } 8000
    Assert 'T6 real tray menu quit exits the app' ($menuShown -and $quit6)

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (T1-T6)"
}
finally {
    foreach ($launchedPid in @($script:launched)) {
        try { if (Test-PidAlive ([int]$launchedPid)) { Stop-TestPid ([int]$launchedPid) } } catch { }
    }
    if ($script:failed -eq 0 -and (Test-Path -LiteralPath $workFull)) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
    elseif (Test-Path -LiteralPath $workFull) {
        Write-Host "Preserved test work root for inspection: $workFull"
    }
}
