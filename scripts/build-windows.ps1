param(
    [switch]$FrameworkDependent,
    [string]$Runtime = 'win-x64',
    [string]$OutputDir
)

# Builds the portable Windows artifact only. It does NOT install into LocalAppData and does NOT
# change ACLs/labels. Build into a staging directory first; only after the publish succeeds does it
# swap the target. A portable 'data' directory beside the old exe is moved across intact.
#
# Safety rules (phase 05):
# - A non-empty OutputDir is only replaced when it is confirmed to be a LanClip build artifact
#   (LanClip.exe + LanClip.dll + runtimeconfig/deps + our docs/helper). An unrelated directory is
#   never renamed or deleted; the script stops before building.
# - Rollback never recursively deletes a tree that still contains a 'data' directory. If moving
#   portable data back into the old backup fails, the new tree is preserved and the exact data
#   location + recovery steps are reported.
# - Test-only fault hooks (never set in normal use):
#     LANCLIP_TEST_FAIL_AFTER_DATA_MOVE=1   fail after portable data was moved to the new tree
#     LANCLIP_TEST_FAIL_MOVE_DATA_BACK=1    make the rollback data-move fail
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'windows\LanClip.Windows.csproj'
$defaultOut = Join-Path $root 'dist\LanClip-win-x64'
$out = if ($OutputDir) { [IO.Path]::GetFullPath($OutputDir) } else { $defaultOut }
$outFull = [IO.Path]::GetFullPath($out).TrimEnd('\')
$parent = Split-Path -Parent $outFull

function Test-LanClipArtifactDirectory {
    param([string]$Dir)
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
    if (Test-Path -LiteralPath (Join-Path $Dir 'lanclip-installed.flag')) { return $false }
    foreach ($name in 'LanClip.exe', 'LanClip.dll', 'LanClip.deps.json', 'LanClip.runtimeconfig.json') {
        if (-not (Test-Path -LiteralPath (Join-Path $Dir $name) -PathType Leaf)) { return $false }
    }
    $hasDocs = (Test-Path -LiteralPath (Join-Path $Dir 'README.md') -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $Dir 'CHANGELOG.md') -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $Dir 'allow-firewall.ps1') -PathType Leaf)
    return $hasDocs
}

if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }

