<#
    为 LanClip 添加 Windows 防火墙入站规则（TCP，仅用于局域网同步）。

    为什么需要：Windows 默认会拦截来自手机等其它设备的入站连接。
    Windows 热点 / 手机热点常被系统识别为“公用网络”，只勾选“专用网络”往往会连不上，
    所以这里对“专用”和“公用”配置文件都放行。LanClip 服务端自身仍只接受私网来源并需要配对令牌。

    用法：右键“以管理员身份运行”，或在终端运行：
        powershell -ExecutionPolicy Bypass -File .\allow-firewall.ps1
        powershell -ExecutionPolicy Bypass -File .\allow-firewall.ps1 -Port 8765
    如果你在 LanClip 设置里改了端口，请用 -Port 指定新端口。
#>
param(
    [int]$Port = 8765,
    [string]$ProgramPath,
    [switch]$NoElevate
)

$ErrorActionPreference = 'Stop'
if ($Port -lt 1024 -or $Port -gt 65535) { throw "端口需在 1024–65535 之间 / Port must be 1024–65535" }

if (-not $ProgramPath) {
    $candidates = @(
        (Join-Path $PSScriptRoot 'LanClip.exe'),
        (Join-Path $PSScriptRoot '..\dist\LanClip-win-x64\LanClip.exe'),
        (Join-Path $PSScriptRoot '..\windows\bin\Release\net10.0-windows\LanClip.exe')
    )
    $found = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($found) { $ProgramPath = [IO.Path]::GetFullPath($found) }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($NoElevate) { throw "需要管理员权限 / Administrator rights required. 请右键以管理员身份运行。" }
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'), '-Port', $Port)
    if ($ProgramPath) { $arguments += @('-ProgramPath', ('"' + $ProgramPath + '"')) }
    Write-Host '正在请求管理员权限，请在弹出的 UAC 窗口点“是”… / Requesting administrator permission...'
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments
    exit 0
}

$ruleName = "LanClip LAN clipboard (TCP $Port)"
Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue

$params = @{
    DisplayName = $ruleName
    Direction   = 'Inbound'
    Action      = 'Allow'
    Protocol    = 'TCP'
    LocalPort   = $Port
    Profile     = 'Any'
    Description = 'LanClip local clipboard sync. The app itself only accepts private-network sources and requires pairing.'
}
if ($ProgramPath -and (Test-Path -LiteralPath $ProgramPath)) {
    $params['Program'] = $ProgramPath
    Write-Host "Program: $ProgramPath"
}
New-NetFirewallRule @params | Out-Null
Write-Host "已添加防火墙入站规则: $ruleName（专用 + 公用配置文件，仅 TCP $Port）"
Write-Host "Firewall rule added. If you change the port in LanClip settings, run this script again with -Port <new port>."
