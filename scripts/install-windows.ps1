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
if (-not $DataDir) { $DataDir = Join-Path $env:LOCALAPPDATA 'LanClip\data' }
if (-not $LegacyDataDir) { $LegacyDataDir = Join-Path $root 'dist\LanClip-win-x64\data' }
if (-not $BackupRoot) { $BackupRoot = Join-Path $env:LOCALAPPDATA 'LanClip\backups' }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$guid = [Guid]::NewGuid().ToString('N').Substring(0, 6)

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

function Invoke-Rollback {
    $installParent = Split-Path -Parent $InstallDir
    $installLeaf = Split-Path -Leaf $InstallDir
    if (-not (Test-Path -LiteralPath $installParent)) { throw "Install parent not found: $installParent" }
    $backups = @(Get-ChildItem -LiteralPath $installParent -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like ($installLeaf + '.rollback-*') } | Sort-Object Name -Descending)
    if ($backups.Count -eq 0) { throw "No rollback backup found next to $InstallDir" }
    $backup = $backups[0].FullName
    if (-not (Test-Path -LiteralPath (Join-Path $backup 'LanClip.exe'))) { throw "Rollback backup is missing LanClip.exe: $backup" }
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
    Write-Host "Rolled back program files: $backup -> $InstallDir"
    if ($failed) { Write-Host "Previous (failed-rollback) install kept at: $failed" }
    Write-Host "Data directory was not changed: $DataDir"
    Write-Host "To use the old portable copy + old data instead: $SourceDir\LanClip.exe (legacy data: $LegacyDataDir)"
}

if ($Rollback) {
    Invoke-Rollback
    exit 0
}

