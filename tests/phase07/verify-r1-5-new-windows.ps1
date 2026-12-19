# Phase 07-R1 / R1-5 — NEW-build Windows verification in the SAFE SEAM MODE (R1-1 compliant).
#
# DEFAULT = SKIP.  This script only runs with -SeamMode; it launches the NEW build with
#   LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1  (app never reads/writes/registers the OS clipboard)
#   LANCLIP_TEST_UI_TELEMETRY=1           (app logs timing/counts only to <dataDir>\logs\ui-telemetry.log)
# The test process itself never calls any OS clipboard API (clipboard-safety.ps1 guard; counters printed),
# never snapshots/restores, never reads clipboard text.  BEFORE any POST it verifies the seam evidence in
# the app's logs and aborts (no POST) if the seam is not active.  No old 0.1.4 program is launched.
#
# Covers (R1-5):
#   S0 identity + seam evidence (must fail before any POST if absent)
#   S1 locator selftest on 0 / 1 / 115 synthetic-history datasets (name+AutomationId/hwnd, sidebar scope,
#      page-unique markers: 发送当前剪贴板 / 返回剪贴板 / 配对二维码; every click must change page)
#   S2 100 real round-trips = 200 page switches (50 x clipboard<->文件传输, 50 x clipboard<->设备):
#      each switch verified by page-unique UIA marker + telemetry navigate page= delta + actual count;
#      start=clipboard, end=clipboard; 20 phone texts posted during navigation (every 5 rounds).
#   S3 sync/logs: seq contiguous, no dup, no pc echo; server.log seam-suppressed count == posts; no real
#      OS clipboard write/listener lines; listener/service/clipboard-window/tray-window counts == 1.
#   S4 disconnect/recover 10 (raw in-flight long-poll close; health after each; same PID/listener/service)
#   S5 close->minimize to tray->second launch restore 30 cycles (tray HWND same+live+GetRect S_OK; hidden/restored)
#   S6 clean exit via dialog + relaunch 10 cycles (port released, seq preserved, one listener, seam still on)
#   S7 final exit, port free, data dir inventory (no transfers/security/.part), evidence copy + cleanup.
#
# Tray-icon coordination: S5/S6 use the real tray icon. Do NOT run while win-dev/root tray tests are active;
# run with -SkipTray/-SkipExitCycles first if needed and coordinate a tray window before running S5.
#
# Usage: pwsh -NoProfile -File tests\phase07\verify-r1-5-new-windows.ps1 -SeamMode [-SkipTray] [-SkipExitCycles]
[CmdletBinding()]
param(
    [string]$Artifact = '',
    [string]$EvidenceRoot = '',
    [string]$RunId = '',
    [switch]$SeamMode,
    [int]$RoundTrips = 100,
    [int]$TrayCycles = 30,
    [int]$ExitCycles = 10,
    [int]$Reconnect = 10,
    [switch]$SkipSelftest,
    [switch]$SkipNav,
    [switch]$SkipTray,
    [switch]$SkipExitCycles,
    [switch]$SkipReconnect,
    [switch]$RunProtocolMatrix
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not $SeamMode) {
    Write-P7Skip -Entry 'verify-r1-5-new-windows.ps1' -Reason 'R1-5 new-build check; default = SKIP. Runs only with -SeamMode against a NEW build that logs the LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 seam; old 0.1.4 is never launched; no OS clipboard access/snapshot by this process.'
    exit 0
}
if (Test-P7IsolatedSession) { throw 'Do not run R1-5 seam mode with LANCLIP_CLIPBOARD_ISOLATION set; this script is for the new-build suppression seam only.' }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Artifact) { $Artifact = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-dev\artifact' }
if (-not $EvidenceRoot) { $EvidenceRoot = Join-Path $repo '.tmp\phase07\logs' }
if (-not (Test-Path -LiteralPath (Join-Path $Artifact 'LanClip.exe'))) { throw "new artifact missing LanClip.exe: $Artifact" }
$artifactFull = (Resolve-Path -LiteralPath $Artifact).Path.TrimEnd('\')
if (-not $RunId) { $RunId = 'r1-5-new-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
$ev = Join-Path $EvidenceRoot "run-$RunId"
$runRoot = Join-Path $env:LOCALAPPDATA "LanClipTrayAB\phase07\qa-$RunId"
$prefix = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07')).TrimEnd('\') + '\'
if (-not ([IO.Path]::GetFullPath($runRoot)).StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw "runRoot outside phase07 root: $runRoot" }
if (Test-Path -LiteralPath $runRoot) { throw "runRoot exists: $runRoot" }
if (Test-Path -LiteralPath $ev) { throw "evidence dir exists: $ev" }
New-Item -ItemType Directory -Force -Path $runRoot, $ev | Out-Null
$script:Launched = New-Object System.Collections.ArrayList
$script:AppPids = New-Object System.Collections.ArrayList
$script:Passed = 0; $script:Failed = 0; $script:Notes = New-Object System.Collections.ArrayList
$script:StartedAt = Get-Date
$transcript = Join-Path $ev 'transcript.log'
function Log([string]$m) { $l = ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss.fff'), $m); [IO.File]::AppendAllText($transcript, $l + "`n", [Text.UTF8Encoding]::new($false)); Write-Host $l }
function Note([string]$m) { [void]$script:Notes.Add($m); Log "NOTE $m" }
function Assert([string]$n, [bool]$c, [string]$d = '') { if ($c) { $script:Passed++; Log "PASS $n" } else { $script:Failed++; Log "FAIL $n | $d" } }

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$srcWin = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Phase07R15Win {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("shell32.dll")] private static extern int Shell_NotifyIconGetRect(ref NII id, out RECT r);
  [StructLayout(LayoutKind.Sequential)] private struct NII { public uint cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }
  [StructLayout(LayoutKind.Sequential)] private struct RECT { public int Left,Top,Right,Bottom; }
  public static string[] TopWindows(int pid) { var list=new List<string>(); EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); list.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+sb.ToString()); } return true; }, IntPtr.Zero); return list.ToArray(); }
  public static int RectHr(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; return Shell_NotifyIconGetRect(ref id,out r); }
  public static string RectText(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; int hr=Shell_NotifyIconGetRect(ref id,out r); return "hr=0x"+hr.ToString("X8")+" rect=("+r.Left+","+r.Top+","+r.Right+","+r.Bottom+")"; }
  public static bool PostScClose(long h) { return PostMessage(new IntPtr(h), 0x0112, (IntPtr)0xF060, IntPtr.Zero); }
  public static bool PostClick(long h, int x, int y) { IntPtr lp=(IntPtr)((y<<16)|(x&0xFFFF)); bool a=PostMessage(new IntPtr(h),0x0201,(IntPtr)1,lp); System.Threading.Thread.Sleep(70); bool b=PostMessage(new IntPtr(h),0x0202,IntPtr.Zero,lp); return a&&b; }
}
'@
Add-Type -TypeDefinition $srcWin
function Get-TopWindows([int]$procId) { $o=@(); foreach($s in [Phase07R15Win]::TopWindows($procId)){ $p=$s -split '\|',3; $o += [pscustomobject]@{ Hwnd=[long]$p[0]; Visible=($p[1] -eq '1'); Title=$p[2] } }; return $o }
function Get-MainHwnd([int]$procId) { $w = Get-TopWindows $procId | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' } | Select-Object -First 1; if ($w) { return $w.Hwnd }; return [long]0 }
function Get-TrayHwnd([int]$procId) { $w = Get-TopWindows $procId | Where-Object { $_.Title -eq 'LanClip Tray Host' } | Select-Object -First 1; if ($w) { return $w.Hwnd }; return [long]0 }
function Wait-Until([scriptblock]$cond, [int]$ms = 10000) { $sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.ElapsedMilliseconds -lt $ms){ try { if (& $cond) { return $true } } catch {}; Start-Sleep -Milliseconds 100 }; return $false }
function Wait-Page([int]$procId, [string]$page, [int]$ms = 6000, [int]$settleMs = 500) {
    # Let the UI thread process the click / build the page before polling UIA (polling the full tree every
    # 100ms can itself keep a busy UI thread busy on large histories).
    if ($settleMs -gt 0) { Start-Sleep -Milliseconds $settleMs }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) {
        if ((Get-PageState $procId) -eq $page) { return $true }
        Start-Sleep -Milliseconds 300
    }
    return $false
}
function Read-Log([string]$data, [string]$name = 'app.log') { $p=Join-Path $data "logs\$name"; if (Test-Path -LiteralPath $p) { try { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8) } catch { return '' } }; return '' }
function Wait-Log([string]$data, [string]$pattern, [int]$ms = 20000) { return (Wait-Until { (Read-Log $data 'app.log') -match $pattern } $ms) }
function Count-Log([string]$data, [string]$name, [string]$pattern) { return ([regex]::Matches((Read-Log $data $name), $pattern)).Count }
function Get-FreePort { $l=[System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback,0); $l.Start(); $p=$l.LocalEndpoint.Port; $l.Stop(); return $p }
function Get-ListenerPids([int]$port) { return @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique) }
function Get-PidListenPorts([int]$procId) { return @(Get-NetTCPConnection -State Listen -OwningProcess $procId -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalPort -Unique) }
function Wait-Ping([int]$port, [int]$ms = 25000) { return (Wait-Until { try { $r=Invoke-WebRequest -Uri "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; return ($r.StatusCode -eq 200) } catch { return $false } } $ms) }
function Get-Sha256Hex([string]$s) { return ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($s)))).ToLowerInvariant() }
function Invoke-Api([string]$method, [string]$path, $body = $null, [string]$token = '', [int]$timeoutSec = 20) {
    $headers = @{}; if ($token) { $headers['Authorization'] = "Bearer $token" }
    $params = @{ Uri = ($script:BaseUrl + $path); Method = $method; UseBasicParsing = $true; TimeoutSec = $timeoutSec; SkipHttpErrorCheck = $true; Headers = $headers }
    if ($null -ne $body) { $params['Body'] = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 8 -Compress)); $params['ContentType'] = 'application/json; charset=utf-8' }
    $r = Invoke-WebRequest @params; $content = $r.Content; if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    $parsed = $null; if ($content) { try { $parsed = $content | ConvertFrom-Json } catch {} }
    return [pscustomobject]@{ Status=[int]$r.StatusCode; Json=$parsed; Text=[string]$content }
}

