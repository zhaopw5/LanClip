# Simulated install / data-migration tests for scripts\install-windows.ps1.
# Uses only temporary directories under %LOCALAPPDATA%\LanClipTrayAB\migtest and synthetic data;
# never reads/writes the real %LOCALAPPDATA%\LanClip\data, never touches production install/autostart.
[CmdletBinding()]
param(
    [string]$SourceDir = (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'dist\LanClip-win-x64'),
    [string]$WorkRoot = (Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\migtest')
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$installer = Join-Path $root 'scripts\install-windows.ps1'
if (-not (Test-Path -LiteralPath (Join-Path $SourceDir 'LanClip.exe'))) { throw "SourceDir missing LanClip.exe: $SourceDir" }
$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')

$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\migtest')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null

$script:passed = 0
$script:failed = 0
function Assert([string]$Name, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { $script:passed++; Write-Host "PASS $Name" }
    else { $script:failed++; Write-Host "FAIL $Name $Detail" }
}

function New-Manifest([string]$Dir) {
    $full = (Resolve-Path -LiteralPath $Dir).Path.TrimEnd('\')
    Get-ChildItem -LiteralPath $full -Recurse -File -Force | ForEach-Object {
        "$($_.FullName.Substring($full.Length + 1))=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)"
    } | Sort-Object
}

function Run-Installer([string[]]$Arguments) {
    # Expected failures write to stderr; keep them as captured output instead of terminating the test.
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer @Arguments 2>&1 | Out-String
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ Code = $code; Output = $out }
}

function New-SyntheticData([string]$Dir) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'media') | Out-Null
    Set-Content -LiteralPath (Join-Path $Dir 'history.json') -Value '{"nextSeq":3,"clips":[]}' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'devices.json') -Value '[]' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'settings.json') -Value '{"language":"zh","port":8765,"serverName":"TEST","autoStart":false}' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'seq.txt') -Value '2' -Encoding UTF8
    [IO.File]::WriteAllBytes((Join-Path $Dir 'media\c_test.bin'), [byte[]](1,2,3,4,5,6,7,8))
}

