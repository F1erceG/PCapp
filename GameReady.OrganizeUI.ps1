# Organize tab (dot-sourced by GameReady.ps1): preview, tick, green button, journaled + undoable.
Import-Module (Join-Path $here 'GameReady.Organize.psm1') -DisableNameChecking

$ui.OrgDeskBtn.Content = 'Desktop'
$ui.OrgDlBtn.Content = 'Downloads'
$ui.OrgColorBtn.Content = 'Folder colors'
$ui.OrgUndoBtn.Content = 'Undo last'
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
$ui.OrgGrid.Add_PreviewMouseLeftButtonUp({ $window.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action] { Update-GROrgTotal }) | Out-Null })

function Start-GROrgPreview([string]$Which) {
    foreach ($b in 'OrgDeskBtn', 'OrgDlBtn', 'OrgColorBtn', 'OrgAllBtn') { $ui[$b].IsEnabled = $false }
    $ui.OrgGoBtn.Visibility = 'Collapsed'
    Start-GRWork -Label "planning: $Which" -Script {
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
        foreach ($b in 'OrgDeskBtn', 'OrgDlBtn', 'OrgColorBtn', 'OrgAllBtn') { $ui[$b].IsEnabled = $true }
        Update-GROrgTotal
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
    foreach ($b in 'OrgDeskBtn', 'OrgDlBtn', 'OrgColorBtn', 'OrgAllBtn', 'OrgUndoBtn') { $ui[$b].IsEnabled = $false }
    $ui.OrgGoBtn.Visibility = 'Collapsed'
    $rows = @($sel | ForEach-Object {
        [pscustomobject]@{ Action = $_.Id; Source = $_.Name; Category = $_.Info
            Dest = $(if ($_.Id -eq 'Move') { $_.Url } else { '' }) }
    })
    Start-GRWork -Label 'organizing' -Script { param($rows) Invoke-GROrganize -Rows $rows } -Arguments (, $rows) -OnDone {
        param($res)
        $orgRows.Clear(); Update-GROrgTotal
        foreach ($b in 'OrgDeskBtn', 'OrgDlBtn', 'OrgColorBtn', 'OrgAllBtn', 'OrgUndoBtn') { $ui[$b].IsEnabled = $true }
        [GRMsg]::Show("Done: $($res | Select-Object -Last 1) change(s). If a folder still shows the old icon, Explorer is caching it - it updates after the next sign-in.") | Out-Null
    }
})

$ui.OrgUndoBtn.Add_Click({
    if (-not (Confirm-GR 'Undo the last organize run (moves items back, removes the folder icons it added)?')) { return }
    $ui.OrgUndoBtn.IsEnabled = $false
    Start-GRWork -Label 'undoing last organize' -Script { Undo-GROrganize } -OnDone {
        param($res)
        $ui.OrgUndoBtn.IsEnabled = $true
        [GRMsg]::Show("Undo finished: $($res | Select-Object -Last 1) change(s) reversed.") | Out-Null
    }
})
