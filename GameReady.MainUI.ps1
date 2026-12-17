# "Clean & Optimize" tab (dot-sourced by GameReady.ps1): one scan for junk + waste, one green button,
# Game Boost / services / automation in the top row, Windows gaming settings and biggest folders in expanders.
Import-Module (Join-Path $here 'GameReady.Boost.psm1') -DisableNameChecking
$script:mainDefaults = @{}
$verbs = @{ clean = 'clean'; path = 'delete'; olderthan = 'delete old files'; uninstall = 'run uninstaller'; appx = 'remove app'; settings = 'open Settings' }

function Get-GRRowKey($row) { "$($row.Id)|$($row.Url)|$($row.Name)" }
$verbs.duplicate = 'recycle duplicate'
$ui.FindDuplicatesBtn.Add_Click({
    if (-not $ui.ScanAllBtn.IsEnabled) { return }
    $ui.Tabs.SelectedIndex = 0
    $ui.FindDuplicatesBtn.IsEnabled = $false; $ui.ScanAllBtn.IsEnabled = $false
    $ui.MainGoBtn.Visibility = 'Collapsed'; $ui.MainTotal.Text = 'Comparing file contents...'
    $mainRows.Clear(); $script:mainDefaults = @{}
    Start-GRWork -Label 'comparing files in your libraries' -Script {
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
        $ui.FindDuplicatesBtn.IsEnabled = $true; $ui.ScanAllBtn.IsEnabled = $true
        Update-GRMainTotal
        $ui.MainTotal.Text = "$($mainRows.Count) duplicates, none selected"
        $ui.OptInfo.Text = 'The Why column shows the matching original. Select only copies you no longer need. PC Tuner checks SHA-256 again before recycling them.'
        Write-GRLog "DUPLICATE review: $($mainRows.Count) files" | Out-Null
    }
})

function Update-GRMainTotal {
    $sel = @($mainRows | Where-Object Selected)
    $sum = [long](($sel | Measure-Object Bytes -Sum).Sum)
    $dism = if ($sel | Where-Object { $_.Id -eq 'clean' -and ($_.Url -split ',') -contains 'ComponentStore' }) { ' + DISM cleanup' } else { '' }
    $ui.MainTotal.Text = $(if ($mainRows.Count -eq 0) { '' } elseif ($sel.Count) { '{0} ticked, about {1}{2}' -f $sel.Count, (Format-GRSize $sum), $dism } else { 'Nothing ticked' })
    $ui.MainGoBtn.Content = 'Clean {0} item(s)  -  {1}' -f $sel.Count, (Format-GRSize $sum)
    $ui.MainGoBtn.Visibility = $(if ($sel.Count -gt 0 -and $ui.ScanAllBtn.IsEnabled) { 'Visible' } else { 'Collapsed' })
}
$ui.MainGrid.Add_PreviewMouseLeftButtonUp({ $window.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action] { Update-GRMainTotal }) | Out-Null })

