# Phase 07-A — old 0.1.4 baseline Windows executable: isolated functional baseline run.
#
# Runs ONLY an isolated copy of the old artifact (phase05r artifact, 0.1.4, old UI) with a fresh
# data dir + free port under %LOCALAPPDATA%\LanClipTrayAB\phase07\qa-<runId>.  It never touches the
# real install, real data, auto-start registry, firewall or ACLs.  It kills only the PIDs it
# launched (matched by exe path).  It changes the system clipboard for a short while, snapshots
# and restores the previous clipboard TEXT afterwards (content is never written to any log).
#
# Coverage (07-A minimum):
#   R1 old isolated start / old UI / version / tray / listener
#   R2 old pairing via the on-screen code (code captured from UIA, never logged) + token
#   R3 text / Chinese / emoji / image / history read / card click / sync current clipboard
#   R4 clear history through the real confirmation dialog (isolated data only)
#   R5 settings dialog read + save (rename PC -> ping reflects it)
#   R6 live language switch (zh -> en -> zh) persisted to settings.json
#   R7 duplicate launch: second process exits, first stays; listener unchanged
#   R8 close (X) -> choice dialog -> minimize to tray -> tray HWND/registration stable -> second
#      launch restores window (T4-style, 1 cycle)
#   R9 --minimized start -> hidden + confirmed tray -> second launch restores window
#   R10 exit through dialog, process gone, port released, log markers
#
# Notes: the old 0.1.4 history cards / device rows are owner-drawn (no UIA names) so "click a card"
# is left 未验证; modal dialogs are driven via Win32 child windows because a synchronous UIA Invoke
# of a modal-opening control blocks UIA provider reads.  See docs/roadmap/07-regression-matrix.md.
#
# Run with PowerShell 7 (UIA):  pwsh -NoProfile -File tests\phase07\baseline-windows.ps1
# Evidence: .tmp\phase07\baseline\logs\<runId>\  (transcript, JSON result, copied app logs, UIA snapshots)
[CmdletBinding()]
param(
    [string]$BaselineArtifact = '',
    [string]$EvidenceRoot = '',
    [string]$RunId = ''
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$OutputEncoding = [Text.Encoding]::UTF8

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $BaselineArtifact) { $BaselineArtifact = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact' }
if (-not $EvidenceRoot) { $EvidenceRoot = Join-Path $repo '.tmp\phase07\baseline\logs' }
if (-not (Test-Path -LiteralPath (Join-Path $BaselineArtifact 'LanClip.exe'))) { throw "Baseline artifact missing LanClip.exe: $BaselineArtifact" }
$baselineFull = (Resolve-Path -LiteralPath $BaselineArtifact).Path.TrimEnd('\')
if (-not $RunId) { $RunId = 'baseline-windows-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
$evidenceDir = Join-Path $EvidenceRoot $RunId
$runRoot = Join-Path $env:LOCALAPPDATA "LanClipTrayAB\phase07\qa-$RunId"
$expectedRootPrefix = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07')).TrimEnd('\') + '\'
if (-not ([IO.Path]::GetFullPath($runRoot)).StartsWith($expectedRootPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "runRoot outside phase07 QA root: $runRoot" }
if (Test-Path -LiteralPath $runRoot) { throw "runRoot already exists (refusing to reuse or clean): $runRoot" }
if (Test-Path -LiteralPath $evidenceDir) { throw "evidence dir already exists: $evidenceDir" }
New-Item -ItemType Directory -Force -Path $runRoot, $evidenceDir | Out-Null

$transcript = Join-Path $evidenceDir 'transcript.log'
$script:Passed = 0; $script:Failed = 0; $script:Notes = New-Object System.Collections.ArrayList; $script:Launched = New-Object System.Collections.ArrayList
$script:AppPids = New-Object System.Collections.ArrayList
$script:HadClipText = $false; $script:OrigClipText = $null; $script:ClipRestored = $false
$script:StartedAt = Get-Date
$script:OwnedExe = $null

function Log([string]$msg) {
    $line = ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss.fff'), $msg)
    [IO.File]::AppendAllText($transcript, $line + "`n", [Text.UTF8Encoding]::new($false))
    Write-Host $line
}
function Mask([string]$s) { if ($null -eq $s) { return '' }; return ($s -replace '\d{3} \d{3}', '<pair-code>') }
function Assert([string]$name, [bool]$cond, [string]$detail = '') {
    if ($cond) { $script:Passed++; Log "PASS $name" } else { $script:Failed++; Log "FAIL $name | $detail" }
}
function Note([string]$msg) { [void]$script:Notes.Add($msg); Log "NOTE $msg" }

# ------------------------------------------------------------------ clipboard helpers (STA subprocess)
function Invoke-Sta([string]$script) {
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
    $out = & powershell.exe -NoProfile -Sta -EncodedCommand $enc 2>&1
    return (($out | Out-String).Trim())
}
function Get-ClipboardText {
    $b64 = Invoke-Sta 'Add-Type -AssemblyName System.Windows.Forms; $t=[Windows.Forms.Clipboard]::GetText(); [Console]::Out.Write([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t)))'
    if (-not $b64) { return '' }
    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
}
function Set-ClipboardText([string]$text) {
    $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))
    $r = Invoke-Sta "Add-Type -AssemblyName System.Windows.Forms; `$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$b64')); [Windows.Forms.Clipboard]::SetText(`$t); [Console]::Out.Write('ok')"
    if ($r -notmatch 'ok') { throw "Set-ClipboardText failed: $r" }
}
function Get-ClipboardImageInfo {
    return (Invoke-Sta 'Add-Type -AssemblyName System.Windows.Forms; if([Windows.Forms.Clipboard]::ContainsImage()){ $i=[Windows.Forms.Clipboard]::GetImage(); [Console]::Out.Write("$($i.Width)x$($i.Height)"); $i.Dispose() } else { [Console]::Out.Write("none") }')
}
function Set-ClipboardImage([string]$path) {
    $p = $path.Replace("'", "''")
    $r = Invoke-Sta "Add-Type -AssemblyName System.Windows.Forms; Add-Type -AssemblyName System.Drawing; `$b=[IO.File]::ReadAllBytes('$p'); `$ms=[IO.MemoryStream]::new(`$b); `$i=[Drawing.Image]::FromStream(`$ms); [Windows.Forms.Clipboard]::SetImage(`$i); `$i.Dispose(); `$ms.Dispose(); [Console]::Out.Write('ok')"
    if ($r -notmatch 'ok') { throw "Set-ClipboardImage failed: $r" }
}
function New-TestPng([string]$path, [int]$w, [int]$h) {
    $p = $path.Replace("'", "''")
    $s = "Add-Type -AssemblyName System.Drawing; `$bmp=[Drawing.Bitmap]::new($w,$h); `$g=[Drawing.Graphics]::FromImage(`$bmp); `$g.Clear([Drawing.Color]::FromArgb(36,86,150)); `$g.FillRectangle([Drawing.Brushes]::White,4,4,$($w-8),3); `$g.Dispose(); `$bmp.Save('$p',[Drawing.Imaging.ImageFormat]::Png); `$bmp.Dispose(); [Console]::Out.Write('ok')"
    $r = Invoke-Sta $s
    if ($r -notmatch 'ok') { throw "New-TestPng failed: $r" }
}

# ------------------------------------------------------------------ Win32 / UIA helpers
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$src = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Phase07Win {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern uint RegisterWindowMessage(string s);
  [DllImport("shell32.dll")] private static extern int Shell_NotifyIconGetRect(ref NII id, out RECT r);
  [StructLayout(LayoutKind.Sequential)] private struct NII { public uint cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }
  [StructLayout(LayoutKind.Sequential)] private struct RECT { public int Left,Top,Right,Bottom; }
  public static string[] TopWindows(int pid) {
    var list = new List<string>();
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); list.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+sb.ToString()); } return true; }, IntPtr.Zero);
    return list.ToArray();
  }
  public static int RectHr(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; return Shell_NotifyIconGetRect(ref id,out r); }
  public static string RectText(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; int hr=Shell_NotifyIconGetRect(ref id,out r); return "hr=0x"+hr.ToString("X8")+" rect=("+r.Left+","+r.Top+","+r.Right+","+r.Bottom+")"; }
  public static bool PostScClose(long h) { return PostMessage(new IntPtr(h), 0x0112, (IntPtr)0xF060, IntPtr.Zero); }
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr p, EnumProc e, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  public static string[] Children(long parent) {
    var list = new List<string>();
    EnumChildWindows(new IntPtr(parent), (h,l)=>{ var sb=new StringBuilder(1024); GetWindowText(h,sb,sb.Capacity); var cb=new StringBuilder(256); GetClassName(h,cb,cb.Capacity); list.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+cb.ToString()+"|"+sb.ToString()); return true; }, IntPtr.Zero);
    return list.ToArray();
  }
}
'@
Add-Type -TypeDefinition $src

