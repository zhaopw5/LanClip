# Phase 07-F — protocol-level matrix + stress against the OLD 0.1.4 baseline (old/old combo).
# Launches ONLY the isolated baseline artifact with a fresh data dir, seeded synthetic device token
# (hash only) and a free port; runs interop-matrix.py + stress-protocol.py; kills only this own PID;
# removes only this own run root.  Does not touch the real install/data/autostart/firewall/ACL.
#
# NOTE: this is the "old Windows + simulated old-Android protocol role" combination.  No Android
# device/emulator exists, so it is NOT a real two-device interop result.
#
# Usage: pwsh -NoProfile -File tests\phase07\run-07f-baseline.ps1 [-Label old-baseline]
[CmdletBinding()]
param(
    [string]$Label = 'old-baseline',
    [int]$ProtocolPolls = 100,
    [int]$Texts = 100,
    [int]$Reconnect = 10,
    [switch]$SkipInterop
)
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real new LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'run-07f-baseline.ps1' -Reason 'launches a real new LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$artifact = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact'
if (-not (Test-Path -LiteralPath (Join-Path $artifact 'LanClip.exe'))) { throw "baseline artifact missing: $artifact" }
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'
$runId = "07f-$Label-$ts"
$runRoot = Join-Path $env:LOCALAPPDATA "LanClipTrayAB\phase07\qa-$runId"
$prefix = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07')).TrimEnd('\') + '\'
if (-not ([IO.Path]::GetFullPath($runRoot)).StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw "runRoot outside phase07 root: $runRoot" }
if (Test-Path -LiteralPath $runRoot) { throw "runRoot exists: $runRoot" }
$ev = Join-Path $repo ".tmp\phase07\logs\run-$runId"
New-Item -ItemType Directory -Force -Path $runRoot, $ev | Out-Null
$appDir = Join-Path $runRoot 'app'
# Must launch from a Medium-integrity copy under LocalAppData: the repo tree (myApps) inherits a Low
# integrity label, and a Low process cannot write logs/settings under LocalAppData (observed: no logs).
Copy-Item -LiteralPath $artifact -Destination $appDir -Recurse -Force
$exe = Join-Path $appDir 'LanClip.exe'
$data = Join-Path $runRoot 'data'; New-Item -ItemType Directory -Force -Path $data | Out-Null
$token = -join ((1..64) | ForEach-Object { '0123456789abcdef'[(Get-Random -Maximum 16)] })
$tokHash = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($token)) | ForEach-Object { $_.ToString('x2') }) -join ''
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$devObj = @(@{ id = 'd_cccccccccccccccc'; name = 'QA-07F-OldBaseline-Phone'; platform = 'android'; tokenHash = $tokHash; pairedAt = $now; lastSeenAt = $now })
$devJson = ConvertTo-Json -InputObject $devObj -Depth 5   # NOTE: -InputObject keeps the JSON array (pipeline would unwrap a 1-item array)
[IO.File]::WriteAllText((Join-Path $data 'devices.json'), $devJson, [Text.UTF8Encoding]::new($false))
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-07F-OLD'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$tokenFile = Join-Path $runRoot 'qa-token.txt'; [IO.File]::WriteAllText($tokenFile, $token, [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.WorkingDirectory = $appDir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
foreach ($a in @('--data-dir', $data, '--port', "$port", '--minimized')) { $psi.ArgumentList.Add($a) }
$p = [System.Diagnostics.Process]::Start($psi)
Write-Host "runId=$runId pid=$($p.Id) port=$port runRoot=$runRoot"
$exit = 1
try {
    $up = $false
    for ($i = 0; $i -lt 120; $i++) { try { $r = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 2 -SkipHttpErrorCheck; if ($r.StatusCode -eq 200) { $up = $true; break } } catch {}; Start-Sleep -Milliseconds 250 }
    if (-not $up) { throw 'old baseline did not start' }
    for ($i = 0; $i -lt 80; $i++) { if ((Test-Path (Join-Path $data 'logs\app.log')) -and ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'tray initialization finished')) { break }; Start-Sleep -Milliseconds 250 }
    Start-Sleep -Milliseconds 500
    Write-Host "old baseline up: $((Invoke-RestMethod "http://127.0.0.1:$port/api/ping") | ConvertTo-Json -Compress)"
    Write-Host '=== stress-protocol.py (old Windows, protocol-level) ==='
    python (Join-Path $PSScriptRoot 'stress-protocol.py') --base-url "http://127.0.0.1:$port" --token-file $tokenFile --pid $p.Id --protocol-polls $ProtocolPolls --texts $Texts --reconnect $Reconnect --label "old-baseline" --out (Join-Path $ev 'stress-old-baseline.json') 2>&1 | Tee-Object -FilePath (Join-Path $ev 'stress-old-baseline.log') | Select-Object -Last 12
    $stressExit = $LASTEXITCODE
    Write-Host "stress exit=$stressExit"
    $interopExit = 0
    if (-not $SkipInterop) {
        Write-Host '=== interop-matrix.py (old/old, protocol-level Android role) ==='
        python (Join-Path $PSScriptRoot 'interop-matrix.py') --label 'old-old' --windows old --android-role old --base-url "http://127.0.0.1:$port" --token-file $tokenFile --check-clipboard --out (Join-Path $ev 'interop-old-old.json') 2>&1 | Tee-Object -FilePath (Join-Path $ev 'interop-old-old.log') | Select-Object -Last 10
        $interopExit = $LASTEXITCODE
        Write-Host "interop exit=$interopExit"
    }
    $exit = if ($stressExit -eq 0 -and $interopExit -eq 0) { 0 } else { 1 }
}
catch { Write-Host "ERROR: $($_.Exception.Message)"; $exit = 1 }
finally {
    try { if (-not $p.HasExited) { $c = Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" -ErrorAction SilentlyContinue; if ($c -and $c.ExecutablePath -eq $exe) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 6 -ErrorAction SilentlyContinue } } } catch {}
    Start-Sleep -Milliseconds 400
    try { if (Test-Path (Join-Path $data 'logs')) { Copy-Item -LiteralPath (Join-Path $data 'logs') -Destination (Join-Path $ev 'applogs') -Recurse -Force } } catch {}
    try { if (Test-Path -LiteralPath $tokenFile) { Remove-Item -LiteralPath $tokenFile -Force } } catch {}
    $ports = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($ports.Count -eq 0) {
        try { $full = [IO.Path]::GetFullPath($runRoot); if ($full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $full)) { Remove-Item -LiteralPath $full -Recurse -Force } } catch {}
        Write-Host "run root cleaned: $runRoot"
    } else { Write-Host "run root preserved (listener still on port): $runRoot" }
    Write-Host "evidence: $ev"
}
exit $exit
