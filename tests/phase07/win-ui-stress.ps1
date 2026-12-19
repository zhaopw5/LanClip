#requires -Version 7.0
<#
Phase 07-R1 · R1-3 Windows continuous-sync UI responsiveness harness (SAFE: never touches the OS clipboard).

- Launches an isolated copy of the artifact with:
    LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1   -> app never reads/writes/registers the Windows clipboard
    LANCLIP_TEST_UI_TELEMETRY=1            -> app appends <dataDir>\logs\ui-telemetry.log
- Sends synthetic clips over the real v1 HTTP path `POST /api/clips` with a synthetic device token
  (the same server -> HistoryStore -> ClipboardController -> ShellForm/ClipboardPage path).
- Records only timings, counts, sequence numbers, kinds and states (never clipboard text/content/tokens).
- Own run root: %LOCALAPPDATA%\LanClipTrayAB\phase07\win-r1\<label>-<stamp> ; own PIDs/ports; refuses
  to start while another LanClip.exe or a tray/nav verification script is running (tray icon conflict).
- Never calls Get-Clipboard / Set-Clipboard / any clipboard API. It only reads the Windows clipboard
  *sequence number* (GetClipboardSequenceNumber, no content access) before/after as weak evidence.

Usage (pwsh 7):
  pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact> -Label before
  pwsh -NoProfile -File .\tests\phase07\win-ui-stress.ps1 -SourceDir <artifact> -Label after -RequirePass
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [string]$Label = 'r13',
    [int]$Rounds = 3,
    [int]$MessagesPerRound = 100,
    [int]$IntervalMs = 70,
    [int]$SettleMs = 2500,
    [int]$WaitForClearSeconds = 90,
    [string]$RunRoot = '',
    [switch]$RequirePass
)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Run with PowerShell 7 (pwsh) for UI Automation.' }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $sourceFull 'LanClip.exe'))) { throw "SourceDir missing LanClip.exe: $SourceDir" }

$defaultBase = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-r1'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $RunRoot) { $RunRoot = Join-Path $defaultBase ("$Label-$stamp") }
$runRoot = [IO.Path]::GetFullPath($RunRoot).TrimEnd('\')
$allowedRoots = @([IO.Path]::GetFullPath($defaultBase).TrimEnd('\'), [IO.Path]::GetFullPath((Join-Path $repo '.tmp\phase07\win-r1')).TrimEnd('\'))
$allowed = $false
foreach ($a in $allowedRoots) { if ($runRoot -eq $a -or $runRoot.StartsWith($a + '\', [StringComparison]::OrdinalIgnoreCase)) { $allowed = $true } }
if (-not $allowed) { throw "RunRoot must be under $($allowedRoots -join ' or '): $runRoot" }
if (Test-Path -LiteralPath $runRoot) { throw "RunRoot already exists (refusing to reuse/clean unknown content): $runRoot" }
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
$appDir = Join-Path $runRoot 'app'
Copy-Item -LiteralPath $sourceFull -Destination $appDir -Recurse -Force
$exe = Join-Path $appDir 'LanClip.exe'
$transcript = New-Object System.Collections.ArrayList
function Say([string]$m) { Write-Host $m; [void]$transcript.Add($m) }
Say "win-ui-stress label=$Label rounds=$Rounds messages=$MessagesPerRound intervalMs=$IntervalMs runRoot=$runRoot"

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class R13Win {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc p, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static string Title(IntPtr h) { var sb = new StringBuilder(512); GetWindowText(h, sb, sb.Capacity); return sb.ToString(); }
  public static string Class(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, sb.Capacity); return sb.ToString(); }
  public static long MainWindow(int pid) {
    long res = 0; EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == (uint)pid && IsWindowVisible(h)) { var t = Title(h); if (t.StartsWith("LanClip ")) res = h.ToInt64(); }
      return true; }, IntPtr.Zero);
    return res;
  }
  public static string[] TopWindows(int pid) {
    var list = new List<string>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == (uint)pid && IsWindowVisible(h)) list.Add(h.ToInt64().ToString("X") + "|" + Title(h)); return true; }, IntPtr.Zero);
    return list.ToArray();
  }
  public static long FindChild(long parent, string text) {
    long res = 0; EnumChildWindows(new IntPtr(parent), (h, l) => {
      if (IsWindowVisible(h) && Title(h) == text) { res = h.ToInt64(); return false; } return true; }, IntPtr.Zero);
    return res;
  }
  public static long FindChildAt(long parent, int left, int top, int width, int height) {
    long res = 0; EnumChildWindows(new IntPtr(parent), (h, l) => {
      if (!IsWindowVisible(h)) return true;
      RECT r; GetWindowRect(h, out r);
      int w = r.Right - r.Left, hh = r.Bottom - r.Top;
      if (Math.Abs(r.Left - left) <= 8 && Math.Abs(r.Top - top) <= 8 && Math.Abs(w - width) <= 20 && Math.Abs(hh - height) <= 24) { res = h.ToInt64(); return false; }
      return true; }, IntPtr.Zero);
    return res;
  }
  public static string ChildInfo(long h) {
    RECT r; GetClientRect(new IntPtr(h), out r); RECT w; GetWindowRect(new IntPtr(h), out w);
    POINT o = new POINT { X = 0, Y = 0 }; ClientToScreen(new IntPtr(h), ref o);
    return (r.Right - r.Left) + "," + (r.Bottom - r.Top) + "," + o.X + "," + o.Y + "," + (w.Right - w.Left) + "," + (w.Bottom - w.Top);
  }
  public static string ClientOrigin(long h) {
    RECT r; GetClientRect(new IntPtr(h), out r); POINT o = new POINT { X = 0, Y = 0 }; ClientToScreen(new IntPtr(h), ref o);
    return o.X + "," + o.Y + "," + (r.Right - r.Left) + "," + (r.Bottom - r.Top) + "," + GetDpiForWindow(new IntPtr(h));
  }
  public static bool PostClick(long h, int x, int y) {
    IntPtr p = new IntPtr(h); IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
    bool a = PostMessage(p, 0x0201, (IntPtr)1, lp); System.Threading.Thread.Sleep(50);
    bool b = PostMessage(p, 0x0202, IntPtr.Zero, lp); return a && b;
  }
  public static bool PostClickCenter(long h) {
    RECT r; GetClientRect(new IntPtr(h), out r);
    return PostClick(h, (r.Right - r.Left) / 2, (r.Bottom - r.Top) / 2);
  }
  public static void PostVScroll(long h, int code, int times, int gapMs) {
    for (int i = 0; i < times; i++) { PostMessage(new IntPtr(h), 0x0115, (IntPtr)code, IntPtr.Zero); System.Threading.Thread.Sleep(gapMs); }
  }
  public static void PostWheel(long h, int delta, int screenX, int screenY) {
    IntPtr wp = new IntPtr(unchecked((long)((uint)(delta & 0xFFFF) << 16)));
    IntPtr lp = (IntPtr)((screenY << 16) | (screenX & 0xFFFF));
    PostMessage(new IntPtr(h), 0x020A, wp, lp);
  }
  public static void PostClose(long h) { PostMessage(new IntPtr(h), 0x0112, (IntPtr)0xF060, IntPtr.Zero); }
  public static long ClipSeq() { return (long)GetClipboardSequenceNumber(); }
}
'@