if (Test-Path -LiteralPath $outFull) {
    if (-not (Test-Path -LiteralPath $outFull -PathType Container)) {
        throw "OutputDir exists but is not a directory; refusing to replace: $outFull"
    }
    $resolvedOut = (Resolve-Path -LiteralPath $outFull).Path.TrimEnd('\')
    if ($resolvedOut -ne $outFull) { throw "OutputDir resolves to a different path: $resolvedOut" }
    if (Test-Path -LiteralPath (Join-Path $outFull 'lanclip-installed.flag')) {
        throw "Refusing to build over an installed copy ($outFull). Use .\scripts\build-windows.ps1 for artifacts and .\scripts\install-windows.ps1 for installation."
    }
    $existingEntries = @(Get-ChildItem -LiteralPath $outFull -Force -ErrorAction Stop)
    if ($existingEntries.Count -gt 0 -and -not (Test-LanClipArtifactDirectory -Dir $outFull)) {
        throw "Refusing to replace a non-empty directory that is not a confirmed LanClip build artifact: $outFull. Nothing was modified. Move it aside or choose another -OutputDir."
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
        if ($env:LANCLIP_TEST_FAIL_AFTER_DATA_MOVE -eq '1') { throw 'injected failure after data moved (test hook)' }
        $swappedHash = (Get-FileHash -LiteralPath (Join-Path $outFull 'LanClip.exe') -Algorithm SHA256).Hash
        if ($swappedHash -ne $stagingExeHash) { throw 'Published exe hash mismatch after swap; rolling back' }
    }
    catch {
        $swapError = $_.Exception.Message
        $recovery = @()
        Write-Warning "Build swap failed: $swapError. Starting safe rollback..."

        $newData = Join-Path $outFull 'data'
        $backupData = if ($backup) { Join-Path $backup 'data' } else { $null }
        $dataStillInNew = $dataMoved -and (Test-Path -LiteralPath $newData)

        if ($dataMoved -and $backup -and $dataStillInNew -and -not (Test-Path -LiteralPath $backupData)) {
            try {
                if ($env:LANCLIP_TEST_FAIL_MOVE_DATA_BACK -eq '1') { throw 'injected failure moving data back (test hook)' }
                Move-Item -LiteralPath $newData -Destination $backupData -ErrorAction Stop
                $dataStillInNew = $false
            }
            catch {
                $msg = "Rollback could not move portable data back to the old backup: $($_.Exception.Message)"
                Write-Warning $msg
                $recovery += $msg
            }
        }
        $dataStillInNew = Test-Path -LiteralPath $newData

        if ($movedNew -and (Test-Path -LiteralPath $outFull)) {
            if ($dataStillInNew) {
                # The new tree still contains user data. NEVER recursively delete it. Preserve it by
                # renaming it aside, then restore the old program tree from the backup (without data).
                $preserved = $outFull + '.rollback-preserved-' + $stamp + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 6)
                $movedAside = $false
                try {
                    Move-Item -LiteralPath $outFull -Destination $preserved -ErrorAction Stop
                    $movedAside = $true
                }
                catch {
                    Write-Warning "Could not rename new tree aside: $($_.Exception.Message). It will be left untouched in place."
                }
                if ($movedAside) {
                    $recovery += "NEW TREE (including user data) preserved at: $preserved"
                    $recovery += "USER DATA LOCATION: $(Join-Path $preserved 'data')"
                    if ($backup -and (Test-Path -LiteralPath $backup)) {
                        try {
                            Move-Item -LiteralPath $backup -Destination $outFull -ErrorAction Stop
                            $recovery += "Old program files restored at: $outFull (without data; old data was not moved back)."
                        }
                        catch {
                            Write-Warning "Could not restore old program from backup: $($_.Exception.Message)"
                            $recovery += "OLD PROGRAM BACKUP remains at: $backup"
                        }
                    }
                    $recovery += "RECOVERY: close any LanClip launched from these paths. Back up '$(Join-Path $preserved 'data')' first, then either move that data folder into '$outFull\data' (only when $outFull\data does not exist) or start '$outFull\LanClip.exe' with --data-dir `"$(Join-Path $preserved 'data')`". Do not delete the preserved tree."
                }
                else {
                    $recovery += "NEW TREE (including user data) was NOT deleted and remains at: $outFull"
                    $recovery += "USER DATA LOCATION: $newData"
                    if ($backup -and (Test-Path -LiteralPath $backup)) {
                        $recovery += "OLD PROGRAM BACKUP remains at: $backup"
                        $recovery += "RECOVERY: close LanClip. Back up '$newData' first. You can run the old program from '$backup\LanClip.exe' with --data-dir `"$newData`" (old program defaults to data beside itself, so pass --data-dir explicitly). To restore the old tree in place, first move '$outFull' aside and then move '$backup' to '$outFull'."
                    }
                }
            }
            else {
                # No data directory remains in the new tree. Remove only the new program files and
                # restore the old tree (which has either its original data or none, depending on where
                # the data was moved back to).
                try { Remove-Item -LiteralPath $outFull -Recurse -Force -ErrorAction Stop }
                catch { Write-Warning "Rollback remove new program tree: $($_.Exception.Message)" }
                if ($backup -and (Test-Path -LiteralPath $backup)) {
                    try {
                        Move-Item -LiteralPath $backup -Destination $outFull -ErrorAction Stop
                        $recovery += "Old tree restored at: $outFull"
                        if ($dataMoved) { $recovery += "Portable data restored at: $(Join-Path $outFull 'data')" }
                    }
                    catch {
                        Write-Warning "Rollback restore old tree: $($_.Exception.Message)"
                        $recovery += "OLD TREE BACKUP remains at: $backup"
                    }
                }
                else {
                    $recovery += "No old tree backup was present; new program tree removed at: $outFull"
                }
            }
        }
        elseif (-not $movedNew -and $backup -and (Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $outFull)) {
            try {
                Move-Item -LiteralPath $backup -Destination $outFull -ErrorAction Stop
                $recovery += "Old tree restored at: $outFull"
            }
            catch {
                Write-Warning "Rollback restore old tree: $($_.Exception.Message)"
                $recovery += "OLD TREE BACKUP remains at: $backup"
            }
        }

        $report = "Build swap failed: $swapError. " + ($recovery -join ' ')
        Write-Host $report
        throw $report
    }

    if ($backup -and (Test-Path -LiteralPath $backup)) {
        try { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop }
        catch { Write-Warning "Build succeeded, but could not remove old backup: $backup ($($_.Exception.Message))" }
    }
}
finally {
    if (Test-Path -LiteralPath $staging) {
        # $staging is the freshly published program tree only (never user data); safe to remove.
        try { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}

$item = Get-Item -LiteralPath (Join-Path $outFull 'LanClip.exe')
Write-Host ("Done: {0} ({1:N1} MB)" -f $item.FullName, ($item.Length / 1MB))
Write-Host ("Portable artifact directory: {0}" -f $outFull)
