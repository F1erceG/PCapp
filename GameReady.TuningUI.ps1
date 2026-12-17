# Tuning tab wiring (dot-sourced by GameReady.ps1).
Import-Module (Join-Path $here 'GameReady.Tuning.psm1') -DisableNameChecking

function Update-GRTuningRows {
    Start-GRWork -Label 'reading tuning status' -Script { Get-GRTuningStatus } -OnDone {
        param($res)
        $tuneRows.Clear()
        foreach ($r in $res) { $row = New-Object GRRow; $row.Name = $r.Item; $row.Info = $r.Status; $row.Note = $r.Detail; $tuneRows.Add($row) }
    }
}

$ui.ReminderChk.IsChecked = Get-GRWeeklyReminder
$ui.ReminderChk.Add_Click({ Set-GRWeeklyReminder -On ([bool]$ui.ReminderChk.IsChecked) | Out-Null })

$ui.TuneRefreshBtn.Add_Click({ Update-GRTuningRows })

$ui.TuneStockBtn.Add_Click({
    if (-not (Confirm-GR "Put CPU and GPU back to stock?`n`n - CPU: ThrottleStop offsets set to 0 mV`n - GPU: Afterburner startup curve set to stock (profile 1)`n`nYour current settings are backed up first; use 'Restore my tuning' to get them back.")) { return }
    Start-GRWork -Label 'going back to stock' -Script { Set-GRTuningStock } -OnDone {
        param($res)
        [GRMsg]::Show("Done. CPU offsets are 0 mV and Afterburner restarted with stock startup settings.`n`nTo be sure the GPU is stock right now: in Afterburner click Reset (circular arrow) and then Apply (check mark).") | Out-Null
        Update-GRTuningRows
    }
})

$ui.TuneRestoreBtn.Add_Click({
    if (-not (Confirm-GR 'Restore the tuning settings from the last backup (made when you clicked Back to stock)?')) { return }
    Start-GRWork -Label 'restoring tuning' -Script { Restore-GRTuning } -OnDone {
        param($res)
        if ($res -and $res[-1]) {
            [GRMsg]::Show("Restored. ThrottleStop re-applied your saved undervolt.`n`nFor the GPU: in Afterburner click profile 5 and then Apply (check mark).") | Out-Null
        } else { [GRMsg]::Show('No backup found - nothing changed.') | Out-Null }
        Update-GRTuningRows
    }
})

Update-GRTuningRows
