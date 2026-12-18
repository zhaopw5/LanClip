# Simulated install / data-migration tests for scripts\install-windows.ps1 (phase 05).
# Uses only temporary directories under %LOCALAPPDATA%\LanClipTrayAB\migtest and synthetic data;
# never reads/writes the real %LOCALAPPDATA%\LanClip\data, never touches production install/autostart.
# T1-T6: install/migrate/refuse/lock/write-failure/program-rollback.
# T7: custom-directory parent/child overlap refusal. T8: installed app (no --data-dir) uses the
#     custom DataDir recorded by the installer marker. T9: injected post-data-move failure preserves
#     migrated data (quarantine) and restores the old program. T0: harness negative controls.
[CmdletBinding()]
param(
    [string]$SourceDir,
    [string]$WorkRoot
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $SourceDir) { $SourceDir = Join-Path $root 'dist\LanClip-win-x64' }
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\migtest' }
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

function Test-ManifestMatches([string]$DirA, [string]$DirB) {
    $a = @(New-Manifest $DirA)
    $b = @(New-Manifest $DirB)
    return (@(Compare-Object -ReferenceObject $a -DifferenceObject $b -ErrorAction SilentlyContinue).Count -eq 0)
}

function Run-Installer([string[]]$Arguments, [hashtable]$EnvOverrides = @{}) {
    # Expected failures write to stderr; keep them as captured output instead of terminating the test.
    $previous = $ErrorActionPreference
    $saved = @{}
    try {
        $ErrorActionPreference = 'Continue'
        foreach ($k in $EnvOverrides.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$EnvOverrides[$k], 'Process')
        }
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer @Arguments 2>&1 | Out-String
        $code = $LASTEXITCODE
    }
    finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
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

