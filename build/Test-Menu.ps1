# Run in a fresh Windows PowerShell process with -NoProfile -STA.
# Only UI scripts and display assets are copied. No real app modules, update
# code, installers, startup tasks or privileged entry points are ever loaded.
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA' -or ('GRRow' -as [type]) -or (Get-Module GameReady.*)) {
    throw 'Use a fresh powershell.exe -NoProfile -STA -File build\Test-Menu.ps1 process.'
}
$sourceRoot = Split-Path $PSScriptRoot
$tempRoot = [IO.Path]::GetTempPath().TrimEnd('\')
$sandbox = Join-Path $tempRoot ("PC Tuner's menu test " + [guid]::NewGuid().ToString('N'))
$fixture = @'
function Write-GRLog([string]$Message) {
    $log = Join-Path $PSScriptRoot ("Logs\GameReady_{0:yyyyMMdd}.log" -f (Get-Date))
    [IO.File]::AppendAllText($log, "$Message`r`n")
}
function Get-TestVolumes { [pscustomobject]@{ DriveLetter='C'; DriveType='Fixed'; Size=512GB; SizeRemaining=210GB } }
function Format-GRSize($size) { '{0} MB' -f ($size / 1MB) }
function Start-TestProgram { Write-GRLog "launch $args" }
function Checkpoint-TestComputer { Write-GRLog 'checkpoint' }
function Get-TestProperties { [pscustomobject]@{ EnableTransparency=1 } }
function Get-GRAutoBoost { $false }
function Get-GRAutoMaintenance { $false }
function Get-GRWeeklyReminder { $false }
function Set-GRAutoBoost($On) { Write-GRLog "autoboost=$On" }
function Set-GRAutoMaintenance($On) { Write-GRLog "maintenance=$On" }
function Set-GRWeeklyReminder($On) { Write-GRLog "weekly=$On" }
function Invoke-GRBoost { Write-GRLog 'boost fixture'; [pscustomobject]@{ Services=3; Apps=2; Failed=0 } }
function Undo-GRBoost { Write-GRLog 'undo boost'; [pscustomobject]@{ Changed=3; Failed=0 } }
function Set-GRLeanServices { Write-GRLog 'lean on'; [pscustomobject]@{ Changed=1; Failed=0 } }
function Undo-GRLeanServices { Write-GRLog 'lean off'; [pscustomobject]@{ Changed=1; Failed=0 } }
function Restore-GRStartupApps { Write-GRLog 'startup restored' }
function Invoke-GRNetworkTest { Write-GRLog 'network fixture' }
function Get-GROptimizeStatus { [pscustomobject]@{ Name='Game Mode'; Now='Off'; Note='Test'; SettingsUri='mock:settings'; Action='Enable' } }
function Get-GRBigFolders($Root,$Top) { [pscustomobject]@{ Path='Test directory'; Bytes=3GB; Size='3 GB' } }
function Invoke-GRCleanScan([switch]$SkipComponentStore) {
    Write-GRLog "SkipComponentStore=$([bool]$SkipComponentStore)"
    [pscustomobject]@{ Id='Temp'; Default=$true; Name='Temporary files'; Bytes=12MB; Size='12 MB' }
    [pscustomobject]@{ Id='ShaderCache'; Default=$false; Name='Shaders'; Bytes=8MB; Size='8 MB' }
    if (-not $SkipComponentStore) {
        [pscustomobject]@{ Id='ComponentStore'; Default=$false; Name='Component store'; Bytes=32MB; Size='32 MB' }
    }
}
function Get-GRWasteList {
    [pscustomobject]@{ Kind='path'; Default=$false; Category='Example'; Path=(Join-Path $PSScriptRoot 'VERSION'); Bytes=3MB; Why='Fixture' }
}
function Invoke-GRClean($Ids) {
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'fail-clean'))) { throw 'Synthetic cleanup error' }
    Write-GRLog "clean fixture $Ids"
}
function Invoke-GRWasteActions($Items) { foreach ($i in $Items) { Write-GRLog "waste $($i.Kind) $($i.Path) $($i.Command)" } }
function Get-GRLibraryFolders { @{ Library='Photos' } }
function Find-GRDuplicateFiles($Roots,$MinSize) { [pscustomobject]@{ Duplicates=@('second.jpg','protected.jpg'); Keep='first.jpg'; EachBytes=1MB } }
function Test-GRProtectedPath($path) { $path -eq 'protected.jpg' }
function Get-GRWindowsUpdateDrivers {
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'offline'))) { throw 'Synthetic driver error' }
    [pscustomobject]@{ Default=$true; UpdateId='mock-id'; Title='USB driver'; InstalledVersion='1.0'; Note='Mock' }
}
function Get-GRLenovoDriverList {
    [pscustomobject]@{ Title='Sample driver'; UpdateAvailable=$true; Url='mock:download'; Version='1.1' }
    [pscustomobject]@{ Title='Tool'; IsToolOrApp=$true }
}
function Get-GRNvidiaDriver { [pscustomobject]@{ Name='Mock GPU'; NvidiaVersion='1.2' } }
function Install-GRWindowsUpdateDrivers($UpdateIds) { Write-GRLog "install $UpdateIds"; [pscustomobject]@{ Installed=1; Failed=0; RebootRequired=$false } }
function Get-GROrganizePlan($which) {
    Write-GRLog "preview $which"
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'empty-plan'))) { return }
    [pscustomobject]@{ Action='Move'; Category='Photos'; Source='a.jpg'; Dest='Photos'; Why='Example'; Default=$true }
    [pscustomobject]@{ Action='Icon'; Category='Games'; Source='Games'; Why='Example'; Default=$false }
}
function Invoke-GROrganize($Rows) { Write-GRLog "organize $($Rows[0].Source) to $($Rows[0].Dest)"; $Rows.Count }
function Undo-GROrganize { Write-GRLog 'undo organize'; 1 }
function Invoke-GRWithoutWatcher($Work) { & $Work }
function Get-GRDownloadState {
    $enabled = [IO.File]::Exists((Join-Path $PSScriptRoot 'auto-on'))
    [pscustomobject]@{ Enabled=$enabled; Running=$enabled; Message='fixture' }
}
function Set-GRDownloadWatcher($On) {
    $file = Join-Path $PSScriptRoot 'auto-on'
    if ($On) { [IO.File]::WriteAllText($file,'test') } else { [IO.File]::Delete($file) }
    Get-GRDownloadState
}
function Undo-GRDownloadBatch { 'Undo fixture' }
function Set-GRExplorerLook([switch]$Restore) { "mock explorer $([bool]$Restore)" }
function Get-GRTuningStatus { [pscustomobject]@{ Item='Reset available'; Status='Stock'; Detail='Fixture'; CanReset=$true; CanRestore=$true; Profile1=$false } }
function Set-GRTuningStock {
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'fail-tuning'))) { throw 'Synthetic tuning error' }
    Write-GRLog 'stock tuning'
}
function Restore-GRTuning { Write-GRLog 'restore tuning'; $true }
function Get-GRThemeList { [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'catalog.json')) | ConvertFrom-Json | ForEach-Object { $_ } }
function Get-GRCurrentTheme { [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'theme.txt')) }
function Get-GRFullscreenState { [pscustomobject]@{ Enabled=$true; Running=$true; Current=$true } }
function Set-GRFullscreen($On) { [pscustomobject]@{ Enabled=$On; Running=$On; Current=$On } }
function Get-GRYouTubeState { [pscustomobject]@{ Enabled=$false; Running=$false; Current=$false } }
function Set-GRYouTube($On) { [pscustomobject]@{ Enabled=$On; Running=$On; Current=$On } }
function Set-GRTheme($Name) { [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'theme.txt'),$Name) }
function Restore-GRTheme { Set-GRTheme 'Windows default' }
function Test-GRTaskbarStyler { $true }
function Test-GRExplorerStyler { $true }
function Get-GRExplorerGlass { [pscustomobject]@{ Disabled=0; backgroundTranslucentEffect='acrylicblur' } }
function Get-GRWindhawkStatus {
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'windhawk-ready'))) { return [pscustomobject]@{ Installed=$true; Missing=@() } }
    if ([IO.File]::Exists((Join-Path $PSScriptRoot 'windhawk-installed'))) {
        return [pscustomobject]@{ Installed=$true; Missing=@('Mock Styler'); Exe='mock:windhawk' }
    }
    [pscustomobject]@{ Installed=$false; Missing=@('Mock Styler') }
}
function Install-GRWindhawk {
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'windhawk-installed'),'fixture')
    Write-GRLog 'install windhawk fixture'
    'ok'
}
'@