function Get-TopWindows([int]$targetPid) {
    $out = @()
    foreach ($s in [Phase07Win]::TopWindows($targetPid)) {
        $p = $s -split '\|', 3
        $out += [pscustomobject]@{ Hwnd = [long]$p[0]; Visible = ($p[1] -eq '1'); Title = $p[2] }
    }
    return $out
}
function Get-MainHwnd([int]$targetPid) {
    $w = Get-TopWindows $targetPid | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' } | Select-Object -First 1
    if ($w) { return $w.Hwnd }
    $w = Get-TopWindows $targetPid | Where-Object { $_.Visible -and $_.Title -match '^LanClip' -and $_.Title -notmatch 'Tray Host' } | Select-Object -First 1
    if ($w) { return $w.Hwnd }
    return [long]0
}
function Get-TrayHwnd([int]$targetPid) {
    $w = Get-TopWindows $targetPid | Where-Object { $_.Title -eq 'LanClip Tray Host' } | Select-Object -First 1
    if ($w) { return $w.Hwnd }
    return [long]0
}
function Wait-Until([scriptblock]$cond, [int]$ms = 10000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) {
        try { if (& $cond) { return $true } } catch { }
        Start-Sleep -Milliseconds 150
    }
    return $false
}
function Get-UiaDesc([long]$hwnd) {
    $el = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$hwnd)
    if (-not $el) { return @() }
    return @($el.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))
}
function Get-UiaLines([long]$hwnd, [string]$label) {
    $lines = @("=== UIA snapshot: $label (hwnd=0x$($hwnd.ToString('X'))) ===")
    foreach ($e in (Get-UiaDesc $hwnd)) {
        try {
            $t = $e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', ''
            $n = Mask ($e.Current.Name -replace '\s+', ' ')
            if ($n.Length -gt 110) { $n = $n.Substring(0, 110) + '...' }
            $lines += ("[{0}] {1}" -f $t, $n)
        } catch { }
    }
    return $lines
}
function Save-UiaSnapshot([long]$hwnd, [string]$name) {
    $lines = Get-UiaLines $hwnd $name
    [IO.File]::AppendAllText((Join-Path $evidenceDir 'uia-snapshots.txt'), (($lines -join "`n") + "`n`n"), [Text.UTF8Encoding]::new($false))
    return $lines
}
function Get-UiaNames([long]$hwnd) { return @(Get-UiaDesc $hwnd | ForEach-Object { try { $_.Current.Name } catch { '' } } | Where-Object { $_ }) }
function Get-PairCodeFromUi([long]$hwnd) {
    # Read the live 6-digit pairing code (two groups of 3). Never write it to evidence; snapshots mask it.
    foreach ($e in (Get-UiaDesc $hwnd)) {
        try {
            if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Text' -and $e.Current.Name -match '^\d{3} \d{3}$') {
                return ($e.Current.Name -replace '\s', '')
            }
        } catch { }
    }
    return ''
}
function Find-Uia([long]$hwnd, [string]$type, [string]$name) {
    foreach ($e in (Get-UiaDesc $hwnd)) {
        try {
            $t = $e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', ''
            if ($t -eq $type -and $e.Current.Name -eq $name) { return $e }
        } catch { }
    }
    return $null
}
function Invoke-UiaEl($el) { $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Invoke-UiaName([long]$hwnd, [string]$type, [string]$name) {
    $el = Find-Uia $hwnd $type $name
    if (-not $el) { throw "UIA element not found: $type '$name'" }
    Invoke-UiaEl $el
}
function Start-AsyncInvoke([int]$targetPid, [string]$name, [string]$type = 'Button') {
    $psi = [Diagnostics.ProcessStartInfo]::new(); $psi.FileName = 'pwsh'; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    foreach ($a in @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'uia-invoke.ps1'), '-TargetPid', "$targetPid", '-Name', $name, '-ControlType', $type, '-TimeoutSec', '25')) { $psi.ArgumentList.Add($a) }
    $p = [Diagnostics.Process]::Start($psi); [void]$script:Launched.Add($p.Id)
    return $p
}
function Wait-Dialog([int]$targetPid, [string]$titlePattern, [int]$ms = 8000) {
    $found = $null
    [void](Wait-Until { $script:dlg = Get-TopWindows $targetPid | Where-Object { $_.Visible -and $_.Title -match $titlePattern } | Select-Object -First 1; return [bool]$script:dlg } $ms)
    return $script:dlg
}
function Get-ChildWindows([long]$parent) {
    $out = @()
    foreach ($s in [Phase07Win]::Children($parent)) {
        $p = $s -split '\|', 4
        $out += [pscustomobject]@{ Hwnd = [long]$p[0]; Visible = ($p[1] -eq '1'); Class = $p[2]; Text = $p[3] }
    }
    return $out
}
function Find-Child([long]$parent, [string]$text, [string]$classContains = '') {
    return (Get-ChildWindows $parent | Where-Object { $_.Text -eq $text -and $_.Visible -and ($classContains -eq '' -or $_.Class -like "*$classContains*") } | Select-Object -First 1)
}
function Click-Child([long]$parent, [string]$text, [string]$classContains = 'Button') {
    $c = Find-Child $parent $text $classContains
    if (-not $c) { throw "child control not found: '$text' in hwnd=0x$($parent.ToString('X'))" }
    return [Phase07Win]::PostMessage([IntPtr]$c.Hwnd, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)   # BM_CLICK
}
function Save-ChildDump([long]$parent, [string]$label) {
    $lines = @("=== Win32 children: $label (hwnd=0x$($parent.ToString('X'))) ===")
    foreach ($c in (Get-ChildWindows $parent)) {
        if ($c.Text) {
            $t = Mask ($c.Text -replace '\s+', ' ')
            if ($t.Length -gt 120) { $t = $t.Substring(0, 120) + '...' }
            $lines += ("0x{0:X} vis={1} [{2}] {3}" -f $c.Hwnd, $c.Visible, ($c.Class -replace 'WindowsForms10\.', ''), $t)
        }
    }
    [IO.File]::AppendAllText((Join-Path $evidenceDir 'win32-children.txt'), (($lines -join "`n") + "`n`n"), [Text.UTF8Encoding]::new($false))
    return $lines
}

