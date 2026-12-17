# Themes tab (dot-sourced by GameReady.ps1): a card per theme with its preview and an Apply button.
Import-Module (Join-Path $here 'GameReady.Themes.psm1') -DisableNameChecking
Import-Module (Join-Path $here 'GameReady.Fullscreen.psm1') -DisableNameChecking
Import-Module (Join-Path $here 'GameReady.YouTube.psm1') -DisableNameChecking
. (Join-Path $here 'GameReady.Style.ps1')
Initialize-GRWindowStyle

function Start-GRFullscreenChange([bool]$On,[bool]$Sync) {
    $ui.FullscreenChk.IsEnabled = $false
    Start-GRWork -Modules 'Fullscreen' -Label 'fullscreen taskbar' -Unlock 'FullscreenChk' -Script {
        param($enable,$sync)
        if ($sync) { Sync-GRFullscreen } else { Set-GRFullscreen $enable }
    } -Arguments @($On,$Sync) -OnDone {
        param($res)
        $ui.FullscreenChk.IsChecked = [bool]$res[-1].Running
        $ui.FullscreenChk.IsEnabled = $true
    } -OnError {
        $ui.FullscreenChk.IsChecked = [bool](Get-GRFullscreenState).Running
    }
}
$ui.FullscreenChk.Add_Click({ Start-GRFullscreenChange ([bool]$ui.FullscreenChk.IsChecked) $false })
$watchState = Get-GRFullscreenState
$ui.FullscreenChk.IsChecked = [bool]$watchState.Running
if (-not $selfTest -and $isAdmin -and $watchState.Enabled -and -not $watchState.Current) {
    Start-GRFullscreenChange $true $true
}

function Start-GRYouTubeChange([bool]$On,[bool]$Sync) {
    $ui.YouTubeChk.IsEnabled = $false
    Start-GRWork -Modules 'YouTube' -Label 'YouTube ad skipping' -Unlock 'YouTubeChk' -Script {
        param($enable,$sync)
        if ($sync) { Sync-GRYouTube } else { Set-GRYouTube $enable }
    } -Arguments @($On,$Sync) -OnDone {
        param($res)
        $ui.YouTubeChk.IsChecked = [bool]$res[-1].Running
        $ui.YouTubeChk.IsEnabled = $true
    } -OnError {
        $ui.YouTubeChk.IsChecked = [bool](Get-GRYouTubeState).Running
    }
}
$ui.YouTubeChk.Add_Click({ Start-GRYouTubeChange ([bool]$ui.YouTubeChk.IsChecked) $false })
$ytState = Get-GRYouTubeState
$ui.YouTubeChk.IsChecked = [bool]$ytState.Running
if (-not $selfTest -and $isAdmin -and $ytState.Enabled -and -not $ytState.Current) {
    Start-GRYouTubeChange $true $true
}

function Update-GRThemeStatus {
    $currentTheme = Get-GRCurrentTheme
    $script:iconTheme = $currentTheme
    $script:categoryIcons.Clear()
    foreach ($row in $orgRows) { $row.CategoryIcon = Get-GRCategoryIcon $row.Info }
    if ($orgRows.Count) { $ui.OrgGrid.Items.Refresh() }
    $appIcon = Get-GRCategoryIcon 'GameReady'
    if ($appIcon) {
        # WPF exposes the tiny 16 px frame first. Use a high-resolution source for the header too.
        $window.Icon = $appIcon.Decoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
    }
    Update-GRWindowStyle $currentTheme
    $ui.ThemeStatus.Text = "Current theme: $currentTheme"
    $taskbar = if (Test-GRTaskbarStyler) { 'Taskbar Styler installed.' } else { 'Install Windows 11 Taskbar Styler in Windhawk for taskbar glass.' }
    $explorer = if (-not (Test-GRExplorerStyler)) {
        'Install Windows 11 File Explorer Styler in Windhawk for Explorer glass.'
    } elseif ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue).EnableTransparency -eq 0) {
        'Turn on Transparency effects in Windows Settings > Personalization > Colors for Explorer glass.'
    } else {
        $glass = Get-GRExplorerGlass
        if (-not $glass.Disabled -and $glass.backgroundTranslucentEffect -eq 'acrylicblur' -and -not $glass.backgroundTranslucentEffectRegion) {
            'File Explorer is set to full-window blur.'
        } else { 'Apply a theme to enable full-window blur in File Explorer.' }
    }
    $ui.ThemeStyler.Text = "All themes share the same transparency.  $taskbar  $explorer"
}

function Show-GRModHelp($Status) {
    if (-not $Status.Missing) { return }
    [GRMsg]::Show("For the see-through taskbar, Start menu, pop-ups and File Explorer, add these free mods in Windhawk (Explore > search the name > Install):`n`n - " +
        ($Status.Missing -join "`n - ") + "`n`nThen apply the theme again. Windhawk opens now.", 'PC Tuner', 'OK', 'Information') | Out-Null
    if ($Status.Exe) { Start-Process $Status.Exe }
}

