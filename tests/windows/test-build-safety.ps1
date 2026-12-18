# Isolated safety tests for scripts\build-windows.ps1 (phase 05). Never uses dist\ or real user data.
# All outputs are siblings under %LOCALAPPDATA%\LanClipTrayAB\buildsafety; the cleanup target is
# validated to be exactly that directory.
[CmdletBinding()]
param(
    [string]$WorkRoot,
    [string]$ProjectRoot
)

$ErrorActionPreference = 'Stop'
if (-not $ProjectRoot) { $ProjectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\buildsafety' }
$buildScript = Join-Path $ProjectRoot 'scripts\build-windows.ps1'
if (-not (Test-Path -LiteralPath $buildScript)) { throw "build script not found: $buildScript" }
$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\buildsafety')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null

$script:passed = 0
$script:failed = 0
function Assert([string]$Name, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { $script:passed++; Write-Host "PASS $Name" }
    else { $script:failed++; Write-Host "FAIL $Name $Detail" }
}

function Run-Build([string[]]$Arguments, [hashtable]$EnvOverrides = @{}) {
    $previous = $ErrorActionPreference
    $saved = @{}
    try {
        $ErrorActionPreference = 'Continue'
        foreach ($k in $EnvOverrides.Keys) {
            $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
            [Environment]::SetEnvironmentVariable($k, [string]$EnvOverrides[$k], 'Process')
        }
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $buildScript @Arguments 2>&1 | Out-String
        $code = $LASTEXITCODE
    }
    finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ Code = $code; Output = $out }
}

function Write-SentinelTree([string]$Dir, [string]$Text) {
    $data = Join-Path $Dir 'data'
    New-Item -ItemType Directory -Force -Path (Join-Path $data 'media') | Out-Null
    Set-Content -LiteralPath (Join-Path $Dir 'old-marker.txt') -Value 'old-build' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $data 'history.json') -Value $Text -Encoding UTF8
    [IO.File]::WriteAllBytes((Join-Path $data 'media\sentinel.bin'), [byte[]](9,8,7,6,5,4,3,2,1))
}

function Test-OutputContains([string]$Text, [string]$Needle) {
    # PowerShell child stderr wraps at the console width and can split words; strip all whitespace
    # before comparing so formatting/wrapping cannot hide the expected text.
    $hay = ($Text -replace '\s+', '')
    $pin = ($Needle -replace '\s+', '')
    return ($hay.IndexOf($pin, [StringComparison]::OrdinalIgnoreCase) -ge 0)
}

