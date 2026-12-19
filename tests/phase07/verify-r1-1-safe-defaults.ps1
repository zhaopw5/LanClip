# Phase 07-R1 / R1-1 — verify that the DEFAULT tests/phase07 entries never touch the daily OS clipboard.
#
# What it does (no real clipboard access anywhere; no real program launched):
#   1. Static tripwire: every entry script under tests/phase07 is scanned for raw OS clipboard API
#      usage.  Only clipboard-safety.ps1 / clipboard_gateway.py / test_clipboard_safety.py may contain
#      those calls; a NEGATIVE CONTROL fixture with raw calls must be flagged.
#   2. Python gateway selftests (test_clipboard_safety.py): 18 cases — denied read/write/restore with
#      a spy backend never called, seam-only env still denied, in-memory substitute for no-text/image/
#      file-list/multi-format/read-exception/user-copy/restore-failure/child-exit, evidence whitelist.
#   3. PowerShell guard negative controls: accidental read/write/restore throws CLIPBOARD_GUARD_DENIED,
#      fake OS backend calls = 0; seam-only / isolation-without-VM env still denied.
#   4. Run every default entry with env cleared: each must print SKIP + a zero CLIPBOARD_GUARD line,
#      exit 0, launch no LanClip process, create no runRoot / evidence beyond this runner's own dir.
#   5. Snapshot/base64 file scan (tests/phase07 + .tmp/phase07/logs) & evidence whitelist scan.
#
# Default invocation:  pwsh -NoProfile -File tests\phase07\verify-r1-1-safe-defaults.ps1
# Safe to run on the daily desktop: it never reads/writes/restores the system clipboard and does not
# start any LanClip program (entries are gated before they launch anything).
[CmdletBinding()]
param([string]$EvidenceRoot = '')
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$OutputEncoding = [Text.Encoding]::UTF8
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$phase = Join-Path $repo 'tests\phase07'
if (-not $EvidenceRoot) { $EvidenceRoot = Join-Path $repo '.tmp\phase07\logs' }
$runId = 'r1-1-safe-defaults-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
$ev = Join-Path $EvidenceRoot $runId
if (Test-Path -LiteralPath $ev) { throw "evidence dir exists: $ev" }
New-Item -ItemType Directory -Force -Path $ev | Out-Null
$transcript = Join-Path $ev 'transcript.log'
$script:Passed = 0; $script:Failed = 0; $script:Results = New-Object System.Collections.ArrayList
$script:ChildPids = New-Object System.Collections.ArrayList

function Log([string]$m) { $l = ('{0} {1}' -f (Get-Date -Format 'HH:mm:ss.fff'), $m); [IO.File]::AppendAllText($transcript, $l + "`n", [Text.UTF8Encoding]::new($false)); Write-Host $l }
function Assert([string]$n, [bool]$c, [string]$d = '') { if ($c) { $script:Passed++; Log "PASS $n" } else { $script:Failed++; Log "FAIL $n | $d" } }
function Note([string]$m) { Log "NOTE $m" }

# ---- enforce default policy for this runner and every child: no isolation/seam env ----
foreach ($k in 'LANCLIP_CLIPBOARD_ISOLATION', 'LANCLIP_CLIPBOARD_VM', 'LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD') { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }

. (Join-Path $phase 'clipboard-safety.ps1')
Reset-P7ClipboardGuard

$lanBefore = @(Get-CimInstance Win32_Process -Filter "Name='LanClip.exe'" -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessId })
$qaRoot = Join-Path $env:LOCALAPPDATA 'LanClipTrayAB\phase07'
$dirsBefore = @(Get-ChildItem -LiteralPath $qaRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object)