$script:AncestorPids = @()
$curPid = $PID
for ($k = 0; $k -lt 8; $k++) {
    $pInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$curPid" -ErrorAction SilentlyContinue
    if (-not $pInfo) { break }
    $curPid = [int]$pInfo.ParentProcessId
    if ($curPid -le 0) { break }
    $script:AncestorPids += $curPid
}
function Get-Conflicts {
    $names = New-Object System.Collections.ArrayList
    Get-CimInstance Win32_Process -Filter "Name='LanClip.exe'" -ErrorAction SilentlyContinue | ForEach-Object { [void]$names.Add("LanClip.exe pid=$($_.ProcessId)") }
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessId -ne $PID -and ($script:AncestorPids -notcontains $_.ProcessId) -and $_.CommandLine -and ($_.CommandLine -match 'test-tray-|verify-07f-new|baseline-windows|run-07f-baseline|win-ui-stress')
    } | ForEach-Object { [void]$names.Add("script pid=$($_.ProcessId)") }
    return @($names)
}
$waitStart = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
    $conf = @(Get-Conflicts)
    if ($conf.Count -eq 0) { break }
    if ($waitStart.Elapsed.TotalSeconds -ge $WaitForClearSeconds) { throw "Conflicting LanClip/tray-test processes still running after $WaitForClearSeconds s: $($conf -join '; ')" }
    Say "waiting for no-conflict window ($($conf -join '; '))..."
    Start-Sleep -Seconds 2
}

function Read-SharedText([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    try {
        $fs = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { $sr = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8); try { return $sr.ReadToEnd() } finally { $sr.Dispose() } } finally { $fs.Dispose() }
    } catch { return '' }
}
function Read-Events([string]$path) {
    $events = New-Object System.Collections.ArrayList
    $raw = Read-SharedText $path
    foreach ($line in ($raw -split "`r?`n")) {
        if ($line -match '^(\d\d:\d\d:\d\d\.\d\d\d) t=(\d+) event=([A-Za-z0-9_]+)\s*(.*)$') {
            $clock = $matches[1]; $t = [long]$matches[2]; $ev = $matches[3]; $rest = $matches[4]
            $fields = @{}
            foreach ($kv in ($rest -split '\s+')) { if ($kv -match '^([A-Za-z0-9_]+)=(.*)$') { $fields[$matches[1]] = $matches[2] } }
            [void]$events.Add([pscustomobject]@{ clock = $clock; t = $t; event = $ev; f = $fields })
        }
    }
    return $events
}
function Get-EventField($ev, [string]$name, [string]$default = '') { if ($ev.f.ContainsKey($name)) { return [string]$ev.f[$name] } else { return $default } }
function To-Long([string]$s, [long]$default = 0) { $v = 0L; if ([long]::TryParse($s, [ref]$v)) { return $v } else { return $default } }

