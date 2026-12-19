# Phase 05-R4 / R4-02: isolated portable-writability runtime probe test.
# Copies the 05-R4 artifact into isolated dirs under %LOCALAPPDATA%\LanClipTrayAB\portableprobe and
# launches WITHOUT --data-dir. Normal branch: portable <exe>\data is probed with a random file and
# used; an existing .write-test sentinel must survive and no probe residue may remain. Fallback branch:
# a regular file named "data" blocks directory creation; the test-only fallback root
# (LANCLIP_TEST_FALLBACK_LOCALAPPDATA) stands in for LocalAppData so the real user data is untouched.
[CmdletBinding()]
param(
    [string]$SourceDir,
    [string]$WorkRoot
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $SourceDir) { $SourceDir = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase05r4\artifact' }
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\portableprobe' }
$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $sourceFull 'LanClip.exe') -PathType Leaf)) { throw "SourceDir missing LanClip.exe: $SourceDir" }
$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\portableprobe')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null
$script:passed = 0; $script:failed = 0
function Assert([string]$Name, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { $script:passed++; Write-Host "PASS $Name" }
    else { $script:failed++; Write-Host "FAIL $Name $Detail" }
}
function Get-FreePort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop(); return $port
}
function Read-Utf8([string]$Path) {
    for ($i = 0; $i -lt 5; $i++) {
        try { return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) } catch { Start-Sleep -Milliseconds 80 }
    }
    return ''
}
$launched = New-Object System.Collections.ArrayList
function Stop-TestPid([int]$TargetPid, [string]$ExePath) {
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$TargetPid" -ErrorAction SilentlyContinue
    if ($proc -and $proc.ExecutablePath -eq $ExePath) {
        Stop-Process -Id $TargetPid -Force -ErrorAction SilentlyContinue
        try { Wait-Process -Id $TargetPid -Timeout 6 -ErrorAction SilentlyContinue } catch { }
    }
}
function Start-Isolated([string]$Exe, [string]$WorkingDir, [int]$Port, [hashtable]$EnvVars = @{}) {
    $saved = @{}
    try {
        foreach ($k in $EnvVars.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$EnvVars[$k], 'Process')
        }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $Exe
        $psi.Arguments = "--port $Port"
        $psi.WorkingDirectory = $WorkingDir
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        [void]$launched.Add($p.Id)
        return $p
    }
    finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
    }
}
try {
    # ---------- 1) Normal portable branch ----------
    $portable = Join-Path $workFull 'portable'
    Copy-Item -LiteralPath $sourceFull -Destination $portable -Recurse -Force
    $exe = Join-Path $portable 'LanClip.exe'
    $data = Join-Path $portable 'data'
    New-Item -ItemType Directory -Force -Path $data | Out-Null
    $sentinel = Join-Path $data '.write-test'
    [IO.File]::WriteAllText($sentinel, 'sentinel-must-survive-r4', (New-Object System.Text.UTF8Encoding($false)))
    $sentinelHash = (Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash
    $port = Get-FreePort
    $p = Start-Isolated $exe $portable $port
    $log = Join-Path $data 'logs\app.log'
    $sw = [Diagnostics.Stopwatch]::StartNew(); $ready = $false
    while ($sw.ElapsedMilliseconds -lt 15000) {
        Start-Sleep -Milliseconds 250
        $txt = Read-Utf8 $log
        if ($txt -match 'main window loaded') { $ready = $true; break }
        if ($p.HasExited) { break }
    }
    $logText = (Read-Utf8 $log) -replace "`r?`n", ' '
    $probeFiles = @(Get-ChildItem -LiteralPath $data -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.lanclip-write-probe-*' })
    Assert 'R4-02 portable normal: isolated app started without --data-dir' $ready ("log=" + $logText)
    Assert 'R4-02 portable normal: dataDir resolves to portable <exe>\data' (($ready -and ($logText -match [regex]::Escape("dataDir=$data")))) ("log=" + $logText)
    Assert 'R4-02 portable normal: no fallback/probe-failure warning' ($logText -notmatch 'portable data directory probe failed|installed marker resolution failed')
    Assert 'R4-02 portable normal: existing .write-test sentinel content+SHA-256 unchanged' ((Test-Path -LiteralPath $sentinel -PathType Leaf) -and ((Get-FileHash -LiteralPath $sentinel -Algorithm SHA256).Hash -eq $sentinelHash))
    Assert 'R4-02 portable normal: no random probe residue left' ($probeFiles.Count -eq 0) (($probeFiles | ForEach-Object Name) -join ', ')
    Stop-TestPid $p.Id $exe

    # ---------- 2) Fallback branch (blocked portable data dir + isolated fallback root) ----------
    $fallbackApp = Join-Path $workFull 'portable-fallback'
    Copy-Item -LiteralPath $sourceFull -Destination $fallbackApp -Recurse -Force
    $exe2 = Join-Path $fallbackApp 'LanClip.exe'
    $blocker = Join-Path $fallbackApp 'data'
    [IO.File]::WriteAllText($blocker, 'blocking-file-not-a-directory', (New-Object System.Text.UTF8Encoding($false)))
    $blockerHash = (Get-FileHash -LiteralPath $blocker -Algorithm SHA256).Hash
    $fallbackRoot = Join-Path $workFull 'fallback-localappdata'
    $fallbackData = Join-Path $fallbackRoot 'LanClip\data'
    $port2 = Get-FreePort
    $p2 = Start-Isolated $exe2 $fallbackApp $port2 @{ LANCLIP_TEST_FALLBACK_LOCALAPPDATA = $fallbackRoot }
    $log2 = Join-Path $fallbackData 'logs\app.log'
    $sw2 = [Diagnostics.Stopwatch]::StartNew(); $ready2 = $false
    while ($sw2.ElapsedMilliseconds -lt 15000) {
        Start-Sleep -Milliseconds 250
        $txt2 = Read-Utf8 $log2
        if ($txt2 -match 'main window loaded') { $ready2 = $true; break }
        if ($p2.HasExited) { break }
    }
    $logText2 = (Read-Utf8 $log2) -replace "`r?`n", ' '
    Assert 'R4-02 fallback: isolated app started without --data-dir (portable data path blocked)' $ready2 ("log=" + $logText2)
    Assert 'R4-02 fallback: probe failure classified + fallback dataDir used (isolated fallback root)' (($ready2 -and ($logText2 -match 'portable data directory probe failed') -and ($logText2 -match [regex]::Escape("using dataDir=$fallbackData")) -and ($logText2 -match 'directory cannot be created'))) ("log=" + $logText2)
    Assert 'R4-02 fallback: blocking file untouched (still a file, same content/hash); no data directory beside exe' ((-not (Test-Path -LiteralPath $blocker -PathType Container)) -and (Test-Path -LiteralPath $blocker -PathType Leaf) -and ((Get-FileHash -LiteralPath $blocker -Algorithm SHA256).Hash -eq $blockerHash) -and (Test-Path -LiteralPath $fallbackData -PathType Container))
    Assert 'R4-02 fallback: no random probe residue in fallback data' (@(Get-ChildItem -LiteralPath $fallbackData -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.lanclip-write-probe-*' }).Count -eq 0)
    Stop-TestPid $p2.Id $exe2

    Write-Host ''
    if ($script:failed -gt 0) { Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"; exit 1 }
    Write-Host "OK: $($script:passed) checks passed (portable probe runtime)"
}
finally {
    foreach ($id in @($launched)) { try { if ($id) { Stop-TestPid ([int]$id) (Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue | ForEach-Object Path) } } catch { } }
    if ($script:failed -eq 0 -and (Test-Path -LiteralPath $workFull)) { try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull" } }
    elseif (Test-Path -LiteralPath $workFull) { Write-Host "Preserved work root: $workFull" }
}