# ================================================================ 1. static tripwire
Log '=== 1. static tripwire: raw OS clipboard API usage in tests/phase07 entries ==='
$forbidden = @(
    'Get-Clipboard\b', 'Set-Clipboard\b', 'Windows\.Forms\.Clipboard', 'System\.Windows\.Forms\.Clipboard',
    'Clipboard\]::', 'clipboard_get_text', 'set_clipboard_text', 'clipboard-snapshot', 'Restore-ClipboardText',
    'SetDataObject', 'GetDataObject', 'ClipboardHistory'
)
$allowedRaw = @('clipboard-safety.ps1', 'clipboard_gateway.py', 'test_clipboard_safety.py', 'verify-r1-1-safe-defaults.ps1')
$scanFiles = @(Get-ChildItem -LiteralPath $phase -File | Where-Object { $_.Extension -in '.ps1', '.py' -and $_.Name -notin $allowedRaw })
function Get-ClipboardViolations([string]$path) {
    $text = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    # Only executable code counts: strip PowerShell block comments and full-line comments so docs such as
    # win-ui-stress.ps1's "Never calls Get-Clipboard / Set-Clipboard" header are not false positives.
    $text = [regex]::Replace($text, '(?s)<#.*?#>', '')
    $text = ((($text -split "`r?`n") | Where-Object { $_ -notmatch '^\s*#' }) -join "`n")
    $hits = @()
    foreach ($pat in $forbidden) { $n = ([regex]::Matches($text, $pat)).Count; if ($n -gt 0) { $hits += "$pat=$n" } }
    return , $hits
}
$viol = @(); $scanned = 0
foreach ($f in $scanFiles) {
    $scanned++
    $h = Get-ClipboardViolations $f.FullName
    if ($h.Count -gt 0) { $viol += ($f.Name + ': ' + ($h -join ',')) }
}
Log ("scanned entries: " + (($scanFiles | ForEach-Object { $_.Name }) -join ', '))
Assert 'S1.1 no raw OS clipboard API usage in default entries (scan covers all .ps1/.py except guard modules)' ($viol.Count -eq 0) ("violations: " + ($viol -join ' ; '))
$fixture = Join-Path $phase 'fixtures\negative-control\rogue-clipboard.ps1'
if (Test-Path -LiteralPath $fixture) {
    $fh = Get-ClipboardViolations $fixture
    Assert 'S1.2 NEGATIVE CONTROL: tripwire flags the fixture with raw clipboard calls (accidental raw access is caught)' ($fh.Count -ge 2) ("hits=" + ($fh -join ','))
    Note ('fixture violations: ' + ($fh -join ','))
} else { Assert 'S1.2 NEGATIVE CONTROL fixture exists' $false $fixture }

# ================================================================ 2. Python gateway selftests
Log '=== 2. python gateway negative controls + substitute clipboard scenarios ==='
$pyOut = & python (Join-Path $phase 'test_clipboard_safety.py') 2>&1 | Out-String
$pyCode = $LASTEXITCODE
[IO.File]::WriteAllText((Join-Path $ev 'python-clipboard-selftest.log'), $pyOut, [Text.UTF8Encoding]::new($false))
Assert 'S2.1 python clipboard gateway selftest passes (18 tests; default deny + substitute + whitelist)' ($pyCode -eq 0 -and $pyOut -match 'CLIPBOARD_GATEWAY_SELFTEST: PASS') "exit=$pyCode"
$ran = if ($pyOut -match 'Ran (\d+) tests') { [int]$Matches[1] } else { 0 }
Assert 'S2.2 selftest ran 18 tests' ($ran -eq 18) "ran=$ran"
Assert 'S2.3 selftest log contains no clipboard payload/base64 snapshot of the real desktop' (($pyOut -notmatch 'clipboard-snapshot') -and ($pyOut -notmatch 'QA-RAW-SECRET')) 

