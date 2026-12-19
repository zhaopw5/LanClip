# One-off probe: old 0.1.4 "清空历史" LinkLabel -> confirm dialog, via seeded synthetic history + Win32.
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-link2.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$baseline = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact'
$runRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-link-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
Copy-Item -LiteralPath $baseline -Destination (Join-Path $runRoot 'app') -Recurse -Force
$exe = Join-Path $runRoot 'app\LanClip.exe'
$data = Join-Path $runRoot 'data'; New-Item -ItemType Directory -Force -Path $data | Out-Null
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-PROBE-PC'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$txt = 'QA probe seeded text'
$sha = (([System.Security.Cryptography.SHA256]::Create()).ComputeHash([Text.Encoding]::UTF8.GetBytes($txt)) | ForEach-Object { $_.ToString('x2') }) -join ''
$clip = [ordered]@{ id = 'c_0123456789abcdef'; seq = 1; kind = 'text'; text = $txt; size = [Text.Encoding]::UTF8.GetByteCount($txt); chars = $txt.Length; createdAt = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); source = 'pc'; sourceName = 'QA-PROBE-PC'; sha256 = $sha }
[IO.File]::WriteAllText((Join-Path $data 'history.json'), (@{ nextSeq = 2; clips = @($clip) } | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = (Join-Path $runRoot 'app')
$psi.ArgumentList.Add('--data-dir'); $psi.ArgumentList.Add($data); $psi.ArgumentList.Add('--port'); $psi.ArgumentList.Add("$port")
$p = [System.Diagnostics.Process]::Start($psi)
$src = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class ProbeWin2 {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr p, EnumProc e, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] private static extern bool GetClientRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] private struct RECT { public int Left,Top,Right,Bottom; }
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static string[] Tops(int pid){ var r=new List<string>(); EnumWindows((h,x)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+sb.ToString()); } return true; }, IntPtr.Zero); return r.ToArray(); }
  public static string[] Children(long parent){ var r=new List<string>(); EnumChildWindows(new IntPtr(parent),(h,x)=>{ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); var cb=new StringBuilder(256); GetClassName(h,cb,cb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+cb.ToString()+"|"+sb.ToString()); return true; }, IntPtr.Zero); return r.ToArray(); }
  public static bool Click(long h){ return PostMessage(new IntPtr(h),0x00F5,IntPtr.Zero,IntPtr.Zero); }
  public static bool CenterClick(long h, uint down, uint up){ RECT r; if(!GetClientRect(new IntPtr(h), out r)) return false; int x=(r.Right-r.Left)/2, y=(r.Bottom-r.Top)/2; long lp=(y<<16)|(x&0xffff); bool a=PostMessage(new IntPtr(h),down,(IntPtr)1,(IntPtr)lp); System.Threading.Thread.Sleep(80); bool b=PostMessage(new IntPtr(h),up,IntPtr.Zero,(IntPtr)lp); return a&&b; }
}
'@
Add-Type -TypeDefinition $src
try {
  for ($i = 0; $i -lt 100; $i++) { if ((Test-Path (Join-Path $data 'logs\app.log')) -and ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'tray initialization finished')) { break }; Start-Sleep -Milliseconds 250 }
  Start-Sleep -Milliseconds 800
  $tops = [ProbeWin2]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $main = ($tops | Where-Object { $_.V -eq '1' -and $_.T -match '^LanClip\s*·' } | Select-Object -First 1).H
  $kids = [ProbeWin2]::Children($main) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
  Write-Host '=== interesting main children ==='
  $kids | Where-Object { $_.T -match '清空|同步当前|连接设置|简体|条|历史' } | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) [$($_.C -replace 'WindowsForms10\.','')] '$($_.T)'" }
  $psi2 = [System.Diagnostics.ProcessStartInfo]::new(); $psi2.FileName = 'pwsh'; $psi2.UseShellExecute = $false; $psi2.CreateNoWindow = $true
  foreach ($a in @('-NoProfile','-File',(Join-Path $PSScriptRoot 'uia-invoke.ps1'),'-TargetPid',"$($p.Id)",'-Name','清空历史','-ControlType','Hyperlink','-TimeoutSec','25')) { $psi2.ArgumentList.Add($a) }
  $child = [System.Diagnostics.Process]::Start($psi2)
  Write-Host "started async UIA invoke child pid=$($child.Id)"
  for ($i = 0; $i -lt 40; $i++) { $topsA = [ProbeWin2]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }; if ($topsA | Where-Object { $_.V -eq '1' -and $_.T -match '清空|Clear' }) { break }; Start-Sleep -Milliseconds 150 }
  Start-Sleep -Milliseconds 300
  $tops2 = [ProbeWin2]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  Write-Host '=== tops after mouse click ==='
  $tops2 | Where-Object { $_.V -eq '1' } | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) '$($_.T)'" }
  $dlg = ($tops2 | Where-Object { $_.V -eq '1' -and $_.T -match '清空|Clear' } | Select-Object -First 1)
  if ($dlg) {
    Write-Host "=== dialog children ==="
    $dk = [ProbeWin2]::Children($dlg.H) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
    $dk | Where-Object { $_.T } | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) [$($_.C -replace 'WindowsForms10\.','')] '$($_.T -replace '\s+',' ')'" }
    $btn = ($dk | Where-Object { $_.T -match '^(清空历史|清空|确认|确定|Clear history)$' } | Select-Object -Last 1)
    Write-Host "confirm candidate hwnd=0x$($btn.H.ToString('X')) text='$($btn.T)'"
    if ($btn) { [void][ProbeWin2]::Click($btn.H); Start-Sleep -Milliseconds 1000 }
    $hist = Get-Content (Join-Path $data 'history.json') -Raw -Encoding UTF8
    Write-Host "history.json after: $hist"
    $log = Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8
    Write-Host ('log clear lines: ' + (($log -split "`n" | Where-Object { $_ -match 'clear|清空' }) -join ' ;; '))
  }
}
finally {
  try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
  Start-Sleep -Milliseconds 400
  try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}