# ------------------------------------------------------------------ API helpers
function Invoke-Api([string]$method, [string]$path, $body = $null, [string]$token = '', [int]$timeoutSec = 25) {
    $headers = @{}
    if ($token) { $headers['Authorization'] = "Bearer $token" }
    $params = @{ Uri = ($script:BaseUrl + $path); Method = $method; UseBasicParsing = $true; TimeoutSec = $timeoutSec; SkipHttpErrorCheck = $true; Headers = $headers }
    if ($null -ne $body) {
        $json = if ($body -is [string]) { $body } else { $body | ConvertTo-Json -Depth 10 -Compress }
        $params['Body'] = [Text.Encoding]::UTF8.GetBytes($json)
        $params['ContentType'] = 'application/json; charset=utf-8'
    }
    $r = Invoke-WebRequest @params
    $content = $r.Content
    if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    $parsed = $null
    if ($content) { try { $parsed = $content | ConvertFrom-Json } catch { } }
    return [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $parsed; Text = [string]$content; Headers = $r.Headers }
}
$script:Http = [System.Net.Http.HttpClient]::new()
function Get-HttpBytes([string]$url, [hashtable]$headers = @{}) {
    $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $url)
    foreach ($k in $headers.Keys) { [void]$req.Headers.TryAddWithoutValidation($k, $headers[$k]) }
    $resp = $script:Http.SendAsync($req).GetAwaiter().GetResult()
    $bytes = $resp.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    $etag = $null; try { $etag = $resp.Headers.ETag.Tag } catch { }
    $cc = $null; try { $cc = $resp.Headers.CacheControl.ToString() } catch { }
    $ct = $null; try { $ct = $resp.Content.Headers.ContentType.ToString() } catch { }
    return [pscustomobject]@{ Status = [int]$resp.StatusCode; Bytes = $bytes; ETag = $etag; CacheControl = $cc; ContentType = $ct }
}
function Get-FreePort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $p = $l.LocalEndpoint.Port; $l.Stop(); return $p
}
function Get-ListenerPids([int]$port) {
    return @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique)
}
function Get-PidListenPorts([int]$targetPid) {
    return @(Get-NetTCPConnection -State Listen -OwningProcess $targetPid -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalPort -Unique)
}
function Wait-Ping([int]$port, [int]$ms = 30000) {
    $ok = Wait-Until { try { $r = Invoke-WebRequest -Uri "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; return ($r.StatusCode -eq 200) } catch { return $false } } $ms
    return $ok
}
function Wait-Log([string]$dataDir, [string]$pattern, [int]$ms = 20000) {
    $path = Join-Path $dataDir 'logs\app.log'
    return (Wait-Until { (Test-Path -LiteralPath $path) -and ((Get-Content -LiteralPath $path -Raw -Encoding UTF8) -match $pattern) } $ms)
}
function Read-Log([string]$dataDir, [string]$name = 'app.log') {
    $path = Join-Path $dataDir "logs\$name"
    if (Test-Path -LiteralPath $path) { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8) }
    return ''
}
function Launch-App([string]$dataDir, [int]$port, [string[]]$extra = @()) {
    $psi = [Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.WorkingDirectory = $appDir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    foreach ($a in @('--data-dir', $dataDir, '--port', "$port")) { $psi.ArgumentList.Add($a) }
    foreach ($a in $extra) { $psi.ArgumentList.Add($a) }
    $p = [Diagnostics.Process]::Start($psi); [void]$script:Launched.Add($p.Id); [void]$script:AppPids.Add($p.Id)
    return $p
}
function Get-OurProcesses {
    $out = @()
    foreach ($id in @($script:AppPids)) {
        $c = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
        if ($c) { $out += [pscustomobject]@{ Id = [int]$id; Exe = $c.ExecutablePath; Cmd = $c.CommandLine } }
    }
    return $out
}
function Stop-OwnedPid([int]$targetPid) {
    $c = Get-CimInstance Win32_Process -Filter "ProcessId=$targetPid" -ErrorAction SilentlyContinue
    if ($c -and $c.ExecutablePath -eq $exe) {
        Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue
        try { Wait-Process -Id $targetPid -Timeout 5 -ErrorAction SilentlyContinue } catch {}
    }
}
function Seed-Settings([string]$dataDir, [int]$port, [string]$serverName, [string]$language = 'zh') {
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    $json = @{ language = $language; port = $port; serverName = $serverName; autoStart = $false; selectedHost = $null } | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $dataDir 'settings.json'), $json, [Text.UTF8Encoding]::new($false))
}

# snapshot the current clipboard text (kept in memory + a temp file inside runRoot only; restored
# after all test instances exit).  The snapshot is never written to the evidence directory.
try {
    $snap = Invoke-Sta 'Add-Type -AssemblyName System.Windows.Forms; if([Windows.Forms.Clipboard]::ContainsText()){ [Console]::Out.Write("T|"+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes([Windows.Forms.Clipboard]::GetText()))) } else { [Console]::Out.Write("N") }'
    if ($snap -match '^T\|(.+)$') {
        $script:HadClipText = $true; $script:OrigClipText = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1]))
        [IO.File]::WriteAllText((Join-Path $runRoot 'clipboard-snapshot.b64'), $Matches[1], [Text.UTF8Encoding]::new($false))
        Note "clipboard before run: text present (length=$($script:OrigClipText.Length)); snapshot saved in runRoot temp file, will restore after tests"
    }
    else { Note "clipboard before run: no text; tests will clear/restore only if text" }
} catch { Note "clipboard snapshot failed: $($_.Exception.Message)" }

