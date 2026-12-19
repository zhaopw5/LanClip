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

# Phase 05-R2: non-interactive install with closed stdin and a bounded wait. Used to prove the
# installer never hangs on a delete confirmation prompt (e.g. Directory.Delete on a raced directory)
# and returns a real failure promptly.
function Run-InstallerNonInteractive([string[]]$Arguments, [hashtable]$EnvOverrides = @{}, [int]$TimeoutMs = 45000) {
    $previous = $ErrorActionPreference
    $saved = @{}
    try {
        $ErrorActionPreference = 'Continue'
        foreach ($k in $EnvOverrides.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$EnvOverrides[$k], 'Process')
        }
        $quoted = @()
        foreach ($a in $Arguments) { $quoted += ('"' + ([string]$a).Replace('"', '\"') + '"') }
        $argLine = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $installer + '"'
        if ($quoted.Count -gt 0) { $argLine += ' ' + ($quoted -join ' ') }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = $argLine
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $p = [System.Diagnostics.Process]::Start($psi)
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.Close()
        $timedOut = $false
        if (-not $p.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { if (-not $p.HasExited) { $p.Kill() } } catch { }
            try { [void]$p.WaitForExit(5000) } catch { }
        }
        $sw.Stop()
        $out = ''; $err = ''
        try { $out = [string]$outTask.Result } catch { }
        try { $err = [string]$errTask.Result } catch { }
        $code = -999
        if (-not $timedOut) { try { $code = $p.ExitCode } catch { } }
        return [pscustomobject]@{ Code = $code; Output = ($out + $err); TimedOut = $timedOut; DurationMs = [int]$sw.ElapsedMilliseconds }
    }
    finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
        $ErrorActionPreference = $previous
    }
}

function New-SyntheticData([string]$Dir) {
    New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'media') | Out-Null
    Set-Content -LiteralPath (Join-Path $Dir 'history.json') -Value '{"nextSeq":3,"clips":[]}' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'devices.json') -Value '[]' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'settings.json') -Value '{"language":"zh","port":8765,"serverName":"TEST","autoStart":false}' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $Dir 'seq.txt') -Value '2' -Encoding UTF8
    [IO.File]::WriteAllBytes((Join-Path $Dir 'media\c_test.bin'), [byte[]](1,2,3,4,5,6,7,8))
}

function Set-TestHiddenAttribute([string]$Path) {
    $attrs = [IO.File]::GetAttributes($Path)
    [IO.File]::SetAttributes($Path, ($attrs -bor [IO.FileAttributes]::Hidden))
}

