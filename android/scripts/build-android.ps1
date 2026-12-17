#requires -Version 5.1
<#
.SYNOPSIS
    Build LanClip for Android (debug APK) and run the JVM unit tests.

.DESCRIPTION
    Reproducible one-shot build for this checkout:
      1. JAVA_HOME   -> C:\Android\jdk  (JDK 21; JDK 17 also works)
      2. ANDROID_HOME -> C:\Android\Sdk (needs platforms/android-37.1)
      3. Runs Gradle 8.13 (wrapper) tasks: assembleDebug + testDebugUnitTest
      4. Gradle copies the APK to build\outputs\LanClip-android.apk

    The first run may download Gradle/AGP/AndroidX/zxing artifacts and build-tools 35.0.0.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\build-android.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\build-android.ps1 -SkipTests -Clean
#>
[CmdletBinding()]
param(
    [string]$JavaHome = 'C:\Android\jdk',
    [string]$AndroidSdk = 'C:\Android\Sdk',
    [switch]$Clean,
    [switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$androidDir = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $androidDir 'settings.gradle'))) {
    throw "settings.gradle not found next to scripts\; run this script from the android directory."
}
if (-not (Test-Path (Join-Path $JavaHome 'bin\java.exe'))) {
    throw "JDK not found at '$JavaHome'. Pass -JavaHome <jdk>."
}
if (-not (Test-Path (Join-Path $AndroidSdk 'platforms'))) {
    throw "Android SDK not found at '$AndroidSdk'. Pass -AndroidSdk <sdk>."
}

$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidSdk
$env:ANDROID_SDK_ROOT = $AndroidSdk

$gradle = Join-Path $androidDir 'gradlew.bat'
if (-not (Test-Path $gradle)) {
    $cached = 'C:\Users\zpw\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat'
    if (Test-Path $cached) {
        Write-Host "gradlew.bat missing; falling back to cached Gradle 8.13: $cached"
        $gradle = $cached
    } else {
        $gradle = 'gradle'
    }
}

Write-Host "== LanClip Android build =="
Write-Host "project : $androidDir"
Write-Host "JAVA_HOME: $env:JAVA_HOME"
Write-Host "SDK     : $env:ANDROID_HOME"
Write-Host "gradle  : $gradle"

if ($Clean) {
    & $gradle -p $androidDir clean --console=plain
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$tasks = @('assembleDebug')
if (-not $SkipTests) {
    $tasks += 'testDebugUnitTest'
}
& $gradle -p $androidDir @tasks --console=plain
if ($LASTEXITCODE -ne 0) {
    Write-Host 'BUILD FAILED (see the Gradle output above).'
    exit $LASTEXITCODE
}

$apk = Join-Path $androidDir 'build\outputs\LanClip-android.apk'
if (-not (Test-Path $apk)) {
    throw "Build finished but APK was not found at $apk"
}
$item = Get-Item $apk
Write-Host ''
Write-Host ("APK     : {0} ({1:N0} bytes, {2})" -f $item.FullName, $item.Length, $item.LastWriteTime)
Write-Host ("Tests   : {0}" -f ($(if ($SkipTests) { 'skipped (-SkipTests)' } else { 'testDebugUnitTest passed' })))