$p8 = $null
try {
    Write-Host "Source: $sourceFull"
    $sourceExeHash = (Get-FileHash -LiteralPath (Join-Path $sourceFull 'LanClip.exe') -Algorithm SHA256).Hash

    # T0: prove that the harness can fail and that manifest comparison catches a deliberate hash mismatch.
    Write-Host "`n=== T0 harness negative controls ==="
    $c0 = Join-Path $workFull 'case0'
    $t0a = Join-Path $c0 'a'; New-SyntheticData $t0a
    Copy-Item -LiteralPath $t0a -Destination (Join-Path $c0 'b') -Recurse -Force
    Assert 'T0 identical trees match' (Test-ManifestMatches $t0a (Join-Path $c0 'b'))
    Add-Content -LiteralPath (Join-Path $c0 'b\history.json') -Value ' ' -Encoding UTF8
    Assert 'T0 deliberately tampered hash is detected by manifest comparison' (-not (Test-ManifestMatches $t0a (Join-Path $c0 'b')))
    $failedBeforeControl = $script:failed
    Assert 'T0 negative control: deliberately false assertion (expected FAIL line above)' $false 'intentional negative control'
    $controlDetected = ($script:failed -eq $failedBeforeControl + 1)
    $script:failed = $failedBeforeControl
    Assert 'T0 Assert reports a false condition as a failure (negative control)' $controlDetected

    # T1: clean install + migration
    Write-Host "`n=== T1 clean install + data migration ==="
    $c1 = Join-Path $workFull 'case1'
    $legacy1 = Join-Path $c1 'legacy-data'; New-SyntheticData $legacy1
    $legacy1Manifest = New-Manifest $legacy1
    $inst1 = Join-Path $c1 'Programs\LanClip'; $data1 = Join-Path $c1 'Local\LanClip\data'; $backup1 = Join-Path $c1 'backups'
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst1, '-DataDir', $data1, '-LegacyDataDir', $legacy1, '-BackupRoot', $backup1, '-MigrateData')
    Assert 'T1 installer exit 0' ($r.Code -eq 0) $r.Output
    Assert 'T1 installed exe hash matches source' ((Test-Path -LiteralPath (Join-Path $inst1 'LanClip.exe')) -and ((Get-FileHash -LiteralPath (Join-Path $inst1 'LanClip.exe') -Algorithm SHA256).Hash -eq $sourceExeHash))
    Assert 'T1 installed marker exists' (Test-Path -LiteralPath (Join-Path $inst1 'lanclip-installed.flag'))
    Assert 'T1 marker records the custom data-dir' ((Get-Content -LiteralPath (Join-Path $inst1 'lanclip-installed.flag') -Raw) -match [regex]::Escape("data-dir=$data1"))
    Assert 'T1 installed exe is not Low-labeled' ((icacls (Join-Path $inst1 'LanClip.exe') 2>&1 | Select-String 'Low Mandatory Level').Count -eq 0)
    Assert 'T1 target data matches legacy manifest' (Test-ManifestMatches $legacy1 $data1)
    Assert 'T1 legacy data untouched' ((Compare-Object $legacy1Manifest (New-Manifest $legacy1)).Count -eq 0)
    $bk = @(Get-ChildItem -LiteralPath $backup1 -Directory -Filter 'data-*' | Sort-Object Name -Descending)
    Assert 'T1 verified data backup exists and matches' (($bk.Count -eq 1) -and (Test-ManifestMatches $legacy1 $bk[0].FullName))
    $inst1Manifest = New-Manifest $inst1

    # T2: repeat migration must refuse and change nothing
    Write-Host "`n=== T2 repeat migration (target non-empty) ==="
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst1, '-DataDir', $data1, '-LegacyDataDir', $legacy1, '-BackupRoot', $backup1, '-MigrateData')
    Assert 'T2 repeat install rejected' ($r.Code -ne 0) $r.Output
    Assert 'T2 target data unchanged' (Test-ManifestMatches $legacy1 $data1)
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

    # T7: custom directory parent/child overlap must be rejected before any change
    Write-Host "`n=== T7 custom directory overlap refusal ==="
    $c7 = Join-Path $workFull 'case7'
    $legacy7 = Join-Path $c7 'legacy-data'; New-SyntheticData $legacy7
    Set-Content -LiteralPath (Join-Path $c7 'sentinel.txt') -Value 'keep' -Encoding UTF8
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c7 'shared\Programs\LanClip'), '-DataDir', (Join-Path $c7 'shared'), '-LegacyDataDir', $legacy7, '-BackupRoot', (Join-Path $c7 'backups'), '-MigrateData')
    Assert 'T7a InstallDir inside DataDir rejected' ($r.Code -ne 0) $r.Output
    Assert 'T7a no install/data created and sentinel intact' ((-not (Test-Path (Join-Path $c7 'shared'))) -and (Test-Path (Join-Path $c7 'sentinel.txt')))

    $c7b = Join-Path $workFull 'case7b'
    $legacy7b = Join-Path $c7b 'legacy-data'; New-SyntheticData $legacy7b
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c7b 'app'), '-DataDir', (Join-Path $c7b 'app\data'), '-LegacyDataDir', $legacy7b, '-BackupRoot', (Join-Path $c7b 'backups'), '-MigrateData')
    Assert 'T7b DataDir inside InstallDir rejected' ($r.Code -ne 0) $r.Output
    Assert 'T7b no partial install created' (-not (Test-Path (Join-Path $c7b 'app')))

    $c7c = Join-Path $workFull 'case7c'
    $src7c = Join-Path $c7c 'src'; Copy-Item -LiteralPath $sourceFull -Destination $src7c -Recurse -Force
    $r = Run-Installer @('-SourceDir', $src7c, '-InstallDir', (Join-Path $src7c 'install'), '-DataDir', (Join-Path $c7c 'data'), '-LegacyDataDir', (Join-Path $c7c 'legacy'), '-BackupRoot', (Join-Path $c7c 'backups'))
    Assert 'T7c InstallDir inside SourceDir rejected' ($r.Code -ne 0) $r.Output
    Assert 'T7c source build untouched (no install subdir)' (-not (Test-Path (Join-Path $src7c 'install')))

    $c7d = Join-Path $workFull 'case7d'
    $legacy7d = Join-Path $c7d 'legacy-data'; New-SyntheticData $legacy7d
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c7d 'Programs\LanClip'), '-DataDir', (Join-Path $legacy7d 'nested-data'), '-LegacyDataDir', $legacy7d, '-BackupRoot', (Join-Path $c7d 'backups'), '-MigrateData')
    Assert 'T7d DataDir inside LegacyDataDir rejected' ($r.Code -ne 0) $r.Output
    Assert 'T7d legacy data untouched (no nested-data)' (-not (Test-Path (Join-Path $legacy7d 'nested-data')))

    $c7e = Join-Path $workFull 'case7e'
    $legacy7e = Join-Path $c7e 'legacy-data'; New-SyntheticData $legacy7e
    $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c7e 'Programs\LanClip'), '-DataDir', (Join-Path $c7e 'data'), '-LegacyDataDir', $legacy7e, '-BackupRoot', (Join-Path $c7e 'data\backups'), '-MigrateData')
    Assert 'T7e BackupRoot inside DataDir rejected' ($r.Code -ne 0) $r.Output
    Assert 'T7e no target data created' (-not (Test-Path (Join-Path $c7e 'data')))

    # T8: installed app without --data-dir must resolve the custom DataDir from the marker
    Write-Host "`n=== T8 custom DataDir is used by double-click/default launch ==="
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start(); $port8 = $listener.LocalEndpoint.Port; $listener.Stop()
    $log8 = Join-Path $data1 'logs\app.log'
    $installedExe1 = Join-Path $inst1 'LanClip.exe'
    $p8 = Start-Process -FilePath $installedExe1 -ArgumentList @('--port', "$port8") -PassThru -WindowStyle Hidden
    $logText = ''
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 400
        if (Test-Path -LiteralPath $log8) { $logText = Get-Content -LiteralPath $log8 -Raw -ErrorAction SilentlyContinue }
        if ($p8.HasExited) { break }
        if ($logText -and ($logText -match 'LAN service listening on port')) { break }
    }
    if (Test-Path -LiteralPath $log8) { $logText = Get-Content -LiteralPath $log8 -Raw }
    $proc8 = Get-CimInstance Win32_Process -Filter "ProcessId=$($p8.Id)" -ErrorAction SilentlyContinue
    $running8 = ($null -ne $proc8) -and (-not $p8.HasExited)
    $exePath8 = if ($proc8) { $proc8.ExecutablePath } else { '' }
    Assert 'T8 installed app started without --data-dir' ($running8 -and $exePath8 -eq $installedExe1) ("exited=$($p8.HasExited) exe=$exePath8 log=$logText")
    Assert 'T8 app log is in the custom DataDir and records dataDir' (($logText -match [regex]::Escape("dataDir=$data1")) -and ($logText -match [regex]::Escape("port=$port8"))) $logText
    Assert 'T8 no data folder created beside installed exe' (-not (Test-Path -LiteralPath (Join-Path $inst1 'data')))
    if ($running8) {
        Stop-Process -Id $p8.Id -Force -ErrorAction SilentlyContinue
        try { Wait-Process -Id $p8.Id -Timeout 5 -ErrorAction SilentlyContinue } catch { }
        $p8 = $null
    }

    # T9: injected failure after data commit must preserve migrated data and restore the old install
    Write-Host "`n=== T9 installer rollback preserves migrated data (fault injection) ==="
    $c9 = Join-Path $workFull 'case9'
    $legacy9 = Join-Path $c9 'legacy-data'; New-SyntheticData $legacy9
    $legacy9Manifest = New-Manifest $legacy9
    $inst9 = Join-Path $c9 'Programs\LanClip'; $data9 = Join-Path $c9 'Local\LanClip\data'; $backup9 = Join-Path $c9 'backups'
    $rOld = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst9, '-DataDir', $data9, '-BackupRoot', $backup9)
    Assert 'T9 first (old) install setup exit 0' ($rOld.Code -eq 0) $rOld.Output
    Set-Content -LiteralPath (Join-Path $inst9 'old-install-marker.txt') -Value 'old' -Encoding UTF8
    $r9 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst9, '-DataDir', $data9, '-LegacyDataDir', $legacy9, '-BackupRoot', $backup9, '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_FAIL_AFTER_DATA_MOVE = '1' }
    Assert 'T9 injected post-data-move failure rejected' ($r9.Code -ne 0) $r9.Output
    $q9 = @(Get-ChildItem -LiteralPath (Split-Path -Parent $data9) -Directory -Filter 'data.failed-*' -ErrorAction SilentlyContinue)
    Assert 'T9 migrated data quarantined, not deleted' (($q9.Count -ge 1) -and (Test-ManifestMatches $legacy9 $q9[0].FullName))
    Assert 'T9 output reports preserved data location' (($r9.Output -match 'preserved') -and ($r9.Output -match 'data\.failed-')) $r9.Output
    Assert 'T9 old program restored from backup' ((Test-Path -LiteralPath (Join-Path $inst9 'LanClip.exe')) -and (Test-Path -LiteralPath (Join-Path $inst9 'old-install-marker.txt')))
    Assert 'T9 legacy data + verified backup intact' (((Compare-Object $legacy9Manifest (New-Manifest $legacy9)).Count -eq 0) -and ((@(Get-ChildItem -LiteralPath $backup9 -Directory -Filter 'data-*')).Count -eq 1) -and (Test-ManifestMatches $legacy9 (@(Get-ChildItem -LiteralPath $backup9 -Directory -Filter 'data-*' | Select-Object -First 1).FullName)))
    Assert 'T9 failed new program copy preserved (not recursively deleted)' ((@(Get-ChildItem -LiteralPath (Split-Path -Parent $inst9) -Directory -Filter 'LanClip.failed-install-*' -ErrorAction SilentlyContinue)).Count -ge 1)

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (T0-T9)"
}
finally {
    if ($p8 -and -not $p8.HasExited) {
        try { Stop-Process -Id $p8.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p8.Id -Timeout 5 -ErrorAction SilentlyContinue } catch { }
    }
    if (Test-Path -LiteralPath $workFull) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
}