function Test-TestHiddenAttribute([string]$Path) {
    return (([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::Hidden) -ne 0)
}

function Get-StructureSnapshot([string]$Root) {
    # Full recursive snapshot under Root: relative path, type, attributes, and file SHA-256. Used to
    # prove a refused install changed nothing and left no staging/rollback/failed residue.
    if (-not (Test-Path -LiteralPath $Root)) { return @() }
    return @(Get-ChildItem -LiteralPath $Root -Recurse -Force -ErrorAction Stop | ForEach-Object {
        $rel = $_.FullName.Substring((Resolve-Path -LiteralPath $Root).Path.TrimEnd('\').Length + 1)
        if ($_.PSIsContainer) { "D|$rel|$([int]$_.Attributes)" }
        else { "F|$rel|$([int]$_.Attributes)|$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" }
    } | Sort-Object)
}

function Test-MarkerDataDir([string]$InstallDir, [string]$ExpectedDataDir) {
    $marker = Join-Path $InstallDir 'lanclip-installed.flag'
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { return $false }
    $lines = @(Get-Content -LiteralPath $marker)
    return ($lines -contains "data-dir=$ExpectedDataDir")
}

function Test-InstalledDataDirStartup([string]$InstallDir, [string]$ExpectedDataDir, [string]$Label) {
    # SAFETY: the installed test copy is launched WITHOUT --data-dir. Only launch after proving its
    # marker points at the isolated custom DataDir; otherwise a parsing bug could make the app write
    # to the real %LOCALAPPDATA%\LanClip\data. Refuse to launch when the guard does not hold.
    $exe = Join-Path $InstallDir 'LanClip.exe'
    if (-not (Test-Path -LiteralPath $exe)) { throw "SAFETY: $Label installed exe missing: $exe" }
    if (-not (Test-MarkerDataDir -InstallDir $InstallDir -ExpectedDataDir $ExpectedDataDir)) {
        throw "SAFETY: $Label marker does not point at the isolated DataDir '$ExpectedDataDir'; refusing to launch the installed app."
    }
    $log = Join-Path $ExpectedDataDir 'logs\app.log'
    $beforeText = ''
    if (Test-Path -LiteralPath $log) { $beforeText = Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue }
    $beforeCount = ([regex]::Matches([string]$beforeText, 'main window loaded;')).Count
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = "--port $port"
    $psi.WorkingDirectory = $InstallDir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $tail = ''
    try {
        for ($i = 0; $i -lt 35; $i++) {
            Start-Sleep -Milliseconds 350
            if ($p.HasExited) { break }
            if (Test-Path -LiteralPath $log) {
                $text = [string](Get-Content -LiteralPath $log -Raw -ErrorAction SilentlyContinue)
                $count = ([regex]::Matches($text, 'main window loaded;')).Count
                if ($count -gt $beforeCount) {
                    $idx = $text.LastIndexOf('main window loaded;')
                    if ($idx -ge 0) { $tail = $text.Substring($idx); break }
                }
            }
        }
    }
    finally {
        if (-not $p.HasExited) {
            $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" -ErrorAction SilentlyContinue
            if ($proc -and $proc.ExecutablePath -eq $exe) {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
                try { Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch { }
            }
        }
    }
    $ok = ($tail -match [regex]::Escape("dataDir=$ExpectedDataDir")) -and ($tail -match [regex]::Escape("port=$port"))
    if (-not $ok) { Write-Warning "$Label startup did not show the expected DataDir/port. Log segment:`n$tail" }
    return $ok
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

    # T10: custom DataDir; upgrade + rollback WITHOUT -DataDir; actual startup must use the marker dir.
    Write-Host "`n=== T10 custom DataDir: upgrade + rollback without -DataDir, actual startup ==="
    $c10 = Join-Path $workFull 'case10'
    $inst10 = Join-Path $c10 'Programs\LanClip'; $data10 = Join-Path $c10 'Local\LanClip\custom-data'; $backup10 = Join-Path $c10 'backups'
    $r10a = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst10, '-DataDir', $data10, '-BackupRoot', $backup10)
    Assert 'T10 first install with custom DataDir exit 0' ($r10a.Code -eq 0) $r10a.Output
    Assert 'T10 first install marker records custom data-dir' (Test-MarkerDataDir $inst10 $data10)
    if (-not (Test-MarkerDataDir $inst10 $data10)) { throw 'T10 SAFETY: marker does not point at the isolated custom DataDir; aborting before launch.' }
    Assert 'T10 first launch (no --data-dir) uses custom DataDir' (Test-InstalledDataDirStartup $inst10 $data10 'T10-v1')
    $v2 = Join-Path $c10 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2 -Recurse -Force
    Set-Content -LiteralPath (Join-Path $v2 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r10b = Run-Installer @('-SourceDir', $v2, '-InstallDir', $inst10, '-BackupRoot', $backup10)   # no -DataDir
    Assert 'T10 upgrade without -DataDir exit 0' ($r10b.Code -eq 0) $r10b.Output
    Assert 'T10 upgrade reports marker data dir' ($r10b.Output -match [regex]::Escape("Using data directory recorded in installed marker: $data10")) $r10b.Output
    Assert 'T10 upgrade keeps custom data-dir in marker' (Test-MarkerDataDir $inst10 $data10)
    if (-not (Test-MarkerDataDir $inst10 $data10)) { throw 'T10 SAFETY: marker changed after upgrade; aborting before launch.' }
    Assert 'T10 upgraded app launch (no --data-dir) uses custom DataDir' (Test-InstalledDataDirStartup $inst10 $data10 'T10-v2')
    Assert 'T10 upgraded app active (v2 marker present)' (Test-Path -LiteralPath (Join-Path $inst10 'v2-marker.txt'))
    $r10c = Run-Installer @('-Rollback', '-InstallDir', $inst10, '-BackupRoot', $backup10, '-SourceDir', $v2)   # no -DataDir
    Assert 'T10 rollback without -DataDir exit 0' ($r10c.Code -eq 0) $r10c.Output
Assert 'T10 rollback output reports ACTUAL custom DataDir + marker source' (($r10c.Output -match [regex]::Escape("Data directory was not changed: $data10")) -and ($r10c.Output -match 'restored backup marker') -and ($r10c.Output -match [regex]::Escape("verified by re-reading restored marker): $data10"))) $r10c.Output
    Assert 'T10 rollback keeps custom data-dir in marker' (Test-MarkerDataDir $inst10 $data10)
    if (-not (Test-MarkerDataDir $inst10 $data10)) { throw 'T10 SAFETY: marker changed after rollback; aborting before launch.' }
    Assert 'T10 rolled-back app launch (no --data-dir) uses custom DataDir' (Test-InstalledDataDirStartup $inst10 $data10 'T10-rollback')
    Assert 'T10 rollback restored v1 (v2 marker gone)' (-not (Test-Path -LiteralPath (Join-Path $inst10 'v2-marker.txt')))
    Assert 'T10 no data folder created beside installed exe' (-not (Test-Path -LiteralPath (Join-Path $inst10 'data')))

    # T11: only a TRULY empty target directory may be removed; read failure / dir-only / race preserve data.
    Write-Host "`n=== T11 truly-empty target directory safety ==="
    $c11a = Join-Path $workFull 'case11a'
    $legacy11a = Join-Path $c11a 'legacy-data'; New-SyntheticData $legacy11a
    $target11a = Join-Path $c11a 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target11a | Out-Null
    $inst11a = Join-Path $c11a 'Programs\LanClip'
    $r11a = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst11a, '-DataDir', $target11a, '-LegacyDataDir', $legacy11a, '-BackupRoot', (Join-Path $c11a 'backups'), '-MigrateData')
    Assert 'T11a truly empty target accepted and filled' (($r11a.Code -eq 0) -and (Test-ManifestMatches $legacy11a $target11a)) $r11a.Output

    $c11b = Join-Path $workFull 'case11b'
    $legacy11b = Join-Path $c11b 'legacy-data'; New-SyntheticData $legacy11b
    $target11b = Join-Path $c11b 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path (Join-Path $target11b 'keep-dir') | Out-Null
    $inst11b = Join-Path $c11b 'Programs\LanClip'
    $r11b = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst11b, '-DataDir', $target11b, '-LegacyDataDir', $legacy11b, '-BackupRoot', (Join-Path $c11b 'backups'), '-MigrateData')
    Assert 'T11b target with only an empty subdirectory refused' ($r11b.Code -ne 0) $r11b.Output
    Assert 'T11b empty subdirectory preserved and no install created' ((Test-Path -LiteralPath (Join-Path $target11b 'keep-dir')) -and (-not (Test-Path -LiteralPath $inst11b)))

    $c11c = Join-Path $workFull 'case11c'
    $legacy11c = Join-Path $c11c 'legacy-data'; New-SyntheticData $legacy11c
    $target11c = Join-Path $c11c 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target11c | Out-Null
    $inst11c = Join-Path $c11c 'Programs\LanClip'
    $r11c = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst11c, '-DataDir', $target11c, '-LegacyDataDir', $legacy11c, '-BackupRoot', (Join-Path $c11c 'backups'), '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_FAIL_DATA_ENUM = '1' }
    Assert 'T11c target enumeration failure rejected' (($r11c.Code -ne 0) -and ($r11c.Output -match 'injected failure enumerating target data')) $r11c.Output
    Assert 'T11c target directory preserved (not deleted) and no install left' ((Test-Path -LiteralPath $target11c -PathType Container) -and (@(Get-ChildItem -LiteralPath $target11c -Force).Count -eq 0) -and (-not (Test-Path -LiteralPath $inst11c)))

    $c11d = Join-Path $workFull 'case11d'
    $legacy11d = Join-Path $c11d 'legacy-data'; New-SyntheticData $legacy11d
    $target11d = Join-Path $c11d 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target11d | Out-Null
    $inst11d = Join-Path $c11d 'Programs\LanClip'
    $r11d = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst11d, '-DataDir', $target11d, '-LegacyDataDir', $legacy11d, '-BackupRoot', (Join-Path $c11d 'backups'), '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_RACE_DATA_WRITE = '1' }
    $raceSentinel = Join-Path $target11d 'concurrent-write.txt'
Assert 'T11d concurrent write during remove rejected and data preserved' (($r11d.Code -ne 0) -and (Test-Path -LiteralPath $raceSentinel -PathType Leaf) -and ((Get-Content -LiteralPath $raceSentinel -Raw) -match 'race sentinel') -and (-not (Test-Path -LiteralPath $inst11d))) $r11d.Output
Assert 'T11d output says target was preserved' ($r11d.Output -match 'preserving it at') $r11d.Output

# T11e: the same concurrent-write race under a NON-INTERACTIVE installer with closed stdin. The
# non-recursive Directory.Delete must fail immediately (no child-delete prompt / no hang) and keep
# both the raced-in file and the target directory.
$c11e = Join-Path $workFull 'case11e'
$legacy11e = Join-Path $c11e 'legacy-data'; New-SyntheticData $legacy11e
$target11e = Join-Path $c11e 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target11e | Out-Null
$inst11e = Join-Path $c11e 'Programs\LanClip'
$r11e = Run-InstallerNonInteractive @('-SourceDir', $sourceFull, '-InstallDir', $inst11e, '-DataDir', $target11e, '-LegacyDataDir', $legacy11e, '-BackupRoot', (Join-Path $c11e 'backups'), '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_RACE_DATA_WRITE = '1' } -TimeoutMs 45000
$raceSentinel11e = Join-Path $target11e 'concurrent-write.txt'
Assert 'T11e non-interactive + concurrent write did not hang (no delete prompt)' ((-not $r11e.TimedOut) -and ($r11e.Code -ne 0) -and ($r11e.DurationMs -lt 45000)) ("timedOut=$($r11e.TimedOut) code=$($r11e.Code) ms=$($r11e.DurationMs)")
Assert 'T11e non-interactive concurrent write rejected, sentinel+target preserved, no install' ((Test-Path -LiteralPath $raceSentinel11e -PathType Leaf) -and ((Get-Content -LiteralPath $raceSentinel11e -Raw) -match 'race sentinel') -and (Test-Path -LiteralPath $target11e -PathType Container) -and (-not (Test-Path -LiteralPath $inst11e))) $r11e.Output

    # T12: malformed marker is an error before rollback/upgrade; no files are moved or written.
    Write-Host "`n=== T12 malformed marker: no silent fallback, no changes ==="
    $c12 = Join-Path $workFull 'case12'
    $inst12 = Join-Path $c12 'Programs\LanClip'; New-Item -ItemType Directory -Force -Path $inst12 | Out-Null
    $badMarker12 = Join-Path $inst12 'lanclip-installed.flag'
    Set-Content -LiteralPath $badMarker12 -Value "format=2`nthis is not key value`ndata-dir=C:\ShouldNotBeUsed`n" -Encoding UTF8
    $rollback12 = Join-Path $c12 'Programs\LanClip.rollback-manual'
    New-Item -ItemType Directory -Force -Path $rollback12 | Out-Null
    Set-Content -LiteralPath (Join-Path $rollback12 'LanClip.exe') -Value 'backup exe marker' -Encoding UTF8
    $badHash12 = (Get-FileHash -LiteralPath $badMarker12 -Algorithm SHA256).Hash
    $r12a = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst12, '-BackupRoot', (Join-Path $c12 'backups'))
    Assert 'T12 upgrade with malformed marker rejected (no default fallback)' (($r12a.Code -ne 0) -and ($r12a.Output -match 'Malformed installed marker')) $r12a.Output
    $r12b = Run-Installer @('-Rollback', '-InstallDir', $inst12, '-BackupRoot', (Join-Path $c12 'backups'))
    Assert 'T12 rollback with malformed marker rejected before moving anything' (($r12b.Code -ne 0) -and ($r12b.Output -match 'Malformed installed marker')) $r12b.Output
    Assert 'T12 install dir/marker/backup unchanged by failed upgrade+rollback' (((Get-FileHash -LiteralPath $badMarker12 -Algorithm SHA256).Hash -eq $badHash12) -and (Test-Path -LiteralPath (Join-Path $rollback12 'LanClip.exe')) -and (-not (Test-Path -LiteralPath (Join-Path $inst12 'LanClip.exe'))) -and (-not (Test-Path -LiteralPath (Join-Path $inst12 'data'))))

    # T13: install-directory ownership enumeration failure is NOT treated as an empty install.
    # A non-LanClip directory with a sentinel must survive; old SilentlyContinue behavior could
    # misread a read failure as 0 files and allow the directory to be replaced.
    Write-Host "`n=== T13 install ownership read failure is not misjudged as empty ==="
    $c13 = Join-Path $workFull 'case13'
    $inst13 = Join-Path $c13 'Programs\ForeignFolder'; New-Item -ItemType Directory -Force -Path $inst13 | Out-Null
    Set-Content -LiteralPath (Join-Path $inst13 'keep.txt') -Value 'foreign sentinel' -Encoding UTF8
    $keepHash13 = (Get-FileHash -LiteralPath (Join-Path $inst13 'keep.txt') -Algorithm SHA256).Hash
    $r13 = Run-InstallerNonInteractive @('-SourceDir', $sourceFull, '-InstallDir', $inst13, '-BackupRoot', (Join-Path $c13 'backups')) -EnvOverrides @{ LANCLIP_TEST_FAIL_INSTALL_ENUM = '1' } -TimeoutMs 45000
    Assert 'T13 install enumeration failure rejected without hanging' ((-not $r13.TimedOut) -and ($r13.Code -ne 0) -and ($r13.Output -match 'injected failure enumerating install directory')) ("timedOut=$($r13.TimedOut) code=$($r13.Code) out=$($r13.Output)")
    $siblings13 = @(Get-ChildItem -LiteralPath (Split-Path -Parent $inst13) -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'ForeignFolder.*' })
    Assert 'T13 foreign directory untouched / no staging or failed-install artifacts' (((Get-FileHash -LiteralPath (Join-Path $inst13 'keep.txt') -Algorithm SHA256).Hash -eq $keepHash13) -and (-not (Test-Path -LiteralPath (Join-Path $inst13 'LanClip.exe'))) -and ($siblings13.Count -eq 0))

    # T14: V1 uses data dir A; V2 explicitly switches to data dir B; rollback WITHOUT -DataDir.
    # The rollback must resolve BOTH markers, report the switch B -> A explicitly, verify the restored
    # marker after the move, leave both data directories untouched, and actually start with A.
    Write-Host "`n=== T14 V1 dir A -> V2 explicit dir B -> rollback without -DataDir (explicit switch, report=actual) ==="
    $c14 = Join-Path $workFull 'case14'
    $inst14 = Join-Path $c14 'Programs\LanClip'; $dataA14 = Join-Path $c14 'Local\LanClip\data-A'; $dataB14 = Join-Path $c14 'Local\LanClip\data-B'; $backup14 = Join-Path $c14 'backups'
    New-SyntheticData $dataA14; Set-Content -LiteralPath (Join-Path $dataA14 'v1-sentinel.txt') -Value 'v1 data A' -Encoding UTF8
    New-SyntheticData $dataB14; Set-Content -LiteralPath (Join-Path $dataB14 'v2-sentinel.txt') -Value 'v2 data B' -Encoding UTF8
    $manA14 = @(New-Manifest $dataA14); $manB14 = @(New-Manifest $dataB14)
    $r14a = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst14, '-DataDir', $dataA14, '-BackupRoot', $backup14)
    Assert 'T14 V1 install uses dir A in marker' (($r14a.Code -eq 0) -and (Test-MarkerDataDir $inst14 $dataA14)) $r14a.Output
    Set-Content -LiteralPath (Join-Path $inst14 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $v2build14 = Join-Path $c14 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build14 -Recurse -Force
    Set-Content -LiteralPath (Join-Path $v2build14 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r14b = Run-Installer @('-SourceDir', $v2build14, '-InstallDir', $inst14, '-DataDir', $dataB14, '-BackupRoot', $backup14)
    Assert 'T14 V2 explicit -DataDir B exit 0; marker now points B' (($r14b.Code -eq 0) -and (Test-MarkerDataDir $inst14 $dataB14) -and (Test-Path -LiteralPath (Join-Path $inst14 'v2-marker.txt'))) $r14b.Output
    Assert 'T14 V2 install did not touch data A or data B' (((Compare-Object $manA14 (New-Manifest $dataA14)).Count -eq 0) -and ((Compare-Object $manB14 (New-Manifest $dataB14)).Count -eq 0))
    $r14c = Run-Installer @('-Rollback', '-InstallDir', $inst14, '-BackupRoot', $backup14, '-SourceDir', $v2build14)   # no -DataDir
    Assert 'T14 rollback without -DataDir exit 0' ($r14c.Code -eq 0) $r14c.Output
    Assert 'T14 rollback preflight reports current B and backup A' (($r14c.Output -match [regex]::Escape("current version data directory = $dataB14")) -and ($r14c.Output -match [regex]::Escape("backup version data directory = $dataA14"))) $r14c.Output
    Assert 'T14 rollback explicitly discloses ACTIVE data directory change B -> A (not silent)' (($r14c.Output -match 'Data directory CHANGED by rollback') -and ($r14c.Output -match [regex]::Escape("Active before rollback: $dataB14")) -and ($r14c.Output -match [regex]::Escape("Active after rollback:  $dataA14"))) $r14c.Output
    Assert 'T14 rollback report after re-reading restored marker is A (not B)' (($r14c.Output -match [regex]::Escape("verified by re-reading restored marker): $dataA14")) -and ($r14c.Output -notmatch 'Data directory was not changed')) $r14c.Output
    Assert 'T14 restored v1 marker points A; v2 marker gone' ((Test-MarkerDataDir $inst14 $dataA14) -and (Test-Path -LiteralPath (Join-Path $inst14 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst14 'v2-marker.txt'))))
    Assert 'T14 both data directories A and B remain byte-identical (no overwrite/move)' (((Compare-Object $manA14 (New-Manifest $dataA14)).Count -eq 0) -and ((Compare-Object $manB14 (New-Manifest $dataB14)).Count -eq 0))
    if (-not (Test-MarkerDataDir $inst14 $dataA14)) { throw 'T14 SAFETY: restored marker does not point at isolated dir A; aborting before launch.' }
    Assert 'T14 actual rolled-back app launch (no --data-dir) uses dir A' (Test-InstalledDataDirStartup $inst14 $dataA14 'T14-rollback-A')
    Assert 'T14 no data folder created beside installed exe' (-not (Test-Path -LiteralPath (Join-Path $inst14 'data')))

    # T15: malformed BACKUP marker is checked before any move; rollback aborts and current install,
    # backup and data directories stay untouched.
    Write-Host "`n=== T15 malformed backup marker: abort before moving anything ==="
    $c15 = Join-Path $workFull 'case15'
    $inst15 = Join-Path $c15 'Programs\LanClip'; $data15 = Join-Path $c15 'Local\LanClip\data'; $backup15 = Join-Path $c15 'backups'
    $r15a = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst15, '-DataDir', $data15, '-BackupRoot', $backup15)
    $r15b = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst15, '-DataDir', $data15, '-BackupRoot', $backup15)
    $rollbackDir15 = @(Get-ChildItem -LiteralPath (Split-Path -Parent $inst15) -Directory -Force -Filter 'LanClip.rollback-*' | Sort-Object Name -Descending | Select-Object -First 1)
    if ($rollbackDir15.Count -eq 0) { throw 'T15 setup: rollback backup not found' }
    $badBackupMarker15 = Join-Path $rollbackDir15[0].FullName 'lanclip-installed.flag'
    [IO.File]::WriteAllText($badBackupMarker15, "format=2`nnot a valid line`ndata-dir=$data15`n", (New-Object System.Text.UTF8Encoding($false)))
    $badBackupHash15 = (Get-FileHash -LiteralPath $badBackupMarker15 -Algorithm SHA256).Hash
    $currentMarker15 = (Get-FileHash -LiteralPath (Join-Path $inst15 'lanclip-installed.flag') -Algorithm SHA256).Hash
    $r15c = Run-Installer @('-Rollback', '-InstallDir', $inst15, '-BackupRoot', $backup15)
    Assert 'T15 rollback with malformed backup marker rejected (no silent move)' (($r15c.Code -ne 0) -and ($r15c.Output -match 'Malformed installed marker')) $r15c.Output
    $failed15 = @(Get-ChildItem -LiteralPath (Split-Path -Parent $inst15) -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip.failed-*' })
    Assert 'T15 current install/backup marker unchanged; no failed-rollback dir created' (((Get-FileHash -LiteralPath (Join-Path $inst15 'lanclip-installed.flag') -Algorithm SHA256).Hash -eq $currentMarker15) -and ((Get-FileHash -LiteralPath $badBackupMarker15 -Algorithm SHA256).Hash -eq $badBackupHash15) -and (Test-Path -LiteralPath (Join-Path $rollbackDir15[0].FullName 'LanClip.exe')) -and ($failed15.Count -eq 0))

    # T16 (Phase 05-R3): a non-LanClip existing install directory is replaceable ONLY when it has
    # zero direct children. A directory containing only an empty subdirectory (or a hidden file /
    # hidden empty subdirectory) must be refused with no changes and no staging/rollback residue.
    Write-Host "`n=== T16 non-LanClip install dir with only empty subdir / hidden item must be refused ==="
    $c16 = Join-Path $workFull 'case16'
    $base16 = Join-Path $c16 'Programs'
    New-Item -ItemType Directory -Force -Path $base16 | Out-Null
    function Invoke-T16Case {
        param([string]$Name, [string]$Kind)
        $inst = Join-Path $base16 $Name
        New-Item -ItemType Directory -Force -Path $inst | Out-Null
        if ($Kind -eq 'empty-dir') {
            New-Item -ItemType Directory -Force -Path (Join-Path $inst 'empty-sub') | Out-Null
        }
        elseif ($Kind -eq 'hidden-file') {
            $f = Join-Path $inst 'hidden-file.txt'
            Set-Content -LiteralPath $f -Value 'hidden sentinel' -Encoding UTF8
            Set-TestHiddenAttribute $f
        }
        elseif ($Kind -eq 'hidden-empty-dir') {
            $d = Join-Path $inst 'hidden-empty-sub'
            New-Item -ItemType Directory -Force -Path $d | Out-Null
            Set-TestHiddenAttribute $d
        }
        $before = @(Get-StructureSnapshot $c16)
        $r = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst, '-BackupRoot', (Join-Path $c16 'backups'))
        $after = @(Get-StructureSnapshot $c16)
        $residue = @(Get-ChildItem -LiteralPath $c16 -Recurse -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -like '*.staging-*' -or $_.Name -like '*.rollback-*' -or $_.Name -like '*.failed-*' -or $_.Name -eq 'LanClip.exe'
        })
        return [pscustomobject]@{ Inst = $inst; Result = $r; Before = $before; After = $after; Residue = $residue }
    }

    $t16a = Invoke-T16Case -Name 'ForeignEmptySubdir' -Kind 'empty-dir'
    Assert 'T16a non-LanClip dir with ONLY an empty subdir is refused' (($t16a.Result.Code -ne 0) -and ($t16a.Result.Output -match 'not a LanClip install') -and ($t16a.Result.Output -match 'contains 1 direct child item')) $t16a.Result.Output
    Assert 'T16a original structure unchanged (empty subdir still present/empty; no residue/backups)' (($t16a.Before -join "`n") -eq ($t16a.After -join "`n") -and (Test-Path -LiteralPath (Join-Path $t16a.Inst 'empty-sub') -PathType Container) -and (@(Get-ChildItem -LiteralPath (Join-Path $t16a.Inst 'empty-sub') -Force).Count -eq 0) -and ($t16a.Residue.Count -eq 0) -and (-not (Test-Path -LiteralPath (Join-Path $c16 'backups'))))

    $t16b = Invoke-T16Case -Name 'ForeignHiddenFile' -Kind 'hidden-file'
    Assert 'T16b non-LanClip dir with ONLY a hidden file is refused' (($t16b.Result.Code -ne 0) -and ($t16b.Result.Output -match 'not a LanClip install') -and ($t16b.Result.Output -match 'contains 1 direct child item')) $t16b.Result.Output
    Assert 'T16b hidden file preserved (still hidden; structure unchanged; no residue/backups)' (($t16b.Before -join "`n") -eq ($t16b.After -join "`n") -and (Test-Path -LiteralPath (Join-Path $t16b.Inst 'hidden-file.txt') -PathType Leaf) -and (Test-TestHiddenAttribute (Join-Path $t16b.Inst 'hidden-file.txt')) -and ($t16b.Residue.Count -eq 0) -and (-not (Test-Path -LiteralPath (Join-Path $c16 'backups'))))

    $t16c = Invoke-T16Case -Name 'ForeignHiddenEmptyDir' -Kind 'hidden-empty-dir'
    Assert 'T16c non-LanClip dir with ONLY a hidden empty subdir is refused' (($t16c.Result.Code -ne 0) -and ($t16c.Result.Output -match 'not a LanClip install') -and ($t16c.Result.Output -match 'contains 1 direct child item')) $t16c.Result.Output
    Assert 'T16c hidden empty subdir preserved (still hidden; structure unchanged; no residue/backups)' (($t16c.Before -join "`n") -eq ($t16c.After -join "`n") -and (Test-Path -LiteralPath (Join-Path $t16c.Inst 'hidden-empty-sub') -PathType Container) -and (Test-TestHiddenAttribute (Join-Path $t16c.Inst 'hidden-empty-sub')) -and ($t16c.Residue.Count -eq 0) -and (-not (Test-Path -LiteralPath (Join-Path $c16 'backups'))))

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (T0-T16)"
}
finally {
    if ($p8 -and -not $p8.HasExited) {
        try { Stop-Process -Id $p8.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p8.Id -Timeout 5 -ErrorAction SilentlyContinue } catch { }
    }
    if (Test-Path -LiteralPath $workFull) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
}
