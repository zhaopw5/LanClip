# Phase 07 image-open verification (Windows)
# Verifies clipboard-history image cards open the full cached image in the default image viewer:
#   * single click / the 复制 chip keep copy semantics and open nothing;
#   * double-clicking the image card opens the default viewer for the app's cached PNG;
#   * double-clicking a text card or the 复制 chip opens nothing;
#   * a missing image file produces a safe missing result and opens nothing.
#
# IMPORTANT test-host note: physical mouse / posted WM_LBUTTON* injection could not be delivered
# reliably to the owner-drawn list in this background automation desktop. Therefore the app exposes
# the opt-in LANCLIP_TEST_SIMULATE_DOUBLE_CLICK=single|image|text|copy seam, which invokes the SAME
# ClipboardHistoryView.OnMouseClick / OnMouseDoubleClick handlers at the real laid-out card / chip
# coordinates after the first history load. It is empty/disabled in normal runs and changes no
# copy/open logic. This is reported honestly as a handler-level UI verification, not a physical
# mouse double-click test; the controller/ImageOpenTarget logic and the real default-viewer launch
# are exercised end to end.
#
# Safety: isolated artifact copy + isolated data dir/port + LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1 +
# LANCLIP_TEST_UI_TELEMETRY=1. No OS clipboard read/write/snapshot by script or app. Never launches
# the old app. May open the default viewer for a synthetic test image and closes ONLY the viewer
# window/process observed for that image.
[CmdletBinding()]
param(
    [string]$Artifact,
    [string]$RunId
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Artifact) {
    Write-Host 'SKIP image-open: pass -Artifact <isolated preview app dir>; this test intentionally launches the app only in safe-seam mode.'
    Write-Host 'CLIPBOARD_GUARD: safeMode=True; osClipboardCalls=0; snapshots=0; deniedAttempts=0; note=artifact-not-provided'
    exit 0
}
if (-not (Test-Path -LiteralPath $Artifact -PathType Container)) { throw "Artifact directory not found: $Artifact" }
$Artifact = (Resolve-Path -LiteralPath $Artifact).Path.TrimEnd('\')
if (-not (Test-Path -LiteralPath (Join-Path $Artifact 'LanClip.exe') -PathType Leaf)) { throw "Artifact missing LanClip.exe: $Artifact" }
if (-not $RunId) { $RunId = Get-Date -Format 'yyyyMMdd-HHmmss' }
$baseRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07'
$work = Join-Path $baseRoot ("image-open-$RunId")
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path $work | Out-Null
$logDir = Join-Path $root ('.tmp\phase07\logs\image-open-' + $RunId)
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$script:passed = 0; $script:failed = 0; $script:log = New-Object System.Collections.ArrayList
function Say([string]$m) { Write-Host $m; [void]$script:log.Add($m) }
function Assert([string]$Name, [bool]$Cond, [string]$Detail = '') {
    if ($Cond) { $script:passed++; Say "PASS $Name" } else { $script:failed++; Say "FAIL $Name $Detail" }
}
function Read-U8([string]$Path) {
    # The app's telemetry writer keeps the file open for append with FileShare.ReadWrite; read with a
    # compatible share mode (File.ReadAllText would ask for FileShare.Read only and fail while the app runs).
    for ($i=0; $i -lt 8; $i++) {
        try {
            $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            try { $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8); return $sr.ReadToEnd() } finally { if ($sr) { $sr.Dispose() }; $fs.Dispose() }
        } catch { Start-Sleep -Milliseconds 80 }
    }
    return ''
}
function Get-FreePort { $l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0); $l.Start(); $p=$l.LocalEndpoint.Port; $l.Stop(); return $p }

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class R1ImageOpenWin {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr l);
    public static string[] VisibleWindows() {
        var list = new List<string>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            var sb = new StringBuilder(512); GetWindowText(h, sb, sb.Capacity);
            var title = sb.ToString(); if (title.Length == 0) return true;
            uint pid; GetWindowThreadProcessId(h, out pid);
            list.Add(h.ToInt64() + "|" + pid + "|" + title.Replace("|", "/"));
            return true;
        }, IntPtr.Zero);
        return list.ToArray();
    }
}
'@

