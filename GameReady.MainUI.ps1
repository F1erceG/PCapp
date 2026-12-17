# "Clean & Optimize" tab (dot-sourced by GameReady.ps1): one scan for junk + waste, one green button,
# Game Boost / services / automation in the top row, Windows gaming settings and biggest folders in expanders.
Import-Module (Join-Path $here 'GameReady.Boost.psm1') -DisableNameChecking
$script:mainDefaults = @{}
$verbs = @{ clean = 'clean'; path = 'clear cache or recycle file'; olderthan = 'delete old files'; uninstall = 'run uninstaller'; appx = 'remove app'; settings = 'open Settings' }

$script:cleanActions = 'ScanAllBtn','FindDuplicatesBtn','MainGrid','RecBtn','NoneBtn','OpenBtn','DeepScanChk'
function Set-GRCleanEnabled([bool]$Enabled) {
    foreach ($key in $script:cleanActions) { $ui[$key].IsEnabled = $Enabled }
    if ($Enabled) { Update-GRMainTotal } else { $ui.MainGoBtn.Visibility = 'Collapsed' }
}
function Get-GRCleanSelection {
    $rows = @($mainRows | Where-Object Selected)
    if ($rows.Url -contains 'ShaderCache') { $rows | Where-Object Url -ne 'ShaderCacheOld' } else { $rows }
}
function Get-GRRowKey($row) { "$($row.Id)|$($row.Url)|$($row.Name)" }
$verbs.duplicate = 'recycle duplicate'
$verbs.review = 'review in Explorer'
$ui.FindDuplicatesBtn.Add_Click({
    if (-not $ui.ScanAllBtn.IsEnabled) { return }
    $ui.Tabs.SelectedIndex = 0
    Set-GRCleanEnabled $false
    $ui.MainGoBtn.Visibility = 'Collapsed'; $ui.MainTotal.Text = 'Comparing file contents...'
    $mainRows.Clear(); $script:mainDefaults = @{}
    Start-GRWork -Modules 'Waste','Organize' -Unlock $script:cleanActions -OnError { Update-GRMainTotal } -Label 'comparing files in your libraries' -Script {
        $libraries = Get-GRLibraryFolders
        Find-GRDuplicateFiles -Roots @($libraries.Keys) -MinSize 1 | ForEach-Object {
            $group = $_
            foreach ($path in $group.Duplicates) {
                if (-not (Test-GRProtectedPath $path)) {
                    [pscustomobject]@{ Copy=$path; Keep=$group.Keep; Bytes=$group.EachBytes }
                }
            }
        }
    } -OnDone {
        param($res)
        foreach ($entry in $res) {
            $row = New-Object GRRow
            $row.Id = 'duplicate'; $row.Name = $entry.Copy; $row.Url = $entry.Keep
            $row.Info = 'Identical file'; $row.Note = "Keep $($entry.Keep)"
            $row.Bytes = $entry.Bytes; $row.Size = Format-GRSize $row.Bytes
            $mainRows.Add($row)
        }
        Set-GRCleanEnabled $true
        $ui.MainTotal.Text = "$($mainRows.Count) duplicates, none selected"
        $ui.OptInfo.Text = 'The Why column shows the matching original. Select only copies you no longer need. PC Tuner checks SHA-256 again before recycling them.'
        Write-GRLog "DUPLICATE review: $($mainRows.Count) files" | Out-Null
    }
})