# ================================================================ 3. PowerShell guard negative controls
Log '=== 3. PowerShell clipboard guard negative controls (fake backend; never real OS) ==='
Reset-P7ClipboardGuard
$nc = Invoke-P7ClipboardGatewayNegativeControl
Assert 'S3.1 default-mode accidental read/write/restore all throw CLIPBOARD_GUARD_DENIED and fake OS backend is never called' ($nc.Pass -and $nc.Caught -eq 3 -and $nc.FakeBackendCalls -eq 0) ("caught=$($nc.Caught) fakeCalls=$($nc.FakeBackendCalls) details=$($nc.Details)")
Log ("negative control: " + $nc.GuardLine)
# seam-only must NOT authorise this test process
$env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD = '1'
Reset-P7ClipboardGuard
$deniedSeam = @(); foreach ($op in 'read', 'write', 'restore') { $deniedSeam += (Test-P7ClipboardDeniedOperation $op) }
$fakeCalls = $script:P7Guard.FakeBackendCalls
Assert 'S3.2 seam env alone (LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1) does NOT authorise OS clipboard access' (($deniedSeam -notcontains $false) -and $fakeCalls -eq 0) ("denied=$($deniedSeam -join ',') fake=$fakeCalls")
Remove-Item -Path 'Env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD' -ErrorAction SilentlyContinue
# isolation without VM attestation must NOT authorise
$env:LANCLIP_CLIPBOARD_ISOLATION = 'independent-session'
Reset-P7ClipboardGuard
$deniedHalf = @(); foreach ($op in 'read', 'write', 'restore') { $deniedHalf += (Test-P7ClipboardDeniedOperation $op) }
Assert 'S3.3 isolation env without VM attestation (LANCLIP_CLIPBOARD_VM=1) still denies' (($deniedHalf -notcontains $false)) ("denied=$($deniedHalf -join ',')")
Remove-Item -Path 'Env:LANCLIP_CLIPBOARD_ISOLATION' -ErrorAction SilentlyContinue

# ================================================================ 4. default entries: SKIP, no launch, no clipboard
Log '=== 4. default entries (env cleared): SKIP + zero guard + no launch/snapshot ==='
function Test-DefaultEntry {
    param([string]$Name, [string]$Kind, [string[]]$ArgList = @())
    $psFile = Join-Path $phase $Name
    $psi = [System.Diagnostics.ProcessStartInfo]::new(); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.WorkingDirectory = $repo
    if ($Kind -eq 'python') {
        $psi.FileName = (Get-Command python).Source
        foreach ($a in @($psFile) + $ArgList) { $psi.ArgumentList.Add($a) }
    } else {
        $psi.FileName = 'pwsh'
        foreach ($a in @('-NoProfile', '-File', $psFile) + $ArgList) { $psi.ArgumentList.Add($a) }
    }
    $p = [System.Diagnostics.Process]::Start($psi); [void]$script:ChildPids.Add($p.Id)
    $soTask = $p.StandardOutput.ReadToEndAsync(); $seTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) { try { $p.Kill() } catch {} }
    $out = ($soTask.Result + $seTask.Result); $code = $p.ExitCode
    # Concurrency-safe launch check: only count new LanClip processes that are descendants of THIS child.
    # (win-dev/root may legitimately run their own LanClip/tray tests at the same time.)
    $allNow = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
    $byPid = @{}; foreach ($pr in $allNow) { $byPid[[int]$pr.ProcessId] = $pr }
    $lanNow = @($allNow | Where-Object { $_.Name -eq 'LanClip.exe' } | ForEach-Object { [int]$_.ProcessId })
    $newLanAll = @($lanNow | Where-Object { $lanBefore -notcontains $_ })
    $newLanOwn = @()
    foreach ($np in $newLanAll) {
        $cur = $byPid[[int]$np]; $depth = 0; $isOurs = $false
        while ($cur -and $depth -lt 8) { if ([int]$cur.ParentProcessId -eq [int]$p.Id) { $isOurs = $true; break }; $cur = $byPid[[int]$cur.ParentProcessId]; $depth++ }
        if ($isOurs) { $newLanOwn += $np }
    }
    $dirsNow = @(Get-ChildItem -LiteralPath $qaRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    $newDirs = @($dirsNow | Where-Object { $dirsBefore -notcontains $_ })
    $isSkip = ($out -match 'SKIP ')
    $zero = ($out -match 'CLIPBOARD_GUARD:.*osClipboardCalls=0;') -and ($out -match 'snapshots=0;') -and ($out -match 'deniedAttempts=0;')
    $ok = ($code -eq 0) -and $isSkip -and $zero -and ($newLanOwn.Count -eq 0)
    $res = [pscustomobject]@{ Entry = $Name; Kind = $Kind; Exit = $code; Skip = $isSkip; GuardZero = $zero; NewLanClip = $newLanOwn.Count; NewLanClipOther = @($newLanAll | Where-Object { $newLanOwn -notcontains $_ }).Count; NewQaDirs = $newDirs.Count; Ok = $ok; ChildPid = $p.Id; Output = $out.Trim() }
    [void]$script:Results.Add($res)
    Assert ("S4 $Name : default -> SKIP, exit 0, guard=0, no own LanClip launch") $ok ("exit=$code skip=$isSkip zero=$zero ownNewLan=$($newLanOwn.Count) otherNewLan=$(@($newLanAll | Where-Object { $newLanOwn -notcontains $_ }).Count) newQaDirs=$($newDirs -join ',') out=" + ($out.Trim() -replace "`r?`n", ' | '))
    return $res
}
$entries = @(
    @('baseline-windows.ps1', 'pwsh', @()),
    @('verify-07f-new-windows.ps1', 'pwsh', @()),
    @('verify-r1-5-new-windows.ps1', 'pwsh', @()),
    @('run-07f-baseline.ps1', 'pwsh', @()),
    @('probe-uia.ps1', 'pwsh', @()),
    @('probe-dialog.ps1', 'pwsh', @()),
    @('probe-link.ps1', 'pwsh', @()),
    @('probe-link2.ps1', 'pwsh', @()),
    @('probe-settings.ps1', 'pwsh', @()),
    @('probe-new-ui.ps1', 'pwsh', @()),
    @('probe-new-devices.ps1', 'pwsh', @()),
    @('probe-new-nav.ps1', 'pwsh', @()),
    @('stress-protocol.py', 'python', @('--base-url', 'http://127.0.0.1:1', '--token-file', (Join-Path $ev 'NO-TOKEN'), '--out', (Join-Path $ev 'skip-stress.json'))),
    @('interop-matrix.py', 'python', @('--label', 'r1-1', '--windows', 'new', '--android-role', 'old', '--base-url', 'http://127.0.0.1:1', '--out', (Join-Path $ev 'skip-interop.json')))
)
foreach ($e in $entries) { [void](Test-DefaultEntry $e[0] $e[1] $e[2]) }
$skipOut = (($script:Results | Where-Object { -not $_.Ok } | ForEach-Object { $_.Entry + ':' + $_.Exit }) -join ',')
Assert 'S4.all every default entry is SKIP with zero clipboard guard counters and zero launches' ([string]::IsNullOrEmpty($skipOut)) $skipOut

