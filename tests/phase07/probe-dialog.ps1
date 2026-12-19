# One-off probe: how do the old 0.1.4 modal dialogs (settings / clear-history) look via Win32 child windows?
# UIA Invoke opening a modal dialog blocks UIA provider reads, so the baseline script uses Win32 messages instead.
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-dialog.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$baseline = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact'
$runRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-dialog-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
Copy-Item -LiteralPath $baseline -Destination (Join-Path $runRoot 'app') -Recurse -Force
$exe = Join-Path $runRoot 'app\LanClip.exe'
$data = Join-Path $runRoot 'data'
New-Item -ItemType Directory -Force -Path $data | Out-Null
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-PROBE-PC'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = (Join-Path $runRoot 'app')
$psi.ArgumentList.Add('--data-dir'); $psi.ArgumentList.Add($data); $psi.ArgumentList.Add('--port'); $psi.ArgumentList.Add("$port")
$p = [System.Diagnostics.Process]::Start($psi)
$src = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class ProbeWin {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr p, EnumProc e, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  public static string[] Tops(int pid){ var r=new List<string>(); EnumWindows((h,x)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+sb.ToString()); } return true; }, IntPtr.Zero); return r.ToArray(); }
  public static string[] Children(long parent){ var r=new List<string>(); EnumChildWindows(new IntPtr(parent),(h,x)=>{ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); var cb=new StringBuilder(256); GetClassName(h,cb,cb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+cb.ToString()+"|"+sb.ToString()); return true; }, IntPtr.Zero); return r.ToArray(); }
  public static bool Click(long h){ return PostMessage(new IntPtr(h),0x00F5,IntPtr.Zero,IntPtr.Zero); }
  public static bool MouseClick(long h, int x, int y){ bool a=PostMessage(new IntPtr(h),0x0201,(IntPtr)1,(IntPtr)((y<<16)|(x&0xffff))); System.Threading.Thread.Sleep(60); bool b=PostMessage(new IntPtr(h),0x0202,IntPtr.Zero,(IntPtr)((y<<16)|(x&0xffff))); return a&&b; }
}
'@
Add-Type -TypeDefinition $src
try {
  $ok = $false
  for ($i = 0; $i -lt 80; $i++) { try { $r = Invoke-WebRequest "http://127.0.0.1:$port/api/ping" -UseBasicParsing -TimeoutSec 1; if ($r.StatusCode -eq 200) { $ok = $true; break } } catch {}; Start-Sleep -Milliseconds 250 }
  for ($i = 0; $i -lt 80; $i++) { if ((Test-Path (Join-Path $data 'logs\app.log')) -and ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'tray initialization finished')) { break }; Start-Sleep -Milliseconds 250 }
  Start-Sleep -Milliseconds 500
  $tops = [ProbeWin]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $main = ($tops | Where-Object { $_.V -eq '1' -and $_.T -match '^LanClip\s*·' } | Select-Object -First 1).H
  Write-Host "main=0x$($main.ToString('X'))"
  Write-Host '=== main children (text non-empty) ==='
  $kids = [ProbeWin]::Children($main) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
  $kids | Where-Object { $_.T } | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) [$($_.C -replace 'WindowsForms10\.','')] '$($_.T -replace '\d{3} \d{3}','<code>')'" }
  $settingsBtn = ($kids | Where-Object { $_.T -match '连接设置|^设置$' } | Select-Object -First 1).H
  Write-Host "settings button hwnd=0x$($settingsBtn.ToString('X')) -> PostMessage BM_CLICK"
  [void][ProbeWin]::Click($settingsBtn)
  Start-Sleep -Milliseconds 1200
  Write-Host '=== tops after settings click ==='
  $tops2 = [ProbeWin]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $tops2 | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) '$($_.T)'" }
  $dlg = ($tops2 | Where-Object { $_.V -eq '1' -and $_.T -eq '设置' } | Select-Object -First 1).H
  if ($dlg) {
    Write-Host '=== settings dialog children ==='
    [ProbeWin]::Children($dlg) | ForEach-Object { $q = $_ -split '\|',4; "0x$([long]$q[0] | % ToString('X')) v=$($q[1]) [$($q[2] -replace 'WindowsForms10\.','')] '$($q[3])'" } | Select-Object -First 40
    $cancel = [ProbeWin]::Children($dlg) | ForEach-Object { $q = $_ -split '\|',4; if ($q[3] -eq '取消') { $q[0] } } | Select-Object -First 1
    Write-Host "cancel hwnd=$cancel -> BM_CLICK"
    if ($cancel) { [void][ProbeWin]::Click([long]$cancel); Start-Sleep -Milliseconds 800 }
  }
  Write-Host '=== clear-history link click ==='
  $kids2 = [ProbeWin]::Children($main) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
  $clr = ($kids2 | Where-Object { $_.T -eq '清空历史' } | Select-Object -First 1)
  Write-Host "clear control hwnd=0x$($clr.H.ToString('X')) visible=$($clr.V) class=$($clr.C)"
  [void][ProbeWin]::MouseClick($clr.H, 10, 8)
  Start-Sleep -Milliseconds 1200
  $tops3 = [ProbeWin]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $tops3 | ForEach-Object { "0x$($_.H.ToString('X')) v=$($_.V) '$($_.T)'" }
}
finally {
  try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
  Start-Sleep -Milliseconds 400
  try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}