# ---------------- UIA: traverse from RootElement (full tree; role can be Button or Pane depending on state) ----------------
function Get-ProcElements([int]$procId) {
    $out = New-Object System.Collections.ArrayList
    try {
        $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $procId)
        $tops = @([System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, $cond))
        foreach ($w in $tops) {
            [void]$out.Add($w)
            try { foreach ($e in @($w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))) { [void]$out.Add($e) } } catch {}
        }
    } catch {}
    return $out.ToArray()
}
function Get-ElementNames([int]$procId) {
    $names = New-Object System.Collections.ArrayList
    foreach ($e in (Get-ProcElements $procId)) { try { $n = $e.Current.Name; if ($n) { [void]$names.Add($n) } } catch {} }
    return $names.ToArray()
}
function Get-PageState([int]$procId) {
    $names = @(Get-ElementNames $procId)
    # Page-unique ACCESSIBLE controls (verified in source: ClipboardPage send button; FilesPage back/devices
    # buttons; DevicesPage QR image / address combo).  Custom-drawn headline text is NOT exposed via UIA.
    $mClip = @($names | Where-Object { $_ -eq '发送当前剪贴板' }).Count -gt 0
    $mFiles = @($names | Where-Object { $_ -eq '返回剪贴板' -or $_ -eq '查看设备配对' }).Count -gt 0
    $mDev = @($names | Where-Object { $_ -eq '配对二维码' -or $_ -eq '电脑地址' -or $_ -like '*配对二维码*' }).Count -gt 0
    $hit = @(); if ($mClip) { $hit += 'clipboard' }; if ($mFiles) { $hit += 'files' }; if ($mDev) { $hit += 'devices' }
    if ($hit.Count -eq 1) { return $hit[0] }; if ($hit.Count -eq 0) { return 'unknown' }; return ('ambiguous:' + ($hit -join '+'))
}
$script:NavMeta = [ordered]@{
    '剪贴板' = @{ page = 'clipboard'; aids = @('nav-clipboard', 'nav-clipboard-item', 'navclipboard') }
    '文件传输' = @{ page = 'files'; aids = @('nav-files', 'nav-files-item', 'navfiles') }
    '设备' = @{ page = 'devices'; aids = @('nav-devices', 'nav-devices-item', 'navdevices') }
}
function Find-NavElement([int]$procId, [string]$name) {
    $meta = $script:NavMeta[$name]; if (-not $meta) { return $null }
    $main = Get-MainHwnd $procId; $mainEl = $null
    if ($main -ne 0) { try { $mainEl = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$main) } catch {} }
    $ml = 0.0; $mw = 2000.0; if ($mainEl) { $mr = $mainEl.Current.BoundingRectangle; $ml = $mr.Left; $mw = [Math]::Max(400.0, $mr.Width) }
    $cands = @()
    foreach ($e in (Get-ProcElements $procId)) {
        try {
            $n = $e.Current.Name; $aid = [string]$e.Current.AutomationId; $h = [long]$e.Current.NativeWindowHandle
            if ($h -eq 0) { continue }
            $ct = ($e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', '')
            $r = $e.Current.BoundingRectangle
            $aidMatch = $false
            if ($aid) { foreach ($a in $meta.aids) { if ($aid -ieq $a) { $aidMatch = $true } }; if ($aid -match ('(?i)(nav|sidebar).*(clip|file|device)') -and (($name -eq '剪贴板' -and $aid -match 'clip') -or ($name -eq '文件传输' -and $aid -match 'file') -or ($name -eq '设备' -and $aid -match 'device'))) { $aidMatch = $true } }
            if (-not $aidMatch -and $n -ne $name) { continue }
            if ($r.Width -le 0 -or $r.Height -le 0) { continue }
            $inSidebar = ($r.Left -lt ($ml + 0.35 * $mw)) -and ($r.Left -ge ($ml - 30))
            if ($inSidebar) {
                $rank = 0; if ($aidMatch) { $rank += 10 }; if ($ct -eq 'Button') { $rank += 5 }; if ($n -eq $name) { $rank += 3 }
                $cands += [pscustomobject]@{ El = $e; Hwnd = $h; Left = $r.Left; Top = $r.Top; Width = $r.Width; Height = $r.Height; Ct = $ct; Aid = $aid; Rank = $rank }
            }
        } catch {}
    }
    if (-not $cands) { return $null }
    return ($cands | Sort-Object Rank -Descending | Select-Object -First 1)
}
function Click-Nav([int]$procId, [string]$name, [int]$waitMs = 6000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $expectedPage = $script:NavMeta[$name].page
    $before = Get-PageState $procId
    if ($before -eq $expectedPage) {
        # A click must CHANGE the page; being already on the target is NOT a switch and must not count.
        return [pscustomobject]@{ Ok=$false; Reason="already on $expectedPage before click (no switch)"; Before=$before; After=$before; ElapsedMs=[int]$sw.ElapsedMilliseconds; Hwnd=0; Ct=''; Aid=''; Clicked=$false }
    }
    $c = $null; $clicked = $false; $ok = $false
    for ($attempt = 0; $attempt -lt 2 -and -not $ok; $attempt++) {
        $c = Find-NavElement $procId $name
        if (-not $c) { Start-Sleep -Milliseconds 200; continue }
        try { $clicked = [Phase07R15Win]::PostClick([long]$c.Hwnd, [int]($c.Width / 2), [int]($c.Height / 2)) } catch { $clicked = $false }
        $ok = Wait-Page $procId $expectedPage $waitMs 500
        if (-not $ok) {
            # fallback: UIA Invoke if the control supports it (does not touch clipboard; just a click)
            try { $c.El.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); $clicked = $true; $ok = Wait-Page $procId $expectedPage 2500 300 } catch {}
        }
        if (-not $ok) { Start-Sleep -Milliseconds 350 }
    }
    $after = Get-PageState $procId
    $isOk = ($ok -and $after -eq $expectedPage -and $before -ne $expectedPage)
    $reason = if ($isOk) { 'ok' } elseif ($after -eq $before) { "page did not change from $before to $expectedPage after 2 click attempts" } else { "unexpected page $after (wanted $expectedPage)" }
    $h = 0; $ct = ''; $aid = ''; if ($c) { $h = $c.Hwnd; $ct = $c.Ct; $aid = $c.Aid }
    if ($isOk) { Start-Sleep -Milliseconds 150 }
    return [pscustomobject]@{ Ok=$isOk; Reason=$reason; Before=$before; After=$after; ElapsedMs=[int]$sw.ElapsedMilliseconds; Hwnd=$h; Ct=$ct; Aid=$aid; Clicked=$clicked }
}