$appStage = Join-Path $work 'app'
Copy-Item -LiteralPath $Artifact -Destination $appStage -Recurse -Force
$fixture = Join-Path $PSScriptRoot 'fixtures\image-open\synthetic.png'
$clipId = 'c_5a17e0c0ffee0002'
$imgName = $clipId + '.png'
$fixtureBytes = [IO.File]::ReadAllBytes($fixture)
$sha = ([Security.Cryptography.SHA256]::HashData($fixtureBytes) | ForEach-Object { $_.ToString('x2') }) -join ''
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()

function New-IsolatedData([string]$Name, [bool]$WithImage) {
    $d = Join-Path $work ("data-$Name"); $media = Join-Path $d 'media'; New-Item -ItemType Directory -Force -Path $media | Out-Null
    if ($WithImage) { Copy-Item -LiteralPath $fixture -Destination (Join-Path $media $imgName) -Force }
    $history = [ordered]@{ nextSeq = 3; clips = @(
        [ordered]@{ id = 'c_5a17e0c0ffee0001'; seq = 1; kind = 'text'; text = 'R1 合成文本卡片：双击不应打开图片'; size = 53; chars = 18; createdAt = $now - 5000; source = 'pc'; sourceName = 'QA-IMAGEDBL-PC'; sha256 = ('a' * 64) },
        [ordered]@{ id = $clipId; seq = 2; kind = 'image'; mime = 'image/png'; size = $fixtureBytes.Length; width = 640; height = 360; createdAt = $now; source = 'pc'; sourceName = 'QA-IMAGEDBL-PC'; sha256 = $sha }
    ) }
    [IO.File]::WriteAllText((Join-Path $d 'history.json'), ($history | ConvertTo-Json -Depth 8 -Compress), (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $d 'seq.txt'), '3', (New-Object Text.UTF8Encoding($false)))
    return $d
}