try {
    Write-Host '=== Build baseline artifact (isolated output) ==='
    $base = Join-Path $workFull 'baseline'
    $rBase = Run-Build @('-OutputDir', $base)
    Assert 'B0 baseline build exit 0' ($rBase.Code -eq 0) $rBase.Output
    Assert 'B0 baseline has LanClip.exe and docs' ((Test-Path -LiteralPath (Join-Path $base 'LanClip.exe')) -and (Test-Path -LiteralPath (Join-Path $base 'README.md')))
    if ($rBase.Code -ne 0) { throw 'baseline build failed; cannot run safety tests' }

    # B1: unrelated non-empty OutputDir with sentinel files must be refused and left byte-identical.
    Write-Host "`n=== B1 unrelated sentinel directory is refused ==="
    $b1 = Join-Path $workFull 'unrelated'
    New-Item -ItemType Directory -Force -Path (Join-Path $b1 'notes') | Out-Null
    Set-Content -LiteralPath (Join-Path $b1 'keep-me.txt') -Value 'do not delete me' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $b1 'notes\important.txt') -Value 'precious notes' -Encoding UTF8
    $b1Before = @(Get-ChildItem -LiteralPath $b1 -Recurse -File | ForEach-Object { "$($_.FullName.Substring($b1.Length + 1))=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" } | Sort-Object)
    $r1 = Run-Build @('-OutputDir', $b1)
    $b1After = @(Get-ChildItem -LiteralPath $b1 -Recurse -File | ForEach-Object { "$($_.FullName.Substring($b1.Length + 1))=$((Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash)" } | Sort-Object)
    Assert 'B1 unrelated non-empty dir rejected' ($r1.Code -ne 0) $r1.Output
    Assert 'B1 refusal says nothing was modified / not a confirmed artifact' ((Test-OutputContains $r1.Output 'not a confirmed LanClip build artifact') -and (Test-OutputContains $r1.Output 'Nothing was modified')) $r1.Output
    Assert 'B1 sentinel files unchanged' ((Compare-Object $b1Before $b1After).Count -eq 0)
    Assert 'B1 no LanClip.exe/build leftovers created in sentinel dir' (-not (Test-Path -LiteralPath (Join-Path $b1 'LanClip.exe')))

    # B2: a lookalike dir with only a fake LanClip.exe + sentinel is still not confirmed.
    Write-Host "`n=== B2 lookalike directory is not confirmed ==="
    $b2 = Join-Path $workFull 'lookalike'
    New-Item -ItemType Directory -Force -Path $b2 | Out-Null
    Set-Content -LiteralPath (Join-Path $b2 'LanClip.exe') -Value 'fake exe, not a build' -Encoding UTF8
    Set-Content -LiteralPath (Join-Path $b2 'keep-me.txt') -Value 'sentinel' -Encoding UTF8
    $fakeHash = (Get-FileHash -LiteralPath (Join-Path $b2 'LanClip.exe') -Algorithm SHA256).Hash
    $r2 = Run-Build @('-OutputDir', $b2)
    Assert 'B2 lookalike dir rejected' ($r2.Code -ne 0) $r2.Output
    Assert 'B2 fake exe and sentinel untouched' (((Get-FileHash -LiteralPath (Join-Path $b2 'LanClip.exe') -Algorithm SHA256).Hash -eq $fakeHash) -and (Test-Path -LiteralPath (Join-Path $b2 'keep-me.txt')))

    # B3: confirmed LanClip artifact is replaced; portable data is moved across intact.
    Write-Host "`n=== B3 confirmed artifact replace preserves portable data ==="
    $b3 = Join-Path $workFull 'portable3'
    Copy-Item -LiteralPath $base -Destination $b3 -Recurse -Force
    Write-SentinelTree -Dir $b3 -Text '{"sentinel":"b3"}'
    $r3 = Run-Build @('-OutputDir', $b3)
    Assert 'B3 rebuild over confirmed artifact exit 0' ($r3.Code -eq 0) $r3.Output
    Assert 'B3 portable data preserved' (((Get-Content -LiteralPath (Join-Path $b3 'data\history.json') -Raw) -match 'b3') -and (Test-Path -LiteralPath (Join-Path $b3 'data\media\sentinel.bin')))
    Assert 'B3 old marker replaced by new build' (-not (Test-Path -LiteralPath (Join-Path $b3 'old-marker.txt')))
    Assert 'B3 no previous-build leftovers beside output' ((@(Get-ChildItem -LiteralPath $workFull -Directory -Filter '.lanclip-previous-*' -Force -ErrorAction SilentlyContinue)).Count -eq 0)

    # B4: failure after portable data moved to new tree -> normal rollback moves data back and restores old tree.
    Write-Host "`n=== B4 post-data-move failure: normal rollback ==="
    $b4 = Join-Path $workFull 'portable4'
    Copy-Item -LiteralPath $base -Destination $b4 -Recurse -Force
    Write-SentinelTree -Dir $b4 -Text '{"sentinel":"b4"}'
    $r4 = Run-Build @('-OutputDir', $b4) -EnvOverrides @{ LANCLIP_TEST_FAIL_AFTER_DATA_MOVE = '1' }
    Assert 'B4 injected failure rejected' ($r4.Code -ne 0) $r4.Output
    Assert 'B4 old tree/data restored at target' (((Test-Path -LiteralPath (Join-Path $b4 'old-marker.txt')) -and ((Get-Content -LiteralPath (Join-Path $b4 'data\history.json') -Raw) -match 'b4')))
    Assert 'B4 output reports restored old tree and data' (($r4.Output -match 'Old tree restored at') -and ($r4.Output -match 'Portable data restored at'))
    Assert 'B4 no preserved or previous leftovers' ((@(Get-ChildItem -LiteralPath $workFull -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.lanclip-previous-*' -or $_.Name -like '*.rollback-preserved-*' })).Count -eq 0)

    # B5: failure after data moved AND rollback data-move fails -> must NOT delete new tree with data.
    Write-Host "`n=== B5 rollback data-move failure: preserve data, report recovery ==="
    $b5 = Join-Path $workFull 'portable5'
    Copy-Item -LiteralPath $base -Destination $b5 -Recurse -Force
    Write-SentinelTree -Dir $b5 -Text '{"sentinel":"b5-preserve-me"}'
    $r5 = Run-Build @('-OutputDir', $b5) -EnvOverrides @{ LANCLIP_TEST_FAIL_AFTER_DATA_MOVE = '1'; LANCLIP_TEST_FAIL_MOVE_DATA_BACK = '1' }
    Assert 'B5 injected failure rejected' ($r5.Code -ne 0) $r5.Output
    $preserved = @(Get-ChildItem -LiteralPath $workFull -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'portable5.rollback-preserved-*' })
    Assert 'B5 new tree preserved in rollback-preserved dir' ($preserved.Count -eq 1) $r5.Output
    Assert 'B5 sentinel history is still present (not deleted)' (($preserved.Count -eq 1) -and (Test-Path -LiteralPath (Join-Path $preserved[0].FullName 'data\history.json')) -and ((Get-Content -LiteralPath (Join-Path $preserved[0].FullName 'data\history.json') -Raw) -match 'b5-preserve-me'))
    Assert 'B5 media sentinel is still present' (($preserved.Count -eq 1) -and (Test-Path -LiteralPath (Join-Path $preserved[0].FullName 'data\media\sentinel.bin')))
    Assert 'B5 old program restored at target (without deleting preserved data)' (Test-Path -LiteralPath (Join-Path $b5 'old-marker.txt'))
    Assert 'B5 output reports USER DATA LOCATION and recovery' ((Test-OutputContains $r5.Output 'USER DATA LOCATION') -and (Test-OutputContains $r5.Output 'RECOVERY') -and (Test-OutputContains $r5.Output 'rollback-preserved-'))
    Assert 'B5 no old backup leftover beside preserved tree' ((@(Get-ChildItem -LiteralPath $workFull -Directory -Filter '.lanclip-previous-*' -Force -ErrorAction SilentlyContinue)).Count -eq 0)

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"
        exit 1
    }
    Write-Host "OK: $($script:passed) checks passed (B0-B5)"
}
finally {
    # Keep the work root on failure for inspection? Tests are synthetic; clean only on success.
    if ($script:failed -eq 0 -and (Test-Path -LiteralPath $workFull)) {
        try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { Write-Warning "cleanup failed: $workFull ($($_.Exception.Message))" }
    }
    elseif (Test-Path -LiteralPath $workFull) {
        Write-Host "Preserved test work root for inspection: $workFull"
    }
}
