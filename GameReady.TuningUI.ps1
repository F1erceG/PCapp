# Tuning tab wiring. A failed job skips OnDone and unlocks the affected controls.
Import-Module (Join-Path $here 'GameReady.Tuning.psm1') -DisableNameChecking

function Update-GRTuningRows {
    $ui.TuneRefreshBtn.IsEnabled = $false
    $ui.TuneStockBtn.IsEnabled = $false
    $ui.TuneRestoreBtn.IsEnabled = $false
    Start-GRWork -Modules 'Tuning' -Unlock 'TuneRefreshBtn' -Label 'reading tuning status' -Script { Get-GRTuningStatus } -OnDone {
        param($res)
        $tuneRows.Clear()
        foreach ($r in $res) {
            $row = New-Object GRRow; $row.Name = $r.Item; $row.Info = $r.Status; $row.Note = $r.Detail; $tuneRows.Add($row)
            if ($r.Item -eq 'Reset available') {
                $ui.TuneStockBtn.Tag = $r
                $ui.TuneStockBtn.IsEnabled = $r.CanReset
                $ui.TuneRestoreBtn.IsEnabled = $r.CanRestore
            }
        }
        $ui.TuneRefreshBtn.IsEnabled = $true
    }
}
$ui.ReminderChk.IsChecked = Get-GRWeeklyReminder
$ui.ReminderChk.Add_Click({
    try { Set-GRWeeklyReminder -On ([bool]$ui.ReminderChk.IsChecked) }
    catch {
        $ui.ReminderChk.IsChecked = Get-GRWeeklyReminder
        [GRMsg]::Show("Weekly reminder update failed. $($_.Exception.Message)") | Out-Null
    }
})
$ui.TuneRefreshBtn.Add_Click({ Update-GRTuningRows })
$ui.TuneStockBtn.Add_Click({
    $info = $ui.TuneStockBtn.Tag
    $message = "Back up and change these saved settings?`n`n$($info.Status)`n`nRunning tools will restart. Stopped tools will stay stopped."
    if ($info.Profile1) { $message += "`n`nAfterburner defaults are unavailable. Use profile 1 only if you have verified its settings." }
    if (-not (Confirm-GR $message)) { return }
    $ui.TuneStockBtn.IsEnabled = $false; $ui.TuneRestoreBtn.IsEnabled = $false; $ui.TuneRefreshBtn.IsEnabled = $false
    Start-GRWork -Modules 'Tuning' -Unlock 'TuneRefreshBtn' -Label 'resetting saved settings' -Arguments @([bool]$info.Profile1) -Script {
        param($allow) Set-GRTuningStock -AllowProfile1:$allow
    } -OnDone {
        [GRMsg]::Show('Saved settings updated. Check the running tools to verify live values.') | Out-Null
        Update-GRTuningRows
    }
})
$ui.TuneRestoreBtn.Add_Click({
    if (-not (Confirm-GR 'Restore saved settings from your latest tuning backup? Running tools will restart.')) { return }
    $ui.TuneStockBtn.IsEnabled = $false; $ui.TuneRestoreBtn.IsEnabled = $false; $ui.TuneRefreshBtn.IsEnabled = $false
    Start-GRWork -Modules 'Tuning' -Unlock 'TuneRefreshBtn' -Label 'restoring tuning' -Script { Restore-GRTuning } -OnDone {
        [GRMsg]::Show('Saved settings restored. Check the running tools to verify live values.') | Out-Null
        Update-GRTuningRows
    }
})
Update-GRTuningRows
