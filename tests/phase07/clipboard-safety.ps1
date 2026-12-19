# Phase 07-R1 / R1-1 — clipboard safety guard for tests/phase07 PowerShell entries.
#
# DEFAULT POLICY: **no access to the daily desktop system clipboard** (read / write / restore / image).
# This is the ONLY file in tests/phase07 allowed to contain raw OS clipboard API calls; every entry
# script must go through Invoke-P7SystemClipboard / the wrappers below.  In default mode those
# functions throw CLIPBOARD_GUARD_DENIED and increment denied counters WITHOUT calling any OS API.
#
# Real OS clipboard access is permitted ONLY in an independent test session / VM, attested by BOTH:
#     $env:LANCLIP_CLIPBOARD_ISOLATION = 'independent-session'
#     $env:LANCLIP_CLIPBOARD_VM        = '1'
# No snapshot of pre-existing clipboard content is ever read or saved; no base64 snapshot files.
# The `LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD=1` seam is for the *new* program (no OS clipboard in the
# child); it never authorises this test process to touch the OS clipboard.
#
# Dot-source from an entry script:   . (Join-Path $PSScriptRoot 'clipboard-safety.ps1')

$script:P7Guard = [ordered]@{
    OsReads = 0; OsWrites = 0; OsRestores = 0; ImageOps = 0
    DeniedReads = 0; DeniedWrites = 0; DeniedRestores = 0; DeniedImageOps = 0
    FakeBackendCalls = 0; SnapshotsCreated = 0
}
function Reset-P7ClipboardGuard {
    foreach ($k in @($script:P7Guard.Keys)) { $script:P7Guard[$k] = 0 }
}
function Test-P7IsolatedSession {
    return (($env:LANCLIP_CLIPBOARD_ISOLATION -eq 'independent-session') -and ($env:LANCLIP_CLIPBOARD_VM -eq '1'))
}
function Test-P7SeamRequested { return ($env:LANCLIP_TEST_SUPPRESS_OS_CLIPBOARD -eq '1') }
function Get-P7ClipboardGuardSnapshot { return [pscustomobject]$script:P7Guard }
function Get-P7ClipboardGuardLine {
    $g = $script:P7Guard
    $denied = [int]$g.DeniedReads + [int]$g.DeniedWrites + [int]$g.DeniedRestores + [int]$g.DeniedImageOps
    $os = [int]$g.OsReads + [int]$g.OsWrites + [int]$g.OsRestores + [int]$g.ImageOps
    return ("CLIPBOARD_GUARD: safeMode={0}; osClipboardCalls={1}; osReads={2}; osWrites={3}; osRestores={4}; imageOps={5}; snapshots={6}; deniedAttempts={7}; isolatedSession={8}; seamRequested={9}" -f (-not (Test-P7IsolatedSession)), $os, $g.OsReads, $g.OsWrites, $g.OsRestores, $g.ImageOps, $g.SnapshotsCreated, $denied, (Test-P7IsolatedSession), (Test-P7SeamRequested))
}

# The only OS clipboard backend in tests/phase07 (isolated session / VM only; never reached in default mode).
$script:P7OsClipboardBackend = {
    param($Operation, $Text, $Path)
    Add-Type -AssemblyName System.Windows.Forms
    switch ($Operation) {
        'read' { return [System.Windows.Forms.Clipboard]::GetText() }
        'write' { [System.Windows.Forms.Clipboard]::SetText($Text); return $true }
        'restore' { [System.Windows.Forms.Clipboard]::SetText($Text); return $true }
        'imageinfo' {
            if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
                $i = [System.Windows.Forms.Clipboard]::GetImage(); $r = "$($i.Width)x$($i.Height)"; $i.Dispose(); return $r
            }
            return 'none'
        }
        'setimage' {
            Add-Type -AssemblyName System.Drawing
            $b = [IO.File]::ReadAllBytes($Path); $ms = [IO.MemoryStream]::new($b); $i = [Drawing.Image]::FromStream($ms)
            [System.Windows.Forms.Clipboard]::SetImage($i); $i.Dispose(); $ms.Dispose(); return $true
        }
        default { throw "unsupported clipboard operation: $Operation" }
    }
}

