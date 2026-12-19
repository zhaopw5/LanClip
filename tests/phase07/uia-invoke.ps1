# Helper for tests/phase07/baseline-windows.ps1: invoke a UI Automation control in a separate process.
# Needed for controls whose Click handler opens a modal dialog: UIA InvokePattern.Invoke blocks until the
# handler returns, so the parent script runs this child in the background and drives the dialog itself.
param(
    [Parameter(Mandatory=$true)][int]$TargetPid,
    [Parameter(Mandatory=$true)][string]$Name,
    [string]$ControlType = 'Button',
    [int]$TimeoutSec = 20
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$root = [System.Windows.Automation.AutomationElement]::RootElement
$deadline = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
    $windows = @($root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition))
    foreach ($w in $windows) {
        try { if ($w.Current.ProcessId -ne $TargetPid) { continue } } catch { continue }
        try {
            $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        } catch { continue }
        foreach ($e in $all) {
            try {
                if ($e.Current.ControlType.ProgrammaticName -eq "ControlType.$ControlType" -and $e.Current.Name -eq $Name) {
                    $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
                    exit 0
                }
            } catch { }
        }
    }
    Start-Sleep -Milliseconds 150
}
exit 3