$ui.ScanAllBtn.Add_Click({
    $ui.OptInfo.Text = 'Review the selected items before cleaning. Keep any files, apps and game data you still use.'
    $ui.ScanAllBtn.IsEnabled = $false; $ui.MainGoBtn.Visibility = 'Collapsed'
    $ui.MainTotal.Text = 'Scanning all drives... the Windows component store check can take about 5 minutes.'
    Write-GRLog 'Scan everything started' | Out-Null
    Start-GRWork -Label 'scanning all drives for junk and waste (component store check can take ~5 minutes)' -Script {
        @{ Clean = @(Invoke-GRCleanScan); Waste = @(Get-GRWasteList) }
    } -OnDone {
        param($res)
        $r = $res[0]
        $mainRows.Clear(); $script:mainDefaults = @{}
        # One tick for all junk and cache. Only the ones that cost you something stay separate: ALL shader caches
        # (games stutter while they rebuild), Recycle Bins and Steam's unfinished downloads.
        $junk = @($r.Clean | Where-Object { $_.Id -notmatch '^(ShaderCache|RecycleBin_|SteamLeftovers_)' })
        if ($junk) {
            $row = New-Object GRRow
            $row.Selected = $true; $row.Id = 'clean'; $row.Url = ($junk.Id -join ','); $row.Info = 'Junk / cache - one tick'
            $row.Name = 'All junk & cache: ' + (($junk | ForEach-Object { $_.Name -replace ' \(.*\)$', '' }) -join ', ')
            $row.Bytes = [long](($junk | Measure-Object Bytes -Sum).Sum); $row.Size = Format-GRSize $row.Bytes
            $row.Note = (($junk | ForEach-Object { "$($_.Name): $($_.Size)" + $(if ($_.Detail) { " ($($_.Detail))" }) }) -join '; ')
            $script:mainDefaults[(Get-GRRowKey $row)] = $true; $mainRows.Add($row)
        }
        foreach ($c in @($r.Clean | Where-Object { $_.Id -match '^(ShaderCache|RecycleBin_|SteamLeftovers_)' })) {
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
        $ui.ScanAllBtn.IsEnabled = $true
        Update-GRMainTotal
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
    $sel = @($mainRows | Where-Object Selected)
    if (-not $sel) { [GRMsg]::Show('Nothing is ticked.') | Out-Null; return }
    $sum = ($sel | Measure-Object Bytes -Sum).Sum
    $preview = ($sel | Select-Object -First 25 | ForEach-Object { " - [$($verbs[$_.Id])] $($_.Name) ($($_.Size))" }) -join "`n"
    if ($sel.Count -gt 25) { $preview += "`n ...and $($sel.Count - 25) more" }
    $warning = if (@($sel | Where-Object Id -ne 'duplicate').Count) { 'Cleanup can permanently delete files. Uninstallers may open their own windows.' }
               else { 'Only the checked copies will be sent to the Recycle Bin. Their matching originals stay in place.' }
    if (-not (Confirm-GR "Do these $($sel.Count) item(s), about $(Format-GRSize ([long]$sum))?`n`n$preview`n`n$warning")) { return }
    if (-not (New-GRRestorePoint 'before cleanup')) { return }
    $ui.ScanAllBtn.IsEnabled = $false; $ui.MainGoBtn.Visibility = 'Collapsed'
    $ids = @($sel | Where-Object Id -eq 'clean' | ForEach-Object { $_.Url -split ',' })
    $items = @($sel | Where-Object Id -ne 'clean' | ForEach-Object { [pscustomobject]@{ Path = $_.Name; Kind = $_.Id; Command = $_.Url } })
    $script:freeBefore = @{}; foreach ($v in Get-GRFixedDrives) { $script:freeBefore[[string]$v.DriveLetter] = $v.SizeRemaining }
    Write-GRLog ("Clean started: {0} junk item(s), {1} waste item(s)" -f $ids.Count, $items.Count) | Out-Null
    Start-GRWork -Label 'cleaning ticked items' -Script {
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
        foreach ($r in @($mainRows | Where-Object Selected)) {
            if ($r.Name -in $failed) { continue }   # not done (e.g. Steam uninstall cancelled) - stays in the list
            if ($r.Id -ne 'path' -or -not (Test-Path -LiteralPath $r.Name)) { [void]$mainRows.Remove($r) }
        }
        $ui.ScanAllBtn.IsEnabled = $true
        Update-GRMainTotal
        Write-GRLog ("Clean finished. Free space gained: {0}" -f ($gained -join ', ')) | Out-Null
        $notDone = if ($failed) { "`n`nNot done ($($failed.Count)):`n - " + ($failed -join "`n - ") } else { '' }
        [GRMsg]::Show("Done. Free space gained: $($gained -join ', ').$notDone`n`nAnything still in the list was not removed - see the Log tab.") | Out-Null
    }
})

$ui.BigFoldersBtn.Add_Click({
    $ui.BigFoldersBtn.IsEnabled = $false
    $drives = @(Get-GRFixedDrives | ForEach-Object { "$($_.DriveLetter):\" })
    Start-GRWork -Label ('measuring folders on ' + ($drives -join ' ') + ' (can take several minutes)') -Script {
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
        $rows | Sort-Object Bytes -Descending | Select-Object -First 60
    } -Arguments (, $drives) -OnDone {
        param($res)
        $bigRows.Clear()
        foreach ($r in $res) { $row = New-Object GRRow; $row.Name = $r.Path; $row.Size = $r.Size; $row.Bytes = $r.Bytes; $bigRows.Add($row) }
        $ui.BigFoldersBtn.IsEnabled = $true
    }
})

# ---- Game Boost / services / automation (top row)
$ui.AutoBoostChk.IsChecked = Get-GRAutoBoost
$ui.AutoBoostChk.Add_Click({ Set-GRAutoBoost -On ([bool]$ui.AutoBoostChk.IsChecked) | Out-Null })
$ui.AutoMaintChk.IsChecked = Get-GRAutoMaintenance
$ui.AutoMaintChk.Add_Click({ Set-GRAutoMaintenance -On ([bool]$ui.AutoMaintChk.IsChecked) | Out-Null })

$ui.BoostBtn.Add_Click({
    $ui.BoostBtn.IsEnabled = $false
    # one button: pause background services/apps AND disable the unneeded services (Undo boost restores both)
    Start-GRWork -Label 'Game Boost' -Script { $b = Invoke-GRBoost | Select-Object -Last 1; Set-GRLeanServices | Out-Null; $b } -OnDone {
        param($res)
        $r = $res | Where-Object { $_.PSObject.Properties['Services'] } | Select-Object -Last 1
        $ui.OptInfo.Text = "Game Boost active: $($r.Services) background services paused, $($r.Apps) background apps closed, and unneeded services disabled (see Log). Open apps, tuning tools, audio, network, Xbox and launchers were left alone. Undo boost brings everything back."
        $ui.BoostBtn.IsEnabled = $true
    }
})
$ui.UnboostBtn.Add_Click({
    $ui.UnboostBtn.IsEnabled = $false
    Start-GRWork -Label 'Undo Game Boost' -Script { Undo-GRBoost; Undo-GRLeanServices } -OnDone { $ui.OptInfo.Text = 'Game Boost undone: paused services started again and disabled services put back to how they were.'; $ui.UnboostBtn.IsEnabled = $true }
})
$ui.LeanBtn.Add_Click({
    $ui.LeanBtn.IsEnabled = $false
    Start-GRWork -Label 'disabling unneeded services' -Script { Set-GRLeanServices } -OnDone { $ui.OptInfo.Text = 'Unneeded services disabled (see Log). "Restore services" puts them back.'; $ui.LeanBtn.IsEnabled = $true }
})
$ui.UnleanBtn.Add_Click({
    $ui.UnleanBtn.IsEnabled = $false
    Start-GRWork -Label 'restoring services' -Script { Undo-GRLeanServices } -OnDone { $ui.OptInfo.Text = 'Services restored to their original startup types.'; $ui.UnleanBtn.IsEnabled = $true }
})
$ui.PingBtn.Add_Click({
    $ui.PingBtn.IsEnabled = $false
    $ui.Tabs.SelectedItem = ($ui.Tabs.Items | Where-Object { $_.Header -eq 'Log' })
    Start-GRWork -Label 'network test (about 10 s)' -Script { Invoke-GRNetworkTest } -OnDone { $ui.PingBtn.IsEnabled = $true }
})

# ---- Windows gaming settings (expander)
$ui.OptScanBtn.Add_Click({
    $ui.OptScanBtn.IsEnabled = $false
    Start-GRWork -Label 'checking settings' -Script { Get-GROptimizeStatus } -OnDone {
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
    if (-not (Confirm-GR 'Put the removed startup apps back (iCloud, launchers, Gemini, Signal...)?')) { return }
    $ui.UnstartBtn.IsEnabled = $false
    Start-GRWork -Label 'restoring startup apps' -Script { Restore-GRStartupApps } -OnDone { $ui.OptInfo.Text = 'Startup apps restored - they start with Windows again.'; $ui.UnstartBtn.IsEnabled = $true }
})
