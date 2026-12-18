# Shared parser for the installed marker (lanclip-installed.flag), used by install-windows.ps1.
# Phase 05-R: this file is dot-sourced by tests under BOTH Windows PowerShell 5.1 and PowerShell 7
# so both runtimes parse the same marker fixture identically. It is compatible with both runtimes;
# do not use Path.IsPathFullyQualified (absent in .NET Framework 4.8) or other PS7-only syntax.
#
# Marker format written by the installer:
#   format=2
#   installed-at=<stamp>
#   source=<build dir>
#   data-dir=<fully-qualified data directory>
#
# Legacy markers (installed before Phase 05) have installed-at/source but no format/data-dir and are
# reported as Status=Legacy (the caller falls back to %LOCALAPPDATA%\LanClip\data). A marker that
# exists but cannot be read, is malformed, or carries an invalid data-dir is an ERROR: the parser
# throws instead of silently falling back, so rollback/upgrade never guesses the wrong data path.

function Test-InstalledMarkerFullyQualifiedPath {
    param([string]$Candidate)
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return $false }
    if ($Candidate -match '^[A-Za-z]:[\\/]') { return $true }
    if ($Candidate -match '^\\\\[^\\/]+[\\/][^\\/]+') { return $true }
    return $false
}

function Read-InstalledMarker {
    param([Parameter(Mandatory = $true)][string]$InstallDirectory)

    $installFull = [IO.Path]::GetFullPath($InstallDirectory).TrimEnd('\')
    $markerPath = Join-Path $installFull 'lanclip-installed.flag'
    $result = [pscustomobject]@{
        Status     = 'Missing'
        Format     = 0
        DataDir    = $null
        MarkerPath = $markerPath
    }

    if (-not (Test-Path -LiteralPath $markerPath)) { return $result }
    if (Test-Path -LiteralPath $markerPath -PathType Container) {
        throw "Installed marker path is a directory, not a file: $markerPath"
    }
    try {
        $lines = [IO.File]::ReadAllLines($markerPath)
    }
    catch {
        throw "Cannot read installed marker '$markerPath': $($_.Exception.Message)"
    }

    $formatValue = 0
    $hasFormat = $false
    $dataValues = @()
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $line = $lines[$i].Trim()
        if ($line.Length -eq 0 -or $line.StartsWith('#')) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -le 0) {
            throw "Malformed installed marker line $($i + 1) in '$markerPath' (expected key=value)"
        }
        $key = $line.Substring(0, $eq).Trim()
        $value = $line.Substring($eq + 1).Trim()
        if ($key.Equals('format', [StringComparison]::OrdinalIgnoreCase)) {
            if ($value -notmatch '^\d+$') {
                throw "Invalid format value on line $($i + 1) in '$markerPath'"
            }
            $formatValue = [int]$value
            $hasFormat = $true
            if ($formatValue -lt 1 -or $formatValue -gt 2) {
                throw "Unsupported installed marker format '$formatValue' in '$markerPath' (this installer understands format 2 and legacy markers)"
            }
        }
        elseif ($key.Equals('data-dir', [StringComparison]::OrdinalIgnoreCase)) {
            $dataValues += $value
        }
        # installed-at/source and unknown keys are informational/future fields; ignored here.
    }

    $dataDir = $null
    if ($dataValues.Count -gt 0) {
        if ($dataValues.Count -gt 1) {
            $normalized = @()
            foreach ($raw in $dataValues) {
                if (-not (Test-InstalledMarkerFullyQualifiedPath -Candidate ($raw.Trim().Trim('"')))) {
                    throw "Invalid data-dir in '$markerPath' (not a fully-qualified path)"
                }
                $normalized += [IO.Path]::GetFullPath($raw.Trim().Trim('"')).TrimEnd('\')
            }
            $distinct = @($normalized | Select-Object -Unique)
            if ($distinct.Count -gt 1) {
                throw "Conflicting data-dir values in '$markerPath'"
            }
            $dataDir = $distinct[0]
        }
        else {
            $candidate = $dataValues[0].Trim().Trim('"')
            if ($candidate.Length -eq 0) {
                throw "Empty data-dir in '$markerPath'"
            }
            if (-not (Test-InstalledMarkerFullyQualifiedPath -Candidate $candidate)) {
                throw "Invalid data-dir '$candidate' in '$markerPath' (must be a fully-qualified path)"
            }
            if ($candidate -match '^[A-Za-z]:[\\/]?$') {
                throw "Invalid data-dir '$candidate' in '$markerPath' (drive root is not a data directory)"
            }
            try {
                $dataDir = [IO.Path]::GetFullPath($candidate).TrimEnd('\')
            }
            catch {
                throw "Invalid data-dir '$candidate' in '$markerPath': $($_.Exception.Message)"
            }
            if ([string]::IsNullOrWhiteSpace($dataDir)) {
                throw "Invalid data-dir in '$markerPath'"
            }
        }
    }
    elseif ($hasFormat -and $formatValue -ge 2) {
        throw "format=2 installed marker is missing data-dir: $markerPath"
    }

    if ($dataDir) {
        $result.Status = 'Ok'
        if ($hasFormat) { $result.Format = $formatValue } else { $result.Format = 0 }
        $result.DataDir = $dataDir
    }
    else {
        $result.Status = 'Legacy'
        if ($hasFormat) { $result.Format = $formatValue } else { $result.Format = 0 }
    }
    return $result
}