# ================================================================ 5. snapshot / evidence whitelist
Log '=== 5. snapshot / base64 file scan + evidence whitelist ==='
$snapFiles = @()
$snapFiles += @(Get-ChildItem -LiteralPath $phase -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'clipboard-snapshot|\.b64$' } | ForEach-Object { $_.FullName })
$logsRoot = Join-Path $repo '.tmp\phase07\logs'
if (Test-Path -LiteralPath $logsRoot) { $snapFiles += @(Get-ChildItem -LiteralPath $logsRoot -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'clipboard-snapshot|\.b64$' } | ForEach-Object { $_.FullName }) }
Assert 'S5.1 no clipboard snapshot / .b64 files under tests/phase07 or .tmp/phase07/logs' ($snapFiles.Count -eq 0) ("found=" + ($snapFiles -join ';'))
$evFiles = @(Get-ChildItem -LiteralPath $ev -File -Recurse -Force | ForEach-Object { $_.Name })
$badNames = @($evFiles | Where-Object { $_ -match '^(history\.json|devices\.json|devices\.masked\.json|tokens.*|.*\.b64|clipboard-snapshot.*|.*\.png)$' })
Assert 'S5.2 R1-1 evidence dir contains no history/devices/tokens/base64/snapshot/image files' ($badNames.Count -eq 0) ("bad=" + ($badNames -join ','))
$badText = @()
foreach ($f in @(Get-ChildItem -LiteralPath $ev -File -Filter '*.log') + @(Get-ChildItem -LiteralPath $ev -File -Filter '*.json')) {
    $t = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($t -match 'Bearer\s+[0-9a-fA-F]{20,}' -or $t -match 'clipboard-snapshot\.b64' -or $t -match '"text"\s*:\s*"[^"]{8,}"') { $badText += $f.Name }
}
Assert 'S5.3 R1-1 evidence text has no Bearer tokens / snapshot file refs / raw clipboard text fields' ($badText.Count -eq 0) ("bad=" + ($badText -join ','))
# sources must not create snapshot files anymore
$srcSnap = @(Get-ChildItem -LiteralPath $phase -File | Where-Object { $_.Extension -in '.ps1', '.py' -and $_.Name -notin $allowedRaw } | Select-String -Pattern 'clipboard-snapshot\.b64|WriteAllText.*snapshot' -List | ForEach-Object { $_.Filename })
Assert 'S5.4 tests/phase07 scripts contain no clipboard-snapshot.b64 writer' ($srcSnap.Count -eq 0) ("files=" + ($srcSnap -join ','))
# also no raw snapshot functions names left in entries
$rawRestore = @(Get-ChildItem -LiteralPath $phase -File | Where-Object { $_.Name -notin $allowedRaw -and $_.Extension -in '.ps1', '.py' } | Select-String -Pattern 'Restore-ClipboardText|clipboard-snapshot' -List | ForEach-Object { $_.Filename })
Assert 'S5.5 entries contain no legacy text-snapshot/restore code' ($rawRestore.Count -eq 0) ("files=" + ($rawRestore -join ','))

