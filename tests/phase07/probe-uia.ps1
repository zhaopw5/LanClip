# Phase 07-A: one-off probe of the old 0.1.4 baseline window (UIA names) in an isolated run root.
# Not part of the regression suite: quick observation only. Uses only an own run root & own PID.
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-uia.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$baseline = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact'
$runId = 'probe-' + (Get-Date -Format 'HHmmss')
$runRoot = Join-Path $env:LOCALAPPDATA "LanClipTrayAB\phase07\qa-$runId"
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
$appDir = Join-Path $runRoot 'app'
Copy-Item -LiteralPath $baseline -Destination $appDir -Recurse -Force
$exe = Join-Path $appDir 'LanClip.exe'
$data = Join-Path $runRoot 'data'
New-Item -ItemType Directory -Force -Path $data | Out-Null

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $listener.Start(); $port = $listener.LocalEndpoint.Port; $listener.Stop()
$settings = @{ language = 'zh'; port = $port; serverName = 'QA-BASE-PC'; autoStart = $false; selectedHost = $null } | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), $settings, [Text.UTF8Encoding]::new($false))

$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe
$psi.Arguments = "--data-dir `"$data`" --port $port"; $psi.WorkingDirectory = $appDir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$p = [System.Diagnostics.Process]::Start($psi)
Write-Host "runRoot=$runRoot pid=$($p.Id) port=$port"

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$root = [System.Windows.Automation.AutomationElement]::RootElement
function Get-Names([int]$targetPid) {
  $out = @()
  foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($w.Current.ProcessId -eq $targetPid) {
      $out += "WINDOW[$($w.Current.Name)] cls=$($w.Current.ClassName)"
      foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $n = $e.Current.Name; if ($n) { $n = $n -replace '\d{3} \d{3}', '<pair-code>' -replace '\s+', ' '; if ($n.Length -gt 70) { $n = $n.Substring(0,70) + '...' } }
        $out += "  [$($e.Current.ControlType.ProgrammaticName -replace 'ControlType\.','')] $n  hwnd=$($e.Current.NativeWindowHandle)"
      }
    }
  }
  return $out
}
$ok = $false
for ($i = 0; $i -lt 60; $i++) {
  try { $r = Invoke-WebRequest -Uri "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 1; if ($r.StatusCode -eq 200) { $ok = $true; break } } catch {}
  Start-Sleep -Milliseconds 300
}
Write-Host "ping=$ok"
Start-Sleep -Milliseconds 1500
Get-Content (Join-Path $data 'logs\app.log') -Encoding UTF8 | Select-Object -Last 25
Write-Host '=== UIA ==='
$names = Get-Names $p.Id
$names | Select-Object -First 90
Write-Host '=== track pids ==='
Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" | Select-Object ProcessId,ExecutablePath | Format-List
try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
Start-Sleep -Milliseconds 500
try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
