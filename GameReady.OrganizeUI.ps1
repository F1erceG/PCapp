# Organize tab (dot-sourced by GameReady.ps1): preview, tick, green button, journaled + undoable.
Import-Module (Join-Path $here 'GameReady.Organize.psm1') -DisableNameChecking
Import-Module (Join-Path $here 'GameReady.Downloads.psm1') -DisableNameChecking

$ui.OrgDeskBtn.Content = 'Desktop'
$ui.OrgDlBtn.Content = 'Downloads'
$ui.OrgColorBtn.Content = 'Folder colors'
$ui.OrgUndoBtn.Content = 'Undo last'
$script:orgActions = 'OrgDeskBtn', 'OrgDlBtn', 'OrgColorBtn', 'OrgAllBtn', 'OrgUndoBtn', 'AutoDownloadsChk', 'UndoDownloadsBtn'
foreach ($key in 'OrgDeskBtn','OrgDlBtn','OrgColorBtn','OrgAllBtn') {
    $ui[$key].ToolTip = 'Preview only. Review the list before choosing Organize.'
}

function Update-GROrgTotal {
    $sel = @($orgRows | Where-Object Selected)
    $moves = @($sel | Where-Object Id -eq 'Move').Count; $icons = @($sel | Where-Object Id -eq 'Icon').Count; $dels = @($sel | Where-Object Id -eq 'Delete').Count
    $ui.OrgTotal.Text = $(if ($orgRows.Count -eq 0) { '' } elseif ($sel.Count) { "$moves files / $icons folders / $dels links" } else { 'Nothing selected' })
    $ui.OrgGoBtn.Content = "Organize ($($sel.Count))"
    $ui.OrgGoBtn.Visibility = $(if ($sel.Count -gt 0 -and $ui.OrgAllBtn.IsEnabled) { 'Visible' } else { 'Collapsed' })
}
function Start-GROrgPreview([string]$Which) {
    foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $false }
    $ui.OrgGoBtn.Visibility = 'Collapsed'
    Start-GRWork -Label "planning: $Which" -Modules 'Organize' -Unlock $script:orgActions -Script {
        param($which)
        Get-GROrganizePlan $which
    } -Arguments @($Which) -OnDone {
        param($res)
        $orgRows.Clear()
        foreach ($r in $res) {
            $row = New-Object GRRow
            $row.Selected = [bool]$r.Default; $row.Id = $r.Action; $row.Info = $r.Category; $row.Name = $r.Source
            $row.CategoryIcon = Get-GRCategoryIcon $r.Category
            $row.Url = $(if ($r.Action -eq 'Move') { $r.Dest } elseif ($r.Action -eq 'Delete') { '(removed - kept for Undo)' } else { "$($r.Category) icon" })
            $row.Note = $r.Why
            $orgRows.Add($row)
        }
        foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $true }
        Update-GROrgTotal
        if (-not $orgRows.Count) { $ui.OrgTotal.Text = 'No changes needed' }
    }
}
$ui.OrgDeskBtn.Add_Click({ Start-GROrgPreview 'Desktop' })
$ui.OrgDlBtn.Add_Click({ Start-GROrgPreview 'Downloads' })
$ui.OrgColorBtn.Add_Click({ Start-GROrgPreview 'folder colors' })
$ui.OrgAllBtn.Add_Click({ Start-GROrgPreview 'everything' })