function Assert-Menu($Condition, [string]$Detail) {
    $script:checks++
    if (-not $Condition) { throw "Menu test failed at $script:step - $Detail" }
}
function Read-MenuLog {
    $file = Join-Path $sandbox ("Logs\GameReady_{0:yyyyMMdd}.log" -f (Get-Date))
    if ([IO.File]::Exists($file)) { [IO.File]::ReadAllText($file) } else { '' }
}
function Wait-Menu {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        Start-Sleep -Milliseconds 15
        $window.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::ApplicationIdle,[action]{})
        if ($clock.Elapsed.TotalSeconds -gt 12) { throw "Timed out at $script:step" }
    } while ($script:jobs.Count)
    $window.UpdateLayout()
    $log = (Read-MenuLog) -replace '(?im)^.*Synthetic (cleanup|tuning|driver) error.*$',''
    if ($log -match '(?im)^.*(?:UI error|ERROR in ).*$') { throw "Unexpected error at $script:step - $($Matches[0])" }
}
function Select-MenuTab($Index) {
    $script:step = "tab $Index"
    $ui.Tabs.SelectedIndex = $Index
    Wait-Menu
    Assert-Menu ($ui.Tabs.SelectedIndex -eq $Index) "Cannot select tab $Index"
}
function Invoke-MenuButton([string]$Name,[string]$Answer='Yes',$Button=$null) {
    $script:step = $Name
    if (-not $Button) { $Button = $ui[$Name] }
    Assert-Menu ($Button -and $Button.IsEnabled) 'Button missing or disabled'
    if ($Name -notin 'LeanBtn','UnleanBtn','DrvInstallBtn','LenovoOpenBtn') {
        Assert-Menu $Button.IsVisible 'Button not visible on its tab'
        $Button.BringIntoView()
        $window.UpdateLayout()
        $edge = $Button.TranslatePoint([Windows.Point]::new($Button.ActualWidth,0),$window)
        Assert-Menu ($edge.X -le $window.ActualWidth) 'Action extends past the window edge'
    }
    [GRMsg]::AutoAnswer = $Answer
    [GRMsg]::LastText = ''
    if ($Button -is [Windows.Controls.CheckBox]) { $Button.IsChecked = -not $Button.IsChecked }
    $Button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    if (-not $Button.Name) { $script:exercised[$Name] = $true }
    Wait-Menu
    [GRMsg]::AutoAnswer = 'No'
}
function Get-MenuCheckBox($Node) {
    if ($Node -is [Windows.Controls.CheckBox]) { return $Node }
    for ($i=0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($Node); $i++) {
        $box = Get-MenuCheckBox ([Windows.Media.VisualTreeHelper]::GetChild($Node,$i))
        if ($box) { return $box }
    }
}
function Invoke-MenuRowToggle($Grid,$Action) {
    # Exercise the actual TwoWay binding and routed Click without relying on a mouse-up.
    $script:step = "checkbox in $($Grid.Name)"
    $first = $Grid.Items[0]
    $Grid.ScrollIntoView($first)
    Wait-Menu
    $box = Get-MenuCheckBox ($Grid.Columns[0].GetCellContent($first))
    Assert-Menu ($box -and $box.IsEnabled) 'Missing row checkbox'
    $before = $first.Selected
    $box.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'Instance,NonPublic').Invoke($box,$null)
    Wait-Menu
    Assert-Menu ($first.Selected -ne $before) 'Two-way checkbox binding failed'
    Assert-Menu ($Action.IsVisible -eq $first.Selected) 'Action visibility did not follow checkbox'
}
function Assert-MenuLog([string]$Message) { Assert-Menu ((Read-MenuLog).Contains($Message)) "Missing fixture event $Message" }