function Update-GRMainTotal {
    $sel = @(Get-GRCleanSelection)
    $sum = [long](($sel | Where-Object { $_.Id -notin 'review','settings' } | Measure-Object Bytes -Sum).Sum)
    $reviewOnly = $sel.Count -gt 0 -and -not @($sel | Where-Object { $_.Id -notin 'review','settings' }).Count
    $dism = if ($sel | Where-Object { $_.Id -eq 'clean' -and ($_.Url -split ',') -contains 'ComponentStore' }) { ' + DISM cleanup' } else { '' }
    $ui.MainTotal.Text = $(if ($mainRows.Count -eq 0) { '' } elseif ($sel.Count) { '{0} ticked, about {1}{2}' -f $sel.Count, (Format-GRSize $sum), $dism } else { 'Nothing ticked' })
    $ui.MainGoBtn.Content = 'Clean {0} item(s)  -  {1}' -f $sel.Count, (Format-GRSize $sum)
    if ($reviewOnly) {
        $ui.MainTotal.Text = 'Review only'
        $ui.MainGoBtn.Content = "Open $($sel.Count) for review"
    } elseif ($sel.Count -and -not @($sel | Where-Object Id -ne 'duplicate').Count) {
        $ui.MainGoBtn.Content = "Recycle $($sel.Count) copies"
    }
    $ui.MainGoBtn.Visibility = $(if ($sel.Count -gt 0 -and $ui.ScanAllBtn.IsEnabled) { 'Visible' } else { 'Collapsed' })
}

$ui.ScanAllBtn.Add_Click({
    $ui.OptInfo.Text = 'Review the selected items before cleaning. Keep any files, apps and game data you still use.'
    Set-GRCleanEnabled $false
    $deep = [bool]$ui.DeepScanChk.IsChecked
    $ui.MainTotal.Text = if ($deep) { 'Deep scan may take several minutes.' } else { 'Scanning all drives...' }
    Write-GRLog "Scan started. Include Windows component store: $deep" | Out-Null
    Start-GRWork -Modules 'Waste','Organize' -Unlock $script:cleanActions -OnError { Update-GRMainTotal } -Label 'scanning all drives' -Script {
        param($deep)
        @{ Clean = @(Invoke-GRCleanScan -SkipComponentStore:(-not $deep)); Waste = @(Get-GRWasteList) }
    } -Arguments @($deep) -OnDone {
        param($res)
        $r = $res[0]
        $mainRows.Clear(); $script:mainDefaults = @{}
        foreach ($c in $r.Clean) {
            $row = New-Object GRRow
            $row.Selected = [bool]$c.Default; $row.Id = 'clean'; $row.Url = $c.Id; $row.Name = $c.Name
            $row.Info = 'Junk / cache'; $row.Bytes = $c.Bytes; $row.Size = $c.Size
            $row.Note = (($c.Note, $c.Detail) | Where-Object { $_ }) -join '  '
            $script:mainDefaults[(Get-GRRowKey $row)] = $row.Selected; $mainRows.Add($row)
        }
        foreach ($w in $r.Waste) {
            $row = New-Object GRRow
            $row.Selected = [bool]$w.Default; $row.Id = $w.Kind; $row.Url = $w.Command; $row.Name = $w.Path
            $row.Info = $w.Category; $row.Bytes = $w.Bytes; $row.Size = Format-GRSize $w.Bytes; $row.Note = $w.Why
            $script:mainDefaults[(Get-GRRowKey $row)] = $row.Selected; $mainRows.Add($row)
        }
        Set-GRCleanEnabled $true
        Write-GRLog ("Scan everything finished: {0} items" -f $mainRows.Count) | Out-Null
    }
})

