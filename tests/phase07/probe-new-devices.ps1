# One-off probe: new UI devices page UIA (pairing code?) and close dialog labels. Isolated data/port; clipboard untouched.
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-new-devices.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$artifact = Join-Path (Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-dev') 'artifact'
$exe = Join-Path $artifact 'LanClip.exe'
$runRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-new-dev-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
$data = Join-Path $runRoot 'data'; New-Item -ItemType Directory -Force -Path $data | Out-Null
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-NEW-PROBE'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.WorkingDirectory = $artifact; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
foreach ($a in @('--data-dir', $data, '--port', "$port")) { $psi.ArgumentList.Add($a) }
$p = [System.Diagnostics.Process]::Start($psi)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient; Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class PWin {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static void PostClick(IntPtr h, int x, int y) { IntPtr lp=(IntPtr)((y<<16)|(x&0xFFFF)); PostMessage(h,0x0201,(IntPtr)1,lp); System.Threading.Thread.Sleep(60); PostMessage(h,0x0202,IntPtr.Zero,lp); }
  public static bool PostScClose(IntPtr h){ return PostMessage(h,0x0112,(IntPtr)0xF060,IntPtr.Zero); }
}
'@
$root = [System.Windows.Automation.AutomationElement]::RootElement
function All-Els([int]$targetPid) {
    $out = @()
    foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($w.Current.ProcessId -ne $targetPid) { continue }
        $out += "WINDOW[$($w.Current.Name)] hwnd=$($w.Current.NativeWindowHandle)"
        foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            $t = $e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', ''
            $n = $e.Current.Name; if ($n) { $n = ($n -replace '\s+', ' '); if ($n.Length -gt 110) { $n = $n.Substring(0,110) + '...' } }
            $out += ("[{0}] {1} hwnd={2}" -f $t, $n, $e.Current.NativeWindowHandle)
        }
    }
    return $out
}
function Find-Button([int]$targetPid, [string]$name) {
    foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($w.Current.ProcessId -ne $targetPid) { continue }
        foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name -eq $name) { return $e }
        }
    }
    return $null
}
try {
    for ($i = 0; $i -lt 100; $i++) { try { $r = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; if ($r.StatusCode -eq 200) { break } } catch {}; Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 2000
    $dev = Find-Button $p.Id '设备'
    if ($dev) {
        $h = [IntPtr]$dev.Current.NativeWindowHandle
        if ($h -ne [IntPtr]::Zero) { [PWin]::PostClick($h, 60, 20); Write-Host "clicked 设备 (post) hwnd=$('{0:X}' -f $h.ToInt64())" }
        else { $dev.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); Write-Host 'invoked 设备 (UIA)' }
        Start-Sleep -Milliseconds 1600
    } else { Write-Host '设备 button not found' }
    Write-Host '=== UIA on devices page ==='
    All-Els $p.Id | Select-Object -First 40
    Write-Host '=== app.log navigate lines ==='
    Get-Content (Join-Path $data 'logs\app.log') -Encoding UTF8 | Select-String -Pattern 'navigate|page' | Select-Object -Last 6 | ForEach-Object { $_.Line }
    # close dialog
    $w = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.ProcessId -eq $p.Id -and $_.Current.Name -match '^LanClip' } | Select-Object -First 1
    if ($w) { [void][PWin]::PostScClose([IntPtr]$w.Current.NativeWindowHandle); Start-Sleep -Milliseconds 1300 }
    Write-Host '=== after SC_CLOSE: UIA (first 25) ==='
    All-Els $p.Id | Select-Object -First 25
}
finally {
    try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Milliseconds 400
    try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}
