param(
    [switch]$SkipWindowsBuild,
    [switch]$RebuildAndroid,
    [string]$Runtime = 'win-x64'
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$dist = Join-Path $root 'dist'
$winOut = Join-Path $dist 'LanClip-win-x64'
New-Item -ItemType Directory -Force -Path $dist | Out-Null

if (-not $SkipWindowsBuild) {
    & (Join-Path $root 'scripts\build-windows.ps1') -Runtime $Runtime
    if ($LASTEXITCODE -ne 0) { throw "Windows build failed with exit code $LASTEXITCODE" }
} else {
    $existingExe = Join-Path $winOut 'LanClip.exe'
    if (-not (Test-Path $existingExe)) { throw "Windows build not found at $existingExe (run without -SkipWindowsBuild)" }
    Write-Host "Using existing Windows build: $existingExe"
}

if ($RebuildAndroid) {
    & (Join-Path $root 'android\scripts\build-android.ps1')
    if ($LASTEXITCODE -ne 0) { throw "Android build failed with exit code $LASTEXITCODE" }
}

$apkSource = Join-Path $root 'android\build\outputs\LanClip-android.apk'
if (-not (Test-Path $apkSource)) {
    throw "Android APK not found at $apkSource. Build it with android\scripts\build-android.ps1 (or rerun deploy.ps1 -RebuildAndroid)."
}
Copy-Item -Force $apkSource (Join-Path $dist 'LanClip-android.apk')

Copy-Item -Force (Join-Path $root 'README.md') (Join-Path $dist 'README.md')
if (Test-Path (Join-Path $root 'CHANGELOG.md')) { Copy-Item -Force (Join-Path $root 'CHANGELOG.md') (Join-Path $dist 'CHANGELOG.md') }
Copy-Item -Force (Join-Path $root 'scripts\allow-firewall.ps1') (Join-Path $dist 'allow-firewall.ps1')

$exe = Join-Path $winOut 'LanClip.exe'
$apk = Join-Path $dist 'LanClip-android.apk'
Write-Host ''
Write-Host 'LanClip deliverables are ready:'
Write-Host ("  Desktop : {0} ({1:N1} MB)" -f $exe, ((Get-Item $exe).Length / 1MB))
Write-Host ("  Android : {0} ({1:N1} MB)" -f $apk, ((Get-Item $apk).Length / 1MB))
Write-Host ("  README  : {0}" -f (Join-Path $dist 'README.md'))
Write-Host ''
Write-Host 'Phone cannot connect? Run allow-firewall.ps1 as administrator (or the copy next to LanClip).'
Write-Host ''
Write-Host 'Note: deploy.ps1 only publishes build artifacts under dist\ and copies docs/APK.'
Write-Host 'It does not install to LocalAppData or touch %LOCALAPPDATA%\LanClip\data.'
Write-Host 'For the normal user install (Medium-labeled directory) + data migration, run scripts\install-windows.ps1.'