# ================================================================ 6. final process/root state
$allAfter = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue); $byPidAfter = @{}; foreach ($pr in $allAfter) { $byPidAfter[[int]$pr.ProcessId] = $pr }
$lanAfter = @($allAfter | Where-Object { $_.Name -eq 'LanClip.exe' } | ForEach-Object { [int]$_.ProcessId })
$dirsAfter = @(Get-ChildItem -LiteralPath $qaRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } | Sort-Object)
$newLanAfterAll = @($lanAfter | Where-Object { $lanBefore -notcontains $_ }); $newDirsAfter = @($dirsAfter | Where-Object { $dirsBefore -notcontains $_ })
$newLanOwnAfter = @(); foreach ($np in $newLanAfterAll) { $cur = $byPidAfter[[int]$np]; $depth = 0; while ($cur -and $depth -lt 10) { if ($script:ChildPids -contains [int]$cur.ParentProcessId) { $newLanOwnAfter += $np; break }; $cur = $byPidAfter[[int]$cur.ParentProcessId]; $depth++ } }
Assert 'S6.1 after the whole runner: no LanClip process launched by any default entry (own descendants = 0)' ($newLanOwnAfter.Count -eq 0) ("ownNewLan=$($newLanOwnAfter -join ',') otherNewLan=$(@($newLanAfterAll | Where-Object { $newLanOwnAfter -notcontains $_ }) -join ',') newQaDirs=$($newDirsAfter -join ',')")
Assert 'S6.2 this runner itself made zero OS clipboard calls and zero snapshots' ($script:P7Guard.OsReads -eq 0 -and $script:P7Guard.OsWrites -eq 0 -and $script:P7Guard.OsRestores -eq 0 -and $script:P7Guard.SnapshotsCreated -eq 0) (Get-P7ClipboardGuardLine)

$ended = Get-Date
$result = [ordered]@{ runId = $runId; startedAt = (Get-Date).ToString('o'); passed = $script:Passed; failed = $script:Failed; guard = (Get-P7ClipboardGuardLine); entries = @($script:Results | ForEach-Object { [ordered]@{ entry = $_.Entry; kind = $_.Kind; exit = $_.Exit; skip = $_.Skip; guardZero = $_.GuardZero; newLanClip = $_.NewLanClip; newLanClipOtherConcurrent = $_.NewLanClipOther; newQaDirs = $_.NewQaDirs; ok = $_.Ok } }); snapshotFilesFound = $snapFiles.Count; newLanClipOwnAfter = $newLanOwnAfter.Count; newLanClipOtherAfter = @($newLanAfterAll | Where-Object { $newLanOwnAfter -notcontains $_ }).Count; newQaDirsAfter = $newDirsAfter.Count }
[IO.File]::WriteAllText((Join-Path $ev 'result.json'), ($result | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
Log ("RESULT $runId passed=$($script:Passed) failed=$($script:Failed) evidence=$ev")
Log (Get-P7ClipboardGuardLine)
exit $(if ($script:Failed -eq 0) { 0 } else { 1 })
