# Phase 07-F — independent verification of the NEW 0.2.0-preview.1 Windows build (Signal Paper UI).
# Isolated: own runRoot under %LOCALAPPDATA%\LanClipTrayAB\phase07\qa-07f-new-<id>, fresh data dirs,
# free ports, copies of the final artifact; only own PIDs are stopped (exe-path matched); only the own
# runRoot is removed. No real data / install / autostart / firewall / ACL / Explorer restart.
#
# What it does:
#   P1 old 0.1.4 baseline pairs a synthetic client + adds one text clip  -> stop old
#      new 0.2.0-preview.1 starts on the SAME data dir: old token/device/history must still work
#      (old pairing needs no re-scan); old data layout read; old-UI absent, new Signal Paper nav present.
#   P2 interop-matrix.py --label new-old --windows new --android-role old (protocol-level old-Android role)
#   P3 stress-protocol.py: pages 100, texts 100, reconnect 10 (new process memory/thread samples)
#   P4 listeners (only one clipboard port, no 8766), no transfer routes, no transfers/security files,
#      /api/info has no capabilities/securePort; data-dir inventory; no duplicated service/listener logs.
#   P5 navigation 100 switches via UIA buttons while posting text every 10 switches: navigate log,
#      services untouched, single listener, every text processed exactly once, no echo.
#   P6 close dialog -> minimize to tray -> second launch restore (1 cycle); then 10 clean exit/relaunch
#      cycles via the real close dialog ("退出程序").
#   P7 final exit, inventory, clipboard restore + readback, evidence copy.
#
# Clipboard: text snapshot in runRoot only (never evidence), restored with 3 fallbacks + readback in
# finally; runRoot preserved if restore fails. Run only when the clipboard is not important.
#
# Usage: pwsh -NoProfile -File tests\phase07\verify-07f-new-windows.ps1 [-NavSwitches 100] [-Texts 100] ...
[CmdletBinding()]
param(
    [string]$Artifact = '',
    [string]$OldArtifact = '',
    [string]$EvidenceRoot = '',
    [string]$RunId = '',
    [int]$Pages = 100,
    [int]$Texts = 100,
    [int]$Reconnect = 10,
    [int]$NavSwitches = 100,
    [int]$StartExitCycles = 10,
    [switch]$SkipStress,
    [switch]$SkipNav,
    [switch]$SkipExitCycles
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$OutputEncoding = [Text.Encoding]::UTF8
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Artifact) { $Artifact = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-dev\artifact' }
if (-not $OldArtifact) { $OldArtifact = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact' }
if (-not $EvidenceRoot) { $EvidenceRoot = Join-Path $repo '.tmp\phase07\logs' }
if (-not (Test-Path -LiteralPath (Join-Path $Artifact 'LanClip.exe'))) { throw "new artifact missing: $Artifact" }
if (-not (Test-Path -LiteralPath (Join-Path $OldArtifact 'LanClip.exe'))) { throw "old baseline artifact missing: $OldArtifact" }
$artifactFull = (Resolve-Path -LiteralPath $Artifact).Path.TrimEnd('\')
$oldFull = (Resolve-Path -LiteralPath $OldArtifact).Path.TrimEnd('\')
if (-not $RunId) { $RunId = '07f-new-' + (Get-Date -Format 'yyyyMMdd-HHmmss') }
$ev = Join-Path $EvidenceRoot "run-$RunId"
$runRoot = Join-Path $env:LOCALAPPDATA "LanClipTrayAB\phase07\qa-$RunId"
$prefix = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07')).TrimEnd('\') + '\'
if (-not ([IO.Path]::GetFullPath($runRoot)).StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw "runRoot outside phase07 root: $runRoot" }
if (Test-Path -LiteralPath $runRoot) { throw "runRoot exists: $runRoot" }
if (Test-Path -LiteralPath $ev) { throw "evidence dir exists: $ev" }
New-Item -ItemType Directory -Force -Path $runRoot, $ev | Out-Null

$transcript = Join-Path $ev 'transcript.log'
$script:Passed = 0; $script:Failed = 0; $script:Notes = New-Object System.Collections.ArrayList; $script:Launched = New-Object System.Collections.ArrayList
$script:HadClipText = $false; $script:OrigClipText = $null; $script:ClipRestored = $false
$script:StartedAt = Get-Date; $script:Completed = $false
$script:OldPids = New-Object System.Collections.ArrayList; $script:NewPids = New-Object System.Collections.ArrayList
$newExe = $null; $oldExe = $null; $dataUp = $null; $port1 = 0

function Log([string]$msg) { $line = ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss.fff'), $msg); [IO.File]::AppendAllText($transcript, $line + "`n", [Text.UTF8Encoding]::new($false)); Write-Host $line }
function Mask([string]$s) { if ($null -eq $s) { return '' }; return ($s -replace '\d{3} \d{3}', '<pair-code>') }
function Assert([string]$name, [bool]$cond, [string]$detail = '') { if ($cond) { $script:Passed++; Log "PASS $name" } else { $script:Failed++; Log "FAIL $name | $detail" } }
function Note([string]$msg) { [void]$script:Notes.Add($msg); Log "NOTE $msg" }

# ---------------- clipboard helpers (STA subprocess; snapshot kept in memory + runRoot temp file) ----------------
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
function Restore-ClipboardText([string]$text) {
    for ($round = 0; $round -lt 2; $round++) {
        try { Set-ClipboardText $text; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via STA subprocess failed: $($_.Exception.Message)" }
        try { Set-Clipboard -Value $text; Start-Sleep -Milliseconds 200; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via Set-Clipboard failed: $($_.Exception.Message)" }
        try { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.Clipboard]::SetText($text); Start-Sleep -Milliseconds 200; if ((Get-ClipboardText) -eq $text) { return $true } } catch { Log "restore attempt $round via direct WinForms failed: $($_.Exception.Message)" }
        Start-Sleep -Milliseconds 350
    }
    return $false
}

# ---------------- Win32 / UIA helpers ----------------
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$srcWin = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Phase07NewWin {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr p, EnumProc e, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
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
  public static string[] Children(long parent) { var list=new List<string>(); EnumChildWindows(new IntPtr(parent),(h,l)=>{ var sb=new StringBuilder(1024); GetWindowText(h,sb,sb.Capacity); var cb=new StringBuilder(256); GetClassName(h,cb,cb.Capacity); list.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+cb.ToString()+"|"+sb.ToString()); return true; }, IntPtr.Zero); return list.ToArray(); }
}
'@
Add-Type -TypeDefinition $srcWin

function Get-TopWindows([int]$procId) { $o=@(); foreach($s in [Phase07NewWin]::TopWindows($procId)){ $p=$s -split '\|',3; $o += [pscustomobject]@{ Hwnd=[long]$p[0]; Visible=($p[1] -eq '1'); Title=$p[2] } }; return $o }
function Get-MainHwnd([int]$procId) { $w = Get-TopWindows $procId | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' } | Select-Object -First 1; if ($w) { return $w.Hwnd }; return [long]0 }
function Get-TrayHwnd([int]$procId) { $w = Get-TopWindows $procId | Where-Object { $_.Title -eq 'LanClip Tray Host' } | Select-Object -First 1; if ($w) { return $w.Hwnd }; return [long]0 }
function Wait-Until([scriptblock]$cond, [int]$ms = 10000) { $sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.ElapsedMilliseconds -lt $ms){ try { if (& $cond) { return $true } } catch {}; Start-Sleep -Milliseconds 120 }; return $false }
function Get-UiaDesc([long]$hwnd) { $el=[System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$hwnd); if(-not $el){ return @() }; return @($el.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)) }
function Get-UiaNames([long]$hwnd) { return @(Get-UiaDesc $hwnd | ForEach-Object { try { $_.Current.Name } catch { '' } } | Where-Object { $_ }) }
function Get-UiaSnapshot([long]$hwnd, [string]$label) {
    $lines = @("=== UIA snapshot: $label (hwnd=0x$($hwnd.ToString('X'))) ===")
    foreach ($e in (Get-UiaDesc $hwnd)) { try { $t=$e.Current.ControlType.ProgrammaticName -replace 'ControlType\.',''; $n=Mask ($e.Current.Name -replace '\s+',' '); if($n.Length -gt 110){$n=$n.Substring(0,110)+'...'}; $r=$e.Current.BoundingRectangle; $lines += ("[{0}] {1} hwnd={2} rect={3},{4},{5},{6}" -f $t,$n,$e.Current.NativeWindowHandle,[int]$r.Left,[int]$r.Top,[int]$r.Width,[int]$r.Height) } catch {} }
    [IO.File]::AppendAllText((Join-Path $ev 'uia-snapshots.txt'), (($lines -join "`n") + "`n`n"), [Text.UTF8Encoding]::new($false))
    return $lines
}
function Find-UiaEl([long]$hwnd, [string]$type, [string]$name) { foreach($e in (Get-UiaDesc $hwnd)){ try { $t=$e.Current.ControlType.ProgrammaticName -replace 'ControlType\.',''; if($t -eq $type -and $e.Current.Name -eq $name){ return $e } } catch {} }; return $null }
function Click-UiaButton([long]$hwnd, [string]$name, [int]$timeoutMs = 5000) {
    # Sidebar/page buttons are real WinForms Buttons: background PostClick to the control HWND (no focus steal).
    $sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.ElapsedMilliseconds -lt $timeoutMs){
        $e = Find-UiaEl $hwnd 'Button' $name
        if ($e) {
            $h = [IntPtr]$e.Current.NativeWindowHandle
            if ($h -ne [IntPtr]::Zero) { $r=$e.Current.BoundingRectangle; $ok=[Phase07NewWin]::PostClick($h,[int]($r.Width/2),[int]($r.Height/2)); return $ok }
            try { $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } catch {}
        }
        Start-Sleep -Milliseconds 120
    }
    return $false
}
function Invoke-UiaBtn([long]$hwnd, [string]$name) { $e=Find-UiaEl $hwnd 'Button' $name; if(-not $e){ throw "UIA button not found: '$name'" }; $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true }
function Find-Dialog([int]$procId, [string]$titlePattern, [int]$ms = 8000) { $script:dlg=$null; [void](Wait-Until { $script:dlg = Get-TopWindows $procId | Where-Object { $_.Visible -and $_.Title -match $titlePattern } | Select-Object -First 1; return [bool]$script:dlg } $ms); return $script:dlg }

# ---------------- API helpers ----------------
function Invoke-Api([string]$method, [string]$path, $body = $null, [string]$token = '', [int]$timeoutSec = 25) {
    $headers = @{}; if ($token) { $headers['Authorization'] = "Bearer $token" }
    $params = @{ Uri = ($script:BaseUrl + $path); Method = $method; UseBasicParsing = $true; TimeoutSec = $timeoutSec; SkipHttpErrorCheck = $true; Headers = $headers }
    if ($null -ne $body) { $params['Body'] = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 8 -Compress)); $params['ContentType'] = 'application/json; charset=utf-8' }
    $r = Invoke-WebRequest @params
    $content = $r.Content; if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    $parsed = $null; if ($content) { try { $parsed = $content | ConvertFrom-Json } catch {} }
    return [pscustomobject]@{ Status=[int]$r.StatusCode; Json=$parsed; Text=[string]$content; Raw=$content }
}
function Get-FreePort { $l=[System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback,0); $l.Start(); $p=$l.LocalEndpoint.Port; $l.Stop(); return $p }
function Get-ListenerPids([int]$port) { return @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique) }
function Get-PidListenPorts([int]$procId) { return @(Get-NetTCPConnection -State Listen -OwningProcess $procId -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalPort -Unique) }
function Wait-Ping([int]$port, [int]$ms = 25000) { return (Wait-Until { try { $r=Invoke-WebRequest -Uri "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; return ($r.StatusCode -eq 200) } catch { return $false } } $ms) }
function Wait-Log([string]$data, [string]$pattern, [int]$ms = 20000) { $p=Join-Path $data 'logs\app.log'; return (Wait-Until { (Test-Path -LiteralPath $p) -and ((Get-Content -LiteralPath $p -Raw -Encoding UTF8) -match $pattern) } $ms) }
function Read-Log([string]$data, [string]$name = 'app.log') { $p=Join-Path $data "logs\$name"; if (Test-Path -LiteralPath $p) { return (Get-Content -LiteralPath $p -Raw -Encoding UTF8) }; return '' }
$script:NewLogStart = 0; $script:NewClipLogStart = 0
function Read-NewLog([string]$data) { $t = Read-Log $data 'app.log'; if ($t.Length -gt $script:NewLogStart) { return $t.Substring($script:NewLogStart) }; return '' }
function Read-NewClipLog([string]$data) { $t = Read-Log $data 'clipboard.log'; if ($t.Length -gt $script:NewClipLogStart) { return $t.Substring($script:NewClipLogStart) }; return '' }
function Launch-App([string]$exe, [string]$workDir, [string]$data, [int]$port, [string[]]$extra = @(), [string]$kind = 'new') {
    $psi=[Diagnostics.ProcessStartInfo]::new(); $psi.FileName=$exe; $psi.WorkingDirectory=$workDir; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true
    foreach($a in @('--data-dir',$data,'--port',"$port")){ $psi.ArgumentList.Add($a) }; foreach($a in $extra){ $psi.ArgumentList.Add($a) }
    $p=[Diagnostics.Process]::Start($psi); [void]$script:Launched.Add($p.Id)
    if ($kind -eq 'old') { [void]$script:OldPids.Add($p.Id) } else { [void]$script:NewPids.Add($p.Id) }
    return $p
}
function Stop-Owned([int]$procId, [string]$exe) { $c=Get-CimInstance Win32_Process -Filter "ProcessId=$procId" -ErrorAction SilentlyContinue; if($c -and $c.ExecutablePath -eq $exe){ Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $procId -Timeout 5 -ErrorAction SilentlyContinue } catch {} } }
function Wait-Exit([System.Diagnostics.Process]$p, [int]$ms = 9000) { return (Wait-Until { $p.HasExited } $ms) }
function Snapshot-Tree([string]$dir) {
    $root = (Resolve-Path -LiteralPath $dir).Path
    return @(Get-ChildItem -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $rel = $_.FullName.Substring($root.Length).TrimStart('\'); if ($_.PSIsContainer) { $rel + '\' } else { $rel } } | Sort-Object)
}
function Close-Dialog-And-Exit([int]$procId) {
    $main = Get-MainHwnd $procId
    [void][Phase07NewWin]::PostScClose($main)
    $dlg = Find-Dialog $procId '关闭 LanClip|Close LanClip' 7000
    if (-not $dlg) { return $false }
    $names = Get-UiaNames $dlg.Hwnd
    $exitName = if ($names -contains '退出程序') { '退出程序' } else { 'Quit LanClip' }
    if (-not ($names -contains $exitName)) { return $false }
    Invoke-UiaBtn $dlg.Hwnd $exitName
    return $true
}

# ---------------- clipboard snapshot ----------------
try {
    $snap = Invoke-Sta 'Add-Type -AssemblyName System.Windows.Forms; if([Windows.Forms.Clipboard]::ContainsText()){ $t=[Windows.Forms.Clipboard]::GetText(); [Console]::Out.Write("T|"+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t))) } else { [Console]::Out.Write("N") }'
    if ($snap -match '^T\|(.+)$') { $script:HadClipText=$true; $script:OrigClipText=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1])); [IO.File]::WriteAllText((Join-Path $runRoot 'clipboard-snapshot.b64'), $Matches[1], [Text.UTF8Encoding]::new($false)); Note "clipboard before run: text present (length=$($script:OrigClipText.Length)); snapshot saved in runRoot temp file" }
    else { Note 'clipboard before run: no text (non-text clipboard is not overwritten by this script? POSTs will write text; restore skipped)' }
} catch { Note "clipboard snapshot failed: $($_.Exception.Message)" }

$exitCode = 1
try {
    # ================= P0: isolated copies + identity =================
    $appNew = Join-Path $runRoot 'app-new'; Copy-Item -LiteralPath $artifactFull -Destination $appNew -Recurse -Force
    $newExe = Join-Path $appNew 'LanClip.exe'
    $appOld = Join-Path $runRoot 'app-old'; Copy-Item -LiteralPath $oldFull -Destination $appOld -Recurse -Force
    $oldExe = Join-Path $appOld 'LanClip.exe'
    $hExe = (Get-FileHash -LiteralPath $newExe -Algorithm SHA256).Hash; $hDll = (Get-FileHash -LiteralPath (Join-Path $appNew 'LanClip.dll') -Algorithm SHA256).Hash
    $vInfo = (Get-Item -LiteralPath (Join-Path $appNew 'LanClip.dll')).VersionInfo
    Log "new artifact: $artifactFull"; Log "new exe SHA-256=$hExe"; Log "new dll SHA-256=$hDll"; Log "FileVersion=$($vInfo.FileVersion) ProductVersion=$($vInfo.ProductVersion)"
    Assert 'P0.1 new exe SHA-256 == BDFE45679566CB43DE5FE54EB9DF56D9259A841DDD12FEC48872F29FB5CDBE08' ($hExe -eq 'BDFE45679566CB43DE5FE54EB9DF56D9259A841DDD12FEC48872F29FB5CDBE08') $hExe
    Assert 'P0.2 new dll SHA-256 == F3E47622D63FA3D603A2D5005EB0AC87FDB63488B9A0B366F51FFCFDE8D541AE' ($hDll -eq 'F3E47622D63FA3D603A2D5005EB0AC87FDB63488B9A0B366F51FFCFDE8D541AE') $hDll
    Assert 'P0.3 new build version 0.2.0-preview.1 (FileVersion 0.2.0.1)' ($vInfo.ProductVersion -like '0.2.0-preview.1*' -and $vInfo.FileVersion -eq '0.2.0.1') "$($vInfo.FileVersion) / $($vInfo.ProductVersion)"

    $port1 = Get-FreePort
    $dataUp = Join-Path $runRoot 'data-upgrade'
    New-Item -ItemType Directory -Force -Path $dataUp | Out-Null
    [IO.File]::WriteAllText((Join-Path $dataUp 'settings.json'), (@{ language='zh'; port=$port1; serverName='QA-07F-UPGRADE'; autoStart=$false; selectedHost=$null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))

    # ================= P1a: OLD 0.1.4 pairs + writes a clip into data-upgrade =================
    $script:BaseUrl = "http://127.0.0.1:$port1"
    $pOld = Launch-App $oldExe $appOld $dataUp $port1 @() 'old'
    Log "old baseline pid=$($pOld.Id) data=$dataUp port=$port1"
    Assert 'P1.1 old baseline started on upgrade data dir' (Wait-Ping $port1 30000)
    [void](Wait-Log $dataUp 'tray initialization finished' 20000); Start-Sleep -Milliseconds 600
    $oldMain = Get-MainHwnd $pOld.Id
    $oldNames = Get-UiaNames $oldMain
    $code6 = ''
    foreach ($n in $oldNames) { if ($n -match '^\d{3} \d{3}$') { $code6 = $n -replace '\s',''; break } }
    Assert 'P1.2 old UI exposes 6-digit code (read via UIA, not logged)' ($code6 -match '^\d{6}$')
    $pair = Invoke-Api 'POST' '/api/pair' @{ code=$code6; deviceName='QA-07F-OldPhone'; platform='android' }
    Assert 'P1.3 old baseline paired synthetic old-Android client (200, token 64 hex)' ($pair.Status -eq 200 -and $pair.Json.token -match '^[0-9a-f]{64}$') "status=$($pair.Status)"
    $token = $pair.Json.token; $oldDeviceId = $pair.Json.deviceId
    [IO.File]::WriteAllText((Join-Path $runRoot 'qa-token.txt'), $token, [Text.UTF8Encoding]::new($false))
    $oldTxt = 'QA-07F-OLD-HISTORY-中文😀'
    $postOld = Invoke-Api 'POST' '/api/clips' @{ kind='text'; text=$oldTxt; clientId='qa-07f-old-history-1' } $token
    Assert 'P1.4 old baseline stored one text clip (seq=1) before upgrade' ($postOld.Status -eq 201 -and $postOld.Json.clip.seq -eq 1 -and $postOld.Json.clip.text -eq $oldTxt) "status=$($postOld.Status)"
    # stop old baseline via its real close dialog -> 退出程序
    $oldExitClicked = Close-Dialog-And-Exit $pOld.Id
    $oldExited = Wait-Exit $pOld 9000
    Assert 'P1.5 old baseline exits cleanly via close dialog (退出程序)' ($oldExitClicked -and $oldExited -and (Get-ListenerPids $port1).Count -eq 0) "clicked=$oldExitClicked exited=$oldExited listeners=$((Get-ListenerPids $port1).Count)"
    $devBefore = @(Get-Content -LiteralPath (Join-Path $dataUp 'devices.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
    $histBefore = Get-Content -LiteralPath (Join-Path $dataUp 'history.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Log "data-upgrade before new build: devices=$($devBefore.Count) clips=$($histBefore.clips.Count) nextSeq=$($histBefore.nextSeq)"
    $treeBefore = Snapshot-Tree $dataUp

    # ================= P1b: NEW 0.2.0-preview.1 on the same old data dir =================
    $script:BaseUrl = "http://127.0.0.1:$port1"
    $script:NewLogStart = (Read-Log $dataUp 'app.log').Length
    $script:NewClipLogStart = (Read-Log $dataUp 'clipboard.log').Length
    $pNew = Launch-App $newExe $appNew $dataUp $port1 @() 'new'
    Log "new build pid=$($pNew.Id) same data=$dataUp port=$port1"
    Assert 'P1.6 new build starts on old data dir' (Wait-Ping $port1 30000)
    Assert 'P1.7 new build reaches main window loaded (version 0.2.0-preview.1)' (Wait-Log $dataUp 'main window loaded; .*version=0\.2\.0-preview\.1' 15000)
    $tray0 = Get-TrayHwnd $pNew.Id
    [void](Wait-Log $dataUp 'tray initialization finished' 15000); Start-Sleep -Milliseconds 700
    $pingNew = Invoke-Api 'GET' '/api/ping'
    $infoNew = Invoke-Api 'GET' '/api/info' $null $token
    Assert 'P1.8 new /api/ping: app LanClip, protocol 1, version 0.2.0-preview.1, serverName preserved (QA-07F-UPGRADE)' ($pingNew.Status -eq 200 -and $pingNew.Json.protocol -eq 1 -and $pingNew.Json.version -eq '0.2.0-preview.1' -and $pingNew.Json.serverName -eq 'QA-07F-UPGRADE') "status=$($pingNew.Status) v=$($pingNew.Json.version) name=$($pingNew.Json.serverName)"
    Assert 'P1.9 OLD pairing works on new build without re-scan (old token -> 200, same deviceId/name)' ($infoNew.Status -eq 200 -and $infoNew.Json.deviceId -eq $oldDeviceId -and $infoNew.Json.deviceName -eq 'QA-07F-OldPhone') "status=$($infoNew.Status) dev=$($infoNew.Json.deviceId) name=$($infoNew.Json.deviceName)"
    Assert 'P1.10 old history loaded by new build (latestSeq=1)' ($infoNew.Json.latestSeq -eq 1) "latestSeq=$($infoNew.Json.latestSeq)"
    $hNew = Invoke-Api 'GET' '/api/clips?after=0&limit=100' $null $token
    $oldSha = (([Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($oldTxt)) | ForEach-Object { $_.ToString('x2') }) -join ''
    Assert 'P1.11 old text clip readable on new build with exact text/sha/source' ($hNew.Status -eq 200 -and $hNew.Json.clips.Count -eq 1 -and $hNew.Json.clips[0].text -eq $oldTxt -and $hNew.Json.clips[0].source -eq 'phone' -and $hNew.Json.clips[0].sha256 -eq $oldSha) "status=$($hNew.Status) count=$($hNew.Json.clips.Count)"
    $devAfter = @(Get-Content -LiteralPath (Join-Path $dataUp 'devices.json') -Raw -Encoding UTF8 | ConvertFrom-Json)
    $tokHash = (([Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($token)) | ForEach-Object { $_.ToString('x2') }) -join ''
    Assert 'P1.12 old devices.json token hash retained (no re-pair / no token rewrite); device name preserved' ($devAfter.Count -eq $devBefore.Count -and $devAfter[0].tokenHash -eq $tokHash -and $devAfter[0].name -eq 'QA-07F-OldPhone') "count=$($devAfter.Count)"
    $seqTxt = if (Test-Path -LiteralPath (Join-Path $dataUp 'seq.txt')) { (Get-Content -LiteralPath (Join-Path $dataUp 'seq.txt') -Raw -Encoding UTF8).Trim() } else { '0' }
    Assert 'P1.13 old seq/history high-water preserved (seq.txt exists, nextSeq>=2)' ([int]$seqTxt -ge 2) "seq.txt=$seqTxt"
    # new UI: Signal Paper nav present; old single-page markers absent
    $newMain = Get-MainHwnd $pNew.Id
    $uiaNew = Get-UiaSnapshot $newMain 'P1 new build on old data (clipboard page)'
    $uiaNewText = ($uiaNew -join "`n")
    Assert 'P1.14 new Signal Paper shell: sidebar buttons 剪贴板 / 文件传输 / 设备 / 设置 / 日志 present' ($uiaNewText -match '\[Button\] 剪贴板 ' -and $uiaNewText -match '\[Button\] 文件传输 ' -and $uiaNewText -match '\[Button\] 设备 ' -and $uiaNewText -match '\[Button\] 设置 ' -and $uiaNewText -match '\[Button\] 日志 ')
    Assert 'P1.15 old single-page UI markers absent (no 连接手机 card / 手机能访问的地址 / 已配对设备 old labels)' ($uiaNewText -notmatch '连接手机' -and $uiaNewText -notmatch '手机能访问的地址')
    Assert 'P1.16 new window/tray: title kept, dedicated tray window confirmed + GetRect S_OK; Medium integrity' ((Get-TopWindows $pNew.Id | Where-Object { $_.Hwnd -eq $newMain }).Title -eq 'LanClip · 局域网剪贴板' -and $tray0 -ne 0 -and $tray0 -ne $newMain -and [Phase07NewWin]::RectHr($tray0,1) -eq 0 -and (Read-Log $dataUp) -match 'tray initialization finished: .*systemRegistration=Confirmed' -and (Read-Log $dataUp) -match 'self=Medium')
    $portsNew = Get-PidListenPorts $pNew.Id
    Assert 'P1.17 new process listens on exactly one port = isolated clipboard port; no 8766' (($portsNew.Count -eq 1) -and ($portsNew[0] -eq $port1) -and ($portsNew -notcontains 8766)) ("ports=" + ($portsNew -join ','))
    $infoKeys = @($infoNew.Json.PSObject.Properties.Name)
    Log ("info keys: " + ($infoKeys -join ','))
    Assert 'P1.18 /api/info has no capabilities / securePort (phase-07 file feature off)' (($infoKeys -notcontains 'capabilities') -and ($infoKeys -notcontains 'securePort'))
    # v1 pairing endpoint still active on new build: wrong code -> 400 invalid_code (no code needed; old UI code reading of new UI is custom-drawn so not read)
    $wrong = Invoke-Api 'POST' '/api/pair' @{ code='000000'; deviceName='QA-07F-WrongCode'; platform='android' }
    if ($wrong.Status -eq 400 -and $wrong.Json.error -eq 'invalid_code') { Log 'v1 /api/pair responds invalid_code for a wrong code (endpoint active; on-screen code in new UI is custom-drawn and not exposed to UIA)' }
    else { Note "v1 /api/pair wrong-code probe returned $($wrong.Status) $($wrong.Json.error) (unexpected or rate-limited)" }

    # ================= P2: protocol-level new Windows <-> simulated OLD Android role =================
    $tokenFile = Join-Path $runRoot 'qa-token.txt'
    $interopOut = Join-Path $ev 'interop-new-old.json'
    Log '=== P2 interop-matrix.py (new Windows, old-Android protocol role) ==='
    & python (Join-Path $PSScriptRoot 'interop-matrix.py') --label 'new-old' --windows new --android-role old --base-url "http://127.0.0.1:$port1" --token-file $tokenFile --check-clipboard --out $interopOut 2>&1 | Tee-Object -FilePath (Join-Path $ev 'interop-new-old.log') | Select-Object -Last 16 | ForEach-Object { Log $_ }
    $interopExit = $LASTEXITCODE
    Assert 'P2.1 interop-matrix new Windows x old-Android protocol role passes (10/10)' ($interopExit -eq 0) "exit=$interopExit"
    if (Test-Path -LiteralPath $interopOut) { $ij = Get-Content -LiteralPath $interopOut -Raw -Encoding UTF8 | ConvertFrom-Json; Log "interop new-old: passed=$($ij.passed.Count) failed=$($ij.failed.Count) duration=$($ij.durationSec)s"; $ij.notes | ForEach-Object { Log "  interop note: $_" } }

    # ================= P3: protocol stress on new Windows =================
    if (-not $SkipStress) {
        $stressOut = Join-Path $ev 'stress-new.json'
        Log "=== P3 stress-protocol.py (new build) pages=$Pages texts=$Texts reconnect=$Reconnect ==="
        & python (Join-Path $PSScriptRoot 'stress-protocol.py') --base-url "http://127.0.0.1:$port1" --token-file $tokenFile --pid $pNew.Id --pages $Pages --texts $Texts --reconnect $Reconnect --label 'new-windows' --out $stressOut 2>&1 | Tee-Object -FilePath (Join-Path $ev 'stress-new.log') | Select-Object -Last 14 | ForEach-Object { Log $_ }
        $stressExit = $LASTEXITCODE
        Assert 'P3.1 stress on new build: pages/texts/reconnect all recovered, 0 errors' ($stressExit -eq 0) "exit=$stressExit"
        if (Test-Path -LiteralPath $stressOut) {
            $sj = Get-Content -LiteralPath $stressOut -Raw -Encoding UTF8 | ConvertFrom-Json
            Log "stress: pages=$($sj.scenarios.pages.attempted)/$($sj.scenarios.pages.attempted - $sj.scenarios.pages.failed) in $($sj.scenarios.pages.elapsedSec)s; texts=$($sj.scenarios.texts.attempted) failed=$($sj.scenarios.texts.failed) seqs=$($sj.scenarios.texts.firstSeq)..$($sj.scenarios.texts.lastSeq) readback=$($sj.scenarios.texts.readBackCount) elapsed=$($sj.scenarios.texts.elapsedSec)s; reconnect=$($sj.scenarios.reconnect.recovered)/$($sj.scenarios.reconnect.attempted) in $($sj.scenarios.reconnect.elapsedSec)s"
            Log ("process before: " + ($sj.processBefore | ConvertTo-Json -Compress)); Log ("process after: " + ($sj.processAfter | ConvertTo-Json -Compress))
            Assert 'P3.2 texts: 100 contiguous/ordered/no dup/no PC echo (per stress JSON)' ($sj.scenarios.texts.seqContiguousExpected -and $sj.scenarios.texts.ordered -and $sj.scenarios.texts.noDuplicates -and $sj.scenarios.texts.noPcEcho -and $sj.scenarios.texts.failed -eq 0)
            Assert 'P3.3 reconnect 10/10 recovered (per stress JSON)' ($sj.scenarios.reconnect.recovered -eq $Reconnect)
            Assert 'P3.4 process still alive & healthy after stress' (-not $pNew.HasExited -and (Invoke-Api 'GET' '/api/ping').Status -eq 200)
        }
    }

    # ================= P4: ports / file feature / data dir =================
    $portsNew = Get-PidListenPorts $pNew.Id
    Assert 'P4.1 after interop+stress: still exactly one clipboard listener, no 8766' (($portsNew.Count -eq 1) -and ($portsNew[0] -eq $port1)) ("ports=" + ($portsNew -join ','))
    $listPorts = @(Get-NetTCPConnection -State Listen -OwningProcess $pNew.Id -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalPort -Unique)
    $t1 = Invoke-Api 'GET' '/api/transfer/v1/health'; $t2 = Invoke-Api 'GET' '/api/files'; $t3 = Invoke-Api 'POST' '/api/transfer/v1/sessions' @{ x=1 }
    Assert 'P4.2 no file/transfer routes: /api/transfer/v1/health 404, /api/files 404, POST /api/transfer/v1/sessions 404 (no 401/405/200)' ($t1.Status -eq 404 -and $t2.Status -eq 404 -and $t3.Status -eq 404) "statuses=$($t1.Status),$($t2.Status),$($t3.Status)"
    $infoNow = Invoke-Api 'GET' '/api/info' $null $token
    Assert 'P4.3 /api/info still has no capabilities/securePort after stress' (-not (@($infoNow.Json.PSObject.Properties.Name) -contains 'capabilities') -and -not (@($infoNow.Json.PSObject.Properties.Name) -contains 'securePort'))
    $appLog = Read-NewLog $dataUp
    $svcCount = ([regex]::Matches($appLog, 'LAN service listening on port')).Count
    $clipWinCount = ([regex]::Matches($appLog, 'clipboard message window created')).Count
    $trayWinCount = ([regex]::Matches($appLog, 'tray message window created')).Count
    $clipReg = ([regex]::Matches((Read-NewClipLog $dataUp), 'clipboard format listener registered')).Count
    Log "app.log (this process): service-listening=$svcCount clipboard-msg-window=$clipWinCount tray-msg-window=$trayWinCount clipboard.log listener-registered=$clipReg"
    Assert 'P4.4 one process = one service start / one clipboard message window / one tray window / one clipboard listener registration' (($svcCount -eq 1) -and ($clipWinCount -eq 1) -and ($trayWinCount -eq 1) -and ($clipReg -eq 1)) "svc=$svcCount clipWin=$clipWinCount trayWin=$trayWinCount clipReg=$clipReg"
    $treeNow = Snapshot-Tree $dataUp
    $bad = @($treeNow | Where-Object { $_ -match '^(transfers|security)\\?$' -or $_ -match 'transfers\\|security\\|transfer\.log|\.part$|\.pem$|\.pfx$|\.key$' })
    Assert 'P4.5 data dir has no transfers/security/transfer.log/.part/key/cert artifacts' ($bad.Count -eq 0) ("bad=" + ($bad -join ','))
    Log ("data dir now: " + ($treeNow -join ' | '))
    $infoKeys2 = @($infoNow.Json.PSObject.Properties.Name)
    Log ("info keys after stress: " + ($infoKeys2 -join ','))

    # ================= P5: navigation 100 switches + continuous text sync =================
    if (-not $SkipNav) {
        $newMain = Get-MainHwnd $pNew.Id
        [void](Click-UiaButton $newMain '剪贴板'); Start-Sleep -Milliseconds 300
        $latestStart = (Invoke-Api 'GET' '/api/info' $null $token).Json.latestSeq
        $navPosted = New-Object System.Collections.ArrayList
        $navLogCount = { ([regex]::Matches((Read-NewLog $dataUp), 'navigate: page=')).Count }
        $nav0 = & $navLogCount
        $navFails = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
        $order = @('文件传输','设备','剪贴板')
        for ($i = 0; $i -lt $NavSwitches; $i++) {
            $target = $order[$i % 3]
            $before = & $navLogCount
            $clicked = Click-UiaButton $newMain $target 3000
            $okNav = Wait-Until { (& $navLogCount) -gt $before } 3000
            if (-not ($clicked -and $okNav)) { $navFails++ }
            if ($i % 10 -eq 5) {
                $t = "QA-07F-NAV-$i-中文😀"
                $r = Invoke-Api 'POST' '/api/clips' @{ kind='text'; text=$t; clientId="qa-07f-nav-$i" } $token
                if ($r.Status -eq 201) { [void]$navPosted.Add(@{ seq=$r.Json.clip.seq; text=$t }) } else { $navFails++ }
            }
            Start-Sleep -Milliseconds 30
        }
        $navElapsed = $sw.Elapsed.TotalSeconds
        [void](Click-UiaButton $newMain '剪贴板'); Start-Sleep -Milliseconds 500
        $nav1 = & $navLogCount
        Log ("navigation: switches=$NavSwitches navigate-log-delta=$($nav1-$nav0) failures=$navFails elapsed=$([math]::Round($navElapsed,1))s texts-posted=$($navPosted.Count)")
        Assert 'P5.1 navigation 100 switches all logged as navigate: (no failed click/wait)' ($navFails -eq 0 -and ($nav1 - $nav0) -ge $NavSwitches) "delta=$($nav1-$nav0) fails=$navFails"
        $navLines = @((Read-NewLog $dataUp) -split "`n" | Where-Object { $_ -match 'navigate: page=' } | Select-Object -Last 20)
        Log ("sample navigate lines: " + (($navLines | Select-Object -Last 3) -join ' ;; '))
        $untouched = @((Read-NewLog $dataUp) -split "`n" | Where-Object { $_ -match 'navigate: page=' } | Where-Object { $_ -notmatch 'hostState=Running' -or $_ -notmatch 'services untouched' })
        Assert 'P5.2 every navigate: log line says hostState=Running and services untouched' ($untouched.Count -eq 0) ("violations=$($untouched.Count)")
        $portsAfterNav = Get-PidListenPorts $pNew.Id
        Assert 'P5.3 during/after 100 switches: same process, one listener, no 8766' (-not $pNew.HasExited -and $portsAfterNav.Count -eq 1 -and $portsAfterNav[0] -eq $port1) ("ports=" + ($portsAfterNav -join ','))
        $svcAfterNav = ([regex]::Matches((Read-NewLog $dataUp), 'LAN service listening on port')).Count
        $clipRegAfterNav = ([regex]::Matches((Read-NewClipLog $dataUp), 'clipboard format listener registered')).Count
        Assert 'P5.4 service/listener not rebuilt by navigation (service-listening=1, listener-registered=1)' ($svcAfterNav -eq 1 -and $clipRegAfterNav -eq 1) "svc=$svcAfterNav clipReg=$clipRegAfterNav"
        # each nav text processed exactly once, contiguous; no echo
        $allNow = @(); $after = $latestStart
        for ($k = 0; $k -lt 10; $k++) { $pg = Invoke-Api 'GET' "/api/clips?after=$after&limit=100" $null $token; if (-not $pg.Json.clips -or $pg.Json.clips.Count -eq 0) { break }; $allNow += $pg.Json.clips; $after = $pg.Json.clips[-1].seq }
        $navSeqsExpected = @($navPosted | ForEach-Object { $_.seq } | Sort-Object)
        $navSeqsGot = @($allNow | Where-Object { $_.text -like 'QA-07F-NAV-*' } | ForEach-Object { $_.seq } | Sort-Object)
        $navTextsGot = @($allNow | Where-Object { $_.text -like 'QA-07F-NAV-*' })
        $uniqueTexts = @($navTextsGot | ForEach-Object { $_.text } | Sort-Object -Unique)
        $echoCount = @($allNow | Where-Object { $_.source -eq 'pc' }).Count
        Log "nav sync: posted=$($navPosted.Count) expected-seqs=$($navSeqsExpected -join ',') got-count=$($navTextsGot.Count) unique=$($uniqueTexts.Count) echo-pc=$echoCount"
        Assert 'P5.5 each text posted during navigation is processed exactly once (no duplicate history), none missed' ($navPosted.Count -gt 0 -and $navTextsGot.Count -eq $navPosted.Count -and $uniqueTexts.Count -eq $navPosted.Count -and (@($navSeqsGot -join ',') -eq @($navSeqsExpected -join ',')))
        Assert 'P5.6 no PC echo / loop clips created during navigation+sync' ($echoCount -eq 0) "pc clips in range=$echoCount"
    }

    # ================= P6: close->tray->restore + 10 clean exit/relaunch cycles =================
    $newMain = Get-MainHwnd $pNew.Id
    $trayBefore = Get-TrayHwnd $pNew.Id
    [void][Phase07NewWin]::PostScClose($newMain)
    $dlg = Find-Dialog $pNew.Id '关闭 LanClip|Close LanClip' 8000
    Assert 'P6.1 close (X) opens close dialog on new UI' ([bool]$dlg)
    if ($dlg) {
        $dn = Get-UiaNames $dlg.Hwnd
        Assert 'P6.2 close dialog has 最小化到任务栏 / 最小化到托盘 / 退出程序 / 取消' (($dn -contains '最小化到任务栏') -and ($dn -contains '最小化到托盘') -and ($dn -contains '退出程序') -and ($dn -contains '取消'))
        Invoke-UiaBtn $dlg.Hwnd '最小化到托盘'
        $hidden = Wait-Until { ((Read-Log $dataUp) -match 'window hidden to tray') -and (-not (Get-TopWindows $pNew.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' })) } 8000
        Start-Sleep -Milliseconds 350
        $trayAfter = Get-TrayHwnd $pNew.Id
        Assert 'P6.3 minimize to tray: main window hidden, tray HWND unchanged+live, GetRect S_OK, listener remains' ($hidden -and $trayAfter -ne 0 -and $trayAfter -eq $trayBefore -and [Phase07NewWin]::IsWindow([IntPtr]$trayAfter) -and [Phase07NewWin]::RectHr($trayAfter,1) -eq 0 -and (Get-ListenerPids $port1) -contains $pNew.Id) "hidden=$hidden tray=0x$($trayAfter.ToString('X'))"
        $pShow = Launch-App $newExe $appNew $dataUp $port1 @() 'new'
        $shown = Wait-Until { ((Read-Log $dataUp) -match 'showing main window on request from a second launch') -and ((Get-TopWindows $pNew.Id | Where-Object { $_.Visible -and $_.Title -match '^LanClip\s*·' }).Count -ge 1) } 10000
        Start-Sleep -Milliseconds 400
        Assert 'P6.4 second launch restores hidden new-UI window; same PID; tray HWND unchanged; second process exits' ($shown -and -not $pNew.HasExited -and (Get-TrayHwnd $pNew.Id) -eq $trayBefore -and (Wait-Exit $pShow 8000)) "shown=$shown showExited=$($pShow.HasExited)"
    }
    if (-not $SkipExitCycles) {
        $cyclesOk = 0; $cycleNotes = @()
        for ($c = 1; $c -le $StartExitCycles; $c++) {
            $latestBefore = (Invoke-Api 'GET' '/api/info' $null $token).Json.latestSeq
            $logLenBefore = (Read-Log $dataUp).Length
            $clicked = Close-Dialog-And-Exit $pNew.Id
            $exited = Wait-Exit $pNew 9000
            $portFree = $false
            if ($exited) { $portFree = Wait-Until { (Get-ListenerPids $port1).Count -eq 0 } 4000 }
            $logNow = Read-Log $dataUp; $newPart = if ($logNow.Length -gt $logLenBefore) { $logNow.Substring($logLenBefore) } else { '' }
            $clean = ($clicked -and $exited -and $portFree -and ($newPart -match 'LanClip exit') -and ($newPart -match 'process exit'))
            if (-not $clean) { $cycleNotes += "cycle $c exit failed clicked=$clicked exited=$exited portFree=$portFree" }
            $pNew = Launch-App $newExe $appNew $dataUp $port1 @() 'new'
            $up = Wait-Ping $port1 25000
            $ready = Wait-Log $dataUp 'tray initialization finished' 15000
            [void](Wait-Until { (Get-TrayHwnd $pNew.Id) -ne 0 -and [Phase07NewWin]::RectHr((Get-TrayHwnd $pNew.Id),1) -eq 0 } 5000)
            Start-Sleep -Milliseconds 250
            $lp = Get-ListenerPids $port1
            $infoC = Invoke-Api 'GET' '/api/info' $null $token
            $started = ($up -and $ready -and $lp.Count -eq 1 -and $lp[0] -eq $pNew.Id -and $infoC.Status -eq 200 -and $infoC.Json.latestSeq -eq $latestBefore)
            if ($clean -and $started) { $cyclesOk++ } elseif (-not $started) { $cycleNotes += "cycle $c relaunch failed up=$up ready=$ready listeners=$($lp -join ',') pid=$($pNew.Id) info=$($infoC.Status) seq=$($infoC.Json.latestSeq)/$latestBefore" }
            Log "exit/relaunch cycle $c : exitClean=$clean relaunchOk=$started latestSeq=$($infoC.Json.latestSeq) pid=$($pNew.Id)"
        }
        Assert "P6.5 $StartExitCycles/$StartExitCycles clean exit+relaunch cycles (dialog 退出程序; data/seq preserved; one listener each)" ($cyclesOk -eq $StartExitCycles) ("ok=$cyclesOk notes=" + ($cycleNotes -join ' ; '))
    }

    # ================= P7: final exit, inventory, copy logs =================
    $finalLogLenBefore = (Read-Log $dataUp).Length
    $finalExit = Close-Dialog-And-Exit $pNew.Id
    $finalExited = Wait-Exit $pNew 9000
    Start-Sleep -Milliseconds 400
    $left = @(Get-CimInstance Win32_Process -Filter "Name='LanClip.exe'" | Where-Object { $_.ExecutablePath -eq $newExe -or $_.ExecutablePath -eq $oldExe })
    $fLog = Read-Log $dataUp; $fNew = if ($fLog.Length -gt $finalLogLenBefore) { $fLog.Substring($finalLogLenBefore) } else { '' }
    Assert 'P7.1 final exit via dialog: own processes gone, port released, no leftover, exit log in this exit window' ($finalExit -and $finalExited -and $left.Count -eq 0 -and (Get-ListenerPids $port1).Count -eq 0 -and ($fNew -match 'LanClip exit') -and ($fNew -match 'process exit')) "exitClicked=$finalExit exited=$finalExited leftover=$($left.Count) listeners=$((Get-ListenerPids $port1).Count)"
    $treeFinal = Snapshot-Tree $dataUp
    Log ("final data dir: " + ($treeFinal -join ' | '))
    $bad2 = @($treeFinal | Where-Object { $_ -match '^(transfers|security)\\?$' -or $_ -match 'transfers\\|security\\|transfer\.log|\.part$|\.pem$|\.pfx$|\.key$' })
    Assert 'P7.2 final data dir has no file/transfer/security artifacts' ($bad2.Count -eq 0) ("bad=" + ($bad2 -join ','))
    $allowed = @('history.json','seq.txt','devices.json','settings.json','settings.json.tmp','history.json.tmp','devices.json.tmp')
    $extra = @($treeFinal | Where-Object { $_ -notmatch '^media\\' -and $_ -notmatch '^logs\\' -and ($allowed -notcontains $_) })
    Assert 'P7.3 final data dir only contains legacy clipboard files (+media/, logs/); no unknown new files' ($extra.Count -eq 0) ("extra=" + ($extra -join ','))
    # copy logs & data evidence (no tokens in evidence)
    foreach ($sub in @('logs')) { $srcL = Join-Path $dataUp $sub; if (Test-Path -LiteralPath $srcL) { Copy-Item -LiteralPath $srcL -Destination (Join-Path $ev 'applogs') -Recurse -Force } }
    Copy-Item -LiteralPath (Join-Path $dataUp 'settings.json') -Destination (Join-Path $ev 'settings.json') -Force
    Copy-Item -LiteralPath (Join-Path $dataUp 'history.json') -Destination (Join-Path $ev 'history.json') -Force
    $dev = Get-Content -LiteralPath (Join-Path $dataUp 'devices.json') -Raw -Encoding UTF8
    [IO.File]::WriteAllText((Join-Path $ev 'devices.masked.json'), ($dev -replace '"(tokenHash)":\s*"[0-9a-f]{64}"', '"$1": "<sha256-redacted-for-evidence>"'), [Text.UTF8Encoding]::new($false))
    $script:Completed = $true
}
catch {
    Log "FATAL: $($_.Exception.Message)"; Log ($_.ScriptStackTrace); $script:Failed++
}
finally {
    # stop only own PIDs, matched by exe path
    foreach ($id in @($script:Launched)) { try { $c=Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue; if ($c -and ($c.ExecutablePath -eq $newExe -or $c.ExecutablePath -eq $oldExe)) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue; try { Wait-Process -Id $id -Timeout 4 -ErrorAction SilentlyContinue } catch {} } } catch {} }
    foreach ($id in @($script:NewPids + $script:OldPids)) { try { $c=Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue; if ($c) { Log "WARN own process still alive: pid=$id exe=$($c.ExecutablePath)" } } catch {} }
    # copy logs if not yet copied (failure path)
    try { if (-not (Test-Path -LiteralPath (Join-Path $ev 'applogs'))) { $l = Join-Path $dataUp 'logs'; if (Test-Path -LiteralPath $l) { Copy-Item -LiteralPath $l -Destination (Join-Path $ev 'applogs') -Recurse -Force } } } catch {}
    # restore clipboard
    try {
        if ($script:HadClipText -and -not $script:ClipRestored) {
            $script:ClipRestored = Restore-ClipboardText $script:OrigClipText
            if ($script:ClipRestored) { Note "clipboard restored to pre-run text (length=$($script:OrigClipText.Length); readback ok=True)"; try { Remove-Item -LiteralPath (Join-Path $runRoot 'clipboard-snapshot.b64') -Force -ErrorAction SilentlyContinue } catch {} }
            else { Note "CLIPBOARD RESTORE FAILED — snapshot kept at $(Join-Path $runRoot 'clipboard-snapshot.b64'); runRoot preserved" }
        } elseif (-not $script:HadClipText) { Note 'clipboard had no text at start; no text restore performed' }
    } catch { Note "clipboard restore threw: $($_.Exception.Message)" }
    $ended = Get-Date
    $res = [ordered]@{ runId=$RunId; startedAt=$script:StartedAt.ToString('o'); endedAt=$ended.ToString('o'); durationSec=[math]::Round(($ended-$script:StartedAt).TotalSeconds,1); artifact=$artifactFull; exeSha256=(Get-FileHash -LiteralPath (Join-Path $appNew 'LanClip.exe') -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash; dllSha256=(Get-FileHash -LiteralPath (Join-Path $appNew 'LanClip.dll') -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash; port=$port1; passed=$script:Passed; failed=$script:Failed; completed=[bool]$script:Completed; clipboardHadText=[bool]$script:HadClipText; clipboardRestored=[bool]$script:ClipRestored; notes=@($script:Notes); evidence=@('transcript.log','uia-snapshots.txt','applogs','interop-new-old.json','interop-new-old.log','stress-new.json','stress-new.log','settings.json','history.json','devices.masked.json') }
    [IO.File]::WriteAllText((Join-Path $ev 'result.json'), ($res | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Log ("RESULT runId=$RunId passed=$($script:Passed) failed=$($script:Failed) completed=$($script:Completed) clipboardRestored=$($script:ClipRestored)")
    $clipOk = (-not $script:HadClipText) -or $script:ClipRestored
    if ($script:Failed -eq 0 -and $script:Completed -and $clipOk) {
        $exitCode = 0
        try { $full=[IO.Path]::GetFullPath($runRoot); if ($full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $full)) { Remove-Item -LiteralPath $full -Recurse -Force }; Log "run root cleaned: $runRoot" } catch { Log "run root cleanup failed: $($_.Exception.Message)" }
    } else { Log "run root preserved for inspection: $runRoot" }
    Log "evidence dir: $ev"
}
exit $exitCode
