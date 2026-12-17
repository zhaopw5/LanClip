param(
    [switch]$FrameworkDependent,
    [string]$Runtime = 'win-x64',
    [string]$OutputDir
)

# Builds the portable Windows artifact only. It does NOT install into LocalAppData and does NOT
# change ACLs/labels. Build into a staging directory first; only after the publish succeeds does it
# swap the target. A portable 'data' directory beside the old exe is moved across intact.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'windows\LanClip.Windows.csproj'
$defaultOut = Join-Path $root 'dist\LanClip-win-x64'
$out = if ($OutputDir) { [IO.Path]::GetFullPath($OutputDir) } else { $defaultOut }
$outFull = [IO.Path]::GetFullPath($out).TrimEnd('\')
$parent = Split-Path -Parent $outFull
if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }

if (Test-Path -LiteralPath $outFull) {
    $resolvedOut = (Resolve-Path -LiteralPath $outFull).Path.TrimEnd('\')
    if ($resolvedOut -ne $outFull) { throw "OutputDir resolves to a different path: $resolvedOut" }
    if (Test-Path -LiteralPath (Join-Path $outFull 'lanclip-installed.flag')) {
        throw "Refusing to build over an installed copy ($outFull). Use .\scripts\build-windows.ps1 for artifacts and .\scripts\install-windows.ps1 for installation."
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$staging = Join-Path $parent ('.lanclip-build-' + $stamp + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
New-Item -ItemType Directory -Force -Path $staging | Out-Null
$backup = $null

try {
    $publishArgs = @(
        'publish', $project,
        '-c', 'Release',
        '-r', $Runtime,
        '--nologo',
        '-v', 'minimal',
        '-o', $staging
    )
    if ($FrameworkDependent) {
        $publishArgs += @('--self-contained', 'false', '-p:PublishSingleFile=false', '-p:DebugType=None', '-p:DebugSymbols=false')
    } else {
        $publishArgs += @(
            '--self-contained', 'true',
            '-p:PublishSingleFile=false',
            '-p:DebugType=None',
            '-p:DebugSymbols=false'
        )
    }

    Write-Host "Publishing LanClip Windows ($Runtime) to staging..."
    & dotnet @publishArgs
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }

    $exe = Join-Path $staging 'LanClip.exe'
    if (-not (Test-Path -LiteralPath $exe)) { throw "Published executable not found: $exe" }
    $stagingExeHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash

    # Convenience copies inside the portable folder.
    $readme = Join-Path $root 'README.md'
    if (Test-Path $readme) { Copy-Item -Force $readme (Join-Path $staging 'README.md') }
    $changelog = Join-Path $root 'CHANGELOG.md'
    if (Test-Path $changelog) { Copy-Item -Force $changelog (Join-Path $staging 'CHANGELOG.md') }
    Copy-Item -Force (Join-Path $root 'scripts\allow-firewall.ps1') (Join-Path $staging 'allow-firewall.ps1') -ErrorAction SilentlyContinue

    # Swap only after a successful build. The old directory is renamed (never deleted first), so a
    # failed publish leaves the previous program and its data untouched.
    $movedNew = $false
    $dataMoved = $false
    if (Test-Path -LiteralPath $outFull) {
        $backup = Join-Path $parent ('.lanclip-previous-' + $stamp + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6))
        try {
            Move-Item -LiteralPath $outFull -Destination $backup -ErrorAction Stop
        }
        catch {
            throw "Cannot replace $outFull because it is in use or locked (close LanClip.exe launched from it, then retry): $($_.Exception.Message)"
        }
    }

    try {
        Move-Item -LiteralPath $staging -Destination $outFull -ErrorAction Stop
        $movedNew = $true
        if ($backup -and (Test-Path -LiteralPath (Join-Path $backup 'data'))) {
            $dataDst = Join-Path $outFull 'data'
            if (Test-Path -LiteralPath $dataDst) { throw "New build unexpectedly contains data; refusing to merge portable data" }
            Move-Item -LiteralPath (Join-Path $backup 'data') -Destination $dataDst -ErrorAction Stop
            $dataMoved = $true
        }
        $swappedHash = (Get-FileHash -LiteralPath (Join-Path $outFull 'LanClip.exe') -Algorithm SHA256).Hash
        if ($swappedHash -ne $stagingExeHash) { throw 'Published exe hash mismatch after swap; rolling back' }
    }
    catch {
        # Roll back: put portable data back into the backup, remove the new tree, restore the old tree.
        if ($dataMoved -and $backup -and (Test-Path -LiteralPath (Join-Path $outFull 'data')) -and -not (Test-Path -LiteralPath (Join-Path $backup 'data'))) {
            try { Move-Item -LiteralPath (Join-Path $outFull 'data') -Destination (Join-Path $backup 'data') -ErrorAction Stop } catch { Write-Warning "rollback data move: $($_.Exception.Message)" }
        }
        if ($movedNew -and (Test-Path -LiteralPath $outFull)) {
            try { Remove-Item -LiteralPath $outFull -Recurse -Force -ErrorAction Stop } catch { Write-Warning "rollback remove new tree: $($_.Exception.Message)" }
        }
        if ($backup -and (Test-Path -LiteralPath $backup)) {
            try { Move-Item -LiteralPath $backup -Destination $outFull -ErrorAction Stop } catch { Write-Warning "rollback restore old tree: $($_.Exception.Message)" }
        }
        throw
    }

    if ($backup -and (Test-Path -LiteralPath $backup)) {
        try { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop }
        catch { Write-Warning "Build succeeded, but could not remove old backup: $backup ($($_.Exception.Message))" }
    }
}
finally {
    if (Test-Path -LiteralPath $staging) {
        try { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}

$item = Get-Item -LiteralPath (Join-Path $outFull 'LanClip.exe')
Write-Host ("Done: {0} ({1:N1} MB)" -f $item.FullName, ($item.Length / 1MB))
Write-Host ("Portable artifact directory: {0}" -f $outFull)