function Find-CloseDialog([int]$procId, [int]$ms = 8000) {
    $script:dlgRef = $null
    [void](Wait-Until { $script:dlgRef = Get-TopWindows $procId | Where-Object { $_.Visible -and $_.Title -match '关闭 LanClip|Close LanClip' } | Select-Object -First 1; return [bool]$script:dlgRef } $ms)
    return $script:dlgRef
}
function Invoke-DialogButton([int]$procId, [string[]]$names) {
    foreach ($e in (Get-ProcElements $procId)) {
        try {
            $n = $e.Current.Name; if ($names -notcontains $n) { continue }
            $ct = ($e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', ''); if ($ct -ne 'Button') { continue }
            try { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch {}
            $h = [long]$e.Current.NativeWindowHandle; if ($h -ne 0) { $r = $e.Current.BoundingRectangle; if ([Phase07R15Win]::PostClick([long]$h, [int]($r.Width / 2), [int]($r.Height / 2))) { return $true } }
        } catch {}
    }
    return $false
}
function Exit-ByDialog([int]$procId, [System.Diagnostics.Process]$p) {
    $main = Get-MainHwnd $procId; if ($main -eq 0) { return $false }
    [void][Phase07R15Win]::PostScClose($main)
    $dlg = Find-CloseDialog $procId 8000; if (-not $dlg) { return $false }
    $clicked = Invoke-DialogButton $procId @('退出程序', 'Quit LanClip')
    if (-not $clicked) { return $false }
    return (Wait-Until { $p.HasExited } 10000)
}
function Minimize-ToTray([int]$procId, [System.Diagnostics.Process]$p) {
    $main = Get-MainHwnd $procId; if ($main -eq 0) { return $false }
    [void][Phase07R15Win]::PostScClose($main)
    $dlg = Find-CloseDialog $procId 8000; if (-not $dlg) { return $false }
    if (-not (Invoke-DialogButton $procId @('最小化到托盘', 'Minimize to tray'))) { return $false }
    return (Wait-Until { (-not (Get-TopWindows $procId | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' })) -and (Count-Log $script:MainData 'app.log' 'window hidden to tray') -gt 0 } 8000)
}

# ---------------- seeding synthetic data ----------------
$script:Token = -join (1..64 | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
$script:TokenHash = Get-Sha256Hex $script:Token
$tokenFile = Join-Path $runRoot 'qa-token.txt'
[IO.File]::WriteAllText($tokenFile, $script:Token, [Text.UTF8Encoding]::new($false))
function Seed-Data([string]$dir, [int]$port, [int]$clipCount) {
    New-Item -ItemType Directory -Force -Path $dir, (Join-Path $dir 'logs'), (Join-Path $dir 'media') | Out-Null
    $settings = [ordered]@{ language='zh'; port=$port; serverName='QA-R15-PC'; autoStart=$false; selectedHost=$null }
    [IO.File]::WriteAllText((Join-Path $dir 'settings.json'), ($settings | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $dev = @([ordered]@{ id='d_aaaaaaaaaaaaaaa1'; name='QA-R15-Phone'; platform='android'; tokenHash=$script:TokenHash; pairedAt=($now-60000); lastSeenAt=$now })
    # NOTE: -InputObject keeps a single-element array as a JSON array (pipeline would unroll it and the
    # app's DeviceStore would reject a bare object: "devices load failed, starting empty").
    [IO.File]::WriteAllText((Join-Path $dir 'devices.json'), (ConvertTo-Json -InputObject $dev -Depth 5), [Text.UTF8Encoding]::new($false))
    $clips = New-Object System.Collections.ArrayList
    for ($i = 1; $i -le $clipCount; $i++) {
        $t = "QA-R15 seed clip $i - synthetic history"
        $c = [ordered]@{ id=('c_' + ('{0:x16}' -f (0x1500000000000000 + $i))); seq=$i; kind='text'; text=$t; size=[Text.Encoding]::UTF8.GetByteCount($t); chars=$t.Length; createdAt=($now - ($clipCount - $i) * 1000); source='pc'; sourceName='QA-R15-PC'; sha256=(Get-Sha256Hex $t) }
        [void]$clips.Add($c)
    }
    $hist = [ordered]@{ nextSeq = ($clipCount + 1); clips = @($clips) }
    [IO.File]::WriteAllText((Join-Path $dir 'history.json'), (ConvertTo-Json -InputObject $hist -Depth 8), [Text.UTF8Encoding]::new($false))
    [IO.File]::WriteAllText((Join-Path $dir 'seq.txt'), [string]($clipCount + 1), [Text.UTF8Encoding]::new($false))
}

function Launch-Seamed([string]$exe, [string]$workDir, [string]$data, [int]$port, [string[]]$extra = @()) {
    $psi = [Diagnostics.ProcessStartInfo]::new(); $psi.FileName=$exe; $psi.WorkingDirectory=$workDir; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
    foreach ($a in @('--data-dir', $data, '--port', "$port") + $extra) { $psi.ArgumentList.Add($a) }
    $psi.EnvironmentVariables['LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD'] = '1'
    $psi.EnvironmentVariables['LANCLIP_TEST_UI_TELEMETRY'] = '1'
    $psi.EnvironmentVariables.Remove('LANCLIP_CLIPBOARD_ISOLATION'); $psi.EnvironmentVariables.Remove('LANCLIP_CLIPBOARD_VM')
    $p = [Diagnostics.Process]::Start($psi); [void]$script:Launched.Add($p.Id); [void]$script:AppPids.Add($p.Id)
    return $p
}
function Get-SeamState([string]$data, [bool]$requireRemote = $false) {
    $app = Read-Log $data 'app.log'; $clip = Read-Log $data 'clipboard.log'; $srv = Read-Log $data 'server.log'; $all = $app + "`n" + $clip + "`n" + $srv
    $need = @('test seams active: suppressOsClipboard=True', 'clipboard format listener skipped: OS clipboard suppressed by test seam', 'osClipboardSuppressed=True')
    if ($requireRemote) { $need += 'phone clip stored; OS clipboard apply suppressed by test seam' }
    $missing = @($need | Where-Object { $all -notmatch [regex]::Escape($_) })
    $forbid = @('clipboard format listener registered', 'phone clip applied to PC clipboard', 'wrote text to PC clipboard', 'wrote image to PC clipboard')
    $bad = @($forbid | Where-Object { $all -match [regex]::Escape($_) })
    return [pscustomobject]@{ Ok = ($missing.Count -eq 0 -and $bad.Count -eq 0); Missing = ($missing -join '; '); Forbidden = ($bad -join '; '); App=$app; Clip=$clip; Srv=$srv }
}
function Get-Telemetry([string]$data) { $p = Join-Path $data 'logs\ui-telemetry.log'; if (Test-Path -LiteralPath $p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8 -ErrorAction SilentlyContinue) }; return '' }
function Get-NavTelemetryCount([string]$data) { return ([regex]::Matches((Get-Telemetry $data), 'navigate page=')).Count }
function Stop-OwnedPid([int]$procId, [string]$exe) { try { $c = Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction SilentlyContinue; if ($c -and $c.ExecutablePath -eq $exe) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $procId -Timeout 5 -ErrorAction SilentlyContinue } catch {} } } catch {} }

$exitCode = 1
$script:BaseUrl = ''
$script:MainData = ''
$appDir = Join-Path $runRoot 'app'
$exe = Join-Path $appDir 'LanClip.exe'
$script:NewPids = New-Object System.Collections.ArrayList
$result = [ordered]@{}
try {
    Log "R1-5 safe seam mode: runId=$RunId artifact=$artifactFull"
    Log (Get-P7ClipboardGuardLine)
    $script:Launched.Clear()
    Copy-Item -LiteralPath $artifactFull -Destination $appDir -Recurse -Force
    $hExe = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash; $hDll = (Get-FileHash -LiteralPath (Join-Path $appDir 'LanClip.dll') -Algorithm SHA256).Hash
    $vi = (Get-Item -LiteralPath (Join-Path $appDir 'LanClip.dll')).VersionInfo
    Log "exe SHA-256=$hExe"; Log "dll SHA-256=$hDll"; Log "FileVersion=$($vi.FileVersion) ProductVersion=$($vi.ProductVersion)"
    $result.identity = [ordered]@{ exeSha256=$hExe; dllSha256=$hDll; fileVersion=$vi.FileVersion; productVersion=$vi.ProductVersion }
    Assert 'S0.1 new artifact identity: ProductVersion 0.2.0-preview.1 / FileVersion 0.2.0.1' ($vi.ProductVersion -like '0.2.0-preview.1*' -and $vi.FileVersion -eq '0.2.0.1') "$($vi.FileVersion) / $($vi.ProductVersion)"
    $hasSeamStrings = (Select-String -LiteralPath (Join-Path $appDir 'LanClip.dll') -Pattern 'LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD' -Quiet -Encoding Unicode -ErrorAction SilentlyContinue) -or ((Get-Content -LiteralPath (Join-Path $appDir 'LanClip.dll') -Raw -Encoding Unicode -ErrorAction SilentlyContinue) -match 'LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD')
    Note "seam variable string in dll: $hasSeamStrings (runtime seam evidence below is authoritative)"

    # ============ S1: locator selftest on 0 / 1 / 115 synthetic histories ============
    $selftest = [ordered]@{ datasets = @(); ok = $true }
    if (-not $SkipSelftest) {
        Log '=== S1: locator selftest on 0 / 1 / 115 synthetic-history datasets ==='
        $dsList = New-Object System.Collections.ArrayList
        foreach ($cnt in @(0, 1, 115)) {
            $data = Join-Path $runRoot ("data-selftest-$cnt"); $port = Get-FreePort
            Seed-Data $data $port $cnt
            $script:BaseUrl = "http://127.0.0.1:$port"; $script:MainData = $data
            $p = Launch-Seamed $exe $appDir $data $port
            $up = Wait-Ping $port 25000; [void](Wait-Log $data 'tray initialization finished' 15000)
            $seam = Get-SeamState $data; $main = Get-MainHwnd $p.Id
            $ok = $up -and $seam.Ok -and ($main -ne 0) -and ((Get-PageState $p.Id) -eq 'clipboard')
            $dt = [ordered]@{ count=$cnt; port=$port; pid=$p.Id; up=$up; seamOk=$seam.Ok; seamMissing=$seam.Missing; startPage=(Get-PageState $p.Id); steps=@(); ok=$false }
            if ($ok) {
                $seq = @(@('文件传输','files'), @('设备','devices'), @('剪贴板','clipboard'))
                $allOk = $true; $navBefore = Get-NavTelemetryCount $data
                foreach ($s in $seq) {
                    $r = Click-Nav $p.Id $s[0] 9000
                    $stepOk = $r.Ok -and ($r.After -eq $s[1])
                    if (-not $stepOk) { $allOk = $false }
                    $dt.steps += [ordered]@{ target=$s[0]; expected=$s[1]; ok=$stepOk; before=$r.Before; after=$r.After; hwnd=$r.Hwnd; ct=$r.Ct; aid=$r.Aid; elapsedMs=$r.ElapsedMs; clicked=$r.Clicked }
                    Start-Sleep -Milliseconds 120
                }
                $navDelta = (Get-NavTelemetryCount $data) - $navBefore
                $dt.navTelemetryDelta = $navDelta
                $dt.ok = $allOk -and ($navDelta -eq 3)
            }
            Assert "S1 dataset $cnt clip(s): locator finds all 3 nav items in sidebar, 3/3 real switches verified by page-unique markers + telemetry navigate delta=3" $dt.ok ("up=$up seam=$($seam.Ok) steps=" + (($dt.steps | ForEach-Object { "$($_.target):$($_.before)->$($_.after) ok=$($_.ok) ct=$($_.ct) aid=$($_.aid) hwnd=$($_.hwnd)" }) -join ' | ') + " navDelta=$($dt.navTelemetryDelta)")
            [void]$dsList.Add($dt); if (-not $dt.ok) { $selftest.ok = $false }
            if (-not $p.HasExited) { [void](Exit-ByDialog $p.Id $p); [void](Wait-Until { $p.HasExited } 8000); if (-not $p.HasExited) { Stop-OwnedPid $p.Id $exe } }
            [void](Wait-Until { (Get-ListenerPids $port).Count -eq 0 } 5000)
        }
        $selftest.datasets = @($dsList)
        $result.selftest = $selftest
    } else { Note 'S1 skipped by -SkipSelftest' }

    # ============ S2/S3: main run — 100 real round-trips + continuous sync ============
    $mainPort = Get-FreePort; $script:MainData = Join-Path $runRoot 'data-main'
    Seed-Data $script:MainData $mainPort 1
    $script:BaseUrl = "http://127.0.0.1:$mainPort"
    $pMain = Launch-Seamed $exe $appDir $script:MainData $mainPort
    $up = Wait-Ping $mainPort 25000; $ready = Wait-Log $script:MainData 'tray initialization finished' 15000
    $main0 = Get-MainHwnd $pMain.Id; $tray0 = Get-TrayHwnd $pMain.Id
    $seam0 = Get-SeamState $script:MainData
    Log "main instance: pid=$($pMain.Id) port=$mainPort mainHwnd=0x$($main0.ToString('X')) trayHwnd=0x$($tray0.ToString('X'))"
    Assert 'S0.2 main instance up: ping 200 + tray init + main window + seam evidence BEFORE any POST (suppressOsClipboard=True; listener skipped; osClipboardSuppressed=True; no listener registered)' ($up -and $ready -and $main0 -ne 0 -and $seam0.Ok) ("up=$up ready=$ready main=$main0 seamOk=$($seam0.Ok) missing=$($seam0.Missing) forbidden=$($seam0.Forbidden)")
    if (-not ($up -and $seam0.Ok -and $main0 -ne 0)) { throw 'seam not evidenced before POST — aborting without sending any clip' }
    $info0 = Invoke-Api 'GET' '/api/info' $null $script:Token
    $baseSeq = [int]$info0.Json.latestSeq
    $listeners0 = @(Get-PidListenPorts $pMain.Id)
    Assert 'S0.3 base state: latestSeq=1; exactly one listener port == --port, no 8766; /api/info has no capabilities/securePort' ($info0.Status -eq 200 -and $baseSeq -eq 1 -and $listeners0.Count -eq 1 -and $listeners0[0] -eq $mainPort -and ($listeners0 -notcontains 8766) -and ($null -eq $info0.Json.PSObject.Properties['capabilities']) -and ($null -eq $info0.Json.PSObject.Properties['securePort'])) ("info=$($info0.Status) seq=$baseSeq listeners=$($listeners0 -join ',')")
    $r404 = @(); foreach ($rt in @(@('GET','/api/transfer/v1/health'), @('GET','/api/files'), @('POST','/api/transfer/v1/sessions'))) { $r404 += (Invoke-Api $rt[0] $rt[1] $null $script:Token).Status }
    Assert 'S0.4 transfer/file routes remain 404 with seam build (files placeholder only; no 8766 listener)' (($r404 -join ',') -eq '404,404,404' -and ((Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -eq 8766 }).Count -eq 0)) ("statuses=$($r404 -join ',')")
    $svcStart0 = Count-Log $script:MainData 'app.log' 'LAN service listening on port'
    $clipWin0 = Count-Log $script:MainData 'app.log' 'clipboard message window created'
    $trayWin0 = Count-Log $script:MainData 'app.log' 'tray message window created'
    $listenerSkip0 = Count-Log $script:MainData 'clipboard.log' 'clipboard format listener skipped'
    $telemetryStart = Get-Telemetry $script:MainData
    Note "log counts at start: service-listening=$svcStart0 clipboard-msg-window=$clipWin0 tray-msg-window=$trayWin0 listener-skipped=$listenerSkip0 telemetryBytes=$($telemetryStart.Length)"

    $nav = [ordered]@{ roundTrips=0; switchesExpected=0; switchesActual=0; switchOk=0; failures=@(); startPage=(Get-PageState $pMain.Id); endPage=''; telemetryNavigateDelta=0; ok=$false }
    $sync = [ordered]@{ posted=0; postFailures=0; seqs=@(); contiguous=$false; unique=$false; noPcEcho=$false; readBack=0; ok=$false }
    $posted = New-Object System.Collections.ArrayList
    if (-not $SkipNav) {
        Log "=== S2: $RoundTrips real round-trips ($($RoundTrips*2) page switches; 1 round-trip = 2 switches: clipboard->target->clipboard) ==="
        $navBefore = Get-NavTelemetryCount $script:MainData
        $consecutiveFail = 0
        for ($r = 1; $r -le $RoundTrips; $r++) {
            $target = if ($r -le [int]($RoundTrips / 2)) { '文件传输' } else { '设备' }
            $targetPage = $script:NavMeta[$target].page
            $r1 = Click-Nav $pMain.Id $target; $nav.switchesActual++
            $ok1 = $r1.Ok -and ($r1.Before -eq 'clipboard') -and ($r1.After -eq $targetPage)
            if ($ok1) { $nav.switchOk++ } else { $nav.failures += [ordered]@{ round=$r; step="to-$target"; before=$r1.Before; after=$r1.After; reason=$r1.Reason; hwnd=$r1.Hwnd; ct=$r1.Ct; aid=$r1.Aid }; $consecutiveFail++ }
            $r2 = Click-Nav $pMain.Id '剪贴板'; $nav.switchesActual++
            $ok2 = $r2.Ok -and ($r2.Before -eq $targetPage) -and ($r2.After -eq 'clipboard')
            if ($ok2) { $nav.switchOk++ } else { $nav.failures += [ordered]@{ round=$r; step='to-clipboard'; before=$r2.Before; after=$r2.After; reason=$r2.Reason; hwnd=$r2.Hwnd; ct=$r2.Ct; aid=$r2.Aid }; $consecutiveFail++ }
            if ($ok1 -and $ok2) { $consecutiveFail = 0 }
            if (($r % 5) -eq 0) {
                $txt = "QA-R15-NAV-r$r 中文 😀 round-trip sync check"
                $cid = "qa-r15-nav-$r"
                $pr = Invoke-Api 'POST' '/api/clips' @{ kind='text'; text=$txt; clientId=$cid } $script:Token 15
                if ($pr.Status -eq 201 -and $pr.Json.clip) { $sync.posted++; [void]$posted.Add($pr.Json.clip); } else { $sync.postFailures++ }
            }
            if (($r % 10) -eq 0) { Log "nav progress: round $r/$RoundTrips switchesOk=$($nav.switchOk)/$($nav.switchesActual) failures=$($nav.failures.Count) posted=$($sync.posted)" }
            if ($consecutiveFail -ge 6) { Log "STOP nav: 6 consecutive failed switches"; break }
        }
        Start-Sleep -Milliseconds 1200
        $nav.endPage = Get-PageState $pMain.Id
        $nav.roundTrips = $RoundTrips; $nav.switchesExpected = $RoundTrips * 2
        $nav.telemetryNavigateDelta = (Get-NavTelemetryCount $script:MainData) - $navBefore
        $nav.ok = ($nav.failures.Count -eq 0 -and $nav.switchOk -eq $nav.switchesExpected -and $nav.switchesActual -eq $nav.switchesExpected -and $nav.endPage -eq 'clipboard' -and $nav.startPage -eq 'clipboard' -and $nav.telemetryNavigateDelta -eq $nav.switchesExpected)
        Assert "S2.1 $RoundTrips round-trips = $($RoundTrips*2) real page switches ALL verified (start=clipboard, end=clipboard; each switch: page-unique marker changed; 0 failed)" $nav.ok ("actual=$($nav.switchesActual) ok=$($nav.switchOk) end=$($nav.endPage) telemetryDelta=$($nav.telemetryNavigateDelta) failures=" + (($nav.failures | Select-Object -First 4 | ForEach-Object { "r$($_.round)/$($_.step):$($_.before)->$($_.after)($($_.reason))" }) -join ' ; '))
        Assert 'S2.2 telemetry navigate page= delta == actual verified switches' ($nav.telemetryNavigateDelta -eq $nav.switchesExpected) "delta=$($nav.telemetryNavigateDelta) expected=$($nav.switchesExpected)"
        $result.nav = $nav
        # sync verification
        $expectedPosts = [math]::Floor($RoundTrips / 5)
        $s1 = Invoke-Api 'GET' ("/api/clips?after=$baseSeq&limit=100") $null $script:Token
        $got = @(); if ($s1.Json -and $s1.Json.clips) { $got = @($s1.Json.clips) }
        $seqs = @($got | ForEach-Object { [int]$_.seq }); $sync.seqs = $seqs; $sync.readBack = $got.Count
        $exp = @(); for ($i = 1; $i -le $sync.posted; $i++) { $exp += ($baseSeq + $i) }
        $sync.contiguous = (($seqs.Count -eq $expectedPosts) -and (($expectedPosts -eq 0) -or (($seqs -join ',') -eq ($exp -join ','))))
        $sync.unique = (($seqs | Select-Object -Unique).Count -eq $seqs.Count)
        $sync.noPcEcho = (@($got | Where-Object { $_.source -ne 'phone' }).Count -eq 0)
        $sync.ok = ($sync.postFailures -eq 0 -and $sync.posted -eq $expectedPosts -and $sync.contiguous -and $sync.unique -and $sync.noPcEcho)
        Assert "S3.1 continuous sync during navigation: $expectedPosts phone texts stored, seqs contiguous ($baseSeq+1..$($seqs[-1])), unique, all source=phone (no PC echo)" $sync.ok ("posted=$($sync.posted) expected=$expectedPosts postFailures=$($sync.postFailures) seqs=$($seqs -join ',') unique=$($sync.unique) noPcEcho=$($sync.noPcEcho)")
        $result.sync = $sync
        $seamAfterNav = Get-SeamState $script:MainData $true
        $srvSup = Count-Log $script:MainData 'server.log' 'phone clip stored; OS clipboard apply suppressed by test seam'
        Assert 'S3.2 server seam evidence: every POST suppressed OS clipboard apply; no real clipboard write/listener lines' ($seamAfterNav.Ok -and $srvSup -eq $sync.posted) ("seamOk=$($seamAfterNav.Ok) suppressed=$srvSup/$($sync.posted) forbidden=$($seamAfterNav.Forbidden) missing=$($seamAfterNav.Missing)")
        Assert 'S3.3 one service/listener/message-window/listener-skip for the whole navigation run (independent log counts + OS listener + same PID)' ($svcStart0 -eq 1 -and $clipWin0 -eq 1 -and $trayWin0 -eq 1 -and $listenerSkip0 -eq 1 -and (Count-Log $script:MainData 'app.log' 'LAN service listening on port') -eq 1 -and (Count-Log $script:MainData 'clipboard.log' 'clipboard format listener registered') -eq 0 -and (Get-PidListenPorts $pMain.Id).Count -eq 1 -and (Get-PidListenPorts $pMain.Id)[0] -eq $mainPort -and -not $pMain.HasExited) ("svc=$svcStart0 clipWin=$clipWin0 trayWin=$trayWin0 skip=$listenerSkip0 nowSvc=$(Count-Log $script:MainData 'app.log' 'LAN service listening on port')")
        $tl = Get-Telemetry $script:MainData
        $gaps = @([regex]::Matches($tl, 'tick gap_ms=(\d+)') | ForEach-Object { [int]$_.Groups[1].Value })
        $histReloads = @([regex]::Matches($tl, 'history_reload count=')).Count
        Note ("telemetry: bytes=$($tl.Length) tickGapSamples=$($gaps.Count) tickGapMaxMs=$(if ($gaps.Count) { ($gaps | Measure-Object -Maximum).Maximum } else { 'n/a' }) history_reloads=$histReloads (observation only; R1-3 owns the 1500ms threshold)")
    } else { Note 'S2/S3 nav skipped by -SkipNav' }

    # ============ S2.5: protocol matrix in seam mode (optional): interop new-Windows x old-Android-role + stress ============
    if ($RunProtocolMatrix -and -not $pMain.HasExited) {
        Log '=== S2.5 protocol matrix in seam mode: interop-matrix.py (new Windows x old Android role) + stress-protocol.py ==='
        $env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD = '1'   # required by the Python seam-mode gate; test process itself still makes 0 OS clipboard calls
        try {
            & python (Join-Path $PSScriptRoot 'interop-matrix.py') --label 'r1-5-new-old' --windows new --android-role old --seam-mode --data-dir $script:MainData --base-url $script:BaseUrl --token-file $tokenFile --out (Join-Path $ev 'interop-seam.json') 2>&1 | Tee-Object -FilePath (Join-Path $ev 'interop-seam.log') | Select-Object -Last 8 | ForEach-Object { Log $_ }
            $iExit = $LASTEXITCODE
            & python (Join-Path $PSScriptRoot 'stress-protocol.py') --label 'r1-5-new-seam' --seam-mode --data-dir $script:MainData --base-url $script:BaseUrl --token-file $tokenFile --pid $pMain.Id --protocol-polls 100 --texts 100 --reconnect 10 --out (Join-Path $ev 'stress-seam.json') 2>&1 | Tee-Object -FilePath (Join-Path $ev 'stress-seam.log') | Select-Object -Last 8 | ForEach-Object { Log $_ }
            $sExit = $LASTEXITCODE
        } finally { Remove-Item -Path 'Env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD' -ErrorAction SilentlyContinue }
        $ij = $null; $sj = $null
        try { $ij = Get-Content (Join-Path $ev 'interop-seam.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
        try { $sj = Get-Content (Join-Path $ev 'stress-seam.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
        # Seam mode must NOT read the OS clipboard, so interop's 10th check ("Windows clipboard holds the
        # phone text") is intentionally omitted → 9 executed checks expected (all must pass).
        $interopOk = ($iExit -eq 0 -and $ij -and @($ij.passed).Count -eq 9 -and @($ij.failed).Count -eq 0)
        $stressOk = ($sExit -eq 0 -and $sj -and [int]$sj.scenarios.protocol_poll.attempted -eq 100 -and [int]$sj.scenarios.protocol_poll.failed -eq 0 -and [int]$sj.scenarios.texts.attempted -eq 100 -and [int]$sj.scenarios.texts.failed -eq 0 -and $sj.scenarios.texts.seqContiguousExpected -and $sj.scenarios.texts.noDuplicates -and $sj.scenarios.texts.noPcEcho -and [int]$sj.scenarios.reconnect.recovered -eq 10)
        Assert 'S2.5 interop new Windows x old Android protocol role (seam mode): 9/9 executed checks PASS (OS-clipboard readback check intentionally omitted; Android role = protocol simulation only)' $interopOk ("exit=$iExit passed=$(@($ij.passed).Count) failed=$(@($ij.failed).Count) notes=$(@($ij.notes).Count)")
        Assert 'S2.6 stress seam mode: protocol-polls 100/100, texts 100/100 (seq contiguous/unique/no PC echo), reconnect 10/10; seam evidence after POST' $stressOk ("exit=$sExit polls=$($sj.scenarios.protocol_poll.attempted)/$($sj.scenarios.protocol_poll.failed) texts=$($sj.scenarios.texts.attempted)/$($sj.scenarios.texts.failed) contiguous=$($sj.scenarios.texts.seqContiguousExpected) noDup=$($sj.scenarios.texts.noDuplicates) noEcho=$($sj.scenarios.texts.noPcEcho) reconnect=$($sj.scenarios.reconnect.recovered)")
        $result.protocolMatrix = [ordered]@{ interopExit=$iExit; interopPassed=@($ij.passed).Count; interopFailed=@($ij.failed).Count; interopChecksOmitted='OS clipboard readback (seam mode: must not read OS clipboard)'; stressExit=$sExit; stressProtocolPolls=$sj.scenarios.protocol_poll.attempted; stressProtocolPollFailed=$sj.scenarios.protocol_poll.failed; stressTexts=$sj.scenarios.texts.attempted; stressTextsFailed=$sj.scenarios.texts.failed; textsContiguous=[bool]$sj.scenarios.texts.seqContiguousExpected; reconnect=$sj.scenarios.reconnect.recovered; seamAfter=$sj.seamEvidenceAfter; interopNotes=$ij.notes }
        Note ("protocol matrix seam: " + ($result.protocolMatrix | ConvertTo-Json -Compress))
    } elseif ($RunProtocolMatrix) { Note 'S2.5 skipped: main instance not running' }

    # ============ S4: disconnect / recover 10 (same running instance) ============
    if (-not $SkipReconnect -and -not $pMain.HasExited) {
        Log "=== S4: disconnect/recover $Reconnect (close in-flight wait=15 long poll, then health) ==="
        $svcBeforeR = Count-Log $script:MainData 'app.log' 'LAN service listening on port'
        $okR = 0; $failR = @()
        $cur = [int]((Invoke-Api 'GET' '/api/info' $null $script:Token).Json.latestSeq)
        for ($i = 1; $i -le $Reconnect; $i++) {
            try {
                $s = [System.Net.Sockets.TcpClient]::new(); $s.Connect('127.0.0.1', $mainPort)
                $req = "GET /api/clips?after=$cur&wait=15 HTTP/1.1`r`nHost: 127.0.0.1`r`nAuthorization: Bearer $($script:Token)`r`nConnection: close`r`n`r`n"
                $b = [Text.Encoding]::ASCII.GetBytes($req); $s.GetStream().Write($b, 0, $b.Length); Start-Sleep -Milliseconds 350; $s.Close()
                Start-Sleep -Milliseconds 250
                $h = Invoke-Api 'GET' "/api/clips?after=$cur&limit=10" $null $script:Token
                if ($h.Status -eq 200 -and @($h.Json.clips).Count -eq 0) { $okR++ } else { $failR += "i=$i status=$($h.Status)" }
            } catch { $failR += "i=$i err=$($_.Exception.Message)" }
        }
        $svcAfterR = Count-Log $script:MainData 'app.log' 'LAN service listening on port'
        $lpR = @(Get-PidListenPorts $pMain.Id)
        Assert "S4.1 disconnect/recover $Reconnect/${Reconnect}: in-flight long poll closed, service answers 200 empty-poll; same PID, one listener, service start count unchanged" ($okR -eq $Reconnect -and $svcBeforeR -eq 1 -and $svcAfterR -eq 1 -and $lpR.Count -eq 1 -and $lpR[0] -eq $mainPort -and -not $pMain.HasExited) ("ok=$okR fails=$($failR -join ';') svc=$svcBeforeR/$svcAfterR listeners=$($lpR -join ',')")
        $result.reconnect = [ordered]@{ attempted=$Reconnect; ok=$okR; failures=$failR }
    } elseif ($SkipReconnect) { Note 'S4 skipped by -SkipReconnect' }

    # ============ S5: tray hide / restore 30 cycles ============
    if (-not $SkipTray -and -not $pMain.HasExited) {
        Log "=== S5: close->minimize-to-tray->second-launch restore x$TrayCycles ==="
        $trayBefore = Get-TrayHwnd $pMain.Id
        $hidBefore = Count-Log $script:MainData 'app.log' 'window hidden to tray'
        # new build logs BOTH "activation request received from a second launch" and "showing main window
        # on request from a second launch" for one restore; count the activation line only (exactly 1/cycle).
        $restoreRe = 'activation request received from a second launch'
        $showBefore = Count-Log $script:MainData 'app.log' $restoreRe
        $trayOk = 0; $trayFail = @(); $procsBefore = Get-Process -Id $pMain.Id
        $hBefore = $procsBefore.HandleCount; $thBefore = $procsBefore.Threads.Count
        for ($c = 1; $c -le $TrayCycles; $c++) {
            $main = Get-MainHwnd $pMain.Id
            if ($main -eq 0) { $trayFail += "cycle ${c}: main window missing before close"; break }
            [void][Phase07R15Win]::PostScClose($main)
            $dlg = Find-CloseDialog $pMain.Id 8000
            if (-not $dlg) { $trayFail += "cycle ${c}: close dialog missing"; break }
            $clicked = Invoke-DialogButton $pMain.Id @('最小化到托盘', 'Minimize to tray')
            $hidden = Wait-Until { (-not (Get-TopWindows $pMain.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' })) -and ((Count-Log $script:MainData 'app.log' 'window hidden to tray') -eq ($hidBefore + $c)) } 8000
            Start-Sleep -Milliseconds 250
            $trayNow = Get-TrayHwnd $pMain.Id
            $trayStable = ($trayNow -ne 0 -and $trayNow -eq $trayBefore -and [Phase07R15Win]::IsWindow([IntPtr]$trayNow) -and [Phase07R15Win]::RectHr($trayNow, 1) -eq 0)
            $pShow = Launch-Seamed $exe $appDir $script:MainData $mainPort
            $shown = Wait-Until { ((Count-Log $script:MainData 'app.log' $restoreRe) -eq ($showBefore + $c)) -and ((Get-TopWindows $pMain.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' }).Count -ge 1) } 10000
            $showExited = Wait-Until { $pShow.HasExited } 8000
            $oneListener = ((Get-PidListenPorts $pMain.Id).Count -eq 1 -and (Get-PidListenPorts $pMain.Id)[0] -eq $mainPort -and -not $pMain.HasExited)
            $ok = $clicked -and $hidden -and $trayStable -and $shown -and $showExited -and $oneListener
            if ($ok) { $trayOk++ } else { $trayFail += "cycle ${c}: clicked=$clicked hidden=$hidden trayStable=$trayStable(tray=0x$($trayNow.ToString('X'))) shown=$shown showExited=$showExited oneListener=$oneListener"; if (-not $shown) { break } }
            if (($c % 10) -eq 0) { Log "tray cycle $c/$TrayCycles ok=$trayOk" }
        }
        $procsAfter = Get-Process -Id $pMain.Id -ErrorAction SilentlyContinue
        $hidAfter = Count-Log $script:MainData 'app.log' 'window hidden to tray'; $showAfter = Count-Log $script:MainData 'app.log' $restoreRe
        $traySame = ((Get-TrayHwnd $pMain.Id) -eq $trayBefore)
        Assert "S5.1 tray hide/restore $TrayCycles/$TrayCycles cycles: close dialog -> 最小化到托盘 -> hidden -> second launch restores; same PID; tray HWND unchanged+live+GetRect S_OK; one listener" ($trayOk -eq $TrayCycles -and $hidAfter -eq ($hidBefore + $TrayCycles) -and $showAfter -eq ($showBefore + $TrayCycles) -and $traySame -and -not $pMain.HasExited) ("ok=$trayOk hiddenDelta=$($hidAfter-$hidBefore) showDelta=$($showAfter-$showBefore) traySame=$traySame fails=" + (($trayFail | Select-Object -First 5) -join ' ; '))
        if ($procsAfter) { Note "tray cycles process: handles $hBefore->$($procsAfter.HandleCount), threads $thBefore->$($procsAfter.Threads.Count), WS=$([int]($procsAfter.WorkingSet64/1MB))MB (observation only; no leak conclusion)" }
        $result.tray = [ordered]@{ cycles=$TrayCycles; ok=$trayOk; failures=$trayFail; trayHwnd=$trayBefore; hiddenDelta=$hidAfter-$hidBefore; showDelta=$showAfter-$showBefore; handlesBefore=$hBefore; handlesAfter=$(if ($procsAfter) { $procsAfter.HandleCount } else { $null }); threadsBefore=$thBefore; threadsAfter=$(if ($procsAfter) { $procsAfter.Threads.Count } else { $null }) }
    } elseif ($SkipTray) { Note 'S5 skipped by -SkipTray' }

    # ============ S6: exit + relaunch 10 cycles ============
    $exitRes = [ordered]@{ cycles=0; ok=0; failures=@() }
    if (-not $SkipExitCycles -and -not $pMain.HasExited) {
        Log "=== S6: clean exit via dialog + relaunch x$ExitCycles ==="
        for ($c = 1; $c -le $ExitCycles; $c++) {
            $latestBefore = [int]((Invoke-Api 'GET' '/api/info' $null $script:Token).Json.latestSeq)
            $lenBefore = (Read-Log $script:MainData 'app.log').Length
            $clicked = Exit-ByDialog $pMain.Id $pMain
            $exited = Wait-Until { $pMain.HasExited } 10000
            $portFree = $false; if ($exited) { $portFree = Wait-Until { (Get-ListenerPids $mainPort).Count -eq 0 } 5000 }
            $nowLog = Read-Log $script:MainData 'app.log'; $newPart = if ($nowLog.Length -gt $lenBefore) { $nowLog.Substring($lenBefore) } else { '' }
            $cleanExit = ($clicked -and $exited -and $portFree -and ($newPart -match 'LanClip exit') -and ($newPart -match 'process exit'))
            $pMain = Launch-Seamed $exe $appDir $script:MainData $mainPort
            $upC = Wait-Ping $mainPort 25000; $readyC = Wait-Log $script:MainData 'tray initialization finished' 15000
            [void](Wait-Until { (Get-TrayHwnd $pMain.Id) -ne 0 -and [Phase07R15Win]::RectHr((Get-TrayHwnd $pMain.Id), 1) -eq 0 } 5000)
            $lp = @(Get-ListenerPids $mainPort); $infoC = Invoke-Api 'GET' '/api/info' $null $script:Token
            $seamC = Get-SeamState $script:MainData
            $started = ($upC -and $readyC -and $lp.Count -eq 1 -and $lp[0] -eq $pMain.Id -and $infoC.Status -eq 200 -and [int]$infoC.Json.latestSeq -eq $latestBefore -and $seamC.Ok)
            $cycleOk = $cleanExit -and $started
            if ($cycleOk) { $exitRes.ok++ } else { $exitRes.failures += "cycle ${c}: cleanExit=$cleanExit clicked=$clicked exited=$exited portFree=$portFree started=$started up=$upC ready=$readyC listeners=$($lp -join ',') pid=$($pMain.Id) seq=$($infoC.Json.latestSeq)/$latestBefore seam=$($seamC.Ok)" }
            if (($c % 5) -eq 0 -or -not $cycleOk) { Log "exit/relaunch cycle $c/${ExitCycles}: cleanExit=$cleanExit relaunchOk=$started latestSeq=$($infoC.Json.latestSeq) pid=$($pMain.Id)" }
        }
        $exitRes.cycles = $ExitCycles
        Assert "S6.1 clean exit (dialog 退出程序) + relaunch $ExitCycles/${ExitCycles}: port released after exit; seq preserved; one listener; seam still active" ($exitRes.ok -eq $ExitCycles) ("ok=$($exitRes.ok) fails=" + (($exitRes.failures | Select-Object -First 4) -join ' ; '))
        $result.exitRelaunch = $exitRes
    } elseif ($SkipExitCycles) { Note 'S6 skipped by -SkipExitCycles' }

    # ============ S7: final exit, port free, data dir inventory, evidence ============
    if (-not $pMain.HasExited) {
        $finalClicked = Exit-ByDialog $pMain.Id $pMain
        [void](Wait-Until { $pMain.HasExited } 10000)
        $finalFree = Wait-Until { (Get-ListenerPids $mainPort).Count -eq 0 } 5000
        Assert 'S7.1 final exit via dialog: process exited + port released' ($finalClicked -and $pMain.HasExited -and $finalFree) "clicked=$finalClicked exited=$($pMain.HasExited) portFree=$finalFree"
    }
    $tree = @(Get-ChildItem -LiteralPath $script:MainData -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring((Resolve-Path -LiteralPath $script:MainData).Path.Length).TrimStart('\') } | Sort-Object)
    $badTree = @($tree | Where-Object { $_ -match 'transfers|security|\.part$|\.key$|\.pem$|\.crt$' })
    Assert 'S7.2 data dir inventory: no transfers/security/.part/.key/.pem/.crt artifacts; only settings/devices/history/seq/media/logs (+ ui-telemetry in logs)' ($badTree.Count -eq 0) ("bad=" + ($badTree -join ',') + " ; tree=" + (($tree | Select-Object -First 20) -join ', '))
    Assert 'S7.4 this test process made zero OS clipboard calls (guard counters; no snapshot/restore in R1-5)' ($script:P7Guard.OsReads -eq 0 -and $script:P7Guard.OsWrites -eq 0 -and $script:P7Guard.OsRestores -eq 0 -and $script:P7Guard.SnapshotsCreated -eq 0) (Get-P7ClipboardGuardLine)
    $exitCode = if ($script:Failed -eq 0) { 0 } else { 1 }
} catch {
    Log "FATAL: $($_.Exception.Message)"; Log ($_.ScriptStackTrace); $script:Failed++
} finally {
    foreach ($id in @($script:Launched)) { Stop-OwnedPid $id $exe }
    foreach ($id in @($script:AppPids)) { try { $c = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue; if ($c) { Log "WARN own process still alive: pid=$id exe=$($c.ExecutablePath)" } } catch {} }
    # evidence: copy app logs (not history/devices/token); token file stays runRoot-only and is deleted
    try {
        $logDest = Join-Path $ev 'applogs'; New-Item -ItemType Directory -Force -Path $logDest | Out-Null
        foreach ($sub in 'data-main', 'data-selftest-0', 'data-selftest-1', 'data-selftest-115') {
            $ld = Join-Path $runRoot "$sub\logs"; if (Test-Path -LiteralPath $ld) { Copy-Item -LiteralPath $ld -Destination (Join-Path $logDest $sub) -Recurse -Force }
        }
    } catch { Log "evidence copy note: $($_.Exception.Message)" }
    try {
        if (Test-Path -LiteralPath $script:MainData) {
            $tokHashMasked = $script:TokenHash.Substring(0, 6) + '...' + $script:TokenHash.Substring($script:TokenHash.Length - 4)
            $dv = Get-Content (Join-Path $script:MainData 'devices.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            $masked = @($dv | ForEach-Object { [ordered]@{ id=$_.id; name=$_.name; platform=$_.platform; tokenHash=($_.tokenHash.Substring(0,6) + '...' + $_.tokenHash.Substring($_.tokenHash.Length - 4)); pairedAt=$_.pairedAt; lastSeenAt=$_.lastSeenAt } })
            [IO.File]::WriteAllText((Join-Path $ev 'devices.masked.json'), (ConvertTo-Json -InputObject $masked -Depth 5), [Text.UTF8Encoding]::new($false))
        }
    } catch {}
    try { Remove-Item -LiteralPath $tokenFile -Force -ErrorAction SilentlyContinue } catch {}
    $ended = Get-Date
    $result.runId = $RunId; $result.startedAt = $script:StartedAt.ToString('o'); $result.endedAt = $ended.ToString('o'); $result.durationSec = [math]::Round(($ended - $script:StartedAt).TotalSeconds, 1)
    $result.passed = $script:Passed; $result.failed = $script:Failed; $result.guard = (Get-P7ClipboardGuardLine); $result.notes = @($script:Notes)
    $result.artifact = $artifactFull
    [IO.File]::WriteAllText((Join-Path $ev 'result.json'), ($result | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
    Log ("RESULT runId=$RunId passed=$($script:Passed) failed=$($script:Failed) evidence=$ev")
    Log (Get-P7ClipboardGuardLine)
    if ($script:Failed -eq 0 -and $exitCode -eq 0) {
        try { $full = [IO.Path]::GetFullPath($runRoot); if ($full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $full)) { Remove-Item -LiteralPath $full -Recurse -Force }; Log "run root cleaned: $runRoot" } catch { Log "run root cleanup failed: $($_.Exception.Message)" }
    } else { Log "run root preserved for inspection: $runRoot" }
}
exit $exitCode
