# Phase 05-R: marker parsing consistency under Windows PowerShell 5.1 and PowerShell 7.
# Fixtures only under %LOCALAPPDATA%\LanClipTrayAB\markerparse; never touches dist/install data.
[CmdletBinding()]
param([string]$WorkRoot)
$ErrorActionPreference = 'Stop'
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\markerparse' }
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$probe = Join-Path $PSScriptRoot 'marker-probe.ps1'
$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\markerparse')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null
$script:passed = 0; $script:failed = 0
function Assert([string]$Name, [bool]$Condition, [string]$Detail = '') {
    if ($Condition) { $script:passed++; Write-Host "PASS $Name" }
    else { $script:failed++; Write-Host "FAIL $Name $Detail" }
}
function New-Fixture([string]$Name, [string]$MarkerText, [switch]$MarkerAsDirectory, [switch]$NoMarker) {
    $dir = Join-Path $workFull $Name
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    if ($NoMarker) { return $dir }
    $marker = Join-Path $dir 'lanclip-installed.flag'
    if ($MarkerAsDirectory) { New-Item -ItemType Directory -Force -Path $marker | Out-Null }
    else { [IO.File]::WriteAllText($marker, $MarkerText, (New-Object System.Text.UTF8Encoding($false))) }
    return $dir
}
function Invoke-Probe([string]$ShellExe, [string]$InstallDir) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ShellExe
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$probe`" -InstallDir `"$InstallDir`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = ($out.Trim() -replace "`r", ''); Err = $err.Trim() }
}
$ps5 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$pwsh = (Get-Command pwsh -ErrorAction SilentlyContinue).Source
if (-not $pwsh) { throw 'pwsh (PowerShell 7) not found on PATH' }
$v5 = (& $ps5 -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
$v7 = (& $pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()').Trim()
Write-Host "PowerShell 5.1: $v5; PowerShell 7: $v7"
Assert 'Windows PowerShell 5.1 available' ($v5 -like '5.1.*')
Assert 'PowerShell 7 available' ($v7 -like '7.*')
$validData = 'C:\LanClip Test\Data'
$fixtures = @(
    @{ Name = 'valid-f2'; Text = "format=2`ninstalled-at=20261218-000000`nsource=C:\build`ndata-dir=$validData`n"; Expect = 'OK|Ok|2|' + $validData; ExpectOk = $true },
    @{ Name = 'valid-quoted'; Text = "format=2`ndata-dir=`"$validData`"`n"; Expect = 'OK|Ok|2|' + $validData; ExpectOk = $true },
    @{ Name = 'legacy'; Text = "installed-at=20261217-000000`nsource=C:\old-build`n"; Expect = 'OK|Legacy|0|'; ExpectOk = $true },
    @{ Name = 'missing'; NoMarker = $true; Expect = 'OK|Missing|0|'; ExpectOk = $true },
    @{ Name = 'data-no-format'; Text = "installed-at=20261217-000000`ndata-dir=$validData`n"; Expect = 'OK|Ok|0|' + $validData; ExpectOk = $true },
    @{ Name = 'comments-unknown'; Text = "# comment`nformat=2`nfuture-key=abc`ndata-dir=$validData`n"; Expect = 'OK|Ok|2|' + $validData; ExpectOk = $true },
    @{ Name = 'malformed'; Text = "format=2`nthis is not key value`ndata-dir=$validData`n"; ExpectOk = $false },
    @{ Name = 'missing-data'; Text = "format=2`ninstalled-at=20261218-000000`n"; ExpectOk = $false },
    @{ Name = 'relative'; Text = "format=2`ndata-dir=relative\data`n"; ExpectOk = $false },
    @{ Name = 'empty'; Text = "format=2`ndata-dir=`n"; ExpectOk = $false },
    @{ Name = 'conflict'; Text = "format=2`ndata-dir=$validData`ndata-dir=C:\Other Data`n"; ExpectOk = $false },
    @{ Name = 'unsupported-format'; Text = "format=3`ndata-dir=$validData`n"; ExpectOk = $false },
    @{ Name = 'drive-root'; Text = "format=2`ndata-dir=C:\`n"; ExpectOk = $false },
    @{ Name = 'marker-is-dir'; MarkerAsDirectory = $true; ExpectOk = $false },
    @{ Name = 'unreadable-locked'; Text = "format=2`ndata-dir=$validData`n"; ExpectOk = $false; Lock = $true }
)
try {
    foreach ($fx in $fixtures) {
        $fixtureArgs = @{ Name = $fx.Name; MarkerText = $fx.Text; MarkerAsDirectory = $false; NoMarker = $false }
        if ($fx.ContainsKey('MarkerAsDirectory')) { $fixtureArgs.MarkerAsDirectory = [bool]$fx.MarkerAsDirectory }
        if ($fx.ContainsKey('NoMarker')) { $fixtureArgs.NoMarker = [bool]$fx.NoMarker }
        $dir = New-Fixture @fixtureArgs
        $lock = $null
        if ($fx.Lock) {
            # Hold the marker exclusively so both runtimes fail the read (sharing violation); the
            # parser must report an error, not silently fall back to the default directory.
            $lock = [IO.File]::Open((Join-Path $dir 'lanclip-installed.flag'), 'Open', 'Read', 'None')
        }
        try {
            $r5 = Invoke-Probe $ps5 $dir
            $r7 = Invoke-Probe $pwsh $dir
        }
        finally { if ($lock) { $lock.Dispose() } }
        $same = ($r5.Code -eq $r7.Code)
        if ($fx.ExpectOk) {
            $same = $same -and ($r5.Code -eq 0) -and ($r5.Out -eq $r7.Out) -and ($r5.Out -eq $fx.Expect)
            Assert ("{0}: PS5.1 and PS7 agree ({1})" -f $fx.Name, $r5.Out) $same ("ps5=[$($r5.Out)] ps7=[$($r7.Out)] code5=$($r5.Code) code7=$($r7.Code)")
        }
        else {
            $same = $same -and ($r5.Code -eq 3) -and ($r7.Code -eq 3) -and ($r5.Out -like 'ERROR|*') -and ($r7.Out -like 'ERROR|*')
            Assert ("{0}: both reject with ERROR (no silent fallback)" -f $fx.Name) $same ("ps5=[$($r5.Out)] ps7=[$($r7.Out)] code5=$($r5.Code) code7=$($r7.Code)")
        }
    }
    Write-Host ''
    if ($script:failed -gt 0) { Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"; exit 1 }
    Write-Host "OK: $($script:passed) checks passed (marker parser PS5.1/PS7)"
}
finally {
    if ($script:failed -eq 0 -and (Test-Path -LiteralPath $workFull)) { try { Remove-Item -LiteralPath $workFull -Recurse -Force } catch { } }
    elseif (Test-Path -LiteralPath $workFull) { Write-Host "Preserved fixture root: $workFull" }
}