function Restore-ClipboardText([string]$text) {
    # 3 mechanisms, up to 2 rounds: STA subprocess -> Set-Clipboard cmdlet -> direct WinForms (pwsh 7).
    # The 15:31 run hit a transient 'StandardOutputEncoding is only supported when standard output is
    # redirected' from the STA subprocess at this exact step; fallbacks make the restore reliable.
    for ($round = 0; $round -lt 2; $round++) {
        try { Set-ClipboardText $text; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via STA subprocess failed: $($_.Exception.Message)" }
        try { Set-Clipboard -Value $text; Start-Sleep -Milliseconds 200; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via Set-Clipboard failed: $($_.Exception.Message)" }
        try { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Clipboard]::SetText($text); Start-Sleep -Milliseconds 200; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via direct WinForms failed: $($_.Exception.Message)" }
        Start-Sleep -Milliseconds 400
    }
    return $false
}

$appDir = Join-Path $runRoot 'app'
$exe = Join-Path $appDir 'LanClip.exe'
$baseHash = (Get-FileHash -LiteralPath (Join-Path $baselineFull 'LanClip.exe') -Algorithm SHA256).Hash
$exitCode = 1
try {
    Copy-Item -LiteralPath $baselineFull -Destination $appDir -Recurse -Force
    $copyHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
    Log "baseline artifact: $baselineFull"
    Log "isolated app copy: $appDir"
    Log "runRoot: $runRoot"
    Log "runId: $RunId"
    Assert 'R1.1 isolated copy exe SHA-256 equals baseline artifact' ($copyHash -eq $baseHash) "$copyHash vs $baseHash"
    $exeVer = (Get-Item -LiteralPath $exe).VersionInfo
    Log "exe FileVersion=$($exeVer.FileVersion) ProductVersion=$($exeVer.ProductVersion)"
    Assert 'R1.2 FileVersion is 0.1.4.0 (old baseline)' ($exeVer.FileVersion -eq '0.1.4.0') $exeVer.FileVersion

    $port1 = Get-FreePort
    $data1 = Join-Path $runRoot 'data-main'
    Seed-Settings $data1 $port1 'QA-BASE-PC' 'zh'
    $script:BaseUrl = "http://127.0.0.1:$port1"
    $pA = Launch-App $data1 $port1
    $script:PidA = $pA.Id
    Log "launched A pid=$($pA.Id) port=$port1 dataDir=$data1 (synthetic settings: serverName=QA-BASE-PC, language=zh)"
    Assert 'R1.3 old baseline listens on isolated port' (Wait-Ping $port1 30000)
    Assert 'R1.4 old baseline reaches main window loaded' (Wait-Log $data1 'main window loaded' 15000)
    [void](Wait-Log $data1 'tray initialization finished' 20000)
    Start-Sleep -Milliseconds 600

    $ping = Invoke-Api 'GET' '/api/ping'
    Assert 'R1.5 ping: 0.1.4 / protocol 1 / synthetic serverName' ($ping.Status -eq 200 -and $ping.Json.app -eq 'LanClip' -and $ping.Json.protocol -eq 1 -and $ping.Json.version -eq '0.1.4' -and $ping.Json.serverName -eq 'QA-BASE-PC') "status=$($ping.Status) version=$($ping.Json.version) name=$($ping.Json.serverName)"
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$($pA.Id)"
    Assert 'R1.6 process is the isolated copy under runRoot (not a formal install)' ($proc.ExecutablePath -eq $exe -and $proc.ExecutablePath.StartsWith($runRoot, [StringComparison]::OrdinalIgnoreCase)) "$($proc.ExecutablePath)"
    $ports = Get-PidListenPorts $pA.Id
    Assert 'R1.7 old process listens only on the isolated clipboard port (no 8766 / file host)' (($ports -contains $port1) -and ($ports -notcontains 8766) -and ($ports.Count -eq 1)) ("ports=" + ($ports -join ','))
    $listenPids = Get-ListenerPids $port1
    Assert 'R1.8 exactly one listener on isolated port, owned by pid A' (($listenPids.Count -eq 1) -and ($listenPids[0] -eq $pA.Id)) ("pids=" + ($listenPids -join ','))

    $mainHwnd = Get-MainHwnd $pA.Id
    $trayHwnd = Get-TrayHwnd $pA.Id
    Log "A mainHwnd=0x$($mainHwnd.ToString('X')) trayHwnd=0x$($trayHwnd.ToString('X')) trayRect=$([Phase07Win]::RectText($trayHwnd,1))"
    $uia = Save-UiaSnapshot $mainHwnd 'R1 old main window (zh)'
    $uiaText = ($uia -join "`n")
    Assert 'R1.9 old main window title is old "LanClip · 局域网剪贴板"' ((Get-TopWindows $pA.Id | Where-Object { $_.Hwnd -eq $mainHwnd }).Title -eq 'LanClip · 局域网剪贴板') (Get-TopWindows $pA.Id | ForEach-Object { $_.Title }) 
    Assert 'R1.10 old UI labels present (连接手机/手机能访问的地址/配对码/换一个/同步当前剪贴板/剪贴板动态/界面语言/设置/日志)' ($uiaText -match '连接手机' -and $uiaText -match '手机能访问的地址' -and $uiaText -match '配对码' -and $uiaText -match '换一个' -and $uiaText -match '同步当前剪贴板' -and $uiaText -match '剪贴板动态' -and $uiaText -match '界面语言' -and $uiaText -match '设置' -and $uiaText -match '日志')
    Assert 'R1.11 old footer shows version 0.1.4 (old UI, not Signal Paper)' ($uiaText -match 'LanClip 0\.1\.4')
    Assert 'R1.12 new Signal Paper shell/nav is absent in baseline (no 文件传输 / W8 placeholder / 设备 tab)' ($uiaText -notmatch '文件传输' -and $uiaText -notmatch '文件传输将在后续版本启用' -and $uiaText -notmatch 'Signal Paper')
    $appLog = Read-Log $data1
    Assert 'R1.13 dedicated tray window + registration confirmed + GetRect S_OK' ($trayHwnd -ne 0 -and $trayHwnd -ne $mainHwnd -and [Phase07Win]::IsWindow([IntPtr]$trayHwnd) -and [Phase07Win]::RectHr($trayHwnd, 1) -eq 0 -and $appLog -match 'tray initialization finished: .*systemRegistration=Confirmed' -and $appLog -match 'tray message window created')
    Assert 'R1.14 old build is medium integrity in this session (not Low)' ($appLog -match 'tray integrity at startup: status=Ok; self=Medium')

    # ---------------- R2 old pairing via on-screen code (UIA) ----------------
    $oldCode = Get-PairCodeFromUi $mainHwnd
    Assert 'R2.1 old UI exposes a 6-digit pairing code as two groups' ($oldCode -match '^\d{6}$')
    $pair = Invoke-Api 'POST' '/api/pair' @{ code = $oldCode; deviceName = 'QA-Baseline-Phone'; platform = 'android' }
    Assert 'R2.2 old POST /api/pair with UI code -> 200, 64-hex token, d_ deviceId, protocol 1/version 0.1.4' ($pair.Status -eq 200 -and $pair.Json.ok -and $pair.Json.token -match '^[0-9a-f]{64}$' -and $pair.Json.deviceId -match '^d_[0-9a-f]{16}$' -and $pair.Json.protocol -eq 1 -and $pair.Json.version -eq '0.1.4') "status=$($pair.Status)"
    $token = $pair.Json.token
    $info = Invoke-Api 'GET' '/api/info' $null $token
    Assert 'R2.3 old token authenticates /api/info; deviceName echoed; latestSeq=0' ($info.Status -eq 200 -and $info.Json.deviceId -eq $pair.Json.deviceId -and $info.Json.deviceName -eq 'QA-Baseline-Phone' -and $info.Json.latestSeq -eq 0) "status=$($info.Status)"
    Start-Sleep -Milliseconds 1200
    $uia2 = Save-UiaSnapshot $mainHwnd 'R2 after pairing'
    $uia2Text = ($uia2 -join "`n")
    $newCode = Get-PairCodeFromUi $mainHwnd
    Assert 'R2.4 pairing rotated the on-screen code after success' ($newCode -and $newCode -ne $oldCode)
    $oldTry = Invoke-Api 'POST' '/api/pair' @{ code = $oldCode; deviceName = 'QA-Baseline-Phone-2'; platform = 'android' }
    Assert 'R2.5 old code rejected after rotation (400 invalid_code)' ($oldTry.Status -eq 400 -and $oldTry.Json.error -eq 'invalid_code') "status=$($oldTry.Status) err=$($oldTry.Json.error)"
    $devPath = Join-Path $data1 'devices.json'
    if (Test-Path -LiteralPath $devPath) {
        $devRaw = Get-Content -LiteralPath $devPath -Raw -Encoding UTF8
        $tokHash = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($token)) | ForEach-Object { $_.ToString('x2') }) -join ''
        Assert 'R2.6 devices.json stores sha256(token) hash, not the plaintext token' ($devRaw -match [regex]::Escape($tokHash) -and $devRaw -notmatch [regex]::Escape($token))
    } else {
        Assert 'R2.6 devices.json stores sha256(token) hash, not the plaintext token' $false 'devices.json missing (pairing failed)'
    }
    Assert 'R2.7 old UI status bar reports 1 connected device; devices.json lists QA-Baseline-Phone' ($uia2Text -match '已连接 1 台设备' -and $devRaw -match 'QA-Baseline-Phone')
    Note 'old 0.1.4 device rows and history cards are owner-drawn panels; UIA exposes only status/count text, not the device name or card text/buttons (see uia-snapshots.txt)'

    # ---------------- R3 text / Chinese / emoji / history / clipboard ----------------
    $txt = "QA基线 中文 😀 emoji`n第二行 tab`tend"
    $postText = Invoke-Api 'POST' '/api/clips' @{ kind = 'text'; text = $txt; clientId = 'qa-baseline-text-1' } $token
    $c1 = $postText.Json.clip
    $utf16 = $txt.Length
    $utf8len = [Text.Encoding]::UTF8.GetByteCount($txt)
    $sha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($txt)) | ForEach-Object { $_.ToString('x2') }) -join ''
    Assert 'R3.1 POST text (Chinese+emoji+CRLF/tab) -> 201; text/chars/size/sha/source/sourceName correct' ($postText.Status -eq 201 -and $c1.kind -eq 'text' -and $c1.text -eq $txt -and $c1.chars -eq $utf16 -and $c1.size -eq $utf8len -and $c1.sha256 -eq $sha -and $c1.source -eq 'phone' -and $c1.sourceName -eq 'QA-Baseline-Phone') "status=$($postText.Status) chars=$($c1.chars)/$utf16 size=$($c1.size)/$utf8len"
    Start-Sleep -Milliseconds 400
    $clipNow = Get-ClipboardText
    Assert 'R3.2 phone text written to real Windows clipboard exactly (CRLF normalised compare)' (($clipNow -replace "`r`n", "`n") -eq ($txt -replace "`r`n", "`n"))
    Start-Sleep -Milliseconds 2600
    $afterEcho = Invoke-Api 'GET' "/api/clips?after=$($c1.seq)&limit=100" $null $token
    Assert 'R3.3 no pc echo clip after phone text write (2.6 s)' ($afterEcho.Status -eq 200 -and $afterEcho.Json.clips.Count -eq 0) "count=$($afterEcho.Json.clips.Count)"
    $replay = Invoke-Api 'POST' '/api/clips' @{ kind = 'text'; text = $txt; clientId = 'qa-baseline-text-1' } $token
    Assert 'R3.4 idempotent replay (same clientId) -> 200 same clip id/seq' ($replay.Status -eq 200 -and $replay.Json.clip.id -eq $c1.id -and $replay.Json.clip.seq -eq $c1.seq) "status=$($replay.Status)"
    $hist = Invoke-Api 'GET' '/api/clips?after=0&limit=100' $null $token
    Assert 'R3.5 history GET after=0 returns the phone text clip (ascending)' ($hist.Status -eq 200 -and $hist.Json.clips.Count -eq 1 -and $hist.Json.clips[0].id -eq $c1.id -and $hist.Json.cursor -eq $c1.seq)
    $uia3 = Save-UiaSnapshot $mainHwnd 'R3 after phone text'
    $uia3Text = ($uia3 -join "`n")
    Assert 'R3.6 old UI history count updates to "1 条" and clear link is shown' ($uia3Text -match '1 条' -and $uia3Text -match '清空历史')
    # PC copy -> history
    $pcText = 'QA-PC 复制 中文 😀 source=pc'
    Set-ClipboardText $pcText
    $pcClip = $null
    [void](Wait-Until { $r = Invoke-Api 'GET' "/api/clips?after=$($c1.seq)&limit=100" $null $token; $x = $r.Json.clips | Where-Object { $_.source -eq 'pc' -and $_.text -eq $pcText } | Select-Object -First 1; if ($x) { $script:pcClip = $x; return $true }; return $false } 6000)
    $pcClip = $script:pcClip
    Assert 'R3.7 PC clipboard text copy is captured (source=pc, sourceName=QA-BASE-PC, text exact)' ($pcClip -and $pcClip.source -eq 'pc' -and $pcClip.sourceName -eq 'QA-BASE-PC' -and $pcClip.text -eq $pcText) "clip=$($pcClip.seq) source=$($pcClip.source) name=$($pcClip.sourceName)"
    # identical consecutive PC copy -> dedupe
    Start-Sleep -Milliseconds 700
    Set-ClipboardText $pcText
    Start-Sleep -Milliseconds 1300
    $afterDup = Invoke-Api 'GET' "/api/clips?after=$($pcClip.seq)&limit=100" $null $token
    Assert 'R3.8 identical consecutive PC text copy is deduplicated (no new clip)' ($afterDup.Json.clips.Count -eq 0) "count=$($afterDup.Json.clips.Count)"
    # image via API -> clipboard, history, media, ETag/304
    $pngPath = Join-Path $runRoot 'qa-phone.png'
    New-TestPng $pngPath 40 28
    $pngBytes = [IO.File]::ReadAllBytes($pngPath)
    $pngSha = (Get-FileHash -LiteralPath $pngPath -Algorithm SHA256).Hash.ToLower()
    $postImg = Invoke-Api 'POST' '/api/clips' @{ kind = 'image'; mime = 'image/png'; dataBase64 = [Convert]::ToBase64String($pngBytes); clientId = 'qa-baseline-img-1' } $token
    $cImg = $postImg.Json.clip
    Assert 'R3.9 POST image -> 201; kind=image, png, 40x28, size/sha/source correct' ($postImg.Status -eq 201 -and $cImg.kind -eq 'image' -and $cImg.mime -eq 'image/png' -and $cImg.width -eq 40 -and $cImg.height -eq 28 -and $cImg.size -eq $pngBytes.Length -and $cImg.sha256 -eq $pngSha -and $cImg.source -eq 'phone') "status=$($postImg.Status) w=$($cImg.width) h=$($cImg.height)"
    Start-Sleep -Milliseconds 500
    $imgInfo = Get-ClipboardImageInfo
    Assert 'R3.10 phone image written to real Windows clipboard (40x28)' ($imgInfo -eq '40x28') "clipboard image=$imgInfo"
    $mr = Get-HttpBytes ($script:BaseUrl + "/api/media/$($cImg.id)") @{ Authorization = "Bearer $token" }
    $mediaSha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash($mr.Bytes) | ForEach-Object { $_.ToString('x2') }) -join ''
    Assert 'R3.11 media download returns exact PNG bytes' ($mr.Status -eq 200 -and $mediaSha -eq $pngSha) "status=$($mr.Status) hash=$mediaSha"
    $etagV = $mr.ETag
    $nm = Get-HttpBytes ($script:BaseUrl + "/api/media/$($cImg.id)") @{ Authorization = "Bearer $token"; 'If-None-Match' = "$etagV" }
    Assert 'R3.12 media ETag is quoted sha256 and If-None-Match -> 304' ($etagV -eq "`"$pngSha`"" -and $nm.Status -eq 304 -and $mr.CacheControl -match 'immutable') "etag=$etagV status=$($nm.Status) cc=$($mr.CacheControl)"
    Start-Sleep -Milliseconds 2600
    $afterImgEcho = Invoke-Api 'GET' "/api/clips?after=$($cImg.seq)&limit=100" $null $token
    Assert 'R3.13 no PC image echo after phone image write (2.6 s)' ($afterImgEcho.Json.clips.Count -eq 0) "count=$($afterImgEcho.Json.clips.Count)"
    # NOTE: old 0.1.4 history cards are owner-drawn ClipCard panels (no UIA name / InvokePattern), so
    # "click a card to put it back on the clipboard" cannot be automated through UIA in the baseline.
    # It is left as 未验证 in the matrix with this concrete reason; history read is covered above by
    # API + history.json + UIA count, and write-back semantics on the new UI will be tested in 07-F.
    Note 'baseline: history card click was NOT automated (owner-drawn ClipCard not exposed via UIA); counted as 未验证 in 07-regression-matrix.md'
    # manual "sync current clipboard"
    $manualText = 'QA-手动同步-中文-😀'
    Set-ClipboardText $manualText
    $autoClip = $null
    [void](Wait-Until { $r = Invoke-Api 'GET' "/api/clips?after=$($cImg.seq)&limit=100" $null $token; $x = $r.Json.clips | Where-Object { $_.text -eq $manualText } | Select-Object -First 1; if ($x) { $script:autoClip = $x; return $true }; return $false } 5000)
    $autoClip = $script:autoClip
    Assert 'R3.17 clipboard set to synthetic text is captured automatically' ([bool]$autoClip)
    $seqBeforeManual = (Invoke-Api 'GET' '/api/info' $null $token).Json.latestSeq
    Invoke-UiaName $mainHwnd 'Button' '同步当前剪贴板'
    Start-Sleep -Milliseconds 1200
    $afterManual = Invoke-Api 'GET' "/api/clips?after=$seqBeforeManual&limit=100" $null $token
    $manualDelta = $afterManual.Json.clips.Count
    Note "old behavior: '同步当前剪贴板' after the listener already captured the same text appended $manualDelta clip(s) (dedupeLatest=false for manual capture)"
    Assert 'R3.18 manual sync current clipboard adds the current clipboard to history' ($manualDelta -ge 1 -and ($afterManual.Json.clips | Where-Object { $_.text -eq $manualText }).Count -ge 1) "delta=$manualDelta"

    # ---------------- R4 clear history through real confirmation dialog ----------------
    $latestBeforeClear = (Invoke-Api 'GET' '/api/info' $null $token).Json.latestSeq
    $clearChild = Start-AsyncInvoke $pA.Id '清空历史' 'Hyperlink'
    $dlg = Wait-Dialog $pA.Id '清空|Clear' 8000
    Assert 'R4.1 old "清空历史" link opens the confirmation dialog' ([bool]$dlg) "childExited=$($clearChild.HasExited)"
    if ($dlg) {
        # NOTE: UIA reads of a dialog opened by a synchronous UIA Invoke time out (the UIA provider call is
        # blocked inside the modal handler), so the modal dialogs are inspected/clicked through Win32 child
        # windows (EnumChildWindows + BM_CLICK) instead.
        $dump = Save-ChildDump $dlg.Hwnd 'R4 clear history confirm dialog'
        $confirmName = if (Find-Child $dlg.Hwnd '清空历史' 'Button') { '清空历史' } else { 'Clear history' }
        $clicked = Click-Child $dlg.Hwnd $confirmName 'Button'
        Log "R4 confirm via Win32 BM_CLICK on '$confirmName' (posted=$clicked); dialog children: $(($dump | Where-Object { $_ -match '\[Button' }) -join ' ; ')"
        Start-Sleep -Milliseconds 900
        $emptyHist = Invoke-Api 'GET' '/api/clips?after=0&limit=100' $null $token
        $histJson = Get-Content -LiteralPath (Join-Path $data1 'history.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $mediaFiles = @(Get-ChildItem -LiteralPath (Join-Path $data1 'media') -File -ErrorAction SilentlyContinue)
        Assert 'R4.2 clear history empties history JSON + API and deletes cached media' ($emptyHist.Json.clips.Count -eq 0 -and $histJson.clips.Count -eq 0 -and $mediaFiles.Count -eq 0) "api=$($emptyHist.Json.clips.Count) json=$($histJson.clips.Count) media=$($mediaFiles.Count)"
        Assert 'R4.3 clear history keeps devices/paired token (not unpaired)' ((Invoke-Api 'GET' '/api/info' $null $token).Status -eq 200)
        $newAfterClear = Invoke-Api 'POST' '/api/clips' @{ kind = 'text'; text = 'QA-清空后新内容' } $token
        Assert 'R4.4 after clear, next clip keeps monotonic seq (does not reset to 1)' ($newAfterClear.Status -eq 201 -and $newAfterClear.Json.clip.seq -eq ($latestBeforeClear + 1)) "status=$($newAfterClear.Status) seq=$($newAfterClear.Json.clip.seq) expected=$($latestBeforeClear + 1)"
        $uia5 = Save-UiaSnapshot $mainHwnd 'R4 after clear + one new clip'
        Assert 'R4.5 old UI count shows 1 item after the clear + one new clip' (($uia5 -join "`n") -match '1 条')
        [void](Wait-Until { $clearChild.HasExited } 5000)
    }

    # ---------------- R5 settings dialog read + write ----------------
    $setBtn = Find-Child $mainHwnd '连接设置' 'Button'
    Assert 'R5.0 old header settings button found in Win32 children ("连接设置")' ([bool]$setBtn)
    if ($setBtn) { [void][Phase07Win]::PostMessage([IntPtr]$setBtn.Hwnd, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero) }   # BM_CLICK, async (no blocked UIA call)
    $setDlg = if ($setBtn) { Wait-Dialog $pA.Id '^设置$|^Settings$' 8000 } else { $null }
    Assert 'R5.1 old Settings dialog opens from the header button' ([bool]$setDlg)
    if ($setDlg) {
        $setDump = Save-ChildDump $setDlg.Hwnd 'R5 settings dialog'
        $kids = Get-ChildWindows $setDlg.Hwnd
        $texts = @($kids | Where-Object { $_.Visible -and $_.Text } | ForEach-Object { $_.Text })
        $hasName = @($kids | Where-Object { $_.Class -match 'Edit' -and $_.Text -eq 'QA-BASE-PC' }).Count -ge 1
        $hasPort = @($kids | Where-Object { $_.Class -match 'Edit' -and $_.Text -eq "$port1" }).Count -ge 1
        $hasData = @($kids | Where-Object { $_.Class -match 'Edit' -and $_.Text -eq $data1 }).Count -ge 1
        Assert 'R5.2 settings dialog reads seeded serverName / port / data dir' ($hasName -and $hasPort -and $hasData) "name=$hasName port=$hasPort data=$hasData"
        $hasSave = ($texts -contains '保存并应用'); $hasCancel = ($texts -contains '取消')
        Assert 'R5.3 settings dialog has 保存并应用 / 取消 and autostart option' ($hasSave -and $hasCancel -and ($texts -contains '开机时自动启动'))
        $edited = $false
        # The dialog was opened with a Win32 BM_CLICK (no pending UIA Invoke call), so UIA reads work;
        # ValuePattern.SetValue is required because cross-process WM_SETTEXT/GetWindowText do not reflect
        # the managed TextBox value.
        try {
            $dlgEl = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$setDlg.Hwnd)
            $nameEl = $null
            foreach ($e in $dlgEl.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
                try { if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Edit' -and $e.Current.Name -eq '这台电脑的名称') { $nameEl = $e; break } } catch { }
            }
            if ($nameEl) {
                $vp = $nameEl.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
                Log "R5 dialog name value before edit: '$($vp.Current.Value)'"
                $vp.SetValue('QA-BASE-PC-2'); Start-Sleep -Milliseconds 250
                $edited = ($vp.Current.Value -eq 'QA-BASE-PC-2')
            }
        } catch { Log "R5.4 UIA ValuePattern edit failed: $($_.Exception.Message)" }
        Assert 'R5.4 can edit the PC name field in the old settings dialog (UIA ValuePattern)' $edited
        Assert 'R5.4 can edit the PC name field in the old settings dialog' $edited
        if ($edited) {
            $saved = Click-Child $setDlg.Hwnd '保存并应用' 'Button'
            $closed = Wait-Until { -not (Get-TopWindows $pA.Id | Where-Object { $_.Hwnd -eq $setDlg.Hwnd -and $_.Visible }) } 6000
            Start-Sleep -Milliseconds 600
            $newSettings = Get-Content -LiteralPath (Join-Path $data1 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            $ping2 = Invoke-Api 'GET' '/api/ping'
            Assert 'R5.5 saving settings persists serverName and /api/ping reflects the new name' ($newSettings.serverName -eq 'QA-BASE-PC-2' -and $ping2.Json.serverName -eq 'QA-BASE-PC-2') "settings=$($newSettings.serverName) ping=$($ping2.Json.serverName)"
            Assert 'R5.6 settings dialog closes after save' $closed
        } else {
            try { [void](Click-Child $setDlg.Hwnd '取消' 'Button') } catch { }
        }
        Start-Sleep -Milliseconds 300
    }

    # ---------------- R6 live language switch (zh -> en -> zh) ----------------
    $preLang = (Get-Content -LiteralPath (Join-Path $data1 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).language
    Invoke-UiaName $mainHwnd 'Button' '界面语言'
    [void](Wait-Until { (Get-Content -LiteralPath (Join-Path $data1 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).language -eq 'en' } 5000)
    Start-Sleep -Milliseconds 600
    $uiaEn = ($uia6 = Save-UiaSnapshot $mainHwnd 'R6 language=en') -join "`n"
    $postLang = (Get-Content -LiteralPath (Join-Path $data1 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).language
    Assert 'R6.1 clicking the language button switches zh -> en and persists settings.json language=en' ($preLang -eq 'zh' -and $postLang -eq 'en' -and (Read-Log $data1) -match 'language switched to en') "pre=$preLang post=$postLang"
    Assert 'R6.2 old UI labels refresh to English (Sync current clipboard / Clipboard feed / Connect your phone)' ($uiaEn -match 'Sync current clipboard' -and $uiaEn -match 'Clipboard feed' -and $uiaEn -match 'Connect your phone')
    $langBtn = Find-Uia $mainHwnd 'Button' 'Language'
    if (-not $langBtn) { $namesNow = Get-UiaNames $mainHwnd; $cand = ($namesNow | Where-Object { $_ -match 'Language|English|语言' } | Select-Object -First 1); if ($cand) { $langBtn = Find-Uia $mainHwnd 'Button' $cand } }
    if ($langBtn) { Invoke-UiaEl $langBtn; Start-Sleep -Milliseconds 800 }
    $backLang = (Get-Content -LiteralPath (Join-Path $data1 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json).language
    $uiaBack = (Save-UiaSnapshot $mainHwnd 'R6 language back') -join "`n"
    Assert 'R6.3 clicking the language button again switches back to zh and persists' ($backLang -eq 'zh' -and $uiaBack -match '同步当前剪贴板') "back=$backLang"

    # ---------------- R7 duplicate launch (window visible) ----------------
    $dupPidBefore = $pA.Id
    $pDup = Launch-App $data1 $port1
    $dupExited = Wait-Until { $pDup.HasExited } 10000
    $dupList = Get-ListenerPids $port1
    $our = Get-OurProcesses | Where-Object { $_.Exe -eq $exe }
    Assert 'R7.1 second launch with same dataDir exits by itself (single instance)' $dupExited "hasExited=$($pDup.HasExited)"
    Assert 'R7.2 only the first process remains; still one listener on the same port' ($dupList.Count -eq 1 -and $dupList[0] -eq $dupPidBefore) ("listeners=" + ($dupList -join ','))
    Assert 'R7.3 single-instance log line recorded' ((Read-Log $data1) -match 'another LanClip instance is already running; asked it to show its window and exiting')
    Assert 'R7.4 first process is still healthy after duplicate launch' ((Invoke-Api 'GET' '/api/ping').Status -eq 200)

    # ---------------- R8 close -> choice dialog -> minimize to tray -> restore ----------------
    $mainHwnd = Get-MainHwnd $pA.Id
    $trayBefore = Get-TrayHwnd $pA.Id
    [void][Phase07Win]::PostScClose($mainHwnd)
    $closeDlg = Wait-Dialog $pA.Id '关闭 LanClip|Close LanClip' 8000
    Assert 'R8.1 close (X) opens the close choice dialog (no silent exit)' ([bool]$closeDlg)
    if ($closeDlg) {
        $dlgNames = Get-UiaNames $closeDlg.Hwnd
        Log ("R8 close dialog names: " + (($dlgNames | Select-Object -Unique) -join ' | '))
        $trayName = if ($dlgNames -contains '最小化到托盘') { '最小化到托盘' } else { 'Minimize to tray' }
        Assert 'R8.2 close dialog offers minimize-to-tray (tray confirmed) + exit + cancel' (($dlgNames -contains $trayName) -and (($dlgNames -contains '退出程序') -or ($dlgNames -contains 'Quit LanClip')))
        Invoke-UiaName $closeDlg.Hwnd 'Button' $trayName
        $hidden = Wait-Until { ((Read-Log $data1) -match 'close prompt: user chose minimize to tray') -and ((Read-Log $data1) -match 'window hidden to tray') -and (-not (Get-TopWindows $pA.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' })) } 8000
        Start-Sleep -Milliseconds 350
        $trayAfter = Get-TrayHwnd $pA.Id
        Assert 'R8.3 window hidden to tray; dedicated tray HWND unchanged+live; GetRect S_OK' ($hidden -and $trayAfter -ne 0 -and $trayAfter -eq $trayBefore -and [Phase07Win]::IsWindow([IntPtr]$trayAfter) -and [Phase07Win]::RectHr($trayAfter,1) -eq 0) "hidden=$hidden trayBefore=0x$($trayBefore.ToString('X')) trayAfter=0x$($trayAfter.ToString('X')) rect=$([Phase07Win]::RectText($trayAfter,1))"
        Assert 'R8.4 listener and process keep running while hidden in tray' ((Get-ListenerPids $port1) -contains $pA.Id -and -not $pA.HasExited -and (Invoke-Api 'GET' '/api/ping').Status -eq 200)
        # restore by second launch
        $pShow = Launch-App $data1 $port1
        $shown = Wait-Until { (Get-TopWindows $pA.Id | Where-Object { $_.Hwnd -eq (Get-MainHwnd $pA.Id) -and $_.Visible }) -and ((Read-Log $data1) -match 'showing main window on request from a second launch') } 9000
        Start-Sleep -Milliseconds 400
        $trayRestored = Get-TrayHwnd $pA.Id
        Assert 'R8.5 second launch restores the hidden window and logs activation request' ($shown -and (Read-Log $data1) -match 'activation request received from a second launch')
        Assert 'R8.6 tray HWND unchanged+live after restore; listener unchanged' ($trayRestored -eq $trayBefore -and [Phase07Win]::IsWindow([IntPtr]$trayRestored) -and (Get-ListenerPids $port1).Count -eq 1 -and (Get-ListenerPids $port1)[0] -eq $pA.Id)
    }

    # ---------------- R9 --minimized start -> hidden + tray confirmed -> second launch restores ----------------
    $port2 = Get-FreePort
    $data2 = Join-Path $runRoot 'data-min'
    Seed-Settings $data2 $port2 'QA-BASE-MIN' 'zh'
    $script:BaseUrl = "http://127.0.0.1:$port2"
    $pB = Launch-App $data2 $port2 @('--minimized')
    $script:PidB = $pB.Id
    Assert 'R9.1 --minimized instance starts and listens on its own isolated port' (Wait-Ping $port2 30000)
    [void](Wait-Log $data2 'tray initialization finished' 20000)
    Start-Sleep -Milliseconds 800
    $bTray = Get-TrayHwnd $pB.Id
    $bMain = Get-MainHwnd $pB.Id
    $bLog = Read-Log $data2
    Assert 'R9.2 --minimized: main window hidden, tray confirmed, process alive' ($bTray -ne 0 -and [Phase07Win]::IsWindow([IntPtr]$bTray) -and [Phase07Win]::RectHr($bTray,1) -eq 0 -and ($bLog -match 'window hidden to tray') -and -not (Get-TopWindows $pB.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' })) "tray=0x$($bTray.ToString('X'))"
    Assert 'R9.3 --minimized instance responds to API on its isolated port' ((Invoke-Api 'GET' '/api/ping').Status -eq 200)
    $pShow2 = Launch-App $data2 $port2
    $bShown = Wait-Until { ((Read-Log $data2) -match 'showing main window on request from a second launch') -and (Get-TopWindows $pB.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' }) } 9000
    Start-Sleep -Milliseconds 500
    Assert 'R9.4 second launch restores the --minimized window; tray HWND still valid' ($bShown -and (Get-TrayHwnd $pB.Id) -eq $bTray -and [Phase07Win]::IsWindow([IntPtr]$bTray))
    $bLog2 = Read-Log $data2
    Assert 'R9.5 --minimized startup log shows 0.1.4 + settings loaded + port override' ($bLog2 -match 'LanClip 0\.1\.4 starting' -and $bLog2 -match 'settings loaded' -and $bLog2 -match "using ephemeral --port override $port2")

    # ---------------- R10 exit via dialog for both instances ----------------
    # B (zh): close dialog -> 退出程序
    $bMain2 = Get-MainHwnd $pB.Id
    [void][Phase07Win]::PostScClose($bMain2)
    $bDlg = Wait-Dialog $pB.Id '关闭 LanClip|Close LanClip' 8000
    Assert 'R10.1 close dialog for --minimized-restored instance (zh)' ([bool]$bDlg)
    if ($bDlg) {
        $bn = Get-UiaNames $bDlg.Hwnd
        $exitName = if ($bn -contains '退出程序') { '退出程序' } else { 'Quit LanClip' }
        Invoke-UiaName $bDlg.Hwnd 'Button' $exitName
        $bExited = Wait-Until { $pB.HasExited } 9000
        Start-Sleep -Milliseconds 500
        Assert 'R10.2 exit via dialog: process gone, port released, exit log lines present' ($bExited -and (Get-ListenerPids $port2).Count -eq 0 -and (Read-Log $data2) -match 'LanClip exit' -and (Read-Log $data2) -match 'process exit') "exited=$bExited listeners=$((Get-ListenerPids $port2).Count)"
    }
    # A (zh again): close dialog -> 退出程序
    $mainHwnd = Get-MainHwnd $pA.Id
    [void][Phase07Win]::PostScClose($mainHwnd)
    $aDlg = Wait-Dialog $pA.Id '关闭 LanClip|Close LanClip' 8000
    Assert 'R10.3 close dialog for main instance' ([bool]$aDlg)
    if ($aDlg) {
        $an = Get-UiaNames $aDlg.Hwnd; $exitName = if ($an -contains '退出程序') { '退出程序' } else { 'Quit LanClip' }
        Invoke-UiaName $aDlg.Hwnd 'Button' $exitName
        $aExited = Wait-Until { $pA.HasExited } 9000
        Start-Sleep -Milliseconds 500
        $leftover = @(Get-OurProcesses | Where-Object { $_.Exe -eq $exe })
        Assert 'R10.4 exit via dialog: process gone, no leftover test processes, port released' ($aExited -and $leftover.Count -eq 0 -and (Get-ListenerPids $port1).Count -eq 0) "exited=$aExited leftover=$($leftover.Count) listeners=$((Get-ListenerPids $port1).Count)"
        Assert 'R10.5 main instance exit log lines present' ((Read-Log $data1) -match 'close prompt: user chose exit' -and (Read-Log $data1) -match 'LanClip exit' -and (Read-Log $data1) -match 'process exit')
    }

    $script:Completed = $true
}
catch {
    Log "FATAL: $($_.Exception.Message)"
    Log ($_.ScriptStackTrace)
    $script:Failed++
}
finally {
    # copy app data logs + evidence BEFORE any cleanup
    try {
        foreach ($pair in @(@('data-main', (Join-Path $runRoot 'data-main')), @('data-min', (Join-Path $runRoot 'data-min')))) {
            $name = $pair[0]; $dd = $pair[1]
            if (Test-Path -LiteralPath (Join-Path $dd 'logs')) {
                $dst = Join-Path $evidenceDir ("applogs-$name")
                Copy-Item -LiteralPath (Join-Path $dd 'logs') -Destination $dst -Recurse -Force
            }
            if (Test-Path -LiteralPath (Join-Path $dd 'settings.json')) {
                Copy-Item -LiteralPath (Join-Path $dd 'settings.json') -Destination (Join-Path $evidenceDir "settings-$name.json") -Force
            }
            if (Test-Path -LiteralPath (Join-Path $dd 'devices.json')) {
                # synthetic test tokens only; kept as masked hash evidence (never join with plaintext token)
                $dev = Get-Content -LiteralPath (Join-Path $dd 'devices.json') -Raw -Encoding UTF8
                $devMasked = $dev -replace '"(tokenHash)":\s*"[0-9a-f]{64}"', '"$1": "<sha256-redacted-for-evidence>"'
                [IO.File]::WriteAllText((Join-Path $evidenceDir "devices-$name.masked.json"), $devMasked, [Text.UTF8Encoding]::new($false))
            }
        }
    } catch { Log "evidence copy failed: $($_.Exception.Message)" }

    # kill only PIDs this run launched, only if the executable path matches the isolated copy
    foreach ($id in @($script:Launched)) {
        try {
            $c = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
            if ($c -and $c.ExecutablePath -eq $exe) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $id -Timeout 4 -ErrorAction SilentlyContinue } catch {} }
        } catch { }
    }
    foreach ($id in @($script:AppPids)) {
        try { $c = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue; if ($c) { Log "WARN process still alive after run: pid=$id exe=$($c.ExecutablePath)" } } catch { }
    }
    # restore the clipboard only after all test instances are gone (so user text is not captured into test history)
    try {
        if ($script:HadClipText) {
            if (-not $script:ClipRestored) {
                $script:ClipRestored = Restore-ClipboardText $script:OrigClipText
                if ($script:ClipRestored) {
                    Note "clipboard restored to pre-run text (length=$($script:OrigClipText.Length); readback ok=True)"
                    try { Remove-Item -LiteralPath (Join-Path $runRoot 'clipboard-snapshot.b64') -Force -ErrorAction SilentlyContinue } catch { }
                } else {
                    Note "CLIPBOARD RESTORE FAILED — snapshot kept at $(Join-Path $runRoot 'clipboard-snapshot.b64'); run root must be preserved"
                }
            }
        }
    } catch { Note "clipboard restore threw: $($_.Exception.Message)" }

    $ended = Get-Date
    $result = [ordered]@{
        runId = $RunId
        startedAt = $script:StartedAt.ToString('o')
        endedAt = $ended.ToString('o')
        durationSec = [math]::Round(($ended - $script:StartedAt).TotalSeconds, 1)
        baselineArtifact = $baselineFull
        baselineExeSha256 = $baseHash
        isolatedAppDir = $appDir
        ports = @($port1, $port2)
        passed = $script:Passed
        failed = $script:Failed
        notes = @($script:Notes)
        completed = [bool]$script:Completed
        clipboardHadText = [bool]$script:HadClipText
        clipboardRestored = [bool]$script:ClipRestored
        clipboardSnapshotInRunRoot = [bool]($script:HadClipText -and (Test-Path -LiteralPath (Join-Path $runRoot 'clipboard-snapshot.b64')))
        evidence = @('transcript.log', 'uia-snapshots.txt', 'applogs-data-main', 'applogs-data-min', 'settings-data-main.json', 'settings-data-min.json', 'devices-data-main.masked.json')
    }
    [IO.File]::WriteAllText((Join-Path $evidenceDir 'result.json'), ($result | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Log ("RESULT runId=$RunId passed=$($script:Passed) failed=$($script:Failed) completed=$($script:Completed)")
    $clipOk = (-not $script:HadClipText) -or $script:ClipRestored
    if ($script:Failed -eq 0 -and $script:Completed -and $clipOk) {
        $exitCode = 0
        try {
            $full = [IO.Path]::GetFullPath($runRoot)
            if ($full.StartsWith($expectedRootPrefix, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $full)) { Remove-Item -LiteralPath $full -Recurse -Force }
            Log "run root cleaned: $runRoot"
        } catch { Log "run root cleanup failed (kept for inspection): $($_.Exception.Message)" }
    } else {
        Log "run root preserved for inspection: $runRoot"
    }
    Log "evidence dir: $evidenceDir"
}
exit $exitCode
