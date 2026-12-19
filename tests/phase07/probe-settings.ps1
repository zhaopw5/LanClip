# One-off probe: old 0.1.4 settings dialog opened via Win32 BM_CLICK: can UIA read/set values? Does WM_SETTEXT work?
$ErrorActionPreference = 'Stop'

# R1-1 default safe gate: this probe launches a real old 0.1.4 LanClip program,
# which registers a clipboard listener / may write the OS clipboard; default = SKIP before any launch/copy/runRoot.
. (Join-Path $PSScriptRoot 'clipboard-safety.ps1')
if (-not (Test-P7IsolatedSession)) {
    Write-P7Skip -Entry 'probe-settings.ps1' -Reason 'launches a real old 0.1.4 LanClip program (clipboard listener; may read/write the OS clipboard); default = SKIP before launching/copying anything. Independent test session/VM only (LANCLIP_CLIPBOARD_ISOLATION=independent-session + LANCLIP_CLIPBOARD_VM=1); new-build suppression seam not yet integrated. No OS clipboard access.'
    exit 0
}
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$baseline = Join-Path $repo '.tmp\phase07\baseline\windows\phase05r-artifact'
$runRoot = Join-Path $env:LOCALAPPDATA ('LanClipTrayAB\phase07\qa-probe-settings-' + (Get-Date -Format 'HHmmss'))
New-Item -ItemType Directory -Force -Path $runRoot | Out-Null
Copy-Item -LiteralPath $baseline -Destination (Join-Path $runRoot 'app') -Recurse -Force
$exe = Join-Path $runRoot 'app\LanClip.exe'; $data = Join-Path $runRoot 'data'; New-Item -ItemType Directory -Force -Path $data | Out-Null
$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
[IO.File]::WriteAllText((Join-Path $data 'settings.json'), (@{ language = 'zh'; port = $port; serverName = 'QA-PROBE-PC'; autoStart = $false; selectedHost = $null } | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
$psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.FileName = $exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = (Join-Path $runRoot 'app')
$psi.ArgumentList.Add('--data-dir'); $psi.ArgumentList.Add($data); $psi.ArgumentList.Add('--port'); $psi.ArgumentList.Add("$port")
$p = [System.Diagnostics.Process]::Start($psi)
$src = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class ProbeWin3 {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr p, EnumProc e, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  public static string[] Tops(int pid){ var r=new List<string>(); EnumWindows((h,x)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+sb.ToString()); } return true; }, IntPtr.Zero); return r.ToArray(); }
  public static string[] Children(long parent){ var r=new List<string>(); EnumChildWindows(new IntPtr(parent),(h,x)=>{ var sb=new StringBuilder(1024); GetWindowText(h,sb,sb.Capacity); var cb=new StringBuilder(256); GetClassName(h,cb,cb.Capacity); r.Add(h.ToInt64()+"|"+(IsWindowVisible(h)?1:0)+"|"+cb.ToString()+"|"+sb.ToString()); return true; }, IntPtr.Zero); return r.ToArray(); }
  public static bool Click(long h){ return PostMessage(new IntPtr(h),0x00F5,IntPtr.Zero,IntPtr.Zero); }
}
'@
Add-Type -TypeDefinition $src
Add-Type -AssemblyName UIAutomationClient; Add-Type -AssemblyName UIAutomationTypes
try {
  for ($i = 0; $i -lt 100; $i++) { if ((Test-Path (Join-Path $data 'logs\app.log')) -and ((Get-Content (Join-Path $data 'logs\app.log') -Raw -Encoding UTF8) -match 'tray initialization finished')) { break }; Start-Sleep -Milliseconds 250 }
  Start-Sleep -Milliseconds 700
  $tops = [ProbeWin3]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $main = ($tops | Where-Object { $_.V -eq '1' -and $_.T -match '^LanClip\s*·' } | Select-Object -First 1).H
  $kids = [ProbeWin3]::Children($main) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
  $setBtn = ($kids | Where-Object { $_.T -eq '连接设置' -and $_.V -eq '1' } | Select-Object -First 1).H
  [void][ProbeWin3]::Click($setBtn); Start-Sleep -Milliseconds 1200
  $tops2 = [ProbeWin3]::Tops($p.Id) | ForEach-Object { $q = $_ -split '\|',3; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; T = $q[2] } }
  $dlg = ($tops2 | Where-Object { $_.V -eq '1' -and $_.T -eq '设置' } | Select-Object -First 1).H
  Write-Host "settings dlg=0x$($dlg.ToString('X'))"
  # 1) UIA read/set test
  try {
    $el = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$dlg)
    $all = @($el.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition))
    Write-Host "UIA read ok: $($all.Count) elements"
    $edit = $null
    foreach ($e in $all) { try { if ($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Edit' -and $e.Current.Name -eq '这台电脑的名称') { $edit = $e; break } } catch {} }
    if ($edit) {
      $vp = $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
      Write-Host "UIA edit value before='$($vp.Current.Value)'"
      $vp.SetValue('QA-PROBE-2'); Start-Sleep -Milliseconds 250
      Write-Host "UIA edit value after='$($vp.Current.Value)'"
    } else { Write-Host 'UIA edit not found by name' }
  } catch { Write-Host "UIA failed: $($_.Exception.Message)" }
  # 2) readback via Win32
  $k2 = [ProbeWin3]::Children($dlg) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; V = $q[1]; C = $q[2]; T = $q[3] } }
  Write-Host ('Win32 edits now: ' + (($k2 | Where-Object { $_.C -match 'Edit' } | ForEach-Object { $_.T }) -join ' || '))
  # 3) try WM_SETTEXT on first Edit directly if UIA failed
  if (-not $edit -or $vp.Current.Value -ne 'QA-PROBE-2') {
    $firstEdit = ($k2 | Where-Object { $_.C -match 'Edit' } | Select-Object -First 1)
    [void][ProbeWin3]::SendMessage([IntPtr]$firstEdit.H, 0x000C, [IntPtr]::Zero, 'QA-PROBE-2')
    Start-Sleep -Milliseconds 250
    $k3 = [ProbeWin3]::Children($dlg) | ForEach-Object { $q = $_ -split '\|',4; [pscustomobject]@{ H = [long]$q[0]; C = $q[2]; T = $q[3] } }
    Write-Host ('Win32 edits after WM_SETTEXT: ' + (($k3 | Where-Object { $_.C -match 'Edit' } | ForEach-Object { $_.T }) -join ' || '))
  }
  $save = ($k2 | Where-Object { $_.T -eq '保存并应用' } | Select-Object -First 1).H
  Write-Host "click save hwnd=0x$($save.ToString('X'))"
  [void][ProbeWin3]::Click($save); Start-Sleep -Milliseconds 1000
  Write-Host '=== settings.json after ==='
  Get-Content (Join-Path $data 'settings.json') -Encoding UTF8
}
finally {
  try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; Wait-Process -Id $p.Id -Timeout 5 -ErrorAction SilentlyContinue } catch {}
  Start-Sleep -Milliseconds 400
  try { Remove-Item -LiteralPath $runRoot -Recurse -Force } catch { Write-Host "cleanup failed: $($_.Exception.Message)" }
}