$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
$sourceExe = Join-Path $sourceFull 'LanClip.exe'
if (-not (Test-Path -LiteralPath $sourceExe)) { throw "Source build not found: $sourceExe (run scripts\build-windows.ps1 or deploy.ps1 first)" }
$installFull = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
$dataFull = [IO.Path]::GetFullPath($DataDir).TrimEnd('\')
$legacyFull = [IO.Path]::GetFullPath($LegacyDataDir).TrimEnd('\')
$installParent = Split-Path -Parent $installFull
$installLeaf = Split-Path -Leaf $installFull
$dataParent = Split-Path -Parent $dataFull

if ($installFull -eq $sourceFull) { throw "InstallDir must differ from SourceDir (to keep the portable build as rollback)." }
if ($dataFull -eq $installFull -or $dataFull.StartsWith($installFull + '\')) { throw "DataDir must not be inside InstallDir; use a separate %LOCALAPPDATA% data path." }
if ($MigrateData -and ($legacyFull -eq $dataFull)) { throw "LegacyDataDir and DataDir are the same; nothing to migrate." }

# ----- Preflight: existing install may only be replaced if it is a previous LanClip install -----
$installExists = Test-Path -LiteralPath $installFull
if ($installExists) {
    if (-not (Test-Path -LiteralPath $installFull -PathType Container)) { throw "InstallDir exists but is not a directory: $installFull" }
    $installFiles = @(Get-ChildItem -LiteralPath $installFull -Recurse -File -Force -ErrorAction SilentlyContinue)
    $isLanClipInstall = (Test-Path -LiteralPath (Join-Path $installFull 'lanclip-installed.flag')) -or ($installFiles.Count -eq 0)
    if (-not $isLanClipInstall) { throw "InstallDir exists and is not a LanClip install; refusing to replace: $installFull" }
}

# ----- Preflight: data migration target/source -----
$dataTargetHasFiles = $false
if ($MigrateData) {
    if (-not (Test-Path -LiteralPath $legacyFull -PathType Container)) { throw "Legacy data directory not found: $legacyFull" }
    $legacyFiles = @(Get-ChildItem -LiteralPath $legacyFull -Recurse -File -Force)
    if ($legacyFiles.Count -eq 0) { throw "Legacy data directory is empty; refusing to create an empty migrated profile: $legacyFull" }
    if (Test-Path -LiteralPath $dataFull) {
        if (-not (Test-Path -LiteralPath $dataFull -PathType Container)) { throw "DataDir exists but is not a directory: $dataFull" }
        $existingDataFiles = @(Get-ChildItem -LiteralPath $dataFull -Recurse -File -Force)
        if ($existingDataFiles.Count -gt 0) {
            throw "Target data already contains $($existingDataFiles.Count) file(s): $dataFull. Refusing to overwrite; move it aside or pass -DataDir <new path>."
        }
        $dataTargetHasFiles = $false
    }
}

if (-not (Test-Path -LiteralPath $installParent)) { New-Item -ItemType Directory -Force -Path $installParent | Out-Null }
if (-not (Test-Path -LiteralPath $dataParent)) { New-Item -ItemType Directory -Force -Path $dataParent | Out-Null }
if (-not (Test-Path -LiteralPath $BackupRoot)) { New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null }

$appStage = Join-Path $installParent ('.' + $installLeaf + '.staging-' + $stamp + '-' + $guid)
$dataStage = Join-Path $dataParent ('.' + (Split-Path -Leaf $dataFull) + '.staging-' + $stamp + '-' + $guid)
$installBackup = $null
$dataBackup = $null
$appMoved = $false
$oldInstallMoved = $false
$dataMoved = $false

try {
    # 1) Stage & verify the app (no data directory, no inherited marker).
    Copy-Tree -From $sourceFull -To $appStage -ExcludeTopData
    $sourceManifest = @(Get-TreeManifest -Root $sourceFull -ExcludeTopData)
    $appManifest = @(Get-TreeManifest -Root $appStage)
    Compare-Manifests -A $sourceManifest -B $appManifest -Label 'App staging'
    $marker = Join-Path $appStage 'lanclip-installed.flag'
    Set-Content -LiteralPath $marker -Value ("installed-at=$stamp`nsource={0}`n" -f $sourceFull) -Encoding UTF8
    $appFiles = @(Get-ChildItem -LiteralPath $appStage -Recurse -File -Force)
    Write-Host "Staged app: $appStage ($($appFiles.Count) files; exe SHA-256 $((Get-FileHash -LiteralPath (Join-Path $appStage 'LanClip.exe') -Algorithm SHA256).Hash))"

    # 2) Stage & verify data BEFORE touching the live install or data.
    if ($MigrateData) {
        $sourceDataManifest = @(Get-TreeManifest -Root $legacyFull)
        $dataBackup = Join-Path $BackupRoot ('data-' + $stamp + '-' + $guid)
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
        if ($appMoved -and (Test-Path -LiteralPath $installFull)) { try { Remove-Item -LiteralPath $installFull -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
        if ($oldInstallMoved -and $installBackup -and (Test-Path -LiteralPath $installBackup)) { try { Move-Item -LiteralPath $installBackup -Destination $installFull -ErrorAction SilentlyContinue } catch { } }
        throw
    }

    # 4) Commit data. On failure, roll back the app swap so the old install + old data stay usable.
    if ($MigrateData) {
        try {
            if (Test-Path -LiteralPath $dataFull) {
                $remaining = @(Get-ChildItem -LiteralPath $dataFull -Recurse -File -Force -ErrorAction SilentlyContinue)
                if ($remaining.Count -gt 0) { throw "Target data became non-empty during migration: $dataFull" }
                Remove-Item -LiteralPath $dataFull -Recurse -Force -ErrorAction Stop
            }
            Move-Item -LiteralPath $dataStage -Destination $dataFull -ErrorAction Stop
            $dataMoved = $true
            $installedDataManifest = @(Get-TreeManifest -Root $dataFull)
            Compare-Manifests -A $sourceDataManifest -B $installedDataManifest -Label 'Installed data'
        }
        catch {
            if ($dataMoved -and (Test-Path -LiteralPath $dataFull)) { try { Remove-Item -LiteralPath $dataFull -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
            if ($dataStage -and (Test-Path -LiteralPath $dataStage)) { try { Remove-Item -LiteralPath $dataStage -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
            if ($appMoved -and (Test-Path -LiteralPath $installFull)) { try { Remove-Item -LiteralPath $installFull -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
            if ($oldInstallMoved -and $installBackup -and (Test-Path -LiteralPath $installBackup)) { try { Move-Item -LiteralPath $installBackup -Destination $installFull -ErrorAction SilentlyContinue } catch { } }
            throw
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
finally {
    if ($appStage -and (Test-Path -LiteralPath $appStage)) {
        try { Remove-VerifiedTemp -Path $appStage -ExpectedParent $installParent -NamePrefix ('.' + $installLeaf + '.staging-') } catch { Write-Warning "staging cleanup: $($_.Exception.Message)" }
    }
    if ($dataStage -and (Test-Path -LiteralPath $dataStage)) {
        try { Remove-VerifiedTemp -Path $dataStage -ExpectedParent $dataParent -NamePrefix ('.' + (Split-Path -Leaf $dataFull) + '.staging-') } catch { Write-Warning "data staging cleanup: $($_.Exception.Message)" }
    }
}