try {
    [void][IO.Directory]::CreateDirectory((Join-Path $sandbox 'Logs'))
    [void][IO.Directory]::CreateDirectory((Join-Path $sandbox 'Icons'))
    foreach ($asset in 'GameReady','Other','Photos','Games') {
        Copy-Item -LiteralPath (Join-Path $sourceRoot "Icons\$asset.ico") -Destination (Join-Path $sandbox 'Icons')
    }
    Copy-Item -LiteralPath (Join-Path $sourceRoot 'VERSION') -Destination $sandbox
    $colors = [ordered]@{ Vesper='#B179FF'; Aurora='#37E5B1'; Outrun='#FF5298'; Abyss='#32C7FA'; Solstice='#FFAA49'
        Terminal='#E5484D'; Obsidian='#C8794A'; Midnight='#5B7CFA'; Stealth='#6B7280' }
    $catalog = foreach ($name in $colors.Keys) {
        [pscustomobject]@{ Name=$name; Desc="Test $name"; Accent=$colors[$name]; Preview=(Join-Path $sourceRoot "Themes\$name\preview.png") }
    }
    [IO.File]::WriteAllText((Join-Path $sandbox 'catalog.json'),($catalog | ConvertTo-Json))
    [IO.File]::WriteAllText((Join-Path $sandbox 'theme.txt'),'Windows default')
    # Match each stub to the module that defines that API. A missing worker import
    # must fail the smoke test instead of accidentally resolving a catch-all stub.
    $moduleFor = @{}
    foreach ($mod in 'Core','Boost','Drivers','Optimize','Waste','Themes','Tuning','Organize','Downloads','Fullscreen','YouTube') {
        $filename = "GameReady.$mod.psm1"
        $moduleText = [IO.File]::ReadAllText((Join-Path $sourceRoot $filename))
        foreach ($match in [regex]::Matches($moduleText,'(?im)^function\s+([\w-]+)\b')) {
            $moduleFor[$match.Groups[1].Value] = $filename
        }
        [IO.File]::WriteAllText((Join-Path $sandbox $filename),'# Test fixtures only' + "`r`n")
    }
    foreach ($definition in ([scriptblock]::Create($fixture)).Ast.EndBlock.Statements) {
        $filename = $moduleFor[$definition.Name]
        if (-not $filename -and $definition.Name -like '*-Test*') { $filename = 'GameReady.Core.psm1' }
        if (-not $filename) { throw "Unmatched API fixture $($definition.Name)" }
        [IO.File]::AppendAllText((Join-Path $sandbox $filename),$definition.Extent.Text + "`r`n")
    }
    foreach ($file in 'GameReady.ps1','GameReady.MainUI.ps1','GameReady.OrganizeUI.ps1','GameReady.ThemesUI.ps1','GameReady.TuningUI.ps1','GameReady.Style.ps1') {
        $source = [IO.File]::ReadAllText((Join-Path $sourceRoot $file))
        if ($file -eq 'GameReady.ps1') {
            # Strip the entire launcher and stock self-test, retaining event wiring, timers and real job dispatch.
            $start = $source.IndexOf('Add-Type -AssemblyName PresentationFramework')
            $end = $source.IndexOf('$timer.Start()')
            if ($start -lt 0 -or $end -le $start) { throw 'Unrecognized application entry point.' }
            $source = '$here=$PSScriptRoot; $selfTest=$true; $isAdmin=$false' + "`n" + $source.Substring($start,$end-$start)
            $source = $source.Replace('[GRMsg]::Owner = $window',"[GRMsg]::AutoAnswer='No'")
            $source = $source.Replace('function Get-GRFixedDrives {','function Get-GRFixedDrives { return Get-TestVolumes;')
        }
        $source = $source.Replace('Start-Process','Start-TestProgram').Replace('Checkpoint-Computer','Checkpoint-TestComputer')
        $source = $source.Replace('Get-Volume','Get-TestVolumes').Replace('Get-ItemProperty','Get-TestProperties')
        if ($source -match '(?i)\b(?:Set-ItemProperty|Remove-Item|Stop-Process|Start-Process|Checkpoint-Computer|Invoke-WebRequest|Invoke-RestMethod|Start-Service|Stop-Service|Register-ScheduledTask|Set-ScheduledTask|Unregister-ScheduledTask)\b') {
            throw "Unexpected system command in $file"
        }
        Set-Content -LiteralPath (Join-Path $sandbox $file) -Value $source -Encoding UTF8
    }
    $script:step='startup'; $script:checks=0; $script:exercised=@{}
    . (Join-Path $sandbox 'GameReady.ps1')
    foreach ($control in $ui.Values) {
        if ($control -is [Windows.Controls.Primitives.ButtonBase]) {
            # Include hidden handlers that are reached by a visible action button.
            $control.Add_Click({ param($sender) $script:exercised[$sender.Name] = $true })
        }
    }
    $window.WindowStartupLocation='Manual'; $window.Left=-32000; $window.Top=-32000
    $window.ShowActivated=$false; $window.ShowInTaskbar=$false
    $timer.Interval=[TimeSpan]::FromMilliseconds(10)
    $timer.Start(); $window.Show()
    Wait-Menu
    Assert-Menu ($ui.Tabs.Items.Count -eq 6 -and $tuneRows.Count -eq 1) 'Startup tabs or initial tuning job missing'
    Select-MenuTab 0
    Invoke-MenuButton AutoBoostChk
    Invoke-MenuButton AutoMaintChk
    Assert-MenuLog 'autoboost=True'; Assert-MenuLog 'maintenance=True'
    Invoke-MenuButton BoostBtn No
    Assert-Menu (-not (Read-MenuLog).Contains('boost fixture')) 'Boost ran after cancellation'
    Invoke-MenuButton BoostBtn
    Assert-Menu ($ui.OptInfo.Text -match '3 background') 'Boost result missing'
    Invoke-MenuButton UnboostBtn
    Assert-MenuLog 'undo boost'
    Assert-Menu ($ui.OptInfo.Text -match '3 paused') 'Undo skipped the returned restore count'
    if ($ui.LeanBtn) { Invoke-MenuButton LeanBtn; Invoke-MenuButton UnleanBtn }
    Invoke-MenuButton UnstartBtn
    Assert-MenuLog 'startup restored'
    Assert-Menu ($ui.DeepScanChk.IsChecked -eq $false) 'Deep scan should be opt-in'
    Invoke-MenuButton ScanAllBtn
    Assert-MenuLog 'SkipComponentStore=True'
    Assert-Menu ($mainRows.Count -eq 3 -and $ui.MainGoBtn.IsVisible) 'Scan defaults incorrect'
    Invoke-MenuButton DeepScanChk
    Invoke-MenuButton ScanAllBtn
    Assert-MenuLog 'SkipComponentStore=False'
    Assert-Menu ($mainRows.Count -eq 4 -and ($mainRows.Url -contains 'ComponentStore')) 'Deep scan omitted the optional component store'
    Invoke-MenuButton DeepScanChk
    Invoke-MenuButton ScanAllBtn
    Assert-Menu ($mainRows.Count -eq 3 -and -not ($mainRows.Url -contains 'ComponentStore')) 'Regular scan retained stale deep scan output'
    Invoke-MenuButton NoneBtn
    Assert-Menu (-not $ui.MainGoBtn.IsVisible) 'Clean remains visible with no selection'
    Invoke-MenuButton RecBtn
    Assert-Menu ($ui.MainGoBtn.IsVisible -and $mainRows[0].Selected) 'Recommended items not selected'
    $ui.MainGrid.SelectedIndex=2
    Invoke-MenuButton OpenBtn
    Assert-MenuLog 'launch explorer.exe'
    Invoke-MenuButton MainGoBtn No
    Assert-Menu ($mainRows.Count -eq 3 -and -not (Read-MenuLog).Contains('checkpoint')) 'Cancel changed state'
    Invoke-MenuButton MainGoBtn
    Assert-MenuLog 'clean fixture Temp'
    Assert-Menu ($mainRows.Count -eq 2 -and $ui.ScanAllBtn.IsEnabled) 'Cleanup result incorrect'
    $expanders = @($ui.MainGrid.Parent.Children | Where-Object { $_ -is [Windows.Controls.StackPanel] } |
        ForEach-Object { $_.Children } | Where-Object { $_ -is [Windows.Controls.Expander] })
    $expanders[0].IsExpanded=$true; Wait-Menu
    Invoke-MenuButton OptScanBtn
    Assert-Menu ($optRows.Count -eq 1) 'Settings rows missing'
    $ui.OptGrid.SelectedIndex=0
    Invoke-MenuButton OptApplyBtn; Assert-MenuLog 'launch mock:settings'
    Invoke-MenuButton OptUndoBtn OK
    Assert-MenuLog 'guided walkthrough finished'
    $expanders[0].IsExpanded=$false; $expanders[1].IsExpanded=$true; Wait-Menu
    Invoke-MenuButton BigFoldersBtn
    Assert-Menu ($bigRows.Count -gt 0) 'Big folder results missing'
    $expanders[1].IsExpanded=$false
    Invoke-MenuButton PingBtn
    Assert-Menu ($ui.Tabs.SelectedIndex -eq 5) 'Network test did not select Log'
    Assert-MenuLog 'network fixture'
    Select-MenuTab 1
    Invoke-MenuButton DrvScanBtn
    Assert-Menu ($wuRows.Count -eq 1 -and $lenovoRows.Count -eq 1 -and $ui.NvidiaText.Text.Contains('Mock GPU')) 'Driver results missing'
    Invoke-MenuRowToggle $ui.WuGrid $ui.DrvGoBtn
    Invoke-MenuRowToggle $ui.WuGrid $ui.DrvGoBtn
    Invoke-MenuButton ShowToolsChk
    Assert-Menu ($lenovoRows.Count -eq 2) 'Tool filter broken'
    $ui.LenovoGrid.SelectedIndex=0; Wait-Menu
    Invoke-MenuButton LenovoGoBtn
    Assert-MenuLog 'launch mock:download'
    Invoke-MenuButton DrvGoBtn No
    Assert-Menu ($ui.DrvGoBtn.IsVisible) 'Driver cancel lost selection'
    Invoke-MenuButton DrvGoBtn
    Assert-MenuLog 'install mock-id'
    Assert-Menu ($ui.DrvTotal.Text -match 'Installed 1, failed 0') 'Driver installation summary missing'
    Assert-Menu ($wuRows.Count -eq 0 -and $ui.DrvScanBtn.IsEnabled) 'Installed driver still presented as available'
    [IO.File]::WriteAllText((Join-Path $sandbox 'offline'),'fixture')
    Invoke-MenuButton DrvScanBtn
    Assert-Menu ($ui.DrvScanBtn.IsEnabled -and -not $ui.DrvGoBtn.IsVisible) 'Driver scan error blocked a retry'
    Assert-Menu ($ui.DrvTotal.Text -match 'unavailable|failed|error|offline') 'Windows Update failure displayed as no updates'
    Assert-Menu ($lenovoRows.Count -eq 2 -and $ui.NvidiaText.Text.Contains('Mock GPU')) 'Unavailable Windows Update suppressed other driver sources'
    [IO.File]::Delete((Join-Path $sandbox 'offline'))
    Invoke-MenuButton DrvScanBtn
    Assert-Menu ($wuRows.Count -eq 1 -and $ui.DrvGoBtn.IsVisible) 'Driver rescan failed to recover'
    Select-MenuTab 2
    Assert-Menu (-not $ui.AutoDownloadsChk.IsChecked) 'Automatic sorting enabled without opt-in'
    Invoke-MenuButton AutoDownloadsChk No
    Assert-Menu (-not $ui.AutoDownloadsChk.IsChecked) 'Cancellation left automatic sorting on'
    Invoke-MenuButton AutoDownloadsChk
    Assert-Menu ($ui.AutoDownloadsChk.IsChecked -and (Get-GRDownloadState).Enabled) 'Auto-sort did not enable'
    Invoke-MenuButton UndoDownloadsBtn
    Assert-Menu ($ui.DownloadsStatus.Text -eq 'Undo fixture' -and $ui.AutoDownloadsChk.IsChecked) 'Automatic undo status'
    Invoke-MenuButton AutoDownloadsChk
    Assert-Menu (-not (Get-GRDownloadState).Enabled) 'Auto-sort did not disable'
    foreach ($key in 'OrgDeskBtn','OrgDlBtn','OrgColorBtn','OrgAllBtn') {
        Invoke-MenuButton $key
        Assert-Menu ($orgRows.Count -eq 2 -and $orgRows[0].CategoryIcon -and $ui.OrgGoBtn.IsVisible) 'Preview or category icon missing'
    }
    Invoke-MenuRowToggle $ui.OrgGrid $ui.OrgGoBtn
    Invoke-MenuRowToggle $ui.OrgGrid $ui.OrgGoBtn
    Invoke-MenuButton OrgGoBtn No
    Assert-Menu ($orgRows.Count -eq 2) 'Cancelled organize cleared rows'
    Invoke-MenuButton OrgGoBtn
    Assert-MenuLog 'organize a.jpg to Photos'
    Invoke-MenuButton OrgUndoBtn
    Assert-MenuLog 'undo organize'
    [IO.File]::WriteAllText((Join-Path $sandbox 'empty-plan'),'fixture')
    Invoke-MenuButton OrgAllBtn
    Assert-Menu ($orgRows.Count -eq 0 -and -not $ui.OrgGoBtn.IsVisible -and $ui.OrgAllBtn.IsEnabled) 'Empty organizer preview should remain usable'
    Invoke-MenuButton ApplyIconsBtn
    Assert-Menu ($ui.IconsResult.Text -eq 'mock explorer False' -and $ui.Tabs.IsEnabled) 'Apply icons did not recover'
    Invoke-MenuButton RestoreIconsBtn
    Assert-Menu ($ui.IconsResult.Text -eq 'mock explorer True') 'Restore icons failed'
    Invoke-MenuButton FindDuplicatesBtn
    Assert-Menu ($ui.Tabs.SelectedIndex -eq 0 -and $mainRows.Count -eq 1 -and -not $mainRows[0].Selected) 'Duplicate review unsafe'
    Invoke-MenuRowToggle $ui.MainGrid $ui.MainGoBtn
    Invoke-MenuButton MainGoBtn
    Assert-MenuLog 'waste duplicate second.jpg first.jpg'
    Select-MenuTab 3
    Assert-Menu $ui.FullscreenChk.IsChecked 'Fullscreen preference missing'
    Invoke-MenuButton FullscreenChk
    Assert-Menu (-not $ui.FullscreenChk.IsChecked) 'Fullscreen disable failed'
    Invoke-MenuButton FullscreenChk
    Assert-Menu $ui.FullscreenChk.IsChecked 'Fullscreen enable failed'
    Assert-Menu (-not $ui.YouTubeChk.IsChecked) 'YouTube must start off'
    Invoke-MenuButton YouTubeChk
    Assert-Menu ($ui.YouTubeChk.IsChecked -and $ui.FullscreenChk.IsChecked) 'YouTube enable failed'
    Invoke-MenuButton YouTubeChk
    Assert-Menu (-not $ui.YouTubeChk.IsChecked -and $ui.FullscreenChk.IsChecked) 'YouTube disable failed'
    Assert-Menu ($ui.ThemeCards.Children.Count -eq 9) 'Theme count changed'
    $firstTheme = $ui.ThemeCards.Children[0].Child.Children[-1].Children[0]
    Invoke-MenuButton "theme-$($firstTheme.Tag)" Yes $firstTheme
    Assert-MenuLog 'install windhawk fixture'
    Assert-MenuLog 'launch mock:windhawk'
    [IO.File]::WriteAllText((Join-Path $sandbox 'windhawk-ready'),'fixture')
    Invoke-MenuButton "theme-$($firstTheme.Tag)" No $firstTheme
    Assert-Menu ((Get-GRCurrentTheme) -eq 'Windows default') 'Theme changed after cancellation'
    foreach ($card in $ui.ThemeCards.Children) {
        $action = $card.Child.Children[-1].Children[0]
        Invoke-MenuButton "theme-$($card.Tag)" Yes $action
        Assert-Menu ((Get-GRCurrentTheme) -eq $card.Tag -and $window.Background -is [Windows.Media.DrawingBrush] -and $card.IsEnabled) 'Theme did not update'
        Assert-Menu ($window.Resources['GRAccent'].Color.ToString().EndsWith($colors[$card.Tag].TrimStart('#'))) 'Wrong themed accent'
    }
    Invoke-MenuButton ThemeDefaultBtn
    Assert-Menu $ui.FullscreenChk.IsChecked 'Restoring a theme changed fullscreen behavior'
    Assert-Menu ((Get-GRCurrentTheme) -eq 'Windows default' -and $window.Background -is [Windows.Media.SolidColorBrush]) 'Theme reset did not clear artwork'
    Select-MenuTab 4
    Invoke-MenuButton ReminderChk
    Assert-MenuLog 'weekly=True'
    Invoke-MenuButton TuneRefreshBtn
    Invoke-MenuButton TuneStockBtn
    Assert-MenuLog 'stock tuning'
    Invoke-MenuButton TuneRestoreBtn
    Assert-MenuLog 'restore tuning'
    [IO.File]::WriteAllText((Join-Path $sandbox 'fail-tuning'),'fixture')
    Invoke-MenuButton TuneStockBtn
    Assert-MenuLog 'Synthetic tuning error'
    Assert-Menu ($ui.ProgPct.Text -eq 'Failed' -and $ui.TuneRefreshBtn.IsEnabled) 'Tuning failure did not unlock refresh'
    Assert-Menu (-not [GRMsg]::LastText.Contains('Saved settings updated')) 'Failed tuning showed a success dialog'
    Invoke-MenuButton TuneRefreshBtn
    Assert-Menu ($ui.TuneStockBtn.IsEnabled -and $ui.TuneRestoreBtn.IsEnabled) 'Tuning refresh did not recover'
    Select-MenuTab 5
    Assert-Menu ($ui.LogBox.Text.Contains('network fixture')) 'Log tab did not load when selected'
    Assert-Menu ($ui.LogBox.IsReadOnly -and $ui.BusyText.Text -eq 'Ready' -and $ui.ProgPct.Text -eq 'Done') 'Idle status or log missing'
    Select-MenuTab 0
    Invoke-MenuButton ScanAllBtn
    [IO.File]::WriteAllText((Join-Path $sandbox 'fail-clean'),'fixture')
    Invoke-MenuButton MainGoBtn
    Assert-MenuLog 'Synthetic cleanup error'
    Assert-Menu ($mainRows.Count -eq 3 -and $ui.ScanAllBtn.IsEnabled) 'Failed cleanup lost rows or disabled rescan'
    Assert-Menu ($ui.ProgPct.Text -eq 'Failed') 'Failed cleanup reported success'
    $missing = @($ui.Keys | Where-Object { $ui[$_] -is [Windows.Controls.Primitives.ButtonBase] -and -not $script:exercised.ContainsKey($_) })
    Assert-Menu (-not $missing) "Untested controls $missing"
    Write-Host "PASS 6 tabs, $($script:exercised.Count) controls, $script:checks assertions"
} finally {
    if ($timer) { $timer.Stop() }
    if ($window) { $window.Close() }
    foreach ($job in $script:jobs) { $job.PS.Stop(); $job.PS.Runspace.Close(); $job.PS.Dispose() }
    if ((Test-Path -LiteralPath $sandbox) -and (Resolve-Path -LiteralPath $sandbox).Path -eq $sandbox -and
        (Split-Path -LiteralPath $sandbox) -eq $tempRoot -and (Split-Path $sandbox -Leaf) -match "^PC Tuner's menu test [a-f0-9]{32}$") {
        Remove-Item -LiteralPath $sandbox -Recurse -Force
    }
}