try {
    Write-Host "Source: $sourceFull"
    $sourceExeHash = (Get-FileHash -LiteralPath (Join-Path $sourceFull 'LanClip.exe') -Algorithm SHA256).Hash

    # T1: clean install + migration
    Write-Host "`n=== T1 clean install + data migration ==="
    $c1 = Join-Path $workFull 'case1'
    $legacy1 = Join-Path $c1 'legacy-data'; New-SyntheticData $legacy1
    $legacy1Manifest = New-Manifest $legacy1
    $inst1 = Join-Path $c1 'Programs\LanClip'; $data1 = Join-Path $c1 'Local\LanClip\data'; $backup1 = Join-Path $c1 'backups'
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst1, '-DataDir', $data1, '-LegacyDataDir', $legacy1, '-BackupRoot', $backup1, '-MigrateData')
    Assert 'T1 installer exit 0' ($r.Code -eq 0) $r.Output
    Assert 'T1 installed exe hash matches source' (Test-Path (Join-Path $inst1 'LanClip.exe')) -and ((Get-FileHash -LiteralPath (Join-Path $inst1 'LanClip.exe') -Algorithm SHA256).Hash -eq $sourceExeHash)
    Assert 'T1 installed marker exists' (Test-Path -LiteralPath (Join-Path $inst1 'lanclip-installed.flag'))
    Assert 'T1 installed exe is not Low-labeled' ((icacls (Join-Path $inst1 'LanClip.exe') 2>&1 | Select-String 'Low Mandatory Level').Count -eq 0)
    Assert 'T1 target data matches legacy manifest' ((Compare-Object $legacy1Manifest (New-Manifest $data1)).Count -eq 0)
    Assert 'T1 legacy data untouched' ((Compare-Object $legacy1Manifest (New-Manifest $legacy1)).Count -eq 0)
    $bk = @(Get-ChildItem -LiteralPath $backup1 -Directory -Filter 'data-*' | Sort-Object Name -Descending)
    Assert 'T1 verified data backup exists and matches' ($bk.Count -eq 1 -and (Compare-Object $legacy1Manifest (New-Manifest $bk[0].FullName)).Count -eq 0)
    $inst1Manifest = New-Manifest $inst1

    # T2: repeat migration must refuse and change nothing
    Write-Host "`n=== T2 repeat migration (target non-empty) ==="
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst1, '-DataDir', $data1, '-LegacyDataDir', $legacy1, '-BackupRoot', $backup1, '-MigrateData')
    Assert 'T2 repeat install rejected' ($r.Code -ne 0) $r.Output
    Assert 'T2 target data unchanged' ((Compare-Object $legacy1Manifest (New-Manifest $data1)).Count -eq 0)
    Assert 'T2 installed program unchanged' ((Compare-Object $inst1Manifest (New-Manifest $inst1)).Count -eq 0)

    # T3: pre-existing non-empty target with different content must not be overwritten
    Write-Host "`n=== T3 non-empty target with different content ==="
    $c3 = Join-Path $workFull 'case3'
    $legacy3 = Join-Path $c3 'legacy-data'; New-SyntheticData $legacy3
    $target3 = Join-Path $c3 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target3 | Out-Null
    Set-Content -LiteralPath (Join-Path $target3 'keep-me.txt') -Value 'sentinel' -Encoding UTF8
    $sentinelHash = (Get-FileHash -LiteralPath (Join-Path $target3 'keep-me.txt') -Algorithm SHA256).Hash
    $inst3 = Join-Path $c3 'Programs\LanClip'
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst3, '-DataDir', $target3, '-LegacyDataDir', $legacy3, '-BackupRoot', (Join-Path $c3 'backups'), '-MigrateData')
    Assert 'T3 non-empty target rejected' ($r.Code -ne 0) $r.Output
    Assert 'T3 sentinel untouched' ((Test-Path -LiteralPath (Join-Path $target3 'keep-me.txt')) -and ((Get-FileHash -LiteralPath (Join-Path $target3 'keep-me.txt') -Algorithm SHA256).Hash -eq $sentinelHash))
    Assert 'T3 no partial install created' (-not (Test-Path -LiteralPath $inst3))

    # T4: a locked legacy data file aborts before installing anything
    Write-Host "`n=== T4 file in use during migration ==="
    $c4 = Join-Path $workFull 'case4'
    $legacy4 = Join-Path $c4 'legacy-data'; New-SyntheticData $legacy4
    $legacy4Manifest = New-Manifest $legacy4
    $lock = [IO.File]::Open((Join-Path $legacy4 'history.json'), 'Open', 'Read', 'None')
    try {
        $inst4 = Join-Path $c4 'Programs\LanClip'; $data4 = Join-Path $c4 'Local\LanClip\data'
        $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst4, '-DataDir', $data4, '-LegacyDataDir', $legacy4, '-BackupRoot', (Join-Path $c4 'backups'), '-MigrateData')
    }
    finally { $lock.Dispose() }
    Assert 'T4 locked-file install rejected' ($r.Code -ne 0) $r.Output
    Assert 'T4 no partial install created' (-not (Test-Path -LiteralPath $inst4))
    Assert 'T4 no partial target data created' (-not (Test-Path -LiteralPath $data4))
    Assert 'T4 legacy data still intact' ((Compare-Object $legacy4Manifest (New-Manifest $legacy4)).Count -eq 0)

    # T5: simulated write failure (data parent path is a file) leaves old state usable
    Write-Host "`n=== T5 simulated target write failure ==="
    $c5 = Join-Path $workFull 'case5'
    $legacy5 = Join-Path $c5 'legacy-data'; New-SyntheticData $legacy5
    $legacy5Manifest = New-Manifest $legacy5
    New-Item -ItemType Directory -Force -Path $c5 | Out-Null
    Set-Content -LiteralPath (Join-Path $c5 'blocked') -Value 'not a directory' -Encoding UTF8
    $data5 = Join-Path $c5 'blocked\data'; $inst5 = Join-Path $c5 'Programs\LanClip'
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst5, '-DataDir', $data5, '-LegacyDataDir', $legacy5, '-BackupRoot', (Join-Path $c5 'backups'), '-MigrateData')
    Assert 'T5 write-failure install rejected' ($r.Code -ne 0) $r.Output
    Assert 'T5 no partial install created' (-not (Test-Path -LiteralPath $inst5))
    Assert 'T5 legacy data untouched' ((Compare-Object $legacy5Manifest (New-Manifest $legacy5)).Count -eq 0)

    # T6: program rollback to the previous install
    Write-Host "`n=== T6 program rollback ==="
    $c6 = Join-Path $workFull 'case6'
    $inst6 = Join-Path $c6 'Programs\LanClip'; $data6 = Join-Path $c6 'Local\LanClip\data'
    $r1 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst6, '-DataDir', $data6, '-BackupRoot', (Join-Path $c6 'backups'))
    Assert 'T6 first install exit 0' ($r1.Code -eq 0) $r1.Output
    $v2 = Join-Path $c6 'build-v2'
    Copy-Item -LiteralPath $sourceFull -Destination $v2 -Recurse -Force
    Set-Content -LiteralPath (Join-Path $v2 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r2 = Run-Installer @('-SourceDir', $v2, '-InstallDir', $inst6, '-DataDir', $data6, '-BackupRoot', (Join-Path $c6 'backups'))
    Assert 'T6 second install (v2) exit 0' ($r2.Code -eq 0) $r2.Output
    Assert 'T6 v2 is active and rollback backup exists' ((Test-Path (Join-Path $inst6 'v2-marker.txt')) -and ((Get-ChildItem -LiteralPath (Split-Path -Parent $inst6) -Directory -Filter 'LanClip.rollback-*').Count -ge 1))
    $r3 = Run-Installer @('-InstallDir', $inst6, '-DataDir', $data6, '-Rollback')
    Assert 'T6 rollback exit 0' ($r3.Code -eq 0) $r3.Output
    Assert 'T6 previous (v1) files restored' ((Test-Path (Join-Path $inst6 'LanClip.exe')) -and (Test-Path (Join-Path $inst6 'lanclip-installed.flag')) -and -not (Test-Path (Join-Path $inst6 'v2-marker.txt')))
    Assert 'T6 failed-rollback current copy kept for inspection' ((Get-ChildItem -LiteralPath (Split-Path -Parent $inst6) -Directory -Filter 'LanClip.failed-*').Count -ge 1)

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (T1–T6)"
}
finally {
    if (Test-Path -LiteralPath $workFull) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
}