# mode -> expected behavior. "missing" uses the image double-click handler with the media file absent.
$modes = @(
    [ordered]@{ name='single'; seam='single'; withImage=$true; expectCopy=$true; expectOpen=$false; expectViewer=$false; expectMissing=$false; delay=2000; desc='single click on image still copies, opens nothing' },
    [ordered]@{ name='image'; seam='image'; withImage=$true; expectCopy=$false; expectOpen=$true; expectViewer=$true; expectMissing=$false; delay=2000; desc='double-click image opens default viewer' },
    [ordered]@{ name='text'; seam='text'; withImage=$true; expectCopy=$false; expectOpen=$false; expectViewer=$false; expectMissing=$false; delay=2000; desc='double-click text card opens nothing' },
    [ordered]@{ name='copy'; seam='copy'; withImage=$true; expectCopy=$false; expectOpen=$false; expectViewer=$false; expectMissing=$false; delay=2000; desc='double-click copy chip opens nothing' },
    [ordered]@{ name='missing'; seam='image'; withImage=$true; expectCopy=$false; expectOpen=$false; expectViewer=$false; expectMissing=$true; delay=6000; desc='image file missing -> safe missing result, opens nothing' }
)
$results = New-Object System.Collections.ArrayList
foreach ($m in $modes) {
    $mode = $m.name
    Say "`n=== image-open mode '$mode' ($($m.desc)) ==="
    $data = New-IsolatedData $mode $m.withImage
    $logs = Join-Path $data 'logs'; $appLog = Join-Path $logs 'app.log'; $telemetry = Join-Path $logs 'ui-telemetry.log'; $clipLog = Join-Path $logs 'clipboard.log'
    $port = Get-FreePort
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $appStage 'LanClip.exe'
    $psi.Arguments = "--data-dir `"$data`" --port $port"
    $psi.WorkingDirectory = $appStage
    $psi.UseShellExecute = $false
    $psi.Environment['LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD'] = '1'
    $psi.Environment['LANCLIP_TEST_UI_TELEMETRY'] = '1'
    $psi.Environment['LANCLIP_TEST_SIMULATE_DOUBLE_CLICK'] = $m.seam
    if ($m.Contains('delay')) { $psi.Environment['LANCLIP_TEST_SIMULATE_DOUBLE_CLICK_DELAY_MS'] = [string]$m.delay }
    $before = @([R1ImageOpenWin]::VisibleWindows())
    $app = $null; $viewerPid = 0
    try {
        $app = [System.Diagnostics.Process]::Start($psi)
        $ready = $false
        for ($i = 0; $i -lt 80; $i++) { Start-Sleep -Milliseconds 250; if ((Read-U8 $appLog) -match 'main window loaded') { $ready = $true; break }; if ($app.HasExited) { break } }
        # R1-1 safety gate: confirm the app itself reports the OS-clipboard suppression seam BEFORE any
        # simulated click can fire (all modes delay the seam by >=2 s after first history load).
        $preLog = Read-U8 $appLog; $preClip = Read-U8 $clipLog
        if (-not ($preLog -match 'test seams active: suppressOsClipboard=True; uiTelemetry=True') -or -not ($preClip -match 'clipboard format listener skipped') -or ($preClip -match 'clipboard format listener registered')) {
            throw "safe seam not confirmed in app logs; aborting BEFORE any simulated click (ready=$ready)"
        }
        if ($m.expectMissing) {
            # Load with the image present (so the card is shown), then remove the cached media file
            # before the delayed double-click handler runs: exercises the missing-file path end to end.
            $imgPath = Join-Path $data ("media\" + $imgName)
            if (Test-Path -LiteralPath $imgPath) { Remove-Item -LiteralPath $imgPath -Force }
            Say "info: removed media file before delayed double-click (exists=$(Test-Path -LiteralPath $imgPath))"
        }
        $viewerWin = $null
        $deadline = [DateTime]::UtcNow.AddSeconds(12)
        while ([DateTime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 250
            $tel = Read-U8 $telemetry
            $done = $false
            if ($m.expectOpen -and $tel -match 'list_open seq=2 result=ok') { $done = $true }
            if ($m.expectMissing -and $tel -match 'list_open seq=2 result=missing') { $done = $true }
            if ($m.expectCopy -and $tel -match 'list_copy seq=2 via=click') { $done = $true }
            if (-not $m.expectOpen -and -not $m.expectMissing -and -not $m.expectCopy) {
                if ($tel -match 'event=list_seam_triggered' -or $tel -match 'list_select|list_open|list_copy') { $done = $true }
                if ($ready -and ([DateTime]::UtcNow -gt $deadline.AddSeconds(-9.5))) { $done = $true }
            }
            if ($m.expectViewer -and -not $viewerWin) {
                $nowWins = @([R1ImageOpenWin]::VisibleWindows())
                $cand = @($nowWins | Where-Object { $before -notcontains $_ -and $_ -match [regex]::Escape($clipId) })
                if ($cand.Count -gt 0) { $viewerWin = $cand[0] }
            }
            if ($done -and ($viewerWin -or -not $m.expectViewer)) { break }
        }
        # Give the owner-drawn list a moment for text/copy modes where no telemetry event is expected.
        if (-not $ready) { Start-Sleep -Milliseconds 500 }
        Start-Sleep -Milliseconds 900
        $telFinal = Read-U8 $telemetry; $appLogText = Read-U8 $appLog; $clipText = Read-U8 $clipLog
        if ($m.expectViewer -and -not $viewerWin) {
            $nowWins = @([R1ImageOpenWin]::VisibleWindows())
            $cand = @($nowWins | Where-Object { $before -notcontains $_ -and $_ -match [regex]::Escape($clipId) })
            if ($cand.Count -gt 0) { $viewerWin = $cand[0] }
        }
        $newImageWins = @(@([R1ImageOpenWin]::VisibleWindows()) | Where-Object { $before -notcontains $_ -and $_ -match [regex]::Escape($clipId) })
        $seamOk = ($appLogText -match 'test seams active: suppressOsClipboard=True; uiTelemetry=True') -and ($clipText -match 'clipboard format listener skipped') -and ($clipText -notmatch 'clipboard format listener registered')
        $opened = ($telFinal -match 'list_open seq=2 result=ok')
        $missingSeen = ($telFinal -match 'list_open seq=2 result=missing')
        $copied = ($telFinal -match 'list_copy seq=2 via=click')
        $noOpen = ($telFinal -notmatch 'list_open ')
        $noOkOpen = ($telFinal -notmatch 'list_open seq=2 result=ok')
        $viewerOk = $true
        if ($m.expectViewer) {
            $viewerOk = $null -ne $viewerWin
            if ($viewerWin) {
                $parts = $viewerWin.Split('|'); $viewerPid = [int]$parts[1]
                $viewerOk = $viewerOk -and ($viewerPid -ne $app.Id) -and ($parts[2] -match $clipId)
                Say "info: viewer window title='$($parts[2])' pid=$viewerPid appPid=$($app.Id) hwnd=$($parts[0])"
                $vp = Get-Process -Id $viewerPid -ErrorAction SilentlyContinue
                if ($vp) { try { $vp.CloseMainWindow() | Out-Null } catch { }; Start-Sleep -Milliseconds 800; if (Get-Process -Id $viewerPid -ErrorAction SilentlyContinue) { Stop-Process -Id $viewerPid -Force -ErrorAction SilentlyContinue } }
                Start-Sleep -Milliseconds 400
            }
        } else {
            $viewerOk = @($newImageWins).Count -eq 0
        }
        $appAlive = -not $app.HasExited
        $score = $seamOk -and $appAlive -and $viewerOk
        if ($m.expectCopy) { $score = $score -and $copied -and $noOpen }
        if ($m.expectOpen) { $score = $score -and $opened -and -not $missingSeen }
        if ($m.expectMissing) { $score = $score -and $missingSeen -and $noOkOpen }
        if (-not $m.expectCopy -and -not $m.expectOpen -and -not $m.expectMissing) { $score = $score -and $noOpen }
        Assert ("image-open [$mode]: $($m.desc)") $score ("ready=$ready seamOk=$seamOk alive=$appAlive copied=$copied opened=$opened missing=$missingSeen noOpen=$noOpen noOkOpen=$noOkOpen viewerOk=$viewerOk viewer=$viewerWin newImageWins=$($newImageWins -join '; ') tel=" + (($telFinal -split "`n" | Where-Object { $_ -match 'list_copy|list_select|list_open' }) -join ' ~ '))
        Say ("info: telemetry: " + ((($telFinal -split "`n") | Where-Object { $_ -match 'list_copy|list_select|list_open' }) -join ' ~ '))
        [void]$results.Add([ordered]@{ mode=$mode; seam=$m.seam; withImage=$m.withImage; passed=$score; ready=$ready; copied=$copied; opened=$opened; missing=$missingSeen; viewerTitle=if($viewerWin){($viewerWin.Split('|'))[2]}else{''}; viewerPid=$viewerPid; appPid=$app.Id })
        $md = Join-Path $logDir $mode; New-Item -ItemType Directory -Force -Path $md | Out-Null
        foreach ($f in 'app.log','server.log','clipboard.log','ui-telemetry.log') { $src = Join-Path $logs $f; if (Test-Path $src) { try { Copy-Item $src (Join-Path $md $f) -Force } catch { } } }
    }
    finally {
        if ($app -and -not $app.HasExited) {
            $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$($app.Id)" -ErrorAction SilentlyContinue
            if ($proc -and $proc.ExecutablePath -eq (Join-Path $appStage 'LanClip.exe')) { try { $app.Kill() } catch { }; try { [void]$app.WaitForExit(4000) } catch { } }
        }
        if ($viewerPid -ne 0) { $vp = Get-Process -Id $viewerPid -ErrorAction SilentlyContinue; if ($vp -and $vp.MainWindowTitle -match $clipId) { try { $vp.CloseMainWindow() | Out-Null; Start-Sleep -Milliseconds 600; if (Get-Process -Id $viewerPid -ErrorAction SilentlyContinue) { Stop-Process -Id $viewerPid -Force -ErrorAction SilentlyContinue } } catch { } } }
    }
}
$result = [ordered]@{ runId=$RunId; artifact=$Artifact; passed=$script:passed; failed=$script:failed; modes=$results; simulatedMouseSeam=$true; physicalMouseDoubleClickTested=$false }
try { [IO.File]::WriteAllText((Join-Path $logDir 'result.json'), ($result | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false))) } catch { }
try { [IO.File]::WriteAllText((Join-Path $logDir 'transcript.txt'), ($script:log -join "`n") + "`n", (New-Object Text.UTF8Encoding($false))) } catch { }
if ($script:failed -eq 0) { try { Remove-Item -LiteralPath $work -Recurse -Force } catch { } } else { Write-Host "Preserved work root: $work" }
Write-Host ''
if ($script:failed -gt 0) { Write-Host "FAILED: $($script:failed) failed, $($script:passed) passed"; exit 1 }
Write-Host "OK: $($script:passed) checks passed (image double-click -> default viewer, via opt-in handler seam; physical mouse not automated)"
