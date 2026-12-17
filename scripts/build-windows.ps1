param(
    [switch]$FrameworkDependent,
    [string]$Runtime = 'win-x64',
    [string]$OutputDir
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'windows\LanClip.Windows.csproj'
$defaultOut = Join-Path $root 'dist\LanClip-win-x64'
if (-not $OutputDir -and (Test-Path -LiteralPath $defaultOut)) {
    $resolvedDefault = (Resolve-Path -LiteralPath $defaultOut).Path
    if ($resolvedDefault -eq $defaultOut) { Remove-Item -LiteralPath $resolvedDefault -Recurse -Force }
}
$out = if ($OutputDir) { [IO.Path]::GetFullPath($OutputDir) } else { $defaultOut }
New-Item -ItemType Directory -Force -Path $out | Out-Null

$publishArgs = @(
    'publish', $project,
    '-c', 'Release',
    '-r', $Runtime,
    '--nologo',
    '-v', 'minimal',
    '-o', $out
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

Write-Host "Publishing LanClip Windows ($Runtime)..."
& dotnet @publishArgs
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }

$exe = Join-Path $out 'LanClip.exe'
if (-not (Test-Path $exe)) { throw "Published executable not found: $exe" }

# Convenience copies inside the portable folder.
$readme = Join-Path $root 'README.md'
if (Test-Path $readme) { Copy-Item -Force $readme (Join-Path $out 'README.md') }
Copy-Item -Force (Join-Path $root 'scripts\allow-firewall.ps1') (Join-Path $out 'allow-firewall.ps1')

$item = Get-Item $exe
Write-Host ("Done: {0} ({1:N1} MB)" -f $item.FullName, ($item.Length / 1MB))
