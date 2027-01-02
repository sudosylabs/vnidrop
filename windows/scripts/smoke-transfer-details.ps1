param([Parameter(Mandatory)][string]$Executable, [Parameter(Mandatory)][string]$ProfileDirectory)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class TransferDetailsInput {
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
}
'@
$Executable = (Resolve-Path -LiteralPath $Executable).Path
$ProfileDirectory = (Resolve-Path -LiteralPath $ProfileDirectory).Path
$catalog = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot '../../localization/strings.json') | ConvertFrom-Json
$kilobyteUnits = $catalog.strings.windows_size_unit_kilobyte.translations.PSObject.Properties.Value |
    Sort-Object -Unique | ForEach-Object { [regex]::Escape($_) }
$fixtureSizePattern = '^22\D.*22[.,]0 (?:{0})$' -f ($kilobyteUnits -join '|')
$appProcess = $null
function Wait-Until([scriptblock]$Predicate, [string]$Failure) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt 25) {
        if (& $Predicate) { return }
        Start-Sleep -Milliseconds 100
    }
    throw $Failure
}
function Control([string]$Id) {
    $script:root.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::AutomationIdProperty, $Id))
}
function Invoke-Control([string]$Id) {
    (Control $Id).GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}
# Home's Active rows are buttons named "<transfer>, <status>".
function Home-Row([string]$Transfer) {
    $script:root.FindAll([System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)) |
        Where-Object { $_.Current.IsEnabled -and $_.Current.Name.StartsWith("$Transfer,") } | Select-Object -First 1
}
# A label wider than its button is centred, so it starts left of the icon's reserved space and the icon is cut.
function Assert-ButtonLabels {
    foreach ($id in @('SaveInvitationButton', 'ShareTransferButton')) {
        $button = Control $id
        $label = $button.FindFirst([System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text))
        $bounds = $button.Current.BoundingRectangle
        $text = $label.Current.BoundingRectangle
        # 12 padding, 20 icon and 8 gap before the label.
        if ($text.Left - $bounds.Left -lt 40 * $scale - 1 -or $bounds.Right - $text.Right -lt 12 * $scale - 1) {
            throw "The label of $id does not fit: button=$bounds label=$text"
        }
    }
}
# The window keeps its fixed 440 epx width; only the height changes.
function Resize-Window([int]$Height) {
    [TransferDetailsInput]::SetWindowPos($appProcess.MainWindowHandle, [IntPtr]::Zero, 0, 0, [int](440 * $scale), [int]($Height * $scale), 0x0040) | Out-Null
    Wait-Until { $bounds = $script:root.Current.BoundingRectangle; [Math]::Abs($bounds.Height - $Height * $scale) -lt 20 } 'Window did not resize.'
}
# The invitation page names the transfer beside its QR code, then the footer holds Stop and Close.
function Assert-Summary {
    $summary = Control 'FileCountText'
    if ($summary.Current.Name -cnotmatch $fixtureSizePattern) {
        throw "The fixture must show 22 files and 22.0 kilobytes. Summary='$($summary.Current.Name)'."
    }
    $qr = (Control 'QrButton').Current.BoundingRectangle
    $summaryBounds = $summary.Current.BoundingRectangle
    if ($summaryBounds.Left -le $qr.Right -or $summaryBounds.Top -lt $qr.Top -or $summaryBounds.Bottom -gt $qr.Bottom) {
        throw "The summary must sit beside the QR code: qr=$qr summary=$summaryBounds"
    }
    Assert-ButtonLabels
    $stop = (Control 'StopTransferButton').Current.BoundingRectangle
    $close = (Control 'ClosePageButton').Current.BoundingRectangle
    if ([Math]::Abs($stop.Top - $close.Top) -gt 1 -or [Math]::Abs($stop.Width - $close.Width) -gt 1 -or $stop.Right -ge $close.Left -or
        $close.Bottom -gt $script:root.Current.BoundingRectangle.Bottom) {
        throw "Footer must hold two equal buttons, Stop first: stop=$stop close=$close"
    }
}
try {
    $appProcess = Start-Process -FilePath $Executable -ArgumentList @('--profile', ('"' + $ProfileDirectory + '"')) -PassThru
    Wait-Until { $appProcess.Refresh(); if ($appProcess.HasExited) { throw 'The fixture profile must not already be open.' }; $appProcess.MainWindowHandle -ne [IntPtr]::Zero } 'Native window did not open.'
    $script:root = [System.Windows.Automation.AutomationElement]::FromHandle($appProcess.MainWindowHandle)
    Wait-Until { Home-Row 'Layout review' } 'Home did not list the active transfer.'
    $scale = [TransferDetailsInput]::GetDpiForWindow($appProcess.MainWindowHandle) / 96.0
    Resize-Window 760
    (Home-Row 'Layout review').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { Control 'FileCountText' } 'Transfer details did not open.'
    Wait-Until { try { Assert-Summary; return $true } catch { $script:layoutFailure = $_.Exception.Message; return $false } } 'Transfer summary is misaligned in the compact window.'
    Invoke-Control 'Close'
    Wait-Until { Control 'PrimaryButton' } 'The active fixture did not show a close confirmation.'
    if ((Control 'AppTitleBar').Current.IsEnabled -or (Control 'PART_BackButton').Current.IsEnabled) {
        throw 'Title-bar navigation must disable while closing.'
    }
    Invoke-Control 'CloseButton'
    Wait-Until { (Control 'AppTitleBar').Current.IsEnabled -and (Control 'PART_BackButton').Current.IsEnabled } 'Cancelling close did not restore title-bar navigation.'

    foreach ($height in @(760, 520)) {
        Resize-Window $height
        Wait-Until { try { Assert-Summary; return $true } catch { $script:layoutFailure = $_.Exception.Message; return $false } } "Invitation page did not fit at $height effective pixels."
    }
    Invoke-Control 'QrButton'
    Wait-Until { Control 'CloseButton' } 'The enlarged QR code did not open.'
    Invoke-Control 'PART_BackButton'
    if (!(Control 'CloseButton')) { throw 'Title-bar Back must not navigate the page underneath an open dialog.' }
    Invoke-Control 'CloseButton'
    Wait-Until { $null -eq (Control 'CloseButton') } 'The enlarged QR code did not close.'
    if (!(Control 'FileCountText') -or !(Control 'PART_BackButton').Current.IsEnabled) {
        throw 'Closing the QR dialog must return to the invitation page with Back enabled.'
    }
    Write-Output 'PASS: invitation summary, footer layout at both heights, enlarged QR with modal Back protection, and title-bar state during close and cancel.'
} catch {
    Write-Output ("FAIL: " + $_.ScriptStackTrace)
    if ($script:layoutFailure) { Write-Output $script:layoutFailure }
    throw
} finally {
    if ($appProcess) {
        $appProcess.Refresh()
        if (!$appProcess.HasExited -and $appProcess.Path -eq $Executable) {
            $appProcess.CloseMainWindow() | Out-Null
            if (!$appProcess.WaitForExit(1500)) {
                $confirm = Control 'PrimaryButton'
                if ($confirm) { $confirm.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
                if (!$appProcess.WaitForExit(5000)) { Stop-Process -Id $appProcess.Id -Force }
            }
        }
    }
}