function Invoke-P7SystemClipboard {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('read', 'write', 'restore', 'imageinfo', 'setimage')][string]$Operation,
        [string]$Text = '',
        [string]$Path = '',
        [scriptblock]$OsBackend = $null
    )
    if (-not (Test-P7IsolatedSession)) {
        switch ($Operation) {
            'read' { $script:P7Guard.DeniedReads++ }
            'write' { $script:P7Guard.DeniedWrites++ }
            'restore' { $script:P7Guard.DeniedRestores++ }
            'imageinfo' { $script:P7Guard.DeniedImageOps++ }
            'setimage' { $script:P7Guard.DeniedImageOps++ }
        }
        throw "CLIPBOARD_GUARD_DENIED: system clipboard '$Operation' blocked in default safe mode (no independent test session attestation). No OS clipboard call was made."
    }
    $backend = if ($OsBackend) { $OsBackend } else { $script:P7OsClipboardBackend }
    switch ($Operation) {
        'read' { $script:P7Guard.OsReads++; return (& $backend $Operation $Text $Path) }
        'write' { $script:P7Guard.OsWrites++; return (& $backend $Operation $Text $Path) }
        'restore' { $script:P7Guard.OsRestores++; return (& $backend $Operation $Text $Path) }
        'imageinfo' { $script:P7Guard.ImageOps++; return (& $backend $Operation $Text $Path) }
        'setimage' { $script:P7Guard.ImageOps++; return (& $backend $Operation $Text $Path) }
    }
}

# Entry-script wrappers. They only reach the OS backend in an attested independent session.
function Get-P7ClipboardText { return [string](Invoke-P7SystemClipboard -Operation 'read') }
function Set-P7ClipboardText([string]$Text) { [void](Invoke-P7SystemClipboard -Operation 'write' -Text $Text); return $true }
function Get-P7ClipboardImageInfo { return [string](Invoke-P7SystemClipboard -Operation 'imageinfo') }
function Set-P7ClipboardImage([string]$Path) { [void](Invoke-P7SystemClipboard -Operation 'setimage' -Path $Path); return $true }

function Write-P7Skip {
    param([Parameter(Mandatory = $true)][string]$Entry, [Parameter(Mandatory = $true)][string]$Reason)
    Write-Output "SKIP $Entry : $Reason"
    Write-Output (Get-P7ClipboardGuardLine)
}
function Write-P7GuardReport {
    param([string]$Entry = '')
    if ($Entry) { Write-Output "CLIPBOARD_GUARD_REPORT entry=$Entry" }
    Write-Output (Get-P7ClipboardGuardLine)
}

# Negative control: any accidental read/write/restore in default mode must throw CLIPBOARD_GUARD_DENIED
# and must NOT reach an injected fake OS backend. Never touches the real OS clipboard.
function Invoke-P7ClipboardGatewayNegativeControl {
    $script:P7Guard.FakeBackendCalls = 0
    $fake = { param($op, $t, $p) $script:P7Guard.FakeBackendCalls++; return 'FAKE_OS_BACKEND_SHOULD_NOT_BE_CALLED' }
    $caught = 0; $details = @()
    foreach ($op in @('read', 'write', 'restore')) {
        try {
            $r = Invoke-P7SystemClipboard -Operation $op -Text 'p7-negative-control' -OsBackend $fake
            $details += ("$op=NO_THROW($r)")
        } catch {
            if ($_.Exception.Message -like 'CLIPBOARD_GUARD_DENIED:*') { $caught++; $details += "$op=denied" }
            else { $details += ("$op=OTHER:" + $_.Exception.Message) }
        }
    }
    $pass = ($caught -eq 3) -and ($script:P7Guard.FakeBackendCalls -eq 0)
    return [pscustomobject]@{ Pass = $pass; Caught = $caught; FakeBackendCalls = $script:P7Guard.FakeBackendCalls; Details = ($details -join ','); GuardLine = (Get-P7ClipboardGuardLine) }
}

# Probe helper for the R1-1 runner: returns $true iff the operation is denied by the guard right now.
function Test-P7ClipboardDeniedOperation([string]$Operation) {
    $fake = { param($op, $t, $p) $script:P7Guard.FakeBackendCalls++; return 'FAKE' }
    try { [void](Invoke-P7SystemClipboard -Operation $Operation -Text 'p7-probe' -OsBackend $fake); return $false }
    catch { return ($_.Exception.Message -like 'CLIPBOARD_GUARD_DENIED:*') }
}