function Get-MainHwnd([int]$targetPid) {
    $h = 0L
    for ($i = 0; $i -lt 80; $i++) { $h = [R13Win]::MainWindow($targetPid); if ($h -ne 0) { break }; Start-Sleep -Milliseconds 100 }
    return $h
}
function Get-ListHwnd([int]$targetPid, [long]$main) {
    # Primary: UIA by accessible name (works when the tree exposes custom controls).
    try {
        $rootEl = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$main)
        $all = $rootEl.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        foreach ($e in $all) {
            if ($e.Current.Name -eq '剪贴板历史' -and $e.Current.NativeWindowHandle -ne 0) { return [long]$e.Current.NativeWindowHandle }
        }
    } catch { }
    # Fallback: geometry from the known ClipboardPage layout (client origin + DPI scale).
    try {
        $ci = [R13Win]::ClientOrigin($main).Split(',')
        $cx = [int]$ci[0]; $cy = [int]$ci[1]; $cw = [int]$ci[2]; $ch = [int]$ci[3]; $dpi = [int]$ci[4]
        $s = $dpi / 96.0
        function S([int]$n) { return [int][Math]::Round($n * $s) }
        # The list sits inside the page area (right of the 228-logical sidebar), not the whole client.
        $pageW = $cw - (S 228)
        $contentW = $pageW - 2 * (S 30)
        $railW = [Math]::Max((S 250), [Math]::Min((S 316), [int][Math]::Round($contentW * 0.295)))
        $listW = [Math]::Max((S 320), $contentW - $railW - (S 16))
        $listH = $ch - (S 54) - (S 134) - (S 18)
        $h = [R13Win]::FindChildAt($main, $cx + (S 258), $cy + (S 188), $listW, $listH)
        if ($h -ne 0) { return $h }
    } catch { }
    return 0L
}
function Find-ChildHwnd([long]$main, [string]$text) {
    for ($i = 0; $i -lt 20; $i++) {
        $h = [R13Win]::FindChild($main, $text)
        if ($h -ne 0) { return $h }
        Start-Sleep -Milliseconds 60
    }
    return 0L
}
function Wait-NavCount([string]$appLog, [int]$target) {
    for ($i = 0; $i -lt 80; $i++) {
        $txt = Read-SharedText $appLog
        $n = ([regex]::Matches($txt, 'navigate: page=')).Count
        if ($n -ge $target) { return $true }
        Start-Sleep -Milliseconds 25
    }
    return $false
}
function Invoke-Nav([long]$main, [string]$appLog, [string]$pageText, [string]$pageKey) {
    $hwnd = Find-ChildHwnd $main $pageText
    if ($hwnd -eq 0) { return [pscustomobject]@{ ok = $false; page = $pageKey; reason = 'hwnd-not-found'; wait_ms = -1 } }
    $before = ([regex]::Matches((Read-SharedText $appLog), 'navigate: page=')).Count
    $sw = [Diagnostics.Stopwatch]::StartNew()
    [void][R13Win]::PostClickCenter($hwnd)
    $ok = Wait-NavCount $appLog ($before + 1)
    $sw.Stop()
    return [pscustomobject]@{ ok = $ok; page = $pageKey; wait_ms = [int]$sw.ElapsedMilliseconds; reason = '' }
}
function Get-UiaButton([int]$targetPid, [string]$name, [int]$timeoutMs = 6000) {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $timeoutMs) {
        foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
            if ($w.Current.ProcessId -eq $targetPid) {
                try {
                    foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
                        if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name -eq $name) { return $e }
                    }
                } catch { }
            }
        }
        Start-Sleep -Milliseconds 150
    }
    return $null
}
function Close-AppSafe($proc, [long]$main, [string]$exePath) {
    $targetPid = $proc.Id
    [R13Win]::PostClose($main)
    $btn = Get-UiaButton $targetPid '退出程序' 5000
    $how = 'uia'
    if ($btn) {
        try { $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() } catch { $how = 'uia-failed' }
    } else {
        $how = 'win32-fallback'
        foreach ($tw in [R13Win]::TopWindows($targetPid)) {
            $parts = $tw.Split('|', 2)
            if ($parts.Length -eq 2 -and $parts[1] -eq '关闭 LanClip') {
                $dlg = [Convert]::ToInt64($parts[0], 16)
                $quitChild = [R13Win]::FindChild($dlg, '退出程序')
                if ($quitChild -ne 0) { [void][R13Win]::PostClickCenter($quitChild) }
            }
        }
    }
    for ($i = 0; $i -lt 80; $i++) { try { if ($proc.HasExited) { return $true } } catch { return $true }; Start-Sleep -Milliseconds 100 }
    # Last resort: stop only our own verified process.
    $cim = Get-CimInstance Win32_Process -Filter "ProcessId=$targetPid" -ErrorAction SilentlyContinue
    if ($cim -and $cim.ExecutablePath -eq $exePath) { Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $targetPid -Timeout 5 -ErrorAction SilentlyContinue } catch { } }
    return $false
}

