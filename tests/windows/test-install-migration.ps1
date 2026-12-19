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
        if ($PSVersionTable.PSEdition -eq 'Core') {
            $saved['PSModulePath'] = [Environment]::GetEnvironmentVariable('PSModulePath', 'Process')
            [Environment]::SetEnvironmentVariable('PSModulePath', [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine'), 'Process')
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


# ---- Phase 07-R1 fixture helpers: target writes happen HERE (test fixture), never in the installer. ----
function Add-FixtureInstallContent {
    param([Parameter(Mandatory = $true)][string]$Dir, [Parameter(Mandatory = $true)][string]$Mode)
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Force -Path $Dir | Out-Null }
    switch ($Mode) {
        'normal' { Set-Content -LiteralPath (Join-Path $Dir 'external-sentinel.txt') -Value 'external race sentinel' -Encoding UTF8 }
        'hidden' {
            $f = Join-Path $Dir 'external-hidden.txt'
            Set-Content -LiteralPath $f -Value 'external hidden sentinel' -Encoding UTF8
            [IO.File]::SetAttributes($f, ([IO.File]::GetAttributes($f) -bor [IO.FileAttributes]::Hidden))
        }
        'emptydir' { New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'external-empty-sub') | Out-Null }
        'dir' { }
        'foreign' {
            $m = Join-Path $Dir 'lanclip-installed.flag'
            if (Test-Path -LiteralPath $m) { Remove-Item -LiteralPath $m -Force }
            Set-Content -LiteralPath (Join-Path $Dir 'external-sentinel.txt') -Value 'marker replaced with external content' -Encoding UTF8
        }
        default { throw "unknown fixture install mode: $Mode" }
    }
}
function Add-FixtureDataContent {
    param([Parameter(Mandatory = $true)][string]$Dir, [Parameter(Mandatory = $true)][string]$Mode)
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Force -Path $Dir | Out-Null }
    switch ($Mode) {
        'normal' { Set-Content -LiteralPath (Join-Path $Dir 'external-data-sentinel.txt') -Value 'external data race sentinel' -Encoding UTF8 }
        'hidden' {
            $f = Join-Path $Dir 'external-data-hidden.txt'
            Set-Content -LiteralPath $f -Value 'external data hidden sentinel' -Encoding UTF8
            [IO.File]::SetAttributes($f, ([IO.File]::GetAttributes($f) -bor [IO.FileAttributes]::Hidden))
        }
        'emptydir' { New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'external-empty-sub') | Out-Null }
        'dir' { }
        default { throw "unknown fixture data mode: $Mode" }
    }
}
function Run-InstallerWithFixture {
    # External fixture drives race scenarios: installer only waits at pause points whose expect-<point>
    # file this fixture created. Actions mutate the isolated target directories; installer writes no
    # target content for tests. Non-interactive, closed stdin, bounded timeout, process killed on timeout.
    param(
        [string[]]$Arguments,
        [hashtable]$EnvOverrides = @{},
        [System.Collections.IDictionary]$Actions = @{},
        [Parameter(Mandatory = $true)][string]$FixtureDir,
        [int]$TimeoutMs = 45000,
        [string]$PowerShellExe = 'powershell.exe'
    )
    $previous = $ErrorActionPreference
    $saved = @{}
    $p = $null
    try {
        $ErrorActionPreference = 'Continue'
        if (Test-Path -LiteralPath $FixtureDir) { Remove-Item -LiteralPath $FixtureDir -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $FixtureDir | Out-Null
        foreach ($pt in @($Actions.Keys)) { Set-Content -LiteralPath (Join-Path $FixtureDir ('expect-' + $pt)) -Value 'expect' -Encoding ASCII }
        $allEnv = @{}
        foreach ($k in $EnvOverrides.Keys) { $allEnv[$k] = $EnvOverrides[$k] }
        $allEnv['LANCLIP_TEST_FIXTURE_ROOT'] = $FixtureDir
        # When the outer suite runs under pwsh 7, an inherited PS7 PSModulePath can hide Windows
        # PowerShell 5.1's own modules (e.g. Get-FileHash) from a powershell.exe child. Give a
        # 5.1 child the machine's 5.1 module path so its runtime is genuine, unmodified 5.1.
        if ($PSVersionTable.PSEdition -eq 'Core' -and (Split-Path -Leaf $PowerShellExe) -ieq 'powershell.exe') {
            $allEnv['PSModulePath'] = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
        }
        foreach ($k in $allEnv.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$allEnv[$k], 'Process')
        }
        $quoted = @()
        foreach ($a in $Arguments) { $quoted += ('"' + ([string]$a).Replace('"', '\"') + '"') }
        $argLine = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $installer + '"'
        if ($quoted.Count -gt 0) { $argLine += ' ' + ($quoted -join ' ') }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $PowerShellExe
        $psi.Arguments = $argLine
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        $p.StandardInput.Close()
        $pending = @($Actions.Keys)
        $done = @()
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $timedOut = $false
        while (-not $p.HasExited -and $sw.ElapsedMilliseconds -lt $TimeoutMs) {
            foreach ($pt in @($pending)) {
                if (Test-Path -LiteralPath (Join-Path $FixtureDir ('ready-' + $pt)) -PathType Leaf) {
                    try { & $Actions[$pt] }
                    catch {
                        try { if (-not $p.HasExited) { $p.Kill() } } catch { }
                        throw "fixture action '$pt' failed: $($_.Exception.Message)"
                    }
                    [IO.File]::WriteAllText((Join-Path $FixtureDir ('go-' + $pt)), 'go', (New-Object System.Text.UTF8Encoding($false)))
                    $done += $pt
                    $pending = @($pending | Where-Object { $_ -ne $pt })
                }
            }
            if ($p.HasExited) { break }
            Start-Sleep -Milliseconds 40
        }
        if (-not $p.HasExited) {
            $timedOut = $true
            try { $p.Kill() } catch { }
            try { [void]$p.WaitForExit(5000) } catch { }
        }
        $sw.Stop()
        $out = ''; $err = ''
        try { $out = [string]$outTask.Result } catch { }
        try { $err = [string]$errTask.Result } catch { }
        $code = -999
        if (-not $timedOut) { try { $code = $p.ExitCode } catch { } }
        return [pscustomobject]@{
            Code = $code; Output = ($out + $err); TimedOut = $timedOut; DurationMs = [int]$sw.ElapsedMilliseconds;
            PausedPoints = @($done); MissingPauses = @($pending); FixtureDir = $FixtureDir
        }
    }
    finally {
        if ($p -and -not $p.HasExited) { try { $p.Kill() } catch { } }
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
        $ErrorActionPreference = $previous
    }
}

function Get-RollbackCommandFromOutput([string]$Output) {
    # Parse ONLY the explicit, single-line Rollback command emitted by the installer (phase 05-R4).
    # Accepted shape is exactly:  & '<script>' -Rollback -InstallDir '<dir>'  (single-quoted literals,
    # with '' as the escaped single quote). Anything else is rejected by the test parser.
    $m = [regex]::Match($Output, "(?m)^Rollback command: & '((?:[^'\r\n]|'')*)' -Rollback -InstallDir '((?:[^'\r\n]|'')*)'[ \t]*\r?$")
    if (-not $m.Success) { return $null }
    return [pscustomobject]@{
        Line       = $m.Value.Trim()
        Script     = ($m.Groups[1].Value -replace "''", "'")
        InstallDir = ($m.Groups[2].Value -replace "''", "'")
    }
}

function Get-SuccessSummary([string]$Output) {
    $getField = {
        param([string]$Name)
        $m = [regex]::Match($Output, "(?m)^[ \t]*" + [regex]::Escape($Name) + "[ \t]*:[ \t]*(.*?)[ \t]*\r?$")
        if ($m.Success) { return $m.Groups[1].Value.Trim() }
        return $null
    }
    return [pscustomobject]@{
        Program = (& $getField 'Program')
        Data    = (& $getField 'Data')
        Marker  = (& $getField 'Marker')
    }
}

