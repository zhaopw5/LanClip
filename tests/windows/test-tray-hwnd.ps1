# Phase 05-R: HWND stability / registration evidence for the dedicated tray message window.
# Isolated copy + data + free port under %LOCALAPPDATA%\LanClipTrayAB\trayhwnd; run with PowerShell 7 (UIA).
# Records: main HWND before/after hide, tray-bound HWND, IsWindow, external Shell_NotifyIconGetRect.
# Checks: 10 hide/restore cycles, --minimized start -> restore, hidden TaskbarCreated.
[CmdletBinding()]
param(
    [string]$SourceDir,
    [string]$WorkRoot
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $SourceDir) { $SourceDir = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase05r\artifact' }
if (-not $WorkRoot) { $WorkRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\trayhwnd' }
$sourceFull = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $sourceFull 'LanClip.exe'))) { throw "SourceDir missing LanClip.exe: $SourceDir" }
$workFull = [IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
$expectedRoot = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\trayhwnd')).TrimEnd('\')
if ($workFull -ne $expectedRoot) { throw "WorkRoot must be $expectedRoot (refusing to clean an unexpected path)" }
if (Test-Path -LiteralPath $workFull) { Remove-Item -LiteralPath $workFull -Recurse -Force }
New-Item -ItemType Directory -Force -Path $workFull | Out-Null
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$src = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class TrayHwndTest {
  private delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] private static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern uint RegisterWindowMessage(string s);
  [DllImport("shell32.dll")] private static extern int Shell_NotifyIconGetRect(ref NII id, out RECT r);
  [StructLayout(LayoutKind.Sequential)] private struct NII { public uint cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }
  [StructLayout(LayoutKind.Sequential)] private struct RECT { public int Left,Top,Right,Bottom; }
  private static string Title(IntPtr h) { var sb=new StringBuilder(512); GetWindowText(h,sb,sb.Capacity); return sb.ToString(); }
  public static long TrayHwnd(int pid) {
    long res=0; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid && Title(h)=="LanClip Tray Host") res=h.ToInt64(); return true; }, IntPtr.Zero); return res;
  }
  public static long MainHwnd(int pid) {
    long res=0; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ var t=Title(h); if(t.Contains("LanClip") && !t.Contains("关闭") && t.Contains("剪贴板")) res=h.ToInt64(); } return true; }, IntPtr.Zero); return res;
  }
  public static string IsWin(long h) { return IsWindow(new IntPtr(h)) ? "True" : "False"; }
  public static string IsVis(long h) { return IsWindowVisible(new IntPtr(h)) ? "True" : "False"; }
  public static int RectHr(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; return Shell_NotifyIconGetRect(ref id,out r); }
  public static string RectText(long h, uint uID) { var id=new NII{cbSize=(uint)Marshal.SizeOf(typeof(NII)),hWnd=new IntPtr(h),uID=uID,guidItem=Guid.Empty}; RECT r; int hr=Shell_NotifyIconGetRect(ref id,out r); return "hr=0x"+hr.ToString("X8")+" rect=("+r.Left+","+r.Top+","+r.Right+","+r.Bottom+")"; }
  public static bool PostClose(int pid) {
    bool posted=false; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid && IsWindowVisible(h) && Title(h).Contains("LanClip") && !Title(h).Contains("关闭")) { posted=PostMessage(h,0x0112,(IntPtr)0xF060,IntPtr.Zero)||posted; } return true; }, IntPtr.Zero); return posted;
  }
  public static int PostTaskbarCreated(int pid) { uint msg=RegisterWindowMessage("TaskbarCreated"); int n=0; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==(uint)pid){ if(PostMessage(h,msg,IntPtr.Zero,IntPtr.Zero)) n++; } return true; }, IntPtr.Zero); return n; }
}
'@
Add-Type -TypeDefinition $src
$uiaRoot=[System.Windows.Automation.AutomationElement]::RootElement
function Get-UiaButtons([int]$targetPid) { $names=@(); foreach($w in $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)){ if($w.Current.ProcessId -eq $targetPid){ foreach($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)){ if($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name){ $names+=$e.Current.Name } } } }; return $names }
function Click-Uia([int]$targetPid,[string]$name) { foreach($w in $uiaRoot.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)){ if($w.Current.ProcessId -eq $targetPid){ foreach($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)){ if($e.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $e.Current.Name -eq $name){ $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true } } } }; return $false }
function Wait-Until([scriptblock]$c,[int]$ms=8000){ $sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.ElapsedMilliseconds -lt $ms){ try{ if(& $c){ return $true } }catch{}; Start-Sleep -Milliseconds 150 }; return $false }
function Get-Log($d){ $p=Join-Path $d 'logs\app.log'; if(Test-Path $p){ (Get-Content $p -Raw) } else { '' } }
function Close-Dialog([int]$targetPid){ $sw=[Diagnostics.Stopwatch]::StartNew(); while($sw.ElapsedMilliseconds -lt 6000){ if((Get-UiaButtons $targetPid) -contains '退出程序'){ return $true }; [void][TrayHwndTest]::PostClose($targetPid); Start-Sleep -Milliseconds 300 }; return ((Get-UiaButtons $targetPid) -contains '退出程序') }
function Stop-TestPid([int]$targetPid,[string]$exe){ $proc=Get-CimInstance Win32_Process -Filter "ProcessId=$targetPid" -ErrorAction SilentlyContinue; if($proc -and $proc.ExecutablePath -eq $exe){ Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue; try{ Wait-Process -Id $targetPid -Timeout 5 -ErrorAction SilentlyContinue }catch{} } }
$script:passed=0; $script:failed=0
function Assert([string]$Name,[bool]$Condition,[string]$Detail=''){ if($Condition){ $script:passed++; Write-Host "PASS $Name" } else { $script:failed++; Write-Host "FAIL $Name $Detail" } }
$launched=New-Object System.Collections.ArrayList
$exe=Join-Path $workFull 'app\LanClip.exe'
function Launch([string]$data,[int]$port,[string[]]$extra=@()) { $psi=New-Object System.Diagnostics.ProcessStartInfo; $psi.FileName=$exe; $psi.Arguments="--data-dir `"$data`" --port $port " + ($extra -join ' '); $psi.WorkingDirectory=(Split-Path -Parent $exe); $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true; $p=[Diagnostics.Process]::Start($psi); [void]$launched.Add($p.Id); return $p }
function Get-FreePort { $l=[System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback,0); $l.Start(); $port=$l.LocalEndpoint.Port; $l.Stop(); return $port }
try {
  Copy-Item -LiteralPath $sourceFull -Destination (Join-Path $workFull 'app') -Recurse -Force
  Write-Host "Artifact: $exe"
  $port=Get-FreePort; $data=Join-Path $workFull 'data-loop'
  $p=Launch $data $port
  [void](Wait-Until { (Get-Log $data) -match 'tray initialization finished' } 15000); Start-Sleep -Milliseconds 500
  $tray0=[TrayHwndTest]::TrayHwnd($p.Id); $main0=[TrayHwndTest]::MainHwnd($p.Id)
  Write-Host "initial: mainHwnd=0x$($main0.ToString('X')) trayHwnd=0x$($tray0.ToString('X')) trayIsWindow=$([TrayHwndTest]::IsWin($tray0)) trayRect=$([TrayHwndTest]::RectText($tray0,1))"
  Assert 'initial dedicated tray message window exists' (($tray0 -ne 0) -and ($tray0 -ne $main0))
  Assert 'initial tray-bound HWND is a live window' ([TrayHwndTest]::IsWin($tray0) -eq 'True')
  Assert 'initial external GetRect(trayHwnd)=S_OK' ([TrayHwndTest]::RectHr($tray0,1) -eq 0) ([TrayHwndTest]::RectText($tray0,1))
  Assert 'initial log shows dedicated tray window + confirmed' (((Get-Log $data) -match 'tray message window created') -and ((Get-Log $data) -match 'systemRegistration=confirmed'))
  $mainChanged=0; $trayChanged=0; $bad=0; $hidePass=0; $restorePass=0
  for($i=1;$i -le 10;$i++){
    $mainBefore=[TrayHwndTest]::MainHwnd($p.Id); $trayBefore=[TrayHwndTest]::TrayHwnd($p.Id)
    [void](Close-Dialog $p.Id); [void](Wait-Until { (Get-UiaButtons $p.Id) -contains '最小化到托盘' } 5000); [void](Click-Uia $p.Id '最小化到托盘')
    $hid=Wait-Until { ((Get-Log $data) -match 'window hidden to tray') -and ([TrayHwndTest]::IsVis([TrayHwndTest]::MainHwnd($p.Id)) -eq 'False') } 7000
    Start-Sleep -Milliseconds 200
    $mainAfter=[TrayHwndTest]::MainHwnd($p.Id); $trayAfter=[TrayHwndTest]::TrayHwnd($p.Id)
    $rectHr=[TrayHwndTest]::RectHr($tray0,1); $hideLog=Get-Log $data
    if($mainAfter -ne $mainBefore){ $mainChanged++ }; if($trayAfter -ne $trayBefore){ $trayChanged++ }
    # Every hidden cycle must confirm ALL of: window hidden, tray HWND same+live, shell registration
    # S_OK, and the app log still reports the confirmed registration (no failure/recovery line).
    $hideStateOk=($hid -and ($mainAfter -ne 0) -and ([TrayHwndTest]::IsVis($mainAfter) -eq 'False') -and ([TrayHwndTest]::IsVis([TrayHwndTest]::MainHwnd($p.Id)) -eq 'False'))
    $hideTrayOk=(($trayAfter -eq $tray0) -and ($tray0 -ne 0) -and ([TrayHwndTest]::IsWin($tray0) -eq 'True') -and ([TrayHwndTest]::IsWin($trayAfter) -eq 'True'))
    $hideRegOk=(($rectHr -eq 0) -and ($hideLog -match 'systemRegistration=confirmed') -and ($hideLog -notmatch 'tray registration failed|tray icon is not confirmed|restoring the main window'))
    $hideCycleOk=($hideStateOk -and $hideTrayOk -and $hideRegOk)
    if($hideCycleOk){ $hidePass++ } else { $bad++ }
    Write-Host "hide#$i hidden=$hid main 0x$($mainBefore.ToString('X'))->0x$($mainAfter.ToString('X')) tray 0x$($trayBefore.ToString('X'))->0x$($trayAfter.ToString('X')) trayIsWindow=$([TrayHwndTest]::IsWin($tray0)) oldMainIsWindow=$([TrayHwndTest]::IsWin($mainBefore)) trayRectHr=0x$($rectHr.ToString('X8'))"
    Assert "hide#$i window hidden + tray HWND stable/live + shell registration S_OK" $hideCycleOk "state=$hideStateOk tray=$hideTrayOk reg=$hideRegOk main=0x$($mainAfter.ToString('X'))"
    $p2=Launch $data $port
    $restored=Wait-Until { [TrayHwndTest]::IsVis([TrayHwndTest]::MainHwnd($p.Id)) -eq 'True' } 8000
    Start-Sleep -Milliseconds 250
    $trayR=[TrayHwndTest]::TrayHwnd($p.Id); $mainR=[TrayHwndTest]::MainHwnd($p.Id)
    $rectRR=[TrayHwndTest]::RectHr($tray0,1); $restoreLog=Get-Log $data
    if($trayR -ne $tray0){ $trayChanged++ }
    # Every restore cycle must confirm ALL of: window visible again, tray HWND same+live,
    # shell registration S_OK and no tray failure/recovery state.
    $restoreStateOk=($restored -and ($mainR -ne 0) -and ([TrayHwndTest]::IsVis($mainR) -eq 'True'))
    $restoreTrayOk=(($trayR -eq $tray0) -and ($tray0 -ne 0) -and ([TrayHwndTest]::IsWin($tray0) -eq 'True') -and ([TrayHwndTest]::IsWin($trayR) -eq 'True'))
    $restoreRegOk=(($rectRR -eq 0) -and ($restoreLog -match 'systemRegistration=confirmed') -and ($restoreLog -notmatch 'tray registration failed|tray icon is not confirmed|restoring the main window'))
    $restoreCycleOk=($restoreStateOk -and $restoreTrayOk -and $restoreRegOk)
    if($restoreCycleOk){ $restorePass++ } else { $bad++ }
    Write-Host "  restore#$i main=0x$($mainR.ToString('X')) tray=0x$($trayR.ToString('X')) trayRectHr=0x$($rectRR.ToString('X8'))"
    Assert "restore#$i window visible + tray HWND stable/live + shell registration S_OK" $restoreCycleOk "restored=$restored state=$restoreStateOk tray=$restoreTrayOk reg=$restoreRegOk main=0x$($mainR.ToString('X'))"
  }
  Assert '10/10 hide cycles fully verified (window state + tray HWND + registration)' ($hidePass -eq 10) "hidePass=$hidePass"
  Assert '10/10 restore cycles fully verified (window state + tray HWND + registration)' ($restorePass -eq 10) "restorePass=$restorePass"
  Assert '10 hide/restore cycles: tray-bound HWND never changed' ($trayChanged -eq 0) "trayChanged=$trayChanged"
  Assert '10 hide/restore cycles: tray HWND live + external GetRect=S_OK while hidden and restored' ($bad -eq 0) "bad=$bad"
  Write-Host "main HMOD changed in $mainChanged/10 cycles (expected WinForms ShowInTaskbar recreation); tray changed=$trayChanged"
  # hidden TaskbarCreated -> dedicated window receives; icon stays confirmed; window stays hidden
  [void](Close-Dialog $p.Id); [void](Wait-Until { (Get-UiaButtons $p.Id) -contains '最小化到托盘' } 5000); [void](Click-Uia $p.Id '最小化到托盘')
  [void](Wait-Until { (Get-Log $data) -match 'window hidden to tray' } 7000); Start-Sleep -Milliseconds 300
  $posted=[TrayHwndTest]::PostTaskbarCreated($p.Id); Start-Sleep -Seconds 2
  $lg=Get-Log $data
  Assert 'hidden TaskbarCreated reaches dedicated tray message window' (($posted -ge 1) -and ($lg -match 'tray message window received TaskbarCreated'))
  Assert 'hidden TaskbarCreated keeps confirmed registration + window hidden' (($lg -match 'tray icon re-registration after taskbar recreation: state=Confirmed') -and ([TrayHwndTest]::IsVis([TrayHwndTest]::MainHwnd($p.Id)) -eq 'False') -and ([TrayHwndTest]::RectHr($tray0,1) -eq 0))
  Assert 'tray HWND still unchanged after hidden TaskbarCreated' ([TrayHwndTest]::TrayHwnd($p.Id) -eq $tray0)
  [void](Close-Dialog $p.Id); [void](Click-Uia $p.Id '退出程序'); [void](Wait-Until { -not (Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" -ErrorAction SilentlyContinue) } 8000)
  # --minimized start then restore
  Write-Host '=== --minimized start -> restore ==='
  $data2=Join-Path $workFull 'data-min'; $p3=Launch $data2 $port @('--minimized')
  [void](Wait-Until { (Get-Log $data2) -match 'tray initialization finished' } 15000); Start-Sleep -Milliseconds 600
  $tm=[TrayHwndTest]::TrayHwnd($p3.Id); $mm=[TrayHwndTest]::MainHwnd($p3.Id)
  Write-Host "minimized: main=0x$($mm.ToString('X')) tray=0x$($tm.ToString('X')) trayIsWindow=$([TrayHwndTest]::IsWin($tm)) trayRect=$([TrayHwndTest]::RectText($tm,1))"
  Assert '--minimized: tray message window live + GetRect S_OK while main hidden' (($tm -ne 0) -and ([TrayHwndTest]::IsWin($tm) -eq 'True') -and ([TrayHwndTest]::RectHr($tm,1) -eq 0))
  $p4=Launch $data2 $port
  [void](Wait-Until { [TrayHwndTest]::IsVis([TrayHwndTest]::MainHwnd($p3.Id)) -eq 'True' } 8000); Start-Sleep -Milliseconds 300
  $tm2=[TrayHwndTest]::TrayHwnd($p3.Id)
  Assert '--minimized -> restore: tray HWND unchanged and still registered' (($tm2 -eq $tm) -and ([TrayHwndTest]::RectHr($tm,1) -eq 0))
  [void](Close-Dialog $p3.Id); [void](Click-Uia $p3.Id '退出程序'); [void](Wait-Until { -not (Get-CimInstance Win32_Process -Filter "ProcessId=$($p3.Id)" -ErrorAction SilentlyContinue) } 8000)
  Write-Host ''
  if($script:failed -gt 0){ Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"; exit 1 }
  Write-Host "OK: $($script:passed) checks passed (tray HWND stability)"
}
finally {
  foreach($id in @($launched)){ try { if($id){ Stop-TestPid ([int]$id) $exe } } catch {} }
  if($script:failed -eq 0 -and (Test-Path -LiteralPath $workFull)){ try{ Remove-Item -LiteralPath $workFull -Recurse -Force }catch{} }
  elseif(Test-Path -LiteralPath $workFull){ Write-Host "Preserved work root: $workFull" }
}