$token = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
$tokenHash = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($token))).ToLowerInvariant()
$sha256 = [System.Security.Cryptography.SHA256]::Create()
function Get-Sha([string]$text) { return [Convert]::ToHexString($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant() }

$allRoundResults = New-Object System.Collections.ArrayList
$globalSw = [Diagnostics.Stopwatch]::StartNew()

for ($r = 1; $r -le $Rounds; $r++) {
    $interleave = ($r -eq $Rounds)
    $roundDir = Join-Path $runRoot ("round-$r")
    $data = Join-Path $roundDir 'data'
    New-Item -ItemType Directory -Force -Path $data | Out-Null
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $nowMs = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $devices = @([ordered]@{ id = 'd_r13_0000000001'; name = '手机A'; platform = 'android'; tokenHash = $tokenHash; pairedAt = $nowMs; lastSeenAt = $nowMs })
    # NOTE: ConvertTo-Json must get the array via -InputObject; piping a one-element array unrolls it to an object.
    [IO.File]::WriteAllText((Join-Path $data 'devices.json'), (ConvertTo-Json -InputObject @($devices) -Depth 4), [Text.UTF8Encoding]::new($false))
    $settings = [ordered]@{ language = 'zh'; port = $port; serverName = 'R1-3-PC'; autoStart = $false; selectedHost = $null }
    [IO.File]::WriteAllText((Join-Path $data 'settings.json'), ($settings | ConvertTo-Json -Depth 3), [Text.UTF8Encoding]::new($false))
    $appLog = Join-Path $data 'logs\app.log'; $serverLog = Join-Path $data 'logs\server.log'; $clipLog = Join-Path $data 'logs\clipboard.log'; $telemLog = Join-Path $data 'logs\ui-telemetry.log'

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $exe; $psi.WorkingDirectory = $appDir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    foreach ($a in @('--data-dir', $data, '--port', "$port")) { $psi.ArgumentList.Add($a) }
    $psi.EnvironmentVariables['LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD'] = '1'
    $psi.EnvironmentVariables['LANCLIP_TEST_UI_TELEMETRY'] = '1'
    $proc = [System.Diagnostics.Process]::Start($psi)
    Say "round $r/$Rounds start pid=$($proc.Id) port=$port interleave=$interleave data=$data"
    $roundResult = [ordered]@{ round = $r; interleave = $interleave; pid = $proc.Id; port = $port }
    try {
        $ready = $false
        $swReady = [Diagnostics.Stopwatch]::StartNew()
        while ($swReady.ElapsedMilliseconds -lt 20000) {
            try { $resp = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; if ($resp.StatusCode -eq 200) { $ready = $true; break } } catch { }
            Start-Sleep -Milliseconds 200
        }
        if (-not $ready) { throw "round ${r}: /api/ping not ready" }
        $waitLog = [Diagnostics.Stopwatch]::StartNew()
        while ($waitLog.ElapsedMilliseconds -lt 8000) { if ((Read-SharedText $appLog) -match 'tray initialization finished') { break }; Start-Sleep -Milliseconds 100 }
        Start-Sleep -Milliseconds 2000
        $main = Get-MainHwnd $proc.Id
        if ($main -eq 0) { throw "round ${r}: main window not found" }
        $listHwnd = Get-ListHwnd $proc.Id $main
        # The list control is hidden while history is empty; it is resolved lazily once clips exist
        # (for the interleaved round) or after the run for metrics. Pure rounds need no HWND.
        $seqBefore = [R13Win]::ClipSeq()
        $roundResult.clipboardSeqBefore = $seqBefore
        $roundResult.listHwnd = if ($listHwnd -ne 0) { ('0x{0:X}' -f $listHwnd) } else { 'lazy' }
        $navCountBefore = ([regex]::Matches((Read-SharedText $appLog), 'navigate: page=')).Count
        $roundResult.navCountBefore = $navCountBefore

        $client = [System.Net.Http.HttpClient]::new()
        $client.Timeout = [TimeSpan]::FromSeconds(15)
        $client.DefaultRequestHeaders.Authorization = [System.Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $token)
        $url = "http://127.0.0.1:$port/api/clips"
        $sent = New-Object System.Collections.ArrayList
        $actions = New-Object System.Collections.ArrayList
        $nextSendAt = 0L
        $sendSw = [Diagnostics.Stopwatch]::StartNew()
        $sendErrors = 0
        for ($i = 0; $i -lt $MessagesPerRound; $i++) {
            $didAction = $false
            if ($interleave) {
                if ($i -eq 20 -or $i -eq 55 -or $i -eq 90) {
                    $didAction = $true
                    if ($listHwnd -eq 0) { $listHwnd = Get-ListHwnd $proc.Id $main; $roundResult.listHwnd = ('0x{0:X}' -f $listHwnd) }
                    if ($listHwnd -eq 0) { throw "round ${r}: history list HWND not found at msg $i" }
                    $actStart = $sendSw.ElapsedMilliseconds
                    [R13Win]::PostVScroll($listHwnd, 1, 8, 22)
                    $ci = [R13Win]::ChildInfo($listHwnd).Split(',')
                    $sx = [int]$ci[2] + [int]([int]$ci[0] / 2); $sy = [int]$ci[3] + [int]([int]$ci[1] / 2)
                    [R13Win]::PostWheel($listHwnd, -360, $sx, $sy)
                    Start-Sleep -Milliseconds 140
                    [void][R13Win]::PostClick($listHwnd, 220, 260)
                    Start-Sleep -Milliseconds 120
                    [void]$actions.Add([ordered]@{ kind = 'scroll_select'; atMsg = $i; at_ms = [int]$actStart; took_ms = [int]($sendSw.ElapsedMilliseconds - $actStart) })
                } elseif ($i -eq 35) {
                    $didAction = $true
                    $actStart = $sendSw.ElapsedMilliseconds
                    $a1 = Invoke-Nav $main $appLog '文件传输' 'files'
                    Start-Sleep -Milliseconds 120
                    $a2 = Invoke-Nav $main $appLog '设备' 'devices'
                    Start-Sleep -Milliseconds 120
                    $a3 = Invoke-Nav $main $appLog '剪贴板' 'clipboard'
                    [void]$actions.Add([ordered]@{ kind = 'nav_cycle'; atMsg = $i; at_ms = [int]$actStart; took_ms = [int]($sendSw.ElapsedMilliseconds - $actStart); results = @($a1, $a2, $a3) })
                } elseif ($i -eq 75) {
                    $didAction = $true
                    $actStart = $sendSw.ElapsedMilliseconds
                    $a1 = Invoke-Nav $main $appLog '设备' 'devices'
                    Start-Sleep -Milliseconds 120
                    $a2 = Invoke-Nav $main $appLog '剪贴板' 'clipboard'
                    [void]$actions.Add([ordered]@{ kind = 'nav_cycle'; atMsg = $i; at_ms = [int]$actStart; took_ms = [int]($sendSw.ElapsedMilliseconds - $actStart); results = @($a1, $a2) })
                }
            }
            # Fixed-schedule pacing: 100 messages at a nominal 1/IntervalMs rate (default 70 ms -> ~14.3/s,
            # the same order as the recorded 100-in-6.78s phone burst). After an interleaved UI action the
            # schedule restarts from now, so the action delay is not "caught up" as a burst.
            if ($didAction -and $nextSendAt -lt $sendSw.ElapsedMilliseconds) { $nextSendAt = $sendSw.ElapsedMilliseconds }
            while ($sendSw.ElapsedMilliseconds -lt $nextSendAt) { Start-Sleep -Milliseconds 2 }
            $text = "R1-3 synthetic round $r msg $($i.ToString('000')) | " + ('signal paper 合成消息 ' * (($i % 5) + 1))
            $expSha = Get-Sha $text
            $cid = "r13-$Label-r$r-$($i.ToString('000'))"
            $payload = [ordered]@{ kind = 'text'; text = $text; clientId = $cid } | ConvertTo-Json -Compress -Depth 3
            $content = [System.Net.Http.StringContent]::new($payload, [Text.Encoding]::UTF8, 'application/json')
            $reqSw = [Diagnostics.Stopwatch]::StartNew()
            $resp = $null; $body = ''
            try {
                $resp = $client.PostAsync($url, $content).GetAwaiter().GetResult()
                $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            } catch {
                $sendErrors++
                [void]$sent.Add([pscustomobject]@{ i = $i; at_ms = [int]$sendSw.ElapsedMilliseconds; status = -1; seq = -1; sha = ''; expSha = $expSha; ms = [int]$reqSw.ElapsedMilliseconds; err = $_.Exception.GetType().Name })
                $nextSendAt += $IntervalMs
                if ($nextSendAt -lt $sendSw.ElapsedMilliseconds) { $nextSendAt = $sendSw.ElapsedMilliseconds }
                continue
            }
            $reqSw.Stop()
            $status = [int]$resp.StatusCode
            $seq = -1; $rsha = ''
            try { $j = $body | ConvertFrom-Json; if ($j.clip) { $seq = [int]$j.clip.seq; $rsha = [string]$j.clip.sha256 } } catch { }
            if ($status -ne 201 -or $seq -ne ($i + 1) -or $rsha -ne $expSha) { $sendErrors++ }
            [void]$sent.Add([pscustomobject]@{ i = $i; at_ms = [int]$sendSw.ElapsedMilliseconds; status = $status; seq = $seq; sha = $rsha; expSha = $expSha; ms = [int]$reqSw.ElapsedMilliseconds; err = '' })
            $nextSendAt += $IntervalMs
            if ($nextSendAt -lt $sendSw.ElapsedMilliseconds) { $nextSendAt = $sendSw.ElapsedMilliseconds }
        }
        $sendSw.Stop()
        $client.Dispose()
        $sendDuration = [int]$sendSw.ElapsedMilliseconds
        Say "round ${r}: sent $($sent.Count) in ${sendDuration}ms (sendErrors=$sendErrors; actions=$($actions.Count))"
        Start-Sleep -Milliseconds $SettleMs
        $seqAfter = [R13Win]::ClipSeq()
        $roundResult.clipboardSeqAfter = $seqAfter

        # ---- stop the app (graceful close prompt -> 退出程序; fallback = own verified PID only)
        $graceful = Close-AppSafe $proc $main $exe
        $roundResult.gracefulExit = $graceful
        Start-Sleep -Milliseconds 400

        # ---- history.json verification (seq/order/uniqueness/sha only; no text copied to outputs)
        $histClips = @()
        try { $hist = [IO.File]::ReadAllText((Join-Path $data 'history.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json; $histClips = @($hist.clips) } catch { }
        $histCount = $histClips.Count
        $seqs = @($histClips | ForEach-Object { [int]$_.seq })
        $shas = @($histClips | ForEach-Object { [string]$_.sha256 })
        $ids = @($histClips | ForEach-Object { [string]$_.id })
        $expectedSeqs = 1..$MessagesPerRound
        $ordered = ($seqs.Count -eq $MessagesPerRound) -and (@(Compare-Object $seqs $expectedSeqs -SyncWindow 0).Count -eq 0 -and (($seqs -join ',') -eq ($expectedSeqs -join ',')))
        $uniqueSeq = (($seqs | Select-Object -Unique).Count -eq $seqs.Count)
        $uniqueId = (($ids | Select-Object -Unique).Count -eq $ids.Count)
        $uniqueSha = (($shas | Select-Object -Unique).Count -eq $shas.Count)
        $shaMatched = 0; $shaMismatch = 0
        for ($k = 0; $k -lt $MessagesPerRound; $k++) {
            if ($k -lt $shas.Count -and $k -lt $sent.Count -and $shas[$k] -eq $sent[$k].expSha) { $shaMatched++ } else { $shaMismatch++ }
        }
        $missing = @($expectedSeqs | Where-Object { $_ -notin $seqs }).Count
        $extra = @($seqs | Where-Object { $_ -lt 1 -or $_ -gt $MessagesPerRound }).Count
        $roundResult.messages = [ordered]@{
            sent = $sent.Count; httpOk = @($sent | Where-Object { $_.status -eq 201 }).Count; sendErrors = $sendErrors
            sendDurationMs = $sendDuration; inputRatePerSec = [Math]::Round($sent.Count / [Math]::Max(0.001, $sendDuration / 1000.0), 2)
            avgRequestMs = [Math]::Round((@($sent | Measure-Object -Property ms -Average).Average), 1); maxRequestMs = [int](@($sent | Measure-Object -Property ms -Maximum).Maximum)
            historyCount = $histCount; ordered = $ordered; uniqueSeq = $uniqueSeq; uniqueId = $uniqueId; uniqueSha = $uniqueSha
            shaMatched = $shaMatched; shaMismatch = $shaMismatch; missing = $missing; extra = $extra
            seqFirst = if ($seqs.Count) { $seqs[0] } else { -1 }; seqLast = if ($seqs.Count) { $seqs[$seqs.Count - 1] } else { -1 }
        }

        # ---- telemetry / logs
        $events = @(Read-Events $telemLog)
        $ticks = @($events | Where-Object { $_.event -eq 'tick' })
        $gaps = @($ticks | ForEach-Object { To-Long (Get-EventField $_ 'gap_ms') })
        $gapSamples = @()
        foreach ($ev in $ticks) { $g = To-Long (Get-EventField $ev 'gap_ms'); if ($g -gt 0) { $gapSamples += [pscustomobject]@{ t = $ev.t; gap = $g; page = (Get-EventField $ev 'page') } } }
        $maxGap = 0; if ($gaps.Count) { $maxGap = [int](@($gaps | Measure-Object -Maximum).Maximum) }
        $topGaps = @($gapSamples | Sort-Object gap -Descending | Select-Object -First 5)
        $appText = Read-SharedText $appLog; $serverText = Read-SharedText $serverLog; $clipText = Read-SharedText $clipLog
        $stalled = @([regex]::Matches($appText, 'UI timer stalled for (\d+)ms') | ForEach-Object { [int]$_.Groups[1].Value })
        $maxStalled = 0; if ($stalled.Count) { $maxStalled = [int](@($stalled | Measure-Object -Maximum).Maximum) }
        $historyReloads = @($events | Where-Object { $_.event -eq 'history_reload' })
        $pageRefreshes = @($events | Where-Object { $_.event -eq 'page_refresh' })
        $listSets = @($events | Where-Object { $_.event -eq 'list_set' })
        $listUpdates = @($events | Where-Object { $_.event -eq 'list_update' })
        $listRelayouts = @($events | Where-Object { $_.event -eq 'list_relayout' })
        $clipUis = @($events | Where-Object { $_.event -eq 'clip_ui' })
        $navEvents = @($events | Where-Object { $_.event -eq 'navigate' })
        $scrolls = @($events | Where-Object { $_.event -eq 'list_scroll' })
        $selects = @($events | Where-Object { $_.event -eq 'list_select' })
        $copies = @($events | Where-Object { $_.event -eq 'list_copy' })
        $notices = @($events | Where-Object { $_.event -eq 'notice' })

        # reload/refresh buckets per telemetry second
        $bucket = @{}
        foreach ($ev in $historyReloads) { $key = [int][Math]::Floor($ev.t / 1000.0); if (-not $bucket.ContainsKey($key)) { $bucket[$key] = 0 }; $bucket[$key]++ }
        $bucketMax = 0; $bucketSum = 0; foreach ($v in $bucket.Values) { $bucketSum += $v; if ($v -gt $bucketMax) { $bucketMax = $v } }
        $bucketAvg = if ($bucket.Count) { [Math]::Round($bucketSum / $bucket.Count, 2) } else { 0 }
        $reloadElapsed = @($historyReloads | ForEach-Object { To-Long (Get-EventField $_ 'list_ms') })
        $getElapsed = @($historyReloads | ForEach-Object { To-Long (Get-EventField $_ 'get_ms') })
        $setElapsed = @($listSets | ForEach-Object { To-Long (Get-EventField $_ 'elapsed_ms') })
        $updateElapsed = @($listUpdates | ForEach-Object { To-Long (Get-EventField $_ 'elapsed_ms') })
        $ageMs = @($clipUis | ForEach-Object { To-Long (Get-EventField $_ 'age_ms') })
        $navElapsed = @($navEvents | ForEach-Object { To-Long (Get-EventField $_ 'elapsed_ms') })

        # scroll / selection preservation across list updates
        $scrollResetAfterScroll = 0; $scrollPreserved = 0; $selectedLost = 0
        $updateChecks = @($listSets) + @($listUpdates)
        foreach ($ev in $updateChecks) {
            $sb = To-Long (Get-EventField $ev 'scroll_before'); $sa = To-Long (Get-EventField $ev 'scroll_after')
            $ssb = To-Long (Get-EventField $ev 'selected_seq_before', '-1'); $ssa = To-Long (Get-EventField $ev 'selected_seq_after', '-1')
            if ($sb -gt 4 -and $sa -le 4) { $scrollResetAfterScroll++ }
            if ($sb -gt 4 -and $sa -gt 4) { $scrollPreserved++ }
            if ($ssb -gt 0 -and $ssa -ne $ssb) { $selectedLost++ }
        }
        $roundResult.telemetry = [ordered]@{
            tickCount = $ticks.Count; maxTickGapMs = $maxGap; stallWarnCount = $stalled.Count; maxStallWarnMs = $maxStalled
            topGaps = @($topGaps | ForEach-Object { [ordered]@{ t = $_.t; gap = $_.gap; page = $_.page } })
            pageRefreshCount = $pageRefreshes.Count; historyReloadCount = $historyReloads.Count
            reloadsPerSec = [Math]::Round($historyReloads.Count / [Math]::Max(0.001, $sendDuration / 1000.0), 2)
            reloadBucketsPerSec = [ordered]@{ seconds = $bucket.Count; max = $bucketMax; avg = $bucketAvg }
            listSetCount = $listSets.Count; listUpdateCount = $listUpdates.Count; listRelayoutCount = $listRelayouts.Count
            getClipsMs = [ordered]@{ max = if ($getElapsed.Count) { [int](@($getElapsed | Measure-Object -Maximum).Maximum) } else { 0 }; avg = if ($getElapsed.Count) { [Math]::Round((@($getElapsed | Measure-Object -Average).Average), 1) } else { 0 } }
            listSetMs = [ordered]@{ max = if ($setElapsed.Count) { [int](@($setElapsed | Measure-Object -Maximum).Maximum) } else { 0 }; avg = if ($setElapsed.Count) { [Math]::Round((@($setElapsed | Measure-Object -Average).Average), 1) } else { 0 } }
            listUpdateMs = [ordered]@{ max = if ($updateElapsed.Count) { [int](@($updateElapsed | Measure-Object -Maximum).Maximum) } else { 0 }; avg = if ($updateElapsed.Count) { [Math]::Round((@($updateElapsed | Measure-Object -Average).Average), 1) } else { 0 }; addedTotal = [int](@($listUpdates | ForEach-Object { To-Long (Get-EventField $_ 'added') } | Measure-Object -Sum).Sum) }
            clipUiEvents = $clipUis.Count; clipUiAgeMs = [ordered]@{ max = if ($ageMs.Count) { [int](@($ageMs | Measure-Object -Maximum).Maximum) } else { 0 }; avg = if ($ageMs.Count) { [Math]::Round((@($ageMs | Measure-Object -Average).Average), 1) } else { 0 } }
            navigateCount = $navEvents.Count; navigateElapsedMs = [ordered]@{ max = if ($navElapsed.Count) { [int](@($navElapsed | Measure-Object -Maximum).Maximum) } else { 0 }; avg = if ($navElapsed.Count) { [Math]::Round((@($navElapsed | Measure-Object -Average).Average), 1) } else { 0 } }
            scrollEventCount = $scrolls.Count; selectEventCount = $selects.Count; copyEventCount = $copies.Count
            scrollResetAfterScroll = $scrollResetAfterScroll; scrollPreservedUpdates = $scrollPreserved; selectedLostUpdates = $selectedLost
            noticeCount = $notices.Count; noticeErrorCount = @($notices | Where-Object { (Get-EventField $_ 'is_error') -eq '1' }).Count
            actions = @($actions)
            navAppLogCount = ([regex]::Matches($appText, 'navigate: page=')).Count
        }
        $roundResult.clipboardSafety = [ordered]@{
            listenerRegistered = ([regex]::Matches($clipText, 'clipboard format listener registered')).Count
            listenerSkipped = ([regex]::Matches($clipText, 'clipboard format listener skipped')).Count
            suppressedWrites = ([regex]::Matches($clipText, 'test seam suppressed OS clipboard write')).Count
            suppressedUiTextCopies = ([regex]::Matches($clipText, 'test seam suppressed internal UI text copy')).Count
            suppressedCaptures = ([regex]::Matches($clipText, 'test seam suppressed manual clipboard capture')).Count
            echoIgnored = ([regex]::Matches($clipText, 'echo of our own clipboard write')).Count
            wroteToPcClipboard = ([regex]::Matches($clipText, 'wrote text to PC clipboard|wrote image to PC clipboard')).Count
            serverAppliedToPc = ([regex]::Matches($serverText, 'phone clip applied to PC clipboard')).Count
            serverApplySuppressed = ([regex]::Matches($serverText, 'OS clipboard apply suppressed by test seam')).Count
            serverReceived = ([regex]::Matches($serverText, 'phone clip received:')).Count
            serverWarnOrError = @([regex]::Matches($serverText, '\[(WARN|ERROR)\]') | ForEach-Object { $_.Value }).Count
            appWarnOrError = @([regex]::Matches($appText, '\[(WARN|ERROR)\]') | ForEach-Object { $_.Value }).Count
            clipboardSeqBefore = $seqBefore; clipboardSeqAfter = $seqAfter; clipboardSeqUnchanged = ($seqBefore -eq $seqAfter)
            seamLogged = ($appText -match 'test seams active: suppressOsClipboard=True; uiTelemetry=True')
            telemetryEvents = $events.Count
        }
        $roundResult.clipboardSafety.appWarnLines = @([regex]::Matches($appText, '\[(?:WARN|ERROR)\] [^\r\n]*') | ForEach-Object { $_.Value } | Select-Object -First 8)

        # ---- acceptance (reported; exit code only when -RequirePass)
        $m = $roundResult.messages; $t = $roundResult.telemetry; $s = $roundResult.clipboardSafety
        $acc = [ordered]@{
            hundredOrderedNoLossNoDup = ($m.historyCount -eq $MessagesPerRound -and $m.ordered -and $m.uniqueSeq -and $m.uniqueId -and $m.uniqueSha -and $m.shaMatched -eq $MessagesPerRound -and $m.missing -eq 0 -and $m.extra -eq 0)
            # 100 remote clips + one suppressed write per history-copy click (list_copy events); no OS write at all.
            noEchoOrOsClipboard = ($s.listenerRegistered -eq 0 -and $s.echoIgnored -eq 0 -and $s.wroteToPcClipboard -eq 0 -and $s.serverAppliedToPc -eq 0 -and $s.serverApplySuppressed -eq $MessagesPerRound -and $s.suppressedWrites -eq ($MessagesPerRound + $t.copyEventCount))
            maxTickGapWithin1500 = ($t.maxTickGapMs -le 1500 -and $t.stallWarnCount -eq 0)
            clipUiPathCount = ($t.clipUiEvents -eq $MessagesPerRound -and $t.listSetCount + $t.listUpdateCount -gt 0)
        }
        if ($interleave) {
            $acc.interleavedActionsDone = (@($actions | Where-Object { $_.kind -eq 'scroll_select' }).Count -ge 2 -and @($actions | Where-Object { $_.kind -eq 'nav_cycle' }).Count -ge 1 -and $t.selectEventCount -ge 2 -and $t.scrollEventCount -ge 1 -and $t.navigateCount -ge 5)
            $acc.scrollPreservedWhileUpdating = ($t.scrollResetAfterScroll -eq 0 -and $t.scrollPreservedUpdates -gt 0)
            $acc.selectionPreservedWhileUpdating = ($t.selectedLostUpdates -eq 0)
        }
        $roundResult.acceptance = $acc
        $roundResult.acceptancePass = (@($acc.Values | Where-Object { $_ -eq $false }).Count -eq 0)

        [void]$allRoundResults.Add($roundResult)
        $json = $roundResult | ConvertTo-Json -Depth 8
        [IO.File]::WriteAllText((Join-Path $roundDir 'metrics.json'), $json, [Text.UTF8Encoding]::new($false))
        Say ("round {0} result: history={1} ordered={2} shaMatched={3} maxTickGapMs={4} stallWarn={5} reloads={6} listSet={7} listUpdate={8} nav={9} navMaxMs={10} scrollEvents={11} selectEvents={12} scrollReset={13} scrollPreserved={14} selLost={15} pass={16}" -f `
            $r, $m.historyCount, $m.ordered, $m.shaMatched, $t.maxTickGapMs, $t.stallWarnCount, $t.historyReloadCount, $t.listSetCount, $t.listUpdateCount, $t.navigateCount, $t.navigateElapsedMs.max, $t.scrollEventCount, $t.selectEventCount, $t.scrollResetAfterScroll, $t.scrollPreservedUpdates, $t.selectedLostUpdates, $roundResult.acceptancePass)
        if ($t.topGaps.Count) { Say ("  top gaps: " + (($t.topGaps | ForEach-Object { "$($_.gap)ms@t=$($_.t)/$($_.page)" }) -join ', ')) }
        if ($m.sendErrors -gt 0) { Say "  sendErrors=$($m.sendErrors)" }
    } catch {
        Say "round ${r} FAILED: $($_.Exception.Message)"
        Say ("  at: " + ($_.ScriptStackTrace -replace "`r?`n", ' | '))
        $roundResult.error = $_.Exception.Message
        [void]$allRoundResults.Add($roundResult)
        try { if (-not $proc.HasExited) { $cim = Get-CimInstance Win32_Process -Filter "ProcessId=$($proc.Id)" -ErrorAction SilentlyContinue; if ($cim -and $cim.ExecutablePath -eq $exe) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } } } catch { }
    }
}

$summary = [ordered]@{
    label = $Label; sourceDir = $sourceFull; exeSha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash; dllSha256 = (Get-FileHash -LiteralPath (Join-Path $appDir 'LanClip.dll') -Algorithm SHA256).Hash
    artifactVersion = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
    rounds = $Rounds; messagesPerRound = $MessagesPerRound; intervalMs = $IntervalMs
    runRoot = $runRoot; generatedAt = (Get-Date).ToString('o'); durationSec = [Math]::Round($globalSw.Elapsed.TotalSeconds, 1)
    roundsResult = @($allRoundResults)
    allPass = (@($allRoundResults | Where-Object { $_.acceptancePass -ne $true }).Count -eq 0)
}
[IO.File]::WriteAllText((Join-Path $runRoot 'result.json'), ($summary | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllLines((Join-Path $runRoot 'transcript.log'), @($transcript), [Text.UTF8Encoding]::new($false))
Say ("allPass={0} runRoot={1}" -f $summary.allPass, $runRoot)
if ($RequirePass -and -not $summary.allPass) { exit 1 }
exit 0