$ui.RecBtn.Add_Click({ foreach ($r in $mainRows) { $r.Selected = [bool]$script:mainDefaults[(Get-GRRowKey $r)] }; $ui.MainGrid.Items.Refresh(); Update-GRMainTotal })
$ui.NoneBtn.Add_Click({ foreach ($r in $mainRows) { $r.Selected = $false }; $ui.MainGrid.Items.Refresh(); Update-GRMainTotal })
$ui.OpenBtn.Add_Click({
    $row = $ui.MainGrid.SelectedItem
    if (-not $row -or $row.Id -eq 'clean' -or -not (Test-Path -LiteralPath $row.Name)) { [GRMsg]::Show('Click a row that is a file or folder first.') | Out-Null; return }
    if (Test-Path -LiteralPath $row.Name -PathType Container) { Start-Process explorer.exe "`"$($row.Name)`"" } else { Start-Process explorer.exe "/select,`"$($row.Name)`"" }
})

$ui.MainGoBtn.Add_Click({
    $sel = @(Get-GRCleanSelection)
    if (-not $sel) { [GRMsg]::Show('Nothing is ticked.') | Out-Null; return }
    $script:reviewOnly = -not @($sel | Where-Object { $_.Id -notin 'review','settings' }).Count
    $sum = ($sel | Where-Object { $_.Id -notin 'review','settings' } | Measure-Object Bytes -Sum).Sum
    $preview = ($sel | Select-Object -First 25 | ForEach-Object { " - [$($verbs[$_.Id])] $($_.Name) ($($_.Size))" }) -join "`n"
    if ($sel.Count -gt 25) { $preview += "`n ...and $($sel.Count - 25) more" }
    $warning = if ($script:reviewOnly) { 'Open these locations for review? No files will be removed.' }
               elseif (@($sel | Where-Object Id -ne 'duplicate').Count) { 'Cleanup can permanently delete files. Uninstallers may open their own windows.' }
               else { 'Only the checked copies will be sent to the Recycle Bin. Their matching originals stay in place.' }
    if (-not (Confirm-GR "Do these $($sel.Count) item(s), about $(Format-GRSize ([long]$sum))?`n`n$preview`n`n$warning")) { return }
    if (-not $script:reviewOnly -and -not (New-GRRestorePoint 'before cleanup')) { return }
    Set-GRCleanEnabled $false
    $ids = @($sel | Where-Object Id -eq 'clean' | ForEach-Object { $_.Url -split ',' })
    $items = @($sel | Where-Object Id -ne 'clean' | ForEach-Object { [pscustomobject]@{ Path = $_.Name; Kind = $_.Id; Command = $_.Url } })
    $script:freeBefore = @{}; foreach ($v in Get-GRFixedDrives) { $script:freeBefore[[string]$v.DriveLetter] = $v.SizeRemaining }
    Write-GRLog ("Clean started: {0} junk item(s), {1} waste item(s)" -f $ids.Count, $items.Count) | Out-Null
    $script:cleaningRows = @($mainRows | Where-Object Selected)
    Start-GRWork -Modules 'Waste','Organize' -Unlock $script:cleanActions -OnError { Update-GRMainTotal } -Label 'cleaning ticked items' -Script {
        param($ids, $items)
        if ($ids) { Invoke-GRClean -Ids $ids }
        if ($items) { Invoke-GRWasteActions -Items $items }
    } -Arguments @($ids, $items) -OnDone {
        param($res)
        $gained = foreach ($v in Get-GRFixedDrives) {
            $d = [long]$v.SizeRemaining - [long]$script:freeBefore[[string]$v.DriveLetter]
            '{0}: +{1}' -f $v.DriveLetter, (Format-GRSize ([math]::Max([long]0, $d)))
        }
        $failed = @($res | Where-Object { $_ -and $_.PSObject.Properties['GRFailed'] } | ForEach-Object GRFailed)
        if ($failed.Count) { Set-GRWorkFailed 'Some items could not be cleaned' }
        $shaderFailed = @($script:cleaningRows | Where-Object { $_.Url -eq 'ShaderCache' -and $_.Name -in $failed }).Count
        foreach ($r in $script:cleaningRows) {
            if ($shaderFailed -and $r.Url -eq 'ShaderCacheOld') { continue }
            if ($r.Name -in $failed) { continue }   # not done (e.g. Steam uninstall cancelled) - stays in the list
            if ($r.Id -in 'settings','review') { $r.Selected = $false; continue }
            [void]$mainRows.Remove($r)
        }
        $ui.MainGrid.Items.Refresh()
        Set-GRCleanEnabled $true
        if ($script:reviewOnly) { return }
        Write-GRLog ("Clean finished. Free space gained: {0}" -f ($gained -join ', ')) | Out-Null
        $notDone = if ($failed) { "`n`nNot done ($($failed.Count)):`n - " + ($failed -join "`n - ") } else { '' }
        [GRMsg]::Show("Free space gained: $($gained -join ', ').$notDone`n`nReview and Settings entries stay in the list. See Log for details.") | Out-Null
    }
})

$ui.BigFoldersBtn.Add_Click({
    $ui.BigFoldersBtn.IsEnabled = $false
    $drives = @(Get-GRFixedDrives | ForEach-Object { "$($_.DriveLetter):\" })
    Start-GRWork -Unlock 'BigFoldersBtn' -Label ('measuring folders on ' + ($drives -join ' ') + ' (can take several minutes)') -Script {
        param($drives)
        $rows = @()
        foreach ($d in $drives) {
            $rows += @(Get-GRBigFolders -Root $d -Top 15)
            foreach ($sub in 'Users', 'Program Files', 'Program Files (x86)', 'ProgramData', 'SteamLibrary\steamapps\common',
                             'XboxGames', 'Program Files\Steam\steamapps\common', 'Program Files (x86)\Steam\steamapps\common',
                             'Program Files\Epic Games', 'Games') {
                $p = Join-Path $d $sub
                if (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue) { $rows += @(Get-GRBigFolders -Root $p -Top 10) }
            }
        }
        $rows += @(Get-GRBigFolders -Root $env:USERPROFILE -Top 10)
        $rows += @(Get-GRBigFolders -Root $env:LOCALAPPDATA -Top 10)
        $rows | Sort-Object Path -Unique | Sort-Object Bytes -Descending | Select-Object -First 60
    } -Arguments (, $drives) -OnDone {
        param($res)
        $bigRows.Clear()
        foreach ($r in $res) { $row = New-Object GRRow; $row.Name = $r.Path; $row.Size = $r.Size; $row.Bytes = $r.Bytes; $bigRows.Add($row) }
        $ui.BigFoldersBtn.IsEnabled = $true
    }
})

# ---- Game Boost / services / automation (top row)
$ui.AutoBoostChk.IsChecked = Get-GRAutoBoost
$ui.AutoBoostChk.Add_Click({
    try { Set-GRAutoBoost -On ([bool]$ui.AutoBoostChk.IsChecked) | Out-Null }
    catch {
        $ui.AutoBoostChk.IsChecked = Get-GRAutoBoost
        [GRMsg]::Show("Auto boost could not be changed. $($_.Exception.Message)") | Out-Null
    }
})
$ui.AutoMaintChk.IsChecked = Get-GRAutoMaintenance
$ui.AutoMaintChk.Add_Click({
    try { Set-GRAutoMaintenance -On ([bool]$ui.AutoMaintChk.IsChecked) | Out-Null }
    catch {
        $ui.AutoMaintChk.IsChecked = Get-GRAutoMaintenance
        [GRMsg]::Show("Weekly maintenance could not be changed. $($_.Exception.Message)") | Out-Null
    }
})

$script:boostActions = 'BoostBtn','UnboostBtn','LeanBtn','UnleanBtn'
function Start-GRServiceWork([string]$Label, [scriptblock]$Work) {
    foreach ($key in $script:boostActions) { $ui[$key].IsEnabled = $false }
    Start-GRWork -Modules 'Boost' -Unlock $script:boostActions -Label $Label -Script $Work -OnDone {
        param($res)
        foreach ($key in $script:boostActions) { $ui[$key].IsEnabled = $true }
        $r = $res[-1]
        $ui.OptInfo.Text = $r.Message
        if ($r.Failed) {
            $ui.OptInfo.Text += " $($r.Failed) changes failed. See Log."
            Set-GRWorkFailed 'Service changes incomplete'
        }
    }
}
$ui.BoostBtn.Add_Click({
    if (-not (Confirm-GR 'Pause background services, close background apps and disable optional services until you undo Boost? Save your work first. Undo restores services. Closed apps must be reopened manually.')) { return }
    Start-GRServiceWork 'Game Boost' {
        $b = Invoke-GRBoost | Select-Object -Last 1
        $s = Set-GRLeanServices | Select-Object -Last 1
        [pscustomobject]@{ Message="Game Boost paused $($b.Services) background services, closed $($b.Apps) apps and disabled $($s.Changed) services. Undo restores services."; Failed=([int]$b.Failed + [int]$s.Failed) }
    }
})
$ui.UnboostBtn.Add_Click({
    Start-GRServiceWork 'Undo Game Boost' {
        $s = Undo-GRLeanServices | Select-Object -Last 1
        $b = Undo-GRBoost | Select-Object -Last 1
        [pscustomobject]@{ Message="Restored $($s.Changed) service settings and resumed $($b.Changed) paused services."; Failed=([int]$s.Failed + [int]$b.Failed) }
    }
})
$ui.LeanBtn.Add_Click({
    Start-GRServiceWork 'disabling optional services' {
        $s = Set-GRLeanServices | Select-Object -Last 1
        [pscustomobject]@{ Message="Disabled $($s.Changed) optional services."; Failed=$s.Failed }
    }
})
$ui.UnleanBtn.Add_Click({
    Start-GRServiceWork 'restoring services' {
        $s = Undo-GRLeanServices | Select-Object -Last 1
        [pscustomobject]@{ Message="Restored $($s.Changed) service settings."; Failed=$s.Failed }
    }
})
$ui.PingBtn.Add_Click({
    $ui.PingBtn.IsEnabled = $false
    $ui.Tabs.SelectedItem = ($ui.Tabs.Items | Where-Object { $_.Header -eq 'Log' })
    Start-GRWork -Modules 'Optimize' -Unlock 'PingBtn' -Label 'network test (about 10 s)' -Script { Invoke-GRNetworkTest } -OnDone { $ui.PingBtn.IsEnabled = $true }
})

# ---- Windows gaming settings (expander)
$ui.OptScanBtn.Add_Click({
    $ui.OptScanBtn.IsEnabled = $false
    Start-GRWork -Modules 'Optimize' -Unlock 'OptScanBtn' -Label 'checking settings' -Script { Get-GROptimizeStatus } -OnDone {
        param($res)
        $optRows.Clear()
        foreach ($r in $res) {
            $row = New-Object GRRow; $row.Id = $r.Id; $row.Name = $r.Name; $row.Info = $r.Now; $row.Note = $r.Note; $row.Url = $r.SettingsUri; $row.Action = $r.Action
            $optRows.Add($row)
        }
        $ui.OptScanBtn.IsEnabled = $true
    }
})
$ui.OptApplyBtn.Add_Click({
    $row = $ui.OptGrid.SelectedItem
    if (-not $row -or -not $row.Url) { [GRMsg]::Show('Click a row first.') | Out-Null; return }
    Start-Process $row.Url
})
$ui.OptUndoBtn.Add_Click({
    if ($optRows.Count -eq 0) { [GRMsg]::Show('Click "Check settings" first.') | Out-Null; return }
    $steps = @($optRows | Where-Object { $_.Action })
    $i = 0
    foreach ($s in $steps) {
        $i++
        Start-Process $s.Url
        Write-GRLog "OPTIMIZE guided step $i/$($steps.Count): $($s.Name) -> $($s.Action)" | Out-Null
        $answer = [GRMsg]::Show("Step $i of $($steps.Count): $($s.Name)`n`n$($s.Action)`n`nThe Settings page is open. Click OK when done for the next step, or Cancel to stop.", 'Optimize all', 'OKCancel', 'Information')
        if ($answer -ne 'OK') { Write-GRLog 'OPTIMIZE guided walkthrough stopped by user' | Out-Null; return }
    }
    Write-GRLog 'OPTIMIZE guided walkthrough finished' | Out-Null
    [GRMsg]::Show('All steps done. Click "Check settings" again to refresh.') | Out-Null
})

$ui.UnstartBtn.Add_Click({
    if (-not (Confirm-GR 'Restore the startup apps previously backed up by PC Tuner?')) { return }
    $ui.UnstartBtn.IsEnabled = $false
    Start-GRWork -Modules 'Boost' -Unlock 'UnstartBtn' -Label 'restoring startup apps' -Script { Restore-GRStartupApps } -OnDone {
        param($res)
        $ui.UnstartBtn.IsEnabled = $true
        $ui.OptInfo.Text = "Startup entries restored: $($res[-1].Changed)."
        if ($res[-1].Failed) {
            $ui.OptInfo.Text += " $($res[-1].Failed) failed. See Log."
            Set-GRWorkFailed 'Startup restore incomplete'
        }
    }
})
