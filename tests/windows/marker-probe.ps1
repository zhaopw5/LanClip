# Reads one installed-marker fixture using scripts/installed-marker.ps1. Run under Windows PowerShell 5.1
# and PowerShell 7 to prove identical marker parsing. Output: OK|Status|Format|DataDir  or  ERROR|message
param([Parameter(Mandatory = $true)][string]$InstallDir)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $repo 'scripts\installed-marker.ps1')
try {
    $r = Read-InstalledMarker -InstallDirectory $InstallDir
    Write-Output ("OK|{0}|{1}|{2}" -f $r.Status, $r.Format, $r.DataDir)
}
catch {
    $msg = ($_.Exception.Message -replace '\s+', ' ').Trim()
    Write-Output ("ERROR|{0}" -f $msg)
    exit 3
}
