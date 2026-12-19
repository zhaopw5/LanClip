# One-off probe: with a 115-clip history (copy of the 07F upgrade data), how slow is UIA enumeration and
# does a Win32 PostClick on the sidebar button still navigate?  Copy only; does not touch sources.
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-new-nav.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$artifact = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-dev\artifact'
$exe = Join-Path $artifact 'LanClip.exe'
$srcData = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\qa-07f-new-20261219-161334\data-upgrade'
$probeRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-nav-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $probeRoot | Out-Null
$data = Join-Path $probeRoot 'data'
Copy-Item -LiteralPath $srcData -Destination $data -Recurse -Force
# strip old logs to keep counts clean (copied data only)
Remove-Item -LiteralPath (Join-Path $data 'logs') -Recurse -Force -ErrorAction SilentlyContinue
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.WorkingDirectory = $artifact; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
foreach ($a in @('--data-dir', $data, '--port', "$port")) { $psi.ArgumentList.Add($a) }
$p = [System.Diagnostics.Process]::Start($psi)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient; Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text; using System.Collections.Generic;
public static class PNav {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static long Main(int pid){ long r=0; EnumWindows((h,x)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid && IsWindowVisible(h)){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); if(sb.ToString().StartsWith("LanClip ")) r=h.ToInt64(); } return true; }, IntPtr.Zero); return r; }
  public static bool PostClick(long h, int x, int y){ IntPtr lp=(IntPtr)((y<<16)|(x&0xFFFF)); bool a=PostMessage(new IntPtr(h),0x0201,(IntPtr)1,lp); System.Threading.Thread.Sleep(70); bool b=PostMessage(new IntPtr(h),0x0202,IntPtr.Zero,lp); return a&&b; }
}
'@
try {
    for ($i = 0; $i -lt 120; $i++) { try { $r = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; if ($r.StatusCode -eq 200) { break } } catch {}; Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 2500
    $main = [PNav]::Main($p.Id)
    Write-Host "pid=$($p.Id) port=$port main=0x$($main.ToString('X'))"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $el = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$main)
    $all = @($el.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))
    Write-Host "UIA FromHandle+FindAll: $($all.Count) elements in $([math]::Round($sw.Elapsed.TotalSeconds,2))s"
    $btns = @($all | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' })
    Write-Host ("ALL: " + (($all | ForEach-Object { ($_.Current.ControlType.ProgrammaticName -replace 'ControlType\.','') + ':' + ($_.Current.Name -replace '\s+',' ') }) -join ' | '))`n    Write-Host ("buttons=" + (($btns | ForEach-Object { $_.Current.Name + '(hwnd=' + $_.Current.NativeWindowHandle + ',w=' + [int]$_.Current.BoundingRectangle.Width + ',h=' + [int]$_.Current.BoundingRectangle.Height + ')' }) -join ' | '))
    $dev = $btns | Where-Object { $_.Current.Name -eq '设备' } | Select-Object -First 1
    if ($dev) {
        $h = [IntPtr]$dev.Current.NativeWindowHandle; $r = $dev.Current.BoundingRectangle
        $cx = [int]($r.Width / 2); $cy = [int]($r.Height / 2)
        Write-Host "click 设备 hwnd=$($h.ToInt64()) center=($cx,$cy)"
        $sw2 = [Diagnostics.Stopwatch]::StartNew(); $ok = [PNav]::PostClick($h, $cx, $cy)
        $found = $false
        for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Milliseconds 150; if ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'navigate: page=devices') { $found = $true; break } }
        Write-Host "PostClick posted=$ok navigateLog=$found after $([math]::Round($sw2.Elapsed.TotalSeconds,2))s"
        if (-not $found) {
            # try InvokePattern as fallback
            try { $dev.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 800; $found2 = ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'navigate: page=devices'); Write-Host "UIA Invoke fallback navigateLog=$found2" } catch { Write-Host "UIA Invoke fallback failed: $($_.Exception.Message)" }
        }
    } else { Write-Host '设备 button not found in UIA' }
    Write-Host '--- navigate lines ---'
    (Get-Content (Join-Path $data 'logs\app.log') -Encoding UTF8 | Where-Object { $_ -match 'navigate|stalled' } | Select-Object -Last 6)
}
finally {
    try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Milliseconds 400
    try { Remove-Item -LiteralPath $probeRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}
