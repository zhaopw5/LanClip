# NEGATIVE CONTROL FIXTURE for the R1-1 static tripwire — NEVER EXECUTE.
# It deliberately contains raw OS clipboard API calls so verify-r1-1-safe-defaults.ps1 can prove that
# accidental raw clipboard access inside a tests/phase07 entry is detected.  The normal scan skips
# fixtures/; the negative control scans this file explicitly and expects >= 2 violations.
$leaked = Get-Clipboard -Raw
Set-Clipboard -Value 'rogue-clipboard-write-must-be-caught'
[void][System.Windows.Forms.Clipboard]::GetText()
