# One-off probe: new 0.2.0-preview.1 Windows UI — what does UIA expose? (isolated data/port; clipboard untouched)
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-new-ui.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$artifact = Join-Path (Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07\win-dev') 'artifact'
$exe = Join-Path $artifact 'LanClip.exe'
$runRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-new-ui-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
$data = Join-Path $runRoot 'data'; New-Item -ItemType Directory -Force -Path $data | Out-Null
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-NEW-PROBE'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.WorkingDirectory = $artifact; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
foreach ($a in @('--data-dir', $data, '--port', "$port")) { $psi.ArgumentList.Add($a) }
$p = [System.Diagnostics.Process]::Start($psi)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient; Add-Type -AssemblyName UIAutomationTypes
$root = [System.Windows.Automation.AutomationElement]::RootElement
function List-All([int]$targetPid) {
    $out = @()
    foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($w.Current.ProcessId -ne $targetPid) { continue }
        $out += "WINDOW[$($w.Current.Name)]"
        foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            $t = $e.Current.ControlType.ProgrammaticName -replace 'ControlType\.', ''
            $n = $e.Current.Name; if ($n) { $n = ($n -replace '\s+', ' '); if ($n.Length -gt 90) { $n = $n.Substring(0,90) + '...' } }
            $r = $e.Current.BoundingRectangle
            $out += ("[{0}] {1}  hwnd={2} rect={3},{4},{5},{6}" -f $t, $n, $e.Current.NativeWindowHandle, [int]$r.Left, [int]$r.Top, [int]$r.Width, [int]$r.Height)
        }
    }
    return $out
}
try {
    for ($i = 0; $i -lt 100; $i++) { try { $r = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; if ($r.StatusCode -eq 200) { break } } catch {}; Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 2500
    Write-Host "pid=$($p.Id) port=$port"
    Write-Host '=== app.log ==='
    Get-Content (Join-Path $data 'logs\app.log') -Encoding UTF8 | Select-Object -Last 18
    Write-Host '=== UIA ==='
    List-All $p.Id | Select-Object -First 90
    Write-Host '=== ping ==='
    (Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing).Content
}
finally {
    try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
    Start-Sleep -Milliseconds 400
    try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}