function Set-GRThemeEnabled([bool]$Enabled) {
    $ui.ThemeCards.IsEnabled = $Enabled
    $ui.ThemeDefaultBtn.IsEnabled = $Enabled
}
function Start-GRThemeApply([string]$Name) {
    # first run on a PC without Windhawk: offer to install it (themes still work without it, just without the glass effects)
    $wh = Get-GRWindhawkStatus
    if (-not $wh.Installed -and -not $script:whAsked) {
        $script:whAsked = $true
        if (Confirm-GR "The see-through taskbar, Start menu, pop-ups and File Explorer need the free app Windhawk, which isn't installed.`n`nInstall Windhawk now? (No = apply the theme without those effects)") {
            Set-GRThemeEnabled $false
            Start-GRWork -Modules 'Themes' -Unlock 'ThemeCards','ThemeDefaultBtn' -Label 'installing Windhawk' -Script { Install-GRWindhawk } -OnDone {
                param($res)
                Set-GRThemeEnabled $true
                if (($res | Select-Object -Last 1) -eq 'ok') { Show-GRModHelp (Get-GRWindhawkStatus) }
                else { [GRMsg]::Show('Windhawk could not be installed automatically. Get it from windhawk.net, then apply the theme again.') | Out-Null; Start-Process 'https://windhawk.net' }
            }
            return
        }
    }
    elseif ($wh.Installed -and $wh.Missing -and -not $script:modsShown) { $script:modsShown = $true; Show-GRModHelp $wh; return }
    if (-not (Confirm-GR "Apply $Name, including file and folder icons and A-Z sorting?`n`nExplorer restarts and open folder windows close. Your files stay in place.")) { return }
    Set-GRThemeEnabled $false
    Start-GRWork -Modules 'Themes' -Unlock 'ThemeCards','ThemeDefaultBtn' -Label "theme: $Name" -Script { param($n) Set-GRTheme -Name $n } -Arguments @($Name) -OnDone {
        param($res)
        Set-GRThemeEnabled $true
        Update-GRThemeStatus
    }
}

$bc = New-Object System.Windows.Media.BrushConverter
foreach ($t in Get-GRThemeList) {
    $card = New-Object System.Windows.Controls.Border
    $card.Tag = $t.Name
    $card.Width = 324; $card.Margin = '0,0,12,12'; $card.Padding = '8'; $card.CornerRadius = '8'
    $card.Background = $bc.ConvertFromString('#252526'); $card.BorderBrush = $bc.ConvertFromString('#3F3F46'); $card.BorderThickness = '1'
    $sp = New-Object System.Windows.Controls.StackPanel
    if (Test-Path $t.Preview) {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.UriSource = New-Object Uri $t.Preview; $bmp.DecodePixelWidth = 640; $bmp.EndInit()
        $img = New-Object System.Windows.Controls.Image; $img.Source = $bmp; $img.Height = 168; $img.Stretch = 'UniformToFill'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
        [void]$sp.Children.Add($img)
    }
    $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '4,8,4,0'
    $details = New-Object System.Windows.Controls.StackPanel
    $title = New-Object System.Windows.Controls.TextBlock; $title.Text = $t.Name; $title.FontSize = 16; $title.FontWeight = 'SemiBold'
    $desc = New-Object System.Windows.Controls.TextBlock; $desc.Text = $t.Desc; $desc.TextWrapping = 'Wrap'; $desc.Foreground = $bc.ConvertFromString('#C0C0C8'); $desc.FontSize = 12; $desc.Height = 36
    $btn = New-Object System.Windows.Controls.Button; $btn.Content = 'Apply'; $btn.Margin = '8,0,0,0'; $btn.Padding = '12,5'; $btn.VerticalAlignment = 'Center'
    $btn.Background = $bc.ConvertFromString('#202024'); $btn.Foreground = $bc.ConvertFromString('White'); $btn.BorderBrush = $bc.ConvertFromString($t.Accent); $btn.FontWeight = 'SemiBold'; $btn.Cursor = 'Hand'
    [System.Windows.Automation.AutomationProperties]::SetName($btn, "Apply $($t.Name)")
    [System.Windows.Controls.DockPanel]::SetDock($btn, 'Right')
    $btn.Tag = $t.Name
    $btn.Add_Click({ param($sender) Start-GRThemeApply $sender.Tag })
    foreach ($x in $title, $desc) { [void]$details.Children.Add($x) }
    foreach ($x in $btn, $details) { [void]$row.Children.Add($x) }
    [void]$sp.Children.Add($row)
    $card.Child = $sp
    [void]$ui.ThemeCards.Children.Add($card)
}

$ui.ThemeDefaultBtn.Add_Click({
    if (-not (Confirm-GR "Put back your original Windows look (wallpaper, colors, taskbar, Recycle Bin, folder colors, Terminal)?`n`nExplorer restarts at the end.")) { return }
    Set-GRThemeEnabled $false
    Start-GRWork -Modules 'Themes' -Unlock 'ThemeCards','ThemeDefaultBtn' -Label 'theme: Windows default' -Script { Restore-GRTheme } -OnDone { param($res) Set-GRThemeEnabled $true; Update-GRThemeStatus }
})
Update-GRThemeStatus
