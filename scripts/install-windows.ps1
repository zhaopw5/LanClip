# Installs the built Windows artifact into a normal user directory and (optionally) migrates the
# portable data directory. It never changes ACLs/integrity labels, never deletes the old portable
# copy or its data, and never touches startup entries. Close any LanClip launched from the target
# install directory before running this script.
#
# Example (normal install + data migration):
#   .\scripts\install-windows.ps1 -MigrateData
# Roll back the program files to the previous install (data stays where it is):
#   .\scripts\install-windows.ps1 -Rollback
[CmdletBinding()]
param(
    [string]$SourceDir,
    [string]$InstallDir,
    [string]$DataDir,
    [string]$LegacyDataDir,
    [string]$BackupRoot,
    [switch]$MigrateData,
    [switch]$Rollback
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $SourceDir) { $SourceDir = Join-Path $root 'dist\LanClip-win-x64' }
if (-not $InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\LanClip' }
if (-not $LegacyDataDir) { $LegacyDataDir = Join-Path $root 'dist\LanClip-win-x64\data' }
if (-not $BackupRoot) { $BackupRoot = Join-Path $env:LOCALAPPDATA 'LanClip\backups' }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$guid = [Guid]::NewGuid().ToString('N').Substring(0, 6)
. (Join-Path $PSScriptRoot 'installed-marker.ps1')

function Get-TreeManifest {
    param([string]$Root, [switch]$ExcludeTopData)
    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
    Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force | ForEach-Object {
        $rel = $_.FullName.Substring($rootFull.Length + 1)
        if ($ExcludeTopData) {
            if ($rel -eq 'data' -or $rel.StartsWith('data\')) { return }
            if ($rel -eq 'lanclip-installed.flag') { return }
        }
        [pscustomobject]@{ Rel = $rel; SHA = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }
    } | Sort-Object Rel
}

function Compare-Manifests {
    param([object[]]$A, [object[]]$B, [string]$Label)
    $linesA = @($A | ForEach-Object { "$($_.Rel)=$($_.SHA)" })
    $linesB = @($B | ForEach-Object { "$($_.Rel)=$($_.SHA)" })
    $diff = @(Compare-Object -ReferenceObject $linesA -DifferenceObject $linesB -ErrorAction SilentlyContinue)
    if ($diff.Count -gt 0) {
        throw "$Label verification failed: $($diff.Count) path/hash differences"
    }
}

function Copy-Tree {
    param([string]$From, [string]$To, [switch]$ExcludeTopData)
    New-Item -ItemType Directory -Force -Path $To | Out-Null
    $rootFull = (Resolve-Path -LiteralPath $From).Path.TrimEnd('\')
    Get-ChildItem -LiteralPath $rootFull -Force | ForEach-Object {
        if ($ExcludeTopData -and ($_.Name -eq 'data' -or $_.Name -eq 'lanclip-installed.flag')) { return }
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $To $_.Name) -Recurse -Force
    }
}

function Remove-VerifiedTemp {
    param([string]$Path, [string]$ExpectedParent, [string]$NamePrefix)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    $parent = (Resolve-Path -LiteralPath $ExpectedParent).Path.TrimEnd('\')
    $leaf = Split-Path -Path $resolved -Leaf
    if ((Split-Path -Path $resolved -Parent).TrimEnd('\') -ne $parent -or -not $leaf.StartsWith($NamePrefix)) {
        throw "Refusing to remove unexpected path: $resolved"
    }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

function Test-IsSameOrInside {
    param([string]$Child, [string]$ParentPath)
    $c = [IO.Path]::GetFullPath($Child).TrimEnd('\')
    $p = [IO.Path]::GetFullPath($ParentPath).TrimEnd('\')
    return ($c.Equals($p, [StringComparison]::OrdinalIgnoreCase)) -or $c.StartsWith($p + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-RollbackBackup {
    param([Parameter(Mandatory = $true)][string]$InstallDirectory)
    $installParentPath = Split-Path -Parent $InstallDirectory
    $installLeafName = Split-Path -Leaf $InstallDirectory
    if (-not (Test-Path -LiteralPath $installParentPath -PathType Container)) { throw "Install parent not found: $installParentPath" }
    $backups = @(Get-ChildItem -LiteralPath $installParentPath -Directory -Force -ErrorAction Stop |
        Where-Object { $_.Name -like ($installLeafName + '.rollback-*') } | Sort-Object Name -Descending)
    if ($backups.Count -eq 0) { throw "No rollback backup found next to $InstallDirectory" }
    return $backups[0].FullName
}

function Resolve-MarkerDataDir {
    param([object]$Marker, [string]$Fallback)
    if ($Marker -and $Marker.Status -eq 'Ok') { return $Marker.DataDir }
    return $Fallback
}

function Invoke-Rollback {
    # Phase 05-R2: rollback is PROGRAM-ONLY. The active data directory of the restored version is
    # determined by the BACKUP version's marker (not by the current version's marker). Both markers
    # were parsed before this function is called; the restored marker is re-read after the move and
    # must resolve to the same directory that was reported. Data directories are never moved,
    # copied, deleted or overwritten here. If current and restored data directories differ, the
    # change is disclosed explicitly before and after the move (never silent).
    param([object]$Plan, [string]$DefaultDataDir)
    $installParent = Split-Path -Parent $InstallDir
    $installLeaf = Split-Path -Leaf $InstallDir
    $backup = $Plan.BackupPath
    if (-not (Test-Path -LiteralPath $backup -PathType Container)) { throw "Rollback backup missing: $backup" }
    if (-not (Test-Path -LiteralPath (Join-Path $backup 'LanClip.exe'))) { throw "Rollback backup is missing LanClip.exe: $backup" }

    Write-Host ("Rollback preflight: current version data directory = {0}; backup version data directory = {1}" -f $Plan.BeforeDataDir, $Plan.AfterDataDir)
    if ($Plan.BeforeDataDir -ne $Plan.AfterDataDir) {
        Write-Host 'Rollback will change the ACTIVE data directory (program-only rollback; no data is moved, copied, deleted or overwritten):'
        Write-Host ("  before rollback (current marker): {0}" -f $Plan.BeforeDataDir)
        Write-Host ("  after rollback  (backup marker):  {0}" -f $Plan.AfterDataDir)
        if (-not (Test-Path -LiteralPath $Plan.AfterDataDir -PathType Container)) {
            Write-Warning "The restored version's data directory does not currently exist: $($Plan.AfterDataDir). The rolled-back app may create a fresh data directory there; existing data at $($Plan.BeforeDataDir) is untouched."
        }
    }

    $failed = $null
    if (Test-Path -LiteralPath $InstallDir) {
        $failed = Join-Path $installParent ($installLeaf + '.failed-' + $stamp + '-' + $guid)
        try { Move-Item -LiteralPath $InstallDir -Destination $failed -ErrorAction Stop }
        catch { throw "Cannot move current install (close LanClip launched from $InstallDir first): $($_.Exception.Message)" }
    }
    try {
        Move-Item -LiteralPath $backup -Destination $InstallDir -ErrorAction Stop
        if (-not (Test-Path -LiteralPath (Join-Path $InstallDir 'LanClip.exe'))) { throw 'Restored install is missing LanClip.exe' }
    }
    catch {
        if ($failed -and (Test-Path -LiteralPath $failed)) { try { Move-Item -LiteralPath $failed -Destination $InstallDir -ErrorAction SilentlyContinue } catch { } }
        throw
    }

    # Re-read the restored marker AFTER moving it into place. The report must describe the directory
    # the restored app will actually resolve, not the pre-rollback marker.
    $restoredMarker = Read-InstalledMarker -InstallDirectory $InstallDir
    $restoredActual = Resolve-MarkerDataDir -Marker $restoredMarker -Fallback $DefaultDataDir
    if ($restoredMarker.Status -eq 'Missing') {
        throw "Rollback verification failed: restored install has no installed marker, so its data directory cannot be verified. Program files were rolled back; no data directories were changed. Inspect $InstallDir."
    }
    if ($restoredActual -ne $Plan.AfterDataDir) {
        throw "Rollback verification failed: restored marker resolves data directory '$restoredActual' but preflight expected '$($Plan.AfterDataDir)'. Program files were rolled back; no data directories were changed. Inspect $InstallDir\lanclip-installed.flag."
    }

    Write-Host "Rolled back program files: $backup -> $InstallDir"
    if ($failed) { Write-Host "Previous (failed-rollback) install kept at: $failed" }
    if ($restoredActual -eq $Plan.BeforeDataDir) {
        Write-Host "Data directory was not changed: $restoredActual"
    }
    else {
        Write-Host 'Data directory CHANGED by rollback (explicit disclosure; no data moved/copied/deleted/overwritten):'
        if ($Plan.BeforeDataDir) { Write-Host ("  Active before rollback: {0}" -f $Plan.BeforeDataDir) }
        else { Write-Host '  Active before rollback: (no current install existed)' }
        Write-Host ("  Active after rollback:  {0}" -f $restoredActual)
    }
    Write-Host ("Data directory after rollback (verified by re-reading restored marker): {0}" -f $restoredActual)
    Write-Host ("Data directory source: restored backup marker {0} (status={1}, format={2})" -f $restoredMarker.MarkerPath, $restoredMarker.Status, $restoredMarker.Format)
    Write-Host ("Pre-rollback marker: {0} (status={1})" -f $Plan.CurrentMarker.MarkerPath, $Plan.CurrentMarker.Status)
    Write-Host "Data directories were not modified or overwritten: current-version data stays at $(if ($Plan.BeforeDataDir) { $Plan.BeforeDataDir } else { '(none)' }); restored-version data stays at $restoredActual."
    Write-Host "To use the old portable copy + old data instead: $SourceDir\LanClip.exe (legacy data: $LegacyDataDir)"
}

# Resolve the installed marker BEFORE the rollback branch. The current version's marker tells us the
# active data directory before rollback; for -Rollback we ALSO resolve and validate the rollback
# backup's marker (the version that will become active). Read-InstalledMarker throws on read/parse
# errors; never guess, never silently switch data directories.
$installFullForMarker = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
$markerInfo = Read-InstalledMarker -InstallDirectory $installFullForMarker
$defaultDataDir = Join-Path $env:LOCALAPPDATA 'LanClip\data'
$markerDataDir = $null
if ($markerInfo.Status -eq 'Ok') { $markerDataDir = $markerInfo.DataDir }

if ($Rollback) {
    $currentInstallExists = Test-Path -LiteralPath $installFullForMarker -PathType Container
    if ($currentInstallExists -and $markerInfo.Status -eq 'Missing') {
        throw "Current install has no installed marker; cannot verify its data directory. Refusing rollback before moving anything: $installFullForMarker"
    }
    $backupPath = Get-RollbackBackup -InstallDirectory $installFullForMarker
    $backupMarker = Read-InstalledMarker -InstallDirectory $backupPath
    if ($backupMarker.Status -eq 'Missing') {
        throw "Rollback backup has no installed marker; cannot verify the restored version's data directory. Refusing rollback before moving anything: $backupPath"
    }
    if ($currentInstallExists) {
        $beforeDataDir = Resolve-MarkerDataDir -Marker $markerInfo -Fallback $defaultDataDir
    }
    else {
        # No current install to run; there is no active data directory before rollback. Report the
        # restored version's directory after rollback.
        $beforeDataDir = $null
    }
    $afterDataDir = Resolve-MarkerDataDir -Marker $backupMarker -Fallback $defaultDataDir
    if ($DataDir) {
        $explicitDataDir = [IO.Path]::GetFullPath($DataDir).TrimEnd('\')
        if ($explicitDataDir -ne $afterDataDir) {
            Write-Warning "Rollback does not use -DataDir; the rolled-back version will actually use: $afterDataDir (backup marker status: $($backupMarker.Status))"
        }
    }
    $plan = [pscustomobject]@{
        BackupPath    = $backupPath
        BackupMarker  = $backupMarker
        CurrentMarker = $markerInfo
        BeforeDataDir = $beforeDataDir
        AfterDataDir  = $afterDataDir
    }
    Invoke-Rollback -Plan $plan -DefaultDataDir $defaultDataDir
    exit 0
}

if (-not $DataDir) {
    if ($markerDataDir) {
        $DataDir = $markerDataDir
        Write-Host "Using data directory recorded in installed marker: $DataDir (format=$($markerInfo.Format))"
    }
    else {
        $DataDir = $defaultDataDir
        if ($markerInfo.Status -eq 'Legacy') {
            Write-Host "Installed marker is legacy (no data-dir); using default data directory: $DataDir"
        }
    }
}

$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
$sourceExe = Join-Path $sourceFull 'LanClip.exe'
if (-not (Test-Path -LiteralPath $sourceExe)) { throw "Source build not found: $sourceExe (run scripts\build-windows.ps1 or deploy.ps1 first)" }
$installFull = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
$dataFull = [IO.Path]::GetFullPath($DataDir).TrimEnd('\')
$legacyFull = [IO.Path]::GetFullPath($LegacyDataDir).TrimEnd('\')
$backupFull = [IO.Path]::GetFullPath($BackupRoot).TrimEnd('\')
$installParent = Split-Path -Parent $installFull
$installLeaf = Split-Path -Leaf $installFull
$dataParent = Split-Path -Parent $dataFull

# ----- Preflight: no parent/child overlap between managed directories -----
# A custom directory arrangement must not let one step delete/replace another step's input.
$overlapChecks = @(
    @($sourceFull, $installFull, 'SourceDir', 'InstallDir'),
    @($sourceFull, $dataFull, 'SourceDir', 'DataDir'),
    @($installFull, $dataFull, 'InstallDir', 'DataDir'),
    @($installFull, $legacyFull, 'InstallDir', 'LegacyDataDir'),
    @($dataFull, $legacyFull, 'DataDir', 'LegacyDataDir'),
    @($backupFull, $sourceFull, 'BackupRoot', 'SourceDir'),
    @($backupFull, $installFull, 'BackupRoot', 'InstallDir'),
    @($backupFull, $dataFull, 'BackupRoot', 'DataDir'),
    @($backupFull, $legacyFull, 'BackupRoot', 'LegacyDataDir')
)
foreach ($pair in $overlapChecks) {
    $a = $pair[0]; $b = $pair[1]; $an = $pair[2]; $bn = $pair[3]
    if ((Test-IsSameOrInside $a $b) -or (Test-IsSameOrInside $b $a)) {
        throw "$an and $bn must not overlap (equal, parent, or child): $a <-> $b. Nothing was changed."
    }
}
# The portable layout intentionally has data inside the source build directory: SourceDir\data.
# Only that exact relationship is allowed; other SourceDir/LegacyDataDir overlaps are rejected.
$legacyUnderSource = Test-IsSameOrInside $legacyFull $sourceFull
$sourceUnderLegacy = Test-IsSameOrInside $sourceFull $legacyFull
if (($legacyUnderSource -or $sourceUnderLegacy) -and -not ($legacyFull.Equals((Join-Path $sourceFull 'data'), [StringComparison]::OrdinalIgnoreCase))) {
    throw "SourceDir and LegacyDataDir may overlap only as SourceDir\data (portable build); got: $sourceFull <-> $legacyFull. Nothing was changed."
}

# ----- Preflight: existing install may only be replaced if it is a previous LanClip install -----
$installExists = Test-Path -LiteralPath $installFull
if ($installExists) {
    if (-not (Test-Path -LiteralPath $installFull -PathType Container)) { throw "InstallDir exists but is not a directory: $installFull" }
    # Phase 05-R3: an existing install directory WITHOUT a valid install marker is replaceable only
    # when it is completely empty: "empty" means NO child entries at all (files OR directories,
    # hidden/visible). Inspect direct children only (no -File and no -Recurse). A directory that
    # contains only empty subdirectories is NOT empty and must be refused. Enumeration failures
    # must abort the install (never treated as empty).
    if ($env:LANCLIP_TEST_FAIL_INSTALL_ENUM -eq '1') { throw 'injected failure enumerating install directory (test hook)' }
    $installChildren = @(Get-ChildItem -LiteralPath $installFull -Force -ErrorAction Stop)
    $hasInstallMarker = Test-Path -LiteralPath (Join-Path $installFull 'lanclip-installed.flag')
    $isLanClipInstall = $hasInstallMarker -or ($installChildren.Count -eq 0)
    if (-not $isLanClipInstall) { throw "InstallDir exists and is not a LanClip install (contains $($installChildren.Count) direct child item(s) and no installed marker); refusing to replace: $installFull" }
}

# ----- Preflight: data migration target/source -----
if ($MigrateData) {
    if (-not (Test-Path -LiteralPath $legacyFull -PathType Container)) { throw "Legacy data directory not found: $legacyFull" }
    $legacyFiles = @(Get-ChildItem -LiteralPath $legacyFull -Recurse -File -Force)
    if ($legacyFiles.Count -eq 0) { throw "Legacy data directory is empty; refusing to create an empty migrated profile: $legacyFull" }
    if (Test-Path -LiteralPath $dataFull) {
        if (-not (Test-Path -LiteralPath $dataFull -PathType Container)) { throw "DataDir exists but is not a directory: $dataFull" }
        # Do not suppress enumeration errors here. Any entry (file OR directory, including hidden)
        # means the target is not truly empty and must be preserved.
        $existingDataEntries = @(Get-ChildItem -LiteralPath $dataFull -Force -ErrorAction Stop)
        if ($existingDataEntries.Count -gt 0) {
            throw "Target data already contains $($existingDataEntries.Count) item(s): $dataFull. Refusing to overwrite; move it aside or pass -DataDir <new path>."
        }
    }
}

if (-not (Test-Path -LiteralPath $installParent)) { New-Item -ItemType Directory -Force -Path $installParent | Out-Null }
if (-not (Test-Path -LiteralPath $dataParent)) { New-Item -ItemType Directory -Force -Path $dataParent | Out-Null }
if (-not (Test-Path -LiteralPath $backupFull)) { New-Item -ItemType Directory -Force -Path $backupFull | Out-Null }

$appStage = Join-Path $installParent ('.' + $installLeaf + '.staging-' + $stamp + '-' + $guid)
$dataStage = Join-Path $dataParent ('.' + (Split-Path -Leaf $dataFull) + '.staging-' + $stamp + '-' + $guid)
$installBackup = $null
$dataBackup = $null
$appMoved = $false
$oldInstallMoved = $false
$dataMoved = $false
$preserveDataStage = $false

try {
    # 1) Stage & verify the app (no data directory, no inherited marker).
    Copy-Tree -From $sourceFull -To $appStage -ExcludeTopData
    $sourceManifest = @(Get-TreeManifest -Root $sourceFull -ExcludeTopData)
    $appManifest = @(Get-TreeManifest -Root $appStage)
    Compare-Manifests -A $sourceManifest -B $appManifest -Label 'App staging'
    $marker = Join-Path $appStage 'lanclip-installed.flag'
    # format=2 records the resolved data directory so double-click, shortcuts and the Run-key
    # autostart all resolve the same directory even when a custom -DataDir was installed.
    $markerText = "format=2`ninstalled-at=$stamp`nsource=$sourceFull`ndata-dir=$dataFull`n"
    [IO.File]::WriteAllText($marker, $markerText, (New-Object System.Text.UTF8Encoding($false)))
    $appFiles = @(Get-ChildItem -LiteralPath $appStage -Recurse -File -Force)
    Write-Host "Staged app: $appStage ($($appFiles.Count) files; exe SHA-256 $((Get-FileHash -LiteralPath (Join-Path $appStage 'LanClip.exe') -Algorithm SHA256).Hash))"

    # 2) Stage & verify data BEFORE touching the live install or data.
    if ($MigrateData) {
        $sourceDataManifest = @(Get-TreeManifest -Root $legacyFull)
        $dataBackup = Join-Path $backupFull ('data-' + $stamp + '-' + $guid)
        Copy-Tree -From $legacyFull -To $dataBackup
        $backupManifest = @(Get-TreeManifest -Root $dataBackup)
        Compare-Manifests -A $sourceDataManifest -B $backupManifest -Label 'Data backup'
        Copy-Tree -From $legacyFull -To $dataStage
        $dataStageManifest = @(Get-TreeManifest -Root $dataStage)
        Compare-Manifests -A $sourceDataManifest -B $dataStageManifest -Label 'Data staging'
        # Verify the source was not changed while copying.
        $sourceAfter = @(Get-TreeManifest -Root $legacyFull)
        Compare-Manifests -A $sourceDataManifest -B $sourceAfter -Label 'Source data stability'
        Write-Host "Staged data: $($sourceDataManifest.Count) files; backup verified at $dataBackup"
    }

    # 3) Commit: replace program files first, keeping the previous install as a rollback folder.
    if ($installExists) {
        $installBackup = Join-Path $installParent ($installLeaf + '.rollback-' + $stamp + '-' + $guid)
        try { Move-Item -LiteralPath $installFull -Destination $installBackup -ErrorAction Stop }
        catch { throw "Cannot replace running/occupied install at $installFull (close LanClip launched from there first): $($_.Exception.Message)" }
        $oldInstallMoved = $true
    }
    try {
        Move-Item -LiteralPath $appStage -Destination $installFull -ErrorAction Stop
        $appMoved = $true
        $installedExe = Join-Path $installFull 'LanClip.exe'
        if (-not (Test-Path -LiteralPath $installedExe)) { throw 'Installed copy is missing LanClip.exe' }
        if ((Get-FileHash -LiteralPath $installedExe -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256).Hash) { throw 'Installed exe hash mismatch' }
        if (-not (Test-Path -LiteralPath (Join-Path $installFull 'lanclip-installed.flag'))) { throw 'Installed marker missing' }
    }
    catch {
        $err = $_.Exception.Message
        $notes = @()
        $failedInstall = Join-Path $installParent ($installLeaf + '.failed-install-' + $stamp + '-' + $guid)
        if ($appMoved -and (Test-Path -LiteralPath $installFull)) {
            # Never recursively delete the new install tree; quarantine it and report its location.
            try { Move-Item -LiteralPath $installFull -Destination $failedInstall -ErrorAction Stop; $notes += "New program copy preserved at: $failedInstall" }
            catch { $notes += "New program copy remains at: $installFull (not deleted)" }
        }
        if ($oldInstallMoved -and $installBackup -and (Test-Path -LiteralPath $installBackup)) {
            if (-not (Test-Path -LiteralPath $installFull)) {
                try { Move-Item -LiteralPath $installBackup -Destination $installFull -ErrorAction Stop; $notes += "Old install restored at: $installFull" }
                catch { $notes += "Old install backup remains at: $installBackup" }
            }
            else { $notes += "Old install backup remains at: $installBackup" }
        }
        $report = "App install failed: $err. " + ($notes -join ' ')
        Write-Host $report
        throw $report
    }

    # 4) Commit data. On failure, roll back the app swap so the old install + old data stay usable.
    if ($MigrateData) {
        try {
            if (Test-Path -LiteralPath $dataFull) {
                $dataItem = Get-Item -LiteralPath $dataFull -Force -ErrorAction Stop
                if (-not $dataItem.PSIsContainer) { throw "Target data exists but is not a directory: $dataFull" }
                if ($env:LANCLIP_TEST_FAIL_DATA_ENUM -eq '1') { throw 'injected failure enumerating target data (test hook)' }
                # Only a TRULY empty directory may be removed. Errors are never suppressed; any entry
                # (file, subdirectory, hidden item) means the target must be preserved.
                try { $remaining = @(Get-ChildItem -LiteralPath $dataFull -Force -ErrorAction Stop) }
                catch { throw "Cannot verify whether target data is empty; preserving it at $dataFull : $($_.Exception.Message)" }
                if ($remaining.Count -gt 0) { throw "Target data became non-empty during migration ($($remaining.Count) item(s)); refusing to delete: $dataFull" }
                if ($env:LANCLIP_TEST_RACE_DATA_WRITE -eq '1') {
                    # Fault injection: a concurrent writer creates a file after the emptiness check.
                    [IO.File]::WriteAllText((Join-Path $dataFull 'concurrent-write.txt'), 'race sentinel', (New-Object System.Text.UTF8Encoding($false)))
                }
                # Phase 05-R2: Remove-Item (even without -Recurse) may consult/prompt on child items in
                # non-interactive hosts. Directory.Delete(path, false) is non-recursive, never prompts,
                # and throws immediately if any file/subdirectory exists (or appears concurrently).
                try { [System.IO.Directory]::Delete($dataFull, $false) }
                catch { throw "Target data directory is no longer a truly empty directory; preserving it at $dataFull : $($_.Exception.Message)" }
            }
            Move-Item -LiteralPath $dataStage -Destination $dataFull -ErrorAction Stop
            $dataMoved = $true
            if ($env:LANCLIP_TEST_FAIL_AFTER_DATA_MOVE -eq '1') { throw 'injected failure after data moved (test hook)' }
            $installedDataManifest = @(Get-TreeManifest -Root $dataFull)
            Compare-Manifests -A $sourceDataManifest -B $installedDataManifest -Label 'Installed data'
        }
        catch {
            $err = $_.Exception.Message
            $notes = @()
            # User data is NEVER recursively deleted on rollback. Quarantine the migrated data and
            # any staging copy, keep the source + verified backup untouched, and report exact paths.
            if ($dataMoved -and (Test-Path -LiteralPath $dataFull)) {
                $quarantineData = Join-Path $dataParent ((Split-Path -Leaf $dataFull) + '.failed-' + $stamp + '-' + $guid)
                try {
                    Move-Item -LiteralPath $dataFull -Destination $quarantineData -ErrorAction Stop
                    $notes += "Migrated user data preserved (not deleted) at: $quarantineData"
                }
                catch {
                    $notes += "Migrated user data remains (not deleted) at: $dataFull"
                }
            }
            if ($dataStage -and (Test-Path -LiteralPath $dataStage)) {
                $quarantineStage = Join-Path $dataParent ('.' + (Split-Path -Leaf $dataFull) + '.staging-failed-' + $stamp + '-' + $guid)
                try {
                    Move-Item -LiteralPath $dataStage -Destination $quarantineStage -ErrorAction Stop
                    $notes += "Data staging copy preserved at: $quarantineStage"
                    $dataStage = $null
                }
                catch {
                    $preserveDataStage = $true
                    $notes += "Data staging copy remains at: $dataStage (not deleted)"
                }
            }
            # Roll back the program swap without recursively deleting the installed tree.
            $failedInstall = Join-Path $installParent ($installLeaf + '.failed-install-' + $stamp + '-' + $guid)
            if ($appMoved -and (Test-Path -LiteralPath $installFull)) {
                try { Move-Item -LiteralPath $installFull -Destination $failedInstall -ErrorAction Stop; $notes += "New program copy preserved at: $failedInstall" }
                catch { $notes += "New program copy remains at: $installFull (not deleted)" }
            }
            if ($oldInstallMoved -and $installBackup -and (Test-Path -LiteralPath $installBackup)) {
                if (-not (Test-Path -LiteralPath $installFull)) {
                    try { Move-Item -LiteralPath $installBackup -Destination $installFull -ErrorAction Stop; $notes += "Old install restored at: $installFull" }
                    catch { $notes += "Old install backup remains at: $installBackup" }
                }
                else { $notes += "Old install backup remains at: $installBackup" }
            }
            $report = "Data migration failed: $err. " + ($notes -join ' ') + " Legacy data remains at: $legacyFull" + ($(if ($dataBackup) { "; verified backup: $dataBackup" } else { '' }))
            Write-Host $report
            throw $report
        }
    }

    Write-Host ''
    Write-Host 'LanClip installed successfully.'
    Write-Host ("  Program : {0}\LanClip.exe" -f $installFull)
    Write-Host ("  Data    : {0}" -f $dataFull)
    if ($MigrateData) {
        Write-Host ("  Data backup (verified copy): {0}" -f $dataBackup)
        Write-Host ("  Legacy data kept untouched: {0}" -f $legacyFull)
        Write-Host ("  Legacy portable build kept untouched: {0}" -f $sourceFull)
    } else {
        Write-Host '  Data migration: skipped (-MigrateData not given). Existing target data was not changed.'
    }
    Write-Host ("  Data path recorded for double-click/shortcuts/autostart: {0}" -f $marker)
    if ($installBackup) {
        Write-Host ("  Previous program backup (for -Rollback): {0}" -f $installBackup)
    }
    $runValue = $null
    try { $runValue = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'LanClip' -ErrorAction SilentlyContinue).LanClip } catch { }
    if ($runValue) {
        Write-Host ("  NOTE: existing HKCU Run entry was left unchanged: {0}" -f $runValue)
        Write-Host '        If it points at an old path, open Settings in the installed app and toggle 开机自启 to refresh it.'
    } else {
        Write-Host '  Startup entries: none for LanClip; nothing changed.'
    }
    Write-Host ''
    Write-Host 'Rollback program files:  .\scripts\install-windows.ps1 -Rollback'
    Write-Host 'Rollback data:           the legacy data/build above is untouched; data backups are under the backup path.'
}
catch {
    # Any unexpected failure outside the handlers above: preserve (do not delete) a data staging
    # copy that may contain user data, and report where it is.
    if ($dataStage -and (Test-Path -LiteralPath $dataStage)) {
        $preserveDataStage = $true
        Write-Warning "Install failed before data commit; data staging copy preserved at: $dataStage (not deleted)"
    }
    throw
}
finally {
    if ($appStage -and (Test-Path -LiteralPath $appStage)) {
        try { Remove-VerifiedTemp -Path $appStage -ExpectedParent $installParent -NamePrefix ('.' + $installLeaf + '.staging-') } catch { Write-Warning "staging cleanup: $($_.Exception.Message)" }
    }
    if (-not $preserveDataStage -and $dataStage -and (Test-Path -LiteralPath $dataStage)) {
        try { Remove-VerifiedTemp -Path $dataStage -ExpectedParent $dataParent -NamePrefix ('.' + (Split-Path -Leaf $dataFull) + '.staging-') } catch { Write-Warning "data staging cleanup: $($_.Exception.Message)" }
    }
}