function Invoke-PowerShellCommandText([string]$Command, [string]$WorkingDirectory, [hashtable]$EnvOverrides = @{}, [int]$TimeoutMs = 60000) {
    # Controlled subprocess for a PRE-VALIDATED command string (never Invoke-Expression). Used to
    # prove the emitted rollback command works from another working directory with isolated env.
    $previous = $ErrorActionPreference
    $saved = @{}
    try {
        $ErrorActionPreference = 'Continue'
        foreach ($k in $EnvOverrides.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$EnvOverrides[$k], 'Process')
        }
        if ($PSVersionTable.PSEdition -eq 'Core') {
            $saved['PSModulePath'] = [Environment]::GetEnvironmentVariable('PSModulePath', 'Process')
            [Environment]::SetEnvironmentVariable('PSModulePath', [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine'), 'Process')
        }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' + $Command.Replace('"', '\"') + '"'
        $psi.WorkingDirectory = $WorkingDirectory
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
    # [IO.File]::ReadAllLines decodes UTF-8 correctly under Windows PowerShell 5.1 (Get-Content
    # without -Encoding would use the ANSI code page and corrupt non-ASCII data-dir paths).
    $lines = @([IO.File]::ReadAllLines($marker))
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
    # Read logs as UTF-8 explicitly: Windows PowerShell 5.1 Get-Content defaults to the ANSI code
    # page and would corrupt Chinese paths in dataDir=... when comparing/printing.
    if (Test-Path -LiteralPath $log) { $beforeText = [IO.File]::ReadAllText($log, [Text.Encoding]::UTF8) }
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
                $text = [string]([IO.File]::ReadAllText($log, [Text.Encoding]::UTF8))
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
    $r9 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst9, '-DataDir', $data9, '-LegacyDataDir', $legacy9, '-BackupRoot', $backup9, '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_FAIL_AFTER_DATA_MOVE = '1'; LANCLIP_TEST_FIXTURE_ROOT = (Join-Path $c9 'fixture-T9') }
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
    $r11c = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst11c, '-DataDir', $target11c, '-LegacyDataDir', $legacy11c, '-BackupRoot', (Join-Path $c11c 'backups'), '-MigrateData') -EnvOverrides @{ LANCLIP_TEST_FAIL_DATA_ENUM = '1'; LANCLIP_TEST_FIXTURE_ROOT = (Join-Path $c11c 'fixture-T11c') }
    Assert 'T11c target enumeration failure rejected' (($r11c.Code -ne 0) -and ($r11c.Output -match 'injected failure enumerating target data')) $r11c.Output
    Assert 'T11c target directory preserved (not deleted) and no install left' ((Test-Path -LiteralPath $target11c -PathType Container) -and (@(Get-ChildItem -LiteralPath $target11c -Force).Count -eq 0) -and (-not (Test-Path -LiteralPath $inst11c)))

    $c11d = Join-Path $workFull 'case11d'
    $legacy11d = Join-Path $c11d 'legacy-data'; New-SyntheticData $legacy11d
    $target11d = Join-Path $c11d 'Local\LanClip\data'; New-Item -ItemType Directory -Force -Path $target11d | Out-Null
    $inst11d = Join-Path $c11d 'Programs\LanClip'
    $act11d = { [IO.File]::WriteAllText((Join-Path $target11d 'concurrent-write.txt'), 'race sentinel', (New-Object System.Text.UTF8Encoding($false))) }.GetNewClosure()
    $r11d = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $inst11d, '-DataDir', $target11d, '-LegacyDataDir', $legacy11d, '-BackupRoot', (Join-Path $c11d 'backups'), '-MigrateData') -Actions ([ordered]@{ 'after-data-empty-check' = $act11d }) -FixtureDir (Join-Path $c11d 'fixture-T11d') -TimeoutMs 45000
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
$act11e = { [IO.File]::WriteAllText((Join-Path $target11e 'concurrent-write.txt'), 'race sentinel', (New-Object System.Text.UTF8Encoding($false))) }.GetNewClosure()
$r11e = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $inst11e, '-DataDir', $target11e, '-LegacyDataDir', $legacy11e, '-BackupRoot', (Join-Path $c11e 'backups'), '-MigrateData') -Actions ([ordered]@{ 'after-data-empty-check' = $act11e }) -FixtureDir (Join-Path $c11e 'fixture-T11e') -TimeoutMs 45000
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
    $r13 = Run-InstallerNonInteractive @('-SourceDir', $sourceFull, '-InstallDir', $inst13, '-BackupRoot', (Join-Path $c13 'backups')) -EnvOverrides @{ LANCLIP_TEST_FAIL_INSTALL_ENUM = '1'; LANCLIP_TEST_FIXTURE_ROOT = (Join-Path $c13 'fixture-T13') } -TimeoutMs 45000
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

    # T17 (Phase 05-R4): rollback command uses real absolute script + final install dir, survives
    # Chinese/spaces/single quotes/brackets, literal backup matching (similar names), and is only
    # emitted for a valid previous backup found by the real rollback lookup. The default install
    # location is isolated via LOCALAPPDATA so a wrong command cannot touch the production install.
    Write-Host "`n=== T17 rollback command: absolute paths, literal backup matching, special chars ==="
    $c17 = Join-Path $workFull 'case17'
    $programs17 = Join-Path $c17 'Programs'
    $local17 = Join-Path $c17 'LocalAppData'
    $installA = Join-Path $programs17 "LanClip [A] O'Brien 中文 副本"
    $installB = Join-Path $programs17 "LanClip A O'Brien 中文 副本"
    $dataA17 = Join-Path $c17 "Data [A] O'Brien 中文"
    $dataB17 = Join-Path $c17 "Data A O'Brien 中文"
    $env17 = @{ LOCALAPPDATA = $local17 }
    New-SyntheticData $dataA17; Set-Content -LiteralPath (Join-Path $dataA17 'a-sentinel.txt') -Value 'data A sentinel' -Encoding UTF8
    New-SyntheticData $dataB17; Set-Content -LiteralPath (Join-Path $dataB17 'b-sentinel.txt') -Value 'data B sentinel' -Encoding UTF8
    $manA17 = @(New-Manifest $dataA17); $manB17 = @(New-Manifest $dataB17)
    $decoyDefault = Join-Path $local17 'Programs\LanClip'
    New-Item -ItemType Directory -Force -Path $decoyDefault | Out-Null
    Set-Content -LiteralPath (Join-Path $decoyDefault 'DECOY-default-install.txt') -Value 'must not be touched by rollback' -Encoding UTF8
    $decoy17Before = @(Get-StructureSnapshot $decoyDefault)
    $v2build17 = Join-Path $c17 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build17 -Recurse -Force
    Set-Content -LiteralPath (Join-Path $v2build17 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $rA1 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $installA, '-DataDir', $dataA17) -EnvOverrides $env17
    Assert 'T17 A V1 install (special-char install path) exit 0' (($rA1.Code -eq 0) -and (Test-MarkerDataDir $installA $dataA17)) $rA1.Output
    Set-Content -LiteralPath (Join-Path $installA 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $rA2 = Run-Installer @('-SourceDir', $v2build17, '-InstallDir', $installA, '-DataDir', $dataA17) -EnvOverrides $env17
    Assert 'T17 A V2 install exit 0 (backup created)' (($rA2.Code -eq 0) -and (Test-MarkerDataDir $installA $dataA17) -and (Test-Path -LiteralPath (Join-Path $installA 'v2-marker.txt'))) $rA2.Output
    $rB1 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $installB, '-DataDir', $dataB17) -EnvOverrides $env17
    Assert 'T17 B V1 install (similar name without brackets) exit 0' (($rB1.Code -eq 0) -and (Test-MarkerDataDir $installB $dataB17)) $rB1.Output
    Set-Content -LiteralPath (Join-Path $installB 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $rB2 = Run-Installer @('-SourceDir', $v2build17, '-InstallDir', $installB, '-DataDir', $dataB17) -EnvOverrides $env17
    Assert 'T17 B V2 install exit 0 (backup created; similar-name sibling present)' (($rB2.Code -eq 0) -and (Test-MarkerDataDir $installB $dataB17) -and (Test-Path -LiteralPath (Join-Path $installB 'v2-marker.txt'))) $rB2.Output
    $backupDirs17 = @(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name -match '\.rollback-' })
    Assert 'T17 both A and B have independent rollback backups' ($backupDirs17.Count -eq 2) (($backupDirs17 | ForEach-Object Name) -join ' | ')

    $cmdA = Get-RollbackCommandFromOutput $rA2.Output
    $cmdB = Get-RollbackCommandFromOutput $rB2.Output
    Assert 'T17 A success output provides parseable Rollback command' (($null -ne $cmdA) -and ($null -ne $cmdB)) ("A=" + $rA2.Output + "`nB=" + $rB2.Output)
    if ($cmdA) {
        $expectedScript17 = [IO.Path]::GetFullPath($installer)
        Assert 'T17 command uses actual absolute script path + -Rollback + final -InstallDir A' (($cmdA.Script -eq $expectedScript17) -and ($cmdA.InstallDir -eq $installA) -and ($cmdA.Line.StartsWith('Rollback command: & '))) $cmdA.Line
        Assert 'T17 command uses literal backup match: A command target is A, not similar B' (($cmdA.InstallDir -ne $installB) -and ($cmdB.InstallDir -eq $installB) -and ($cmdB.InstallDir -ne $installA))
        Assert 'T17 command shape contains only the allowed two arguments and quoted literals' (($cmdA.Line -match "^Rollback command: & '.*' -Rollback -InstallDir '.*'$") -and ($cmdA.Line -notmatch '[;|`]') -and ($cmdA.Line -notmatch '\$\(|Invoke-Expression')) $cmdA.Line
        # Explicitly verify the default-install decoy was not the target (and the command isn't using it).
        Assert 'T17 command target is inside isolated case17 and not the default Programs\LanClip decoy' (($cmdA.InstallDir.StartsWith($c17 + '\', [StringComparison]::OrdinalIgnoreCase)) -and ($cmdA.InstallDir -ne $decoyDefault))
        # Old-style output without -InstallDir must be recognized as invalid by the parser before execution.
        $legacyOld = "Rollback program files:  .\scripts\install-windows.ps1 -Rollback`nRollback command: .\scripts\install-windows.ps1 -Rollback`n"
        Assert 'T17 legacy rollback output lacking -InstallDir is rejected by parser before execution' ($null -eq (Get-RollbackCommandFromOutput $legacyOld))
        $elsewhere17 = Join-Path $c17 'Elsewhere'; New-Item -ItemType Directory -Force -Path $elsewhere17 | Out-Null
        # Controlled subprocess: run the already-validated generated command from another cwd, with
        # isolated LOCALAPPDATA. Never Invoke-Expression on installer output.
        $rawRollbackCommand = $cmdA.Line.Substring('Rollback command: '.Length)
        $execA = Invoke-PowerShellCommandText -Command $rawRollbackCommand -WorkingDirectory $elsewhere17 -EnvOverrides $env17 -TimeoutMs 60000
        Assert 'T17 generated command runs from another working dir and rolls A back to V1' ((-not $execA.TimedOut) -and ($execA.Code -eq 0) -and (Test-Path -LiteralPath (Join-Path $installA 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $installA 'v2-marker.txt')))) ("timedOut=$($execA.TimedOut) code=$($execA.Code) out=$($execA.Output)")
        Assert 'T17 A restored marker still points to data A' (Test-MarkerDataDir $installA $dataA17) ("execOut=" + $execA.Output)
        Assert 'T17 rollback report states data directory was not changed' ($execA.Output -match 'Data directory was not changed:')
        if (-not (Test-MarkerDataDir $installA $dataA17)) { throw 'T17 SAFETY: restored marker does not point at isolated data A; aborting before launch.' }
        Assert 'T17 B remains V2 and B backup still exists (A rollback did not select B backup)' ((Test-Path -LiteralPath (Join-Path $installB 'v2-marker.txt')) -and (Test-MarkerDataDir $installB $dataB17) -and (@(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name.StartsWith((Split-Path -Leaf $installB) + '.rollback-', [StringComparison]::OrdinalIgnoreCase) }).Count -eq 1))
        Assert 'T17 data A and data B manifests and hashes unchanged by installs/rollback' (((Compare-Object $manA17 (New-Manifest $dataA17)).Count -eq 0) -and ((Compare-Object $manB17 (New-Manifest $dataB17)).Count -eq 0))
        Assert 'T17 isolated default-install decoy untouched' ((((Get-StructureSnapshot $decoyDefault) -join "`n") -eq ($decoy17Before -join "`n")) -and (Test-Path -LiteralPath (Join-Path $decoyDefault 'DECOY-default-install.txt')))
        Assert 'T17 actual rolled-back A launch (no --data-dir) uses data A' (Test-InstalledDataDirStartup $installA $dataA17 'T17-A-rollback')
    }

    # First install: no previous backup -> no rollback command / no misleading prompt.
    $instFirst17 = Join-Path $programs17 'FirstInstallOnly'
    $rFirst17 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instFirst17, '-DataDir', (Join-Path $c17 'FirstData')) -EnvOverrides $env17
    Assert 'T17 first install succeeds and emits NO rollback command' (($rFirst17.Code -eq 0) -and ($null -eq (Get-RollbackCommandFromOutput $rFirst17.Output)) -and ($rFirst17.Output -match 'Rollback: not available') -and ($rFirst17.Output -notmatch 'Rollback command:')) $rFirst17.Output
    Assert 'T17 first install creates no pseudo rollback backup' (@(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name.StartsWith('FirstInstallOnly.rollback-', [StringComparison]::OrdinalIgnoreCase) }).Count -eq 0)

    # Empty-directory takeover: allowed, non-recursive, no pseudo old version/backup, no rollback prompt.
    $instEmpty17 = Join-Path $programs17 'EmptyTakeover'; New-Item -ItemType Directory -Force -Path $instEmpty17 | Out-Null
    $rEmpty17 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instEmpty17, '-DataDir', (Join-Path $c17 'EmptyTakeoverData')) -EnvOverrides $env17
    Assert 'T17 empty-directory takeover succeeds with NO rollback command' (($rEmpty17.Code -eq 0) -and ($null -eq (Get-RollbackCommandFromOutput $rEmpty17.Output)) -and ($rEmpty17.Output -match 'Rollback: not available') -and ($rEmpty17.Output -match 'empty-directory takeover') -and (Test-Path -LiteralPath (Join-Path $instEmpty17 'LanClip.exe'))) $rEmpty17.Output
    Assert 'T17 empty takeover creates no pseudo rollback backup/failed dirs' ((@(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name.StartsWith('EmptyTakeover.rollback-', [StringComparison]::OrdinalIgnoreCase) }).Count -eq 0) -and (@(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name.StartsWith('EmptyTakeover.failed-', [StringComparison]::OrdinalIgnoreCase) }).Count -eq 0))

    # Old "LanClip install" marker-only directory (valid marker, no exe): upgrade works, but the
    # backup is invalid for rollback -> no rollback command, explicit limitation.
    $instInvalid17 = Join-Path $programs17 'OldMarkerOnly'; New-Item -ItemType Directory -Force -Path $instInvalid17 | Out-Null
    Set-Content -LiteralPath (Join-Path $instInvalid17 'old-marker-only.txt') -Value 'old install without exe' -Encoding UTF8
    [IO.File]::WriteAllText((Join-Path $instInvalid17 'lanclip-installed.flag'), "format=2`ninstalled-at=20261219-000000`nsource=C:\old`ndata-dir=$(Join-Path $c17 'OldData')`n", (New-Object System.Text.UTF8Encoding($false)))
    $rInvalid17 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instInvalid17, '-DataDir', (Join-Path $c17 'NewData')) -EnvOverrides $env17
    $invalidBackups17 = @(Get-ChildItem -LiteralPath $programs17 -Directory -Force | Where-Object { $_.Name.StartsWith('OldMarkerOnly.rollback-', [StringComparison]::OrdinalIgnoreCase) })
    Assert 'T17 invalid previous backup (missing exe) produces NO rollback command and explains why' (($rInvalid17.Code -eq 0) -and ($null -eq (Get-RollbackCommandFromOutput $rInvalid17.Output)) -and ($rInvalid17.Output -match 'Rollback: not available') -and ($rInvalid17.Output -match 'missing LanClip\.exe') -and ($rInvalid17.Output -notmatch 'Rollback command:') -and (Test-Path -LiteralPath (Join-Path $instInvalid17 'LanClip.exe')) -and ($invalidBackups17.Count -eq 1)) $rInvalid17.Output

    # T18 (Phase 05-R4/R4-03): final success summary reports the FINAL marker path (not staging),
    # re-reads/verifies it + DataDir, and an actual launch without --data-dir uses the isolated data.
    Write-Host "`n=== T18 final marker path, truthful success summary, actual startup ==="
    $c18 = Join-Path $workFull 'case18'
    $inst18 = Join-Path $c18 'Programs\Install 中文 [T18]'; $data18 = Join-Path $c18 'Local\Data 中文 [T18]'; $local18 = Join-Path $c18 'LocalAppData'
    $r18 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst18, '-DataDir', $data18) -EnvOverrides @{ LOCALAPPDATA = $local18 }
    Assert 'T18 custom InstallDir/DataDir install exit 0' ($r18.Code -eq 0) $r18.Output
    $sum18 = Get-SuccessSummary $r18.Output
    $finalMarker18 = Join-Path $inst18 'lanclip-installed.flag'
    $successIndex18 = $r18.Output.LastIndexOf('LanClip installed successfully.')
    $successText18 = if ($successIndex18 -ge 0) { $r18.Output.Substring($successIndex18) } else { $r18.Output }
    Assert 'T18 summary Program/Marker paths are the final absolute install paths' (($sum18.Program -eq (Join-Path $inst18 'LanClip.exe')) -and ($sum18.Marker -eq $finalMarker18) -and (Test-Path -LiteralPath $finalMarker18 -PathType Leaf) -and (Test-Path -LiteralPath $sum18.Program -PathType Leaf)) ("program=$($sum18.Program) marker=$($sum18.Marker)")
    Assert 'T18 success summary contains no stale staging path and marker located in final dir' (($successText18 -notmatch '\.staging-') -and ($sum18.Marker.StartsWith($inst18 + '\', [StringComparison]::OrdinalIgnoreCase)) -and ($sum18.Marker -ne $null) -and ($successText18 -notmatch [regex]::Escape((Join-Path $inst18 '.staging')))) ("summary=" + $successText18)
    Assert 'T18 summary truthfully says data dir will be created on first launch (does not exist yet)' ((-not (Test-Path -LiteralPath $data18)) -and ($sum18.Data -match [regex]::Escape($data18)) -and ($sum18.Data -match 'will be created on first launch')) ("data=$($sum18.Data)")
    Assert 'T18 marker on disk points only at isolated custom DataDir' (Test-MarkerDataDir $inst18 $data18)
    if (-not (Test-MarkerDataDir $inst18 $data18)) { throw 'T18 SAFETY: marker does not point at isolated DataDir; aborting before launch.' }
    Assert 'T18 actual launch without --data-dir uses the custom DataDir' (Test-InstalledDataDirStartup $inst18 $data18 'T18')
    Assert 'T18 data dir exists after actual startup; no data folder beside exe' ((Test-Path -LiteralPath $data18 -PathType Container) -and (-not (Test-Path -LiteralPath (Join-Path $inst18 'data'))))
    Assert 'T18 final marker still valid after launch; no rollback command for first install' ((Test-MarkerDataDir $inst18 $data18) -and ($r18.Output -notmatch 'Rollback command:'))

    # T19 (Phase 05-R4/R4-04 + R1-4): concurrent directory changes after preflight / before formal
    # commit. Phase 07-R1: target writes are executed by the external fixture at explicit installer
    # pause points; the installer no longer has write-side race hooks. Non-interactive, bounded,
    # external sentinels preserved, no nesting, no false success, backup/staging locatable.
    Write-Host "`n=== T19 concurrent target changes: fixture races, ownership content check, no-overwrite moves ==="
    $c19 = Join-Path $workFull 'case19'
    $local19 = Join-Path $c19 'LocalAppData'
    $programs19 = Join-Path $c19 'Programs'
    New-Item -ItemType Directory -Force -Path $programs19 | Out-Null
    $v2build19 = Join-Path $c19 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build19 -Recurse -Force
    Set-Content -LiteralPath (Join-Path $v2build19 'v2-marker.txt') -Value 'v2' -Encoding UTF8

    # 19a) Initially MISSING install target; external content appears after preflight (fixture pause
    # before revalidation).
    foreach ($raceMode in @('normal', 'hidden', 'emptydir', 'dir')) {
        $inst = Join-Path $programs19 "RaceMissing-$raceMode"
        $data = Join-Path $c19 "Data\RaceMissing-$raceMode"
        $act19a = { Add-FixtureInstallContent -Dir $inst -Mode $raceMode }.GetNewClosure()
        $r = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $inst, '-DataDir', $data, '-BackupRoot', (Join-Path $c19 "Backups\RaceMissing-$raceMode")) -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-revalidate' = $act19a }) -FixtureDir (Join-Path $c19 "fixture-T19a-$raceMode") -TimeoutMs 45000
        $externalOk = $false
        if ($raceMode -eq 'normal') { $externalOk = (Test-Path -LiteralPath (Join-Path $inst 'external-sentinel.txt') -PathType Leaf) -and ((Get-Content -LiteralPath (Join-Path $inst 'external-sentinel.txt') -Raw) -match 'external race sentinel') }
        elseif ($raceMode -eq 'hidden') { $externalOk = (Test-Path -LiteralPath (Join-Path $inst 'external-hidden.txt') -PathType Leaf) -and (Test-TestHiddenAttribute (Join-Path $inst 'external-hidden.txt')) }
        elseif ($raceMode -eq 'emptydir') { $externalOk = (Test-Path -LiteralPath (Join-Path $inst 'external-empty-sub') -PathType Container) -and (@(Get-ChildItem -LiteralPath (Join-Path $inst 'external-empty-sub') -Force).Count -eq 0) }
        else { $externalOk = (Test-Path -LiteralPath $inst -PathType Container) -and (@(Get-ChildItem -LiteralPath $inst -Force).Count -eq 0) }
        $nested = @(Get-ChildItem -LiteralPath $inst -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.staging-*' -or $_.Name -eq 'LanClip.exe' })
        $leftovers = @(Get-ChildItem -LiteralPath $programs19 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "RaceMissing-$raceMode.rollback-*" -or $_.Name -like "RaceMissing-$raceMode.failed*" -or $_.Name -like '.*staging-*' })
        Assert "T19a install race '$raceMode' rejected (fixture pause, non-interactive) and external content preserved" (($r.PausedPoints -contains 'before-revalidate') -and (-not $r.TimedOut) -and ($r.Code -ne 0) -and $externalOk -and ($r.Output -match 'appeared after preflight') -and (-not (Test-Path -LiteralPath (Join-Path $inst 'LanClip.exe'))) -and ($nested.Count -eq 0) -and ($leftovers.Count -eq 0)) ("paused=$($r.PausedPoints -join ',') timedOut=$($r.TimedOut) code=$($r.Code) out=$($r.Output)")
    }

    # 19b) Initially EMPTY UNMARKED install dir; external content appears after preflight -> refuse.
    $instRaceEmpty = Join-Path $programs19 'RaceEmptyInitially'; New-Item -ItemType Directory -Force -Path $instRaceEmpty | Out-Null
    $act19b = { Add-FixtureInstallContent -Dir $instRaceEmpty -Mode 'normal' }.GetNewClosure()
    $r19b = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $instRaceEmpty, '-DataDir', (Join-Path $c19 'Data\RaceEmptyInitially'), '-BackupRoot', (Join-Path $c19 'Backups\RaceEmptyInitially')) -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-revalidate' = $act19b }) -FixtureDir (Join-Path $c19 'fixture-T19b') -TimeoutMs 45000
    $raceEmptyEntries = @(Get-ChildItem -LiteralPath $instRaceEmpty -Force -ErrorAction SilentlyContinue)
    Assert 'T19b initially-empty install dir changed after preflight -> refused, external file preserved, no backup' (($r19b.PausedPoints -contains 'before-revalidate') -and (-not $r19b.TimedOut) -and ($r19b.Code -ne 0) -and ($r19b.Output -match 'changed after preflight') -and ($raceEmptyEntries.Count -eq 1) -and ($raceEmptyEntries[0].Name -eq 'external-sentinel.txt') -and (@(Get-ChildItem -LiteralPath $programs19 -Force | Where-Object { $_.Name -like 'RaceEmptyInitially.*' }).Count -eq 0))

    # 19c) Initially MARKED (valid LanClip install); ownership changes (marker removed + foreign file)
    # after preflight -> refused before backup; original directory not moved/replaced.
    $instMarkedRace = Join-Path $programs19 'RaceMarkedForeign'; $dataMarkedRace = Join-Path $c19 'Data\RaceMarkedForeign'
    $r19c0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instMarkedRace, '-DataDir', $dataMarkedRace, '-BackupRoot', (Join-Path $c19 'Backups\RaceMarkedForeign')) -EnvOverrides @{ LOCALAPPDATA = $local19 }
    Set-Content -LiteralPath (Join-Path $instMarkedRace 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $act19c = { Add-FixtureInstallContent -Dir $instMarkedRace -Mode 'foreign' }.GetNewClosure()
    $r19c = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build19, '-InstallDir', $instMarkedRace, '-DataDir', $dataMarkedRace, '-BackupRoot', (Join-Path $c19 'Backups\RaceMarkedForeign')) -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-revalidate' = $act19c }) -FixtureDir (Join-Path $c19 'fixture-T19c') -TimeoutMs 45000
    Assert 'T19c marked install marker removed + foreign content after preflight -> refused, no backup, old dir preserved' (($r19c0.Code -eq 0) -and ($r19c.PausedPoints -contains 'before-revalidate') -and (-not $r19c.TimedOut) -and ($r19c.Code -ne 0) -and ($r19c.Output -match 'ownership changed after preflight') -and (Test-Path -LiteralPath (Join-Path $instMarkedRace 'external-sentinel.txt')) -and (Test-Path -LiteralPath (Join-Path $instMarkedRace 'LanClip.exe')) -and (Test-Path -LiteralPath (Join-Path $instMarkedRace 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $instMarkedRace 'v2-marker.txt'))) -and (@(Get-ChildItem -LiteralPath $programs19 -Force | Where-Object { $_.Name -like 'RaceMarkedForeign.*' }).Count -eq 0)) ("out=$($r19c.Output)")

    # 19d) Revalidation enumeration read failure -> reject, preserve old install, no backup/staging residue.
    $instRevalFail = Join-Path $programs19 'RaceRevalReadFail'; $dataRevalFail = Join-Path $c19 'Data\RaceRevalReadFail'
    $r19d0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instRevalFail, '-DataDir', $dataRevalFail, '-BackupRoot', (Join-Path $c19 'Backups\RaceRevalReadFail')) -EnvOverrides @{ LOCALAPPDATA = $local19 }
    Set-Content -LiteralPath (Join-Path $instRevalFail 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $fx19d = Join-Path $c19 'fixture-T19d'; New-Item -ItemType Directory -Force -Path $fx19d | Out-Null
    $r19d = Run-InstallerNonInteractive @('-SourceDir', $v2build19, '-InstallDir', $instRevalFail, '-DataDir', $dataRevalFail, '-BackupRoot', (Join-Path $c19 'Backups\RaceRevalReadFail')) -EnvOverrides @{ LOCALAPPDATA = $local19; LANCLIP_TEST_FAIL_REVALIDATE_ENUM = '1'; LANCLIP_TEST_FIXTURE_ROOT = $fx19d } -TimeoutMs 45000
    Assert 'T19d revalidation enumeration failure -> rejected via fixture-gated read hook, old install untouched, no backup/failed' (($r19d0.Code -eq 0) -and (-not $r19d.TimedOut) -and ($r19d.Code -ne 0) -and ($r19d.Output -match 'injected failure enumerating install directory during revalidation') -and (Test-Path -LiteralPath (Join-Path $instRevalFail 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $instRevalFail 'v2-marker.txt'))) -and (@(Get-ChildItem -LiteralPath $programs19 -Force | Where-Object { $_.Name -like 'RaceRevalReadFail.*' -or $_.Name -like '.*staging-*' }).Count -eq 0)) ("out=$($r19d.Output)")

    # 19e) Old install moved to backup, then the install path is recreated externally (fixture pause
    # after-backup): no-overwrite move fails; backup preserved+reported; external dir not overwritten.
    $instAfterBackup = Join-Path $programs19 'RaceAfterBackup'; $dataAfterBackup = Join-Path $c19 'Data\RaceAfterBackup'
    $r19e0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $instAfterBackup, '-DataDir', $dataAfterBackup, '-BackupRoot', (Join-Path $c19 'Backups\RaceAfterBackup')) -EnvOverrides @{ LOCALAPPDATA = $local19 }
    Set-Content -LiteralPath (Join-Path $instAfterBackup 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $act19e = { New-Item -ItemType Directory -Force -Path $instAfterBackup | Out-Null; Set-Content -LiteralPath (Join-Path $instAfterBackup 'external-sentinel.txt') -Value 'path recreated before app commit' -Encoding UTF8 }.GetNewClosure()
    $r19e = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build19, '-InstallDir', $instAfterBackup, '-DataDir', $dataAfterBackup, '-BackupRoot', (Join-Path $c19 'Backups\RaceAfterBackup')) -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'after-backup' = $act19e }) -FixtureDir (Join-Path $c19 'fixture-T19e') -TimeoutMs 45000
    $norm19e = ($r19e.Output -replace "\r?\n", '')
    $backupMatch19e = [regex]::Match($norm19e, 'Previous backup \(if any\): (C:\\[^\r\n]+?\.rollback-\d{8}-\d{6}-[0-9a-f]{6})')
    $reportedBackup19e = if ($backupMatch19e.Success) { $backupMatch19e.Groups[1].Value.Trim() } else { '' }
    $backupOk19e = ($reportedBackup19e.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $reportedBackup19e 'LanClip.exe') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $reportedBackup19e 'v1-marker.txt')) -and ($reportedBackup19e.StartsWith($programs19 + '\', [StringComparison]::OrdinalIgnoreCase))
    $externalOnly19e = @(Get-ChildItem -LiteralPath $instAfterBackup -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    Assert 'T19e install path recreated after backup -> refused, backup preserved+reported, external dir not overwritten/nested' (($r19e0.Code -eq 0) -and ($r19e.PausedPoints -contains 'after-backup') -and (-not $r19e.TimedOut) -and ($r19e.Code -ne 0) -and ($r19e.Output -match 'InstallDir exists immediately before program commit') -and $backupOk19e -and ($externalOnly19e.Count -eq 1) -and ($externalOnly19e[0] -eq 'external-sentinel.txt') -and (-not (Test-Path -LiteralPath (Join-Path $instAfterBackup 'LanClip.exe'))) -and (-not (Test-Path -LiteralPath (Join-Path $instAfterBackup 'v2-marker.txt'))) -and (@(Get-ChildItem -LiteralPath $programs19 -Force | Where-Object { $_.Name -like 'RaceAfterBackup.failed-*' -or $_.Name -like '.*staging-*' }).Count -eq 0)) ("backup=$reportedBackup19e external=$($externalOnly19e -join ',') out=$($r19e.Output)")

    # 19f) Initially missing install target recreated just before the app move (fixture pause).
    $instBeforeMove = Join-Path $programs19 'RaceBeforeAppMove'; $dataBeforeMove = Join-Path $c19 'Data\RaceBeforeAppMove'
    $act19f = { New-Item -ItemType Directory -Force -Path $instBeforeMove | Out-Null; Set-Content -LiteralPath (Join-Path $instBeforeMove 'external-sentinel.txt') -Value 'path recreated before app commit from missing state' -Encoding UTF8 }.GetNewClosure()
    $r19f = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build19, '-InstallDir', $instBeforeMove, '-DataDir', $dataBeforeMove, '-BackupRoot', (Join-Path $c19 'Backups\RaceBeforeAppMove')) -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-app-move' = $act19f }) -FixtureDir (Join-Path $c19 'fixture-T19f') -TimeoutMs 45000
    $external19f = @(Get-ChildItem -LiteralPath $instBeforeMove -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    Assert 'T19f missing install target recreated before app move -> refused, external dir preserved, no backup/nesting' (($r19f.PausedPoints -contains 'before-app-move') -and (-not $r19f.TimedOut) -and ($r19f.Code -ne 0) -and ($r19f.Output -match 'InstallDir exists immediately before program commit') -and ($external19f.Count -eq 1) -and ($external19f[0] -eq 'external-sentinel.txt') -and (-not (Test-Path -LiteralPath (Join-Path $instBeforeMove 'LanClip.exe'))) -and (@(Get-ChildItem -LiteralPath $programs19 -Force | Where-Object { $_.Name -like 'RaceBeforeAppMove.*' -or $_.Name -like '.*staging-*' }).Count -eq 0)) ("out=$($r19f.Output)")

    # 19g) Data empty-dir handling: target is recreated externally after empty-dir removal (pause
    # after-empty-data) -> no-overwrite data move fails; external preserved; app rolled back; staging locatable.
    $instDataAfterEmpty = Join-Path $programs19 'RaceDataAfterEmpty'; $dataAfterEmpty19 = Join-Path $c19 'Data\RaceDataAfterEmpty'; $legacyAfterEmpty = Join-Path $c19 'Legacy\RaceDataAfterEmpty'
    New-Item -ItemType Directory -Force -Path $dataAfterEmpty19 | Out-Null
    New-SyntheticData $legacyAfterEmpty; $legacyMan19 = @(New-Manifest $legacyAfterEmpty)
    $act19g = { New-Item -ItemType Directory -Force -Path $dataAfterEmpty19 | Out-Null; Set-Content -LiteralPath (Join-Path $dataAfterEmpty19 'external-data-sentinel.txt') -Value 'data target recreated after empty-dir handling' -Encoding UTF8 }.GetNewClosure()
    $r19g = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $instDataAfterEmpty, '-DataDir', $dataAfterEmpty19, '-LegacyDataDir', $legacyAfterEmpty, '-BackupRoot', (Join-Path $c19 'Backups\RaceDataAfterEmpty'), '-MigrateData') -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'after-empty-data' = $act19g }) -FixtureDir (Join-Path $c19 'fixture-T19g') -TimeoutMs 60000
    $target19g = @(Get-ChildItem -LiteralPath $dataAfterEmpty19 -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    $stageMatch19g = [regex]::Match($r19g.Output, 'Data staging copy preserved at: (.+?)(?= New program copy preserved at:| Old install| Legacy data|\r?\n|$)')
    $stagePath19g = if ($stageMatch19g.Success) { $stageMatch19g.Groups[1].Value.Trim() } else { '' }
    $stageValid19g = ($stagePath19g.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $stagePath19g 'history.json') -PathType Leaf) -and ((Compare-Object $legacyMan19 (New-Manifest $stagePath19g)).Count -eq 0)
    Assert 'T19g data target recreated after empty-dir handling -> refused, external data preserved, app rolled back, staging locatable' (($r19g.PausedPoints -contains 'after-empty-data') -and (-not $r19g.TimedOut) -and ($r19g.Code -ne 0) -and ($r19g.Output -match 'DataDir exists immediately before data commit') -and (-not ($r19g.Output -match 'LanClip installed successfully')) -and ($target19g.Count -eq 1) -and ($target19g[0] -eq 'external-data-sentinel.txt') -and (Test-Path -LiteralPath (Join-Path $dataAfterEmpty19 'external-data-sentinel.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $dataAfterEmpty19 'history.json'))) -and $stageValid19g -and (-not (Test-Path -LiteralPath $instDataAfterEmpty)) -and ((Compare-Object $legacyMan19 (New-Manifest $legacyAfterEmpty)).Count -eq 0) -and (@(Get-ChildItem -LiteralPath $dataAfterEmpty19 -Recurse -Force | Where-Object { $_.Name -like '*.staging-*' }).Count -eq 0)) ("external=$($target19g -join ',') stage=$stagePath19g out=$($r19g.Output)")

    # 19h) Data target was originally nonexistent and appears with external content before data
    # commit (pause before-data-commit) -> must NOT delete/quarantine external dir; app rolled back; staging locatable.
    $instDataAppeared = Join-Path $programs19 'RaceDataAppeared'; $dataAppeared19 = Join-Path $c19 'Data\RaceDataAppeared'; $legacyAppeared19 = Join-Path $c19 'Legacy\RaceDataAppeared'
    New-SyntheticData $legacyAppeared19; $legacyMan19h = @(New-Manifest $legacyAppeared19)
    $act19h = { Add-FixtureDataContent -Dir $dataAppeared19 -Mode 'normal' }.GetNewClosure()
    $r19h = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $instDataAppeared, '-DataDir', $dataAppeared19, '-LegacyDataDir', $legacyAppeared19, '-BackupRoot', (Join-Path $c19 'Backups\RaceDataAppeared'), '-MigrateData') -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-data-commit' = $act19h }) -FixtureDir (Join-Path $c19 'fixture-T19h') -TimeoutMs 60000
    $target19h = @(Get-ChildItem -LiteralPath $dataAppeared19 -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    $stageMatch19h = [regex]::Match($r19h.Output, 'Data staging copy preserved at: (.+?)(?= New program copy preserved at:| Old install| Legacy data|\r?\n|$)')
    $stagePath19h = if ($stageMatch19h.Success) { $stageMatch19h.Groups[1].Value.Trim() } else { '' }
    $stageValid19h = ($stagePath19h.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $stagePath19h 'history.json') -PathType Leaf)
    Assert 'T19h originally-missing data target appeared with external content -> refused, external data preserved (not deleted), app rolled back, staging locatable' (($r19h.PausedPoints -contains 'before-data-commit') -and (-not $r19h.TimedOut) -and ($r19h.Code -ne 0) -and ($r19h.Output -match 'DataDir appeared after preflight') -and (-not ($r19h.Output -match 'LanClip installed successfully')) -and ($target19h.Count -eq 1) -and ($target19h[0] -eq 'external-data-sentinel.txt') -and (-not (Test-Path -LiteralPath (Join-Path $dataAppeared19 'history.json'))) -and $stageValid19h -and (-not (Test-Path -LiteralPath $instDataAppeared)) -and ((Compare-Object $legacyMan19h (New-Manifest $legacyAppeared19)).Count -eq 0) -and (@(Get-ChildItem -LiteralPath $dataAppeared19 -Recurse -Force | Where-Object { $_.Name -like '*.staging-*' }).Count -eq 0)) ("external=$($target19h -join ',') stage=$stagePath19h out=$($r19h.Output)")

    # 19i) Existing empty data target gets external content after preflight (fixture pause before
    # data commit): refuse, preserve external content, never delete; app rolled back; staging locatable.
    foreach ($dataRaceMode in @('normal', 'hidden', 'emptydir')) {
        $instDataRace = Join-Path $programs19 "RaceDataExisting-$dataRaceMode"; $dataDataRace = Join-Path $c19 "Data\RaceDataExisting-$dataRaceMode"; $legacyDataRace = Join-Path $c19 "Legacy\RaceDataExisting-$dataRaceMode"
        New-Item -ItemType Directory -Force -Path $dataDataRace | Out-Null
        New-SyntheticData $legacyDataRace
        $act19i = { Add-FixtureDataContent -Dir $dataDataRace -Mode $dataRaceMode }.GetNewClosure()
        $r = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $instDataRace, '-DataDir', $dataDataRace, '-LegacyDataDir', $legacyDataRace, '-BackupRoot', (Join-Path $c19 "Backups\RaceDataExisting-$dataRaceMode"), '-MigrateData') -EnvOverrides @{ LOCALAPPDATA = $local19 } -Actions ([ordered]@{ 'before-data-commit' = $act19i }) -FixtureDir (Join-Path $c19 "fixture-T19i-$dataRaceMode") -TimeoutMs 60000
        $preserved = $false
        if ($dataRaceMode -eq 'normal') { $preserved = (Test-Path -LiteralPath (Join-Path $dataDataRace 'external-data-sentinel.txt') -PathType Leaf) }
        elseif ($dataRaceMode -eq 'hidden') { $preserved = (Test-Path -LiteralPath (Join-Path $dataDataRace 'external-data-hidden.txt') -PathType Leaf) -and (Test-TestHiddenAttribute (Join-Path $dataDataRace 'external-data-hidden.txt')) }
        else { $preserved = (Test-Path -LiteralPath (Join-Path $dataDataRace 'external-empty-sub') -PathType Container) }
        $nestedData = @(Get-ChildItem -LiteralPath $dataDataRace -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.staging-*' -or $_.Name -eq 'history.json' })
        $stageMatch = [regex]::Match($r.Output, 'Data staging copy preserved at: (.+?)(?= New program copy preserved at:| Old install| Legacy data|\r?\n|$)')
        $stagePath = if ($stageMatch.Success) { $stageMatch.Groups[1].Value.Trim() } else { '' }
        Assert "T19i existing empty data target changed ($dataRaceMode) -> refused, external data preserved, app rolled back, staging locatable" (($r.PausedPoints -contains 'before-data-commit') -and (-not $r.TimedOut) -and ($r.Code -ne 0) -and ($r.Output -match 'Target data became non-empty during migration') -and (-not ($r.Output -match 'LanClip installed successfully')) -and $preserved -and ($nestedData.Count -eq 0) -and ($stagePath.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $stagePath 'history.json') -PathType Leaf) -and (-not (Test-Path -LiteralPath $instDataRace))) ("preserved=$preserved stage=$stagePath out=$($r.Output)")
    }

    # ==== T20 (Phase 07-R1): ownership = verified marker content, not mere marker existence ====
    Write-Host "`n=== T20 marker content revalidation, damaged/unreadable marker, legacy marker, stale env hooks ==="
    $c20 = Join-Path $workFull 'case20'; $local20 = Join-Path $c20 'LocalAppData'; $programs20 = Join-Path $c20 'Programs'; New-Item -ItemType Directory -Force -Path $programs20 | Out-Null
    $inst20 = Join-Path $programs20 'LanClip20'; $data20 = Join-Path $c20 'Local\LanClip\data20'; $backup20 = Join-Path $c20 'Backups\LanClip20'
    $v2build20 = Join-Path $c20 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build20 -Recurse -Force; Set-Content -LiteralPath (Join-Path $v2build20 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r20init = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst20, '-DataDir', $data20, '-BackupRoot', $backup20) -EnvOverrides @{ LOCALAPPDATA = $local20 }
    Assert 'T20 setup V1 install exit 0' ($r20init.Code -eq 0) $r20init.Output
    Set-Content -LiteralPath (Join-Path $inst20 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $marker20 = Join-Path $inst20 'lanclip-installed.flag'
    $v1MarkerHash20 = (Get-FileHash -LiteralPath $marker20 -Algorithm SHA256).Hash

    # 20a) A VALID marker is replaced by ANOTHER VALID marker (A -> B, different data-dir) after preflight.
    $dataB20 = Join-Path $c20 'Local\LanClip\dataB20'
    $markerBText20 = "format=2`ninstalled-at=20261219-120000`nsource=external-B`ndata-dir=$dataB20`n"
    $expB20 = Join-Path $c20 'expected-marker-B.flag'; [IO.File]::WriteAllText($expB20, $markerBText20, (New-Object System.Text.UTF8Encoding($false)))
    $expBHash20 = (Get-FileHash -LiteralPath $expB20 -Algorithm SHA256).Hash
    $act20a = { [IO.File]::WriteAllText($marker20, $markerBText20, (New-Object System.Text.UTF8Encoding($false))) }.GetNewClosure()
    $r20a = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build20, '-InstallDir', $inst20, '-DataDir', $data20, '-BackupRoot', $backup20) -EnvOverrides @{ LOCALAPPDATA = $local20 } -Actions ([ordered]@{ 'before-revalidate' = $act20a }) -FixtureDir (Join-Path $c20 'fixture-T20a') -TimeoutMs 45000
    $afterMarkerHash20a = (Get-FileHash -LiteralPath $marker20 -Algorithm SHA256).Hash
    $siblings20a = @(Get-ChildItem -LiteralPath $programs20 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20.rollback-*' -or $_.Name -like 'LanClip20.failed-*' -or $_.Name -like '.*staging-*' })
    Assert 'T20a valid marker A replaced by valid marker B after preflight -> refused by marker content check, B preserved, old files intact, no backup/staging' (($r20a.PausedPoints -contains 'before-revalidate') -and (-not $r20a.TimedOut) -and ($r20a.Code -ne 0) -and ($r20a.Output -match 'installed marker content changed') -and ($afterMarkerHash20a -eq $expBHash20) -and ($afterMarkerHash20a -ne $v1MarkerHash20) -and (Test-Path -LiteralPath (Join-Path $inst20 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst20 'v2-marker.txt'))) -and ($siblings20a.Count -eq 0) -and (-not (Test-Path -LiteralPath $dataB20)) -and (-not (Test-Path -LiteralPath (Join-Path $inst20 'external-sentinel.txt')))) ("paused=$($r20a.PausedPoints -join ',') out=$($r20a.Output)")

    # 20b) Marker content becomes malformed after preflight -> ownership cannot be verified, target preserved.
    $damagedText20 = "format=2`nthis is not key value`ndata-dir=$data20`n"
    $expDmg20 = Join-Path $c20 'expected-damaged.flag'; [IO.File]::WriteAllText($expDmg20, $damagedText20, (New-Object System.Text.UTF8Encoding($false)))
    $expDmgHash20 = (Get-FileHash -LiteralPath $expDmg20 -Algorithm SHA256).Hash
    $act20b = { [IO.File]::WriteAllText($marker20, $damagedText20, (New-Object System.Text.UTF8Encoding($false))) }.GetNewClosure()
    $r20b = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build20, '-InstallDir', $inst20, '-DataDir', $data20, '-BackupRoot', $backup20) -EnvOverrides @{ LOCALAPPDATA = $local20 } -Actions ([ordered]@{ 'before-revalidate' = $act20b }) -FixtureDir (Join-Path $c20 'fixture-T20b') -TimeoutMs 45000
    Assert 'T20b marker content damaged after preflight -> ownership revalidation refused, damaged marker preserved, no backup/staging' (($r20b.PausedPoints -contains 'before-revalidate') -and (-not $r20b.TimedOut) -and ($r20b.Code -ne 0) -and ($r20b.Output -match 'could not be revalidated') -and ($r20b.Output -match 'Malformed installed marker') -and ((Get-FileHash -LiteralPath $marker20 -Algorithm SHA256).Hash -eq $expDmgHash20) -and (Test-Path -LiteralPath (Join-Path $inst20 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst20 'v2-marker.txt'))) -and (@(Get-ChildItem -LiteralPath $programs20 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20.rollback-*' -or $_.Name -like 'LanClip20.failed-*' -or $_.Name -like '.*staging-*' }).Count -eq 0)) ("paused=$($r20b.PausedPoints -join ',') out=$($r20b.Output)")

    # 20c) Marker is locked unreadable (exclusive handle held by fixture) -> revalidation refuses, target preserved.
    # Restore the valid marker first (T20b intentionally left a damaged marker; preflight would fail before the pause).
    [IO.File]::WriteAllText($marker20, "format=2`ninstalled-at=20261219-110000`nsource=original-A`ndata-dir=$data20`n", (New-Object System.Text.UTF8Encoding($false)))
    $expectedBeforeC = (Get-FileHash -LiteralPath $marker20 -Algorithm SHA256).Hash
    $lockHolder20 = @{}
    $act20c = { $lockHolder20['fs'] = [IO.File]::Open($marker20, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None) }.GetNewClosure()
    try {
        $r20c = Run-InstallerWithFixture -Arguments @('-SourceDir', $v2build20, '-InstallDir', $inst20, '-DataDir', $data20, '-BackupRoot', $backup20) -EnvOverrides @{ LOCALAPPDATA = $local20 } -Actions ([ordered]@{ 'before-revalidate' = $act20c }) -FixtureDir (Join-Path $c20 'fixture-T20c') -TimeoutMs 45000
    }
    finally {
        if ($lockHolder20.ContainsKey('fs') -and $lockHolder20['fs']) { $lockHolder20['fs'].Dispose(); $lockHolder20.Remove('fs') }
    }
    Assert 'T20c marker unreadable (exclusive lock) after preflight -> ownership revalidation refused, marker+old files preserved, no backup/staging' (($r20c.PausedPoints -contains 'before-revalidate') -and (-not $r20c.TimedOut) -and ($r20c.Code -ne 0) -and ($r20c.Output -match 'could not be revalidated') -and ($r20c.Output -match 'Cannot read installed marker') -and ((Get-FileHash -LiteralPath $marker20 -Algorithm SHA256).Hash -eq $expectedBeforeC) -and (Test-Path -LiteralPath (Join-Path $inst20 'v1-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst20 'v2-marker.txt'))) -and (@(Get-ChildItem -LiteralPath $programs20 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20.rollback-*' -or $_.Name -like 'LanClip20.failed-*' -or $_.Name -like '.*staging-*' }).Count -eq 0)) ("paused=$($r20c.PausedPoints -join ',') out=$($r20c.Output)")

    # 20d) Positive control: unchanged valid marker (restore original A bytes) upgrades normally.
    [IO.File]::WriteAllText($marker20, "format=2`ninstalled-at=20261219-110000`nsource=original-A`ndata-dir=$data20`n", (New-Object System.Text.UTF8Encoding($false)))
    $r20d = Run-Installer @('-SourceDir', $v2build20, '-InstallDir', $inst20, '-DataDir', $data20, '-BackupRoot', $backup20) -EnvOverrides @{ LOCALAPPDATA = $local20 }
    Assert 'T20d unchanged valid old marker upgrades normally (V2 active, backup created, no false refusal)' (($r20d.Code -eq 0) -and (Test-Path -LiteralPath (Join-Path $inst20 'v2-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst20 'v1-marker.txt'))) -and (Test-MarkerDataDir $inst20 $data20) -and (@(Get-ChildItem -LiteralPath $programs20 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20.rollback-*' }).Count -eq 1)) $r20d.Output

    # 20e) Legacy valid marker (installed-at/source only, no format/data-dir; Status=Legacy) is compatible.
    $inst20e = Join-Path $programs20 'LanClip20Legacy'; $data20e = Join-Path $c20 'Local\LanClip\data20e'; $backup20e = Join-Path $c20 'Backups\LanClip20e'
    New-Item -ItemType Directory -Force -Path $inst20e | Out-Null
    Copy-Item -LiteralPath (Join-Path $sourceFull 'LanClip.exe') -Destination (Join-Path $inst20e 'LanClip.exe') -Force
    [IO.File]::WriteAllText((Join-Path $inst20e 'lanclip-installed.flag'), "installed-at=20261217-000000`nsource=legacy-install`n", (New-Object System.Text.UTF8Encoding($false)))
    Set-Content -LiteralPath (Join-Path $inst20e 'legacy-old.txt') -Value 'legacy old' -Encoding UTF8
    $r20e = Run-Installer @('-SourceDir', $v2build20, '-InstallDir', $inst20e, '-DataDir', $data20e, '-BackupRoot', $backup20e) -EnvOverrides @{ LOCALAPPDATA = $local20 }
    $legacyBackups = @(Get-ChildItem -LiteralPath $programs20 -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20Legacy.rollback-*' })
    Assert 'T20e valid legacy marker accepted, upgraded to format=2/data-dir, old legacy backup kept' (($r20e.Code -eq 0) -and (Test-MarkerDataDir $inst20e $data20e) -and (Test-Path -LiteralPath (Join-Path $inst20e 'v2-marker.txt')) -and ($legacyBackups.Count -eq 1) -and (Test-Path -LiteralPath (Join-Path $legacyBackups[0].FullName 'legacy-old.txt')) -and (Test-Path -LiteralPath (Join-Path $legacyBackups[0].FullName 'lanclip-installed.flag'))) $r20e.Output

    # 20f) Stale/inherited test-hook env vars WITHOUT LANCLIP_TEST_FIXTURE_ROOT must not affect a normal install.
    $inst20f = Join-Path $programs20 'LanClip20StaleEnv'; $data20f = Join-Path $c20 'Local\LanClip\data20f'; $backup20f = Join-Path $c20 'Backups\LanClip20f'
    $r20f0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst20f, '-DataDir', $data20f, '-BackupRoot', $backup20f) -EnvOverrides @{ LOCALAPPDATA = $local20 }
    $staleEnv20 = @{
        LOCALAPPDATA = $local20
        LANCLIP_TEST_RACE_INSTALL = 'foreign'; LANCLIP_TEST_RACE_AFTER_BACKUP = '1'; LANCLIP_TEST_RACE_AFTER_EMPTY_INSTALL = '1'; LANCLIP_TEST_RACE_BEFORE_APP_MOVE = '1'
        LANCLIP_TEST_RACE_DATA_TARGET = 'normal'; LANCLIP_TEST_RACE_DATA_AFTER_EMPTY = '1'; LANCLIP_TEST_RACE_DATA_WRITE = '1'
        LANCLIP_TEST_FAIL_AFTER_APP_COMMIT = '1'; LANCLIP_TEST_FAIL_AFTER_DATA_MOVE = '1'; LANCLIP_TEST_FAIL_REVALIDATE_ENUM = '1'; LANCLIP_TEST_FAIL_INSTALL_ENUM = '1'; LANCLIP_TEST_FAIL_DATA_ENUM = '1'
    }
    $r20f = Run-Installer @('-SourceDir', $v2build20, '-InstallDir', $inst20f, '-DataDir', $data20f, '-BackupRoot', $backup20f) -EnvOverrides $staleEnv20
    $staleExtras20 = @(Get-ChildItem -LiteralPath $inst20f -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'external-|concurrent-write|external-data' })
    Assert 'T20f stale test env without fixture root does not alter or fail a normal upgrade (marker intact, V2 active, no external sentinels/backup tampering)' (($r20f0.Code -eq 0) -and ($r20f.Code -eq 0) -and (Test-Path -LiteralPath (Join-Path $inst20f 'v2-marker.txt')) -and (-not (Test-Path -LiteralPath (Join-Path $inst20f 'v1-marker.txt'))) -and (Test-MarkerDataDir $inst20f $data20f) -and ($staleExtras20.Count -eq 0) -and (@(Get-ChildItem -LiteralPath $programs20 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'LanClip20StaleEnv.rollback-*' }).Count -eq 1)) ("setup=$($r20f0.Code) run=$($r20f.Code) out=$($r20f.Output) extras=$($staleExtras20.Count)")

    # ==== T21 (Phase 07-R1): rollback destination recreated / restore fails, report real trees, never nest ====
    Write-Host "`n=== T21 rollback destination recreated / restore failure: accurate paths, no overwrite/nesting ==="
    $c21 = Join-Path $workFull 'case21'; $local21 = Join-Path $c21 'LocalAppData'; $programs21 = Join-Path $c21 'Programs'; New-Item -ItemType Directory -Force -Path $programs21 | Out-Null
    $inst21 = Join-Path $programs21 'LanClip21'; $data21 = Join-Path $c21 'Local\LanClip\data21'; $backup21 = Join-Path $c21 'Backups'
    $v2build21 = Join-Path $c21 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build21 -Recurse -Force; Set-Content -LiteralPath (Join-Path $v2build21 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r21a0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst21, '-DataDir', $data21, '-BackupRoot', $backup21) -EnvOverrides @{ LOCALAPPDATA = $local21 }
    Set-Content -LiteralPath (Join-Path $inst21 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $r21a1 = Run-Installer @('-SourceDir', $v2build21, '-InstallDir', $inst21, '-DataDir', $data21, '-BackupRoot', $backup21) -EnvOverrides @{ LOCALAPPDATA = $local21 }
    Assert 'T21 V1->V2 setup for rollback failure tests' (($r21a0.Code -eq 0) -and ($r21a1.Code -eq 0) -and (Test-Path -LiteralPath (Join-Path $inst21 'v2-marker.txt'))) $r21a1.Output
    $act21a = { New-Item -ItemType Directory -Force -Path $inst21 | Out-Null; Set-Content -LiteralPath (Join-Path $inst21 'external-sentinel.txt') -Value 'rollback target recreated as dir' -Encoding UTF8 }.GetNewClosure()
    $r21a = Run-InstallerWithFixture -Arguments @('-Rollback', '-InstallDir', $inst21, '-BackupRoot', $backup21) -Actions ([ordered]@{ 'rollback-after-current-moved' = $act21a }) -FixtureDir (Join-Path $c21 'fixture-T21a') -TimeoutMs 45000
    $norm21a = ($r21a.Output -replace "\r?\n", '')
    $mMoved21a = [regex]::Match($norm21a, 'moved current install tree: (C:\\[^;]+?\.failed-\d{8}-\d{6}-[0-9a-f]{6})')
    $mBackup21a = [regex]::Match($norm21a, 'backup tree: (C:\\[^;]+?\.rollback-\d{8}-\d{6}-[0-9a-f]{6})')
    $pMoved21a = if ($mMoved21a.Success) { $mMoved21a.Groups[1].Value.Trim() } else { '' }
    $pBackup21a = if ($mBackup21a.Success) { $mBackup21a.Groups[1].Value.Trim() } else { '' }
    $destOnly21a = @(Get-ChildItem -LiteralPath $inst21 -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
    $nested21a = @(Get-ChildItem -LiteralPath $inst21 -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'LanClip.exe' -or $_.Name -like '*.rollback-*' -or $_.Name -like '*.failed-*' -or $_.Name -like '*.staging-*' })
    Assert 'T21a rollback destination recreated as dir after current moved -> refused, backup+current trees preserved and reported at real locations, external dir not nested/overwritten' (($r21a.PausedPoints -contains 'rollback-after-current-moved') -and (-not $r21a.TimedOut) -and ($r21a.Code -ne 0) -and ($r21a.Output -match 'Rollback failed to restore backup') -and ($r21a.Output -match 'NOT overwritten, nested or deleted') -and ($pMoved21a.Length -gt 0) -and ($pBackup21a.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $pMoved21a 'LanClip.exe') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $pMoved21a 'v2-marker.txt') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $pBackup21a 'LanClip.exe') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $pBackup21a 'v1-marker.txt') -PathType Leaf) -and ($destOnly21a.Count -eq 1) -and ($destOnly21a[0] -eq 'external-sentinel.txt') -and ($nested21a.Count -eq 0) -and (-not (Test-Path -LiteralPath (Join-Path $inst21 'LanClip.exe')))) ("paused=$($r21a.PausedPoints -join ',') moved=$pMoved21a backup=$pBackup21a dest=$($destOnly21a -join ',') out=$($r21a.Output)")

    # 21b) Rollback destination is recreated as a FILE by the fixture -> restore fails; file preserved, trees reported.
    $c21b = Join-Path $workFull 'case21b'; $local21b = Join-Path $c21b 'LocalAppData'; $programs21b = Join-Path $c21b 'Programs'; New-Item -ItemType Directory -Force -Path $programs21b | Out-Null
    $inst21b = Join-Path $programs21b 'LanClip21b'; $data21b = Join-Path $c21b 'Local\LanClip\data21b'; $backup21b = Join-Path $c21b 'Backups'
    $v2build21b = Join-Path $c21b 'build-v2'; Copy-Item -LiteralPath $sourceFull -Destination $v2build21b -Recurse -Force; Set-Content -LiteralPath (Join-Path $v2build21b 'v2-marker.txt') -Value 'v2' -Encoding UTF8
    $r21b0 = Run-Installer @('-SourceDir', $sourceFull, '-InstallDir', $inst21b, '-DataDir', $data21b, '-BackupRoot', $backup21b) -EnvOverrides @{ LOCALAPPDATA = $local21b }
    Set-Content -LiteralPath (Join-Path $inst21b 'v1-marker.txt') -Value 'v1' -Encoding UTF8
    $r21b1 = Run-Installer @('-SourceDir', $v2build21b, '-InstallDir', $inst21b, '-DataDir', $data21b, '-BackupRoot', $backup21b) -EnvOverrides @{ LOCALAPPDATA = $local21b }
    $act21b = { [IO.File]::WriteAllText($inst21b, 'external rollback file', (New-Object System.Text.UTF8Encoding($false))) }.GetNewClosure()
    $r21b = Run-InstallerWithFixture -Arguments @('-Rollback', '-InstallDir', $inst21b, '-BackupRoot', $backup21b) -Actions ([ordered]@{ 'rollback-after-current-moved' = $act21b }) -FixtureDir (Join-Path $c21b 'fixture-T21b') -TimeoutMs 45000
    $norm21b = ($r21b.Output -replace "\r?\n", '')
    $mMoved21b = [regex]::Match($norm21b, 'moved current install tree: (C:\\[^;]+?\.failed-\d{8}-\d{6}-[0-9a-f]{6})')
    $mBackup21b = [regex]::Match($norm21b, 'backup tree: (C:\\[^;]+?\.rollback-\d{8}-\d{6}-[0-9a-f]{6})')
    $pMoved21b = if ($mMoved21b.Success) { $mMoved21b.Groups[1].Value.Trim() } else { '' }
    $pBackup21b = if ($mBackup21b.Success) { $mBackup21b.Groups[1].Value.Trim() } else { '' }
    Assert 'T21b rollback destination recreated as file -> restore fails, file preserved, moved current+backup trees reported and present' (($r21b0.Code -eq 0) -and ($r21b1.Code -eq 0) -and ($r21b.PausedPoints -contains 'rollback-after-current-moved') -and (-not $r21b.TimedOut) -and ($r21b.Code -ne 0) -and ($r21b.Output -match 'Rollback failed to restore backup') -and ($r21b.Output -match 'present as file') -and ((Test-Path -LiteralPath $inst21b -PathType Leaf) -and ((Get-Content -LiteralPath $inst21b -Raw) -eq 'external rollback file')) -and ($pMoved21b.Length -gt 0) -and ($pBackup21b.Length -gt 0) -and (Test-Path -LiteralPath (Join-Path $pMoved21b 'v2-marker.txt') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $pBackup21b 'v1-marker.txt') -PathType Leaf)) ("moved=$pMoved21b backup=$pBackup21b out=$($r21b.Output)")

    # ==== T22 (Phase 07-R1): actual child runtime evidence for Windows PowerShell 5.1 AND PowerShell 7 ====
    Write-Host "`n=== T22 actual installer child runtime: PS 5.1 and pwsh 7 ==="
    $c22 = Join-Path $workFull 'case22'; $local22 = Join-Path $c22 'LocalAppData'; New-Item -ItemType Directory -Force -Path $c22 | Out-Null
    $pwshExe22 = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    Assert 'T22 pwsh 7 executable is available for an actual child-process run' ($null -ne $pwshExe22 -and $pwshExe22.Length -gt 0) ('pwsh=' + $pwshExe22)
    $r22ps5 = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c22 'Programs\LanClip-PS5'), '-DataDir', (Join-Path $c22 'Local\Data-PS5'), '-BackupRoot', (Join-Path $c22 'Backups\PS5')) -EnvOverrides @{ LOCALAPPDATA = $local22 } -FixtureDir (Join-Path $c22 'fixture-PS5') -PowerShellExe 'powershell.exe' -TimeoutMs 45000
    $rt22ps5 = [regex]::Match($r22ps5.Output, 'Runtime: PowerShell [^\r\n]+').Value
    Assert 'T22a actual child Windows PowerShell 5.1: exit 0, runtime reported by child, install succeeded' (($r22ps5.Code -eq 0) -and ($r22ps5.Output -match 'Runtime: PowerShell 5\.1') -and (Test-MarkerDataDir (Join-Path $c22 'Programs\LanClip-PS5') (Join-Path $c22 'Local\Data-PS5')) -and (-not $r22ps5.TimedOut)) ("exit=$($r22ps5.Code) [$rt22ps5] out=$($r22ps5.Output)")
    if ($pwshExe22) {
        $r22ps7 = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', (Join-Path $c22 'Programs\LanClip-PS7'), '-DataDir', (Join-Path $c22 'Local\Data-PS7'), '-BackupRoot', (Join-Path $c22 'Backups\PS7')) -EnvOverrides @{ LOCALAPPDATA = $local22 } -FixtureDir (Join-Path $c22 'fixture-PS7') -PowerShellExe $pwshExe22 -TimeoutMs 45000
        $rt22ps7 = [regex]::Match($r22ps7.Output, 'Runtime: PowerShell [^\r\n]+').Value
        Assert 'T22b actual child PowerShell 7 (pwsh): exit 0, runtime reported by child, install succeeded' (($r22ps7.Code -eq 0) -and ($r22ps7.Output -match 'Runtime: PowerShell 7\.') -and (Test-MarkerDataDir (Join-Path $c22 'Programs\LanClip-PS7') (Join-Path $c22 'Local\Data-PS7')) -and (-not $r22ps7.TimedOut)) ("exit=$($r22ps7.Code) [$rt22ps7] out=$($r22ps7.Output)")
    }
    else {
        Assert 'T22b actual child PowerShell 7 (pwsh): NOT TESTED (pwsh not found)' $false
    }
    # T22c/d: actual child failure path (malformed marker) under PS 5.1 and PS 7 -> nonzero exit + runtime reported.
    $inst22bad5 = Join-Path $c22 'Programs\LanClip-Bad-PS5'; New-Item -ItemType Directory -Force -Path $inst22bad5 | Out-Null
    Set-Content -LiteralPath (Join-Path $inst22bad5 'lanclip-installed.flag') -Value "format=2`nthis is broken`ndata-dir=C:\ShouldNotBeUsed`n" -Encoding UTF8
    $r22bad5 = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $inst22bad5, '-BackupRoot', (Join-Path $c22 'Backups\BadPS5')) -EnvOverrides @{ LOCALAPPDATA = $local22 } -FixtureDir (Join-Path $c22 'fixture-BadPS5') -PowerShellExe 'powershell.exe' -TimeoutMs 45000
    Assert 'T22c actual child PS 5.1 failure path (malformed marker): nonzero exit, runtime+error reported, target preserved' (($r22bad5.Code -ne 0) -and ($r22bad5.Output -match 'Runtime: PowerShell 5\.1') -and ($r22bad5.Output -match 'Malformed installed marker|Cannot verify installed marker') -and (Test-Path -LiteralPath (Join-Path $inst22bad5 'lanclip-installed.flag') -PathType Leaf) -and (-not (Test-Path -LiteralPath (Join-Path $inst22bad5 'LanClip.exe'))) -and (-not $r22bad5.TimedOut)) ("exit=$($r22bad5.Code) out=$($r22bad5.Output)")
    if ($pwshExe22) {
        $inst22bad7 = Join-Path $c22 'Programs\LanClip-Bad-PS7'; New-Item -ItemType Directory -Force -Path $inst22bad7 | Out-Null
        Set-Content -LiteralPath (Join-Path $inst22bad7 'lanclip-installed.flag') -Value "format=2`nthis is broken`ndata-dir=C:\ShouldNotBeUsed`n" -Encoding UTF8
        $r22bad7 = Run-InstallerWithFixture -Arguments @('-SourceDir', $sourceFull, '-InstallDir', $inst22bad7, '-BackupRoot', (Join-Path $c22 'Backups\BadPS7')) -EnvOverrides @{ LOCALAPPDATA = $local22 } -FixtureDir (Join-Path $c22 'fixture-BadPS7') -PowerShellExe $pwshExe22 -TimeoutMs 45000
        Assert 'T22d actual child PS 7 failure path (malformed marker): nonzero exit, runtime+error reported, target preserved' (($r22bad7.Code -ne 0) -and ($r22bad7.Output -match 'Runtime: PowerShell 7\.') -and ($r22bad7.Output -match 'Malformed installed marker|Cannot verify installed marker') -and (Test-Path -LiteralPath (Join-Path $inst22bad7 'lanclip-installed.flag') -PathType Leaf) -and (-not (Test-Path -LiteralPath (Join-Path $inst22bad7 'LanClip.exe'))) -and (-not $r22bad7.TimedOut)) ("exit=$($r22bad7.Code) out=$($r22bad7.Output)")
    }

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (T0-T22)"
}
finally {
    if ($p8 -and -not $p8.HasExited) {
        try { Stop-Process -Id $p8.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p8.Id -Timeout 5 -ErrorAction SilentlyContinue } catch { }
    }
    if (Test-Path -LiteralPath $workFull) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
}