$ui.OrgGoBtn.Add_Click({
    $sel = @($orgRows | Where-Object Selected)
    if (-not $sel) { [GRMsg]::Show('Nothing is ticked.') | Out-Null; return }
    if (-not (Confirm-GR "Organize $($sel.Count) item(s)?`n`n$($ui.OrgTotal.Text)`n`nNew category folders use matching icons. Identical files stay in place. Undo last reverses this run.")) { return }
    foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $false }
    $ui.OrgGoBtn.Visibility = 'Collapsed'
    $rows = @($sel | ForEach-Object {
        [pscustomobject]@{ Action = $_.Id; Source = $_.Name; Category = $_.Info
            Dest = $(if ($_.Id -eq 'Move') { $_.Url } else { '' }) }
    })
    Start-GRWork -Label 'organizing' -Modules 'Organize' -Unlock $script:orgActions -Script { param($rows) Invoke-GROrganize -Rows $rows } -Arguments (, $rows) -OnDone {
        param($res)
        $orgRows.Clear(); Update-GROrgTotal
        foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $true }
        $count = [int]($res | Select-Object -Last 1)
        if ($count) { [GRMsg]::Show("Applied $count changes. Undo last can reverse this run.") | Out-Null }
        else { [GRMsg]::Show('No changes were made. Preview again to see what is still available.') | Out-Null }
    }
})

$ui.OrgUndoBtn.Add_Click({
    if (-not (Confirm-GR 'Undo the last organize run (moves items back, removes the folder icons it added)?')) { return }
    foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $false }
    $ui.OrgGoBtn.Visibility = 'Collapsed'
    Start-GRWork -Label 'undoing last organize' -Modules 'Organize','Downloads' -Unlock $script:orgActions -Script { Invoke-GRWithoutWatcher { Undo-GROrganize } } -OnDone {
        param($res)
        foreach ($b in $script:orgActions) { $ui[$b].IsEnabled = $true }
        $orgRows.Clear(); Update-GROrgTotal
        [GRMsg]::Show("Reversed $($res | Select-Object -Last 1) changes. Files already at their original paths were left alone.") | Out-Null
    }
})

function Show-GRDownloadsState($State) {
    $ui.AutoDownloadsChk.IsChecked = [bool]$State.Enabled
    $ui.DownloadsStatus.Text = $State.Message
}
function Start-GRDownloadsChange([bool]$Undo) {
    $on = [bool]$ui.AutoDownloadsChk.IsChecked
    foreach ($key in $script:orgActions) { $ui[$key].IsEnabled = $false }
    Update-GROrgTotal
    $ui.DownloadsStatus.Text = 'Updating...'
    Start-GRWork -Modules 'Downloads' -Unlock $script:orgActions -Label 'automatic Downloads sorting' -Script {
        param($undo,$enable)
        if ($undo) {
            $message = Undo-GRDownloadBatch
            $state = Get-GRDownloadState
            $state.Message = $message
            $state
        } else { Set-GRDownloadWatcher $enable }
    } -Arguments @($Undo,$on) -OnDone {
        param($res)
        Show-GRDownloadsState $res[-1]
        foreach ($key in $script:orgActions) { $ui[$key].IsEnabled = $true }
        $orgRows.Clear(); Update-GROrgTotal
    } -OnError {
        Show-GRDownloadsState (Get-GRDownloadState)
        $ui.DownloadsStatus.Text = 'Could not change Downloads sorting. See Log.'
        Update-GROrgTotal
    }
}
$ui.AutoDownloadsChk.Add_Click({
    if ($ui.AutoDownloadsChk.IsChecked -and -not (Confirm-GR 'Sort new downloads by file type after they finish? This runs at sign-in and while PC Tuner is closed. Existing files, folders and name conflicts stay in place. Turn this off here at any time.')) {
        $ui.AutoDownloadsChk.IsChecked = $false
        return
    }
    Start-GRDownloadsChange $false
})
$ui.UndoDownloadsBtn.Add_Click({
    if (Confirm-GR 'Return the last automatically sorted batch to Downloads? Changed files and name conflicts stay in place.') { Start-GRDownloadsChange $true }
})
if (-not $selfTest -and $isAdmin) {
    try { Repair-GRDesktopAlignment }
    catch { Write-GRLog "Desktop alignment skipped: $_" | Out-Null }
    try { Sync-GRDownloadWatcher }
    catch { Write-GRLog "Downloads watcher unavailable: $_" | Out-Null }
}
Show-GRDownloadsState (Get-GRDownloadState)
