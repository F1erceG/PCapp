# PC Tuner (files keep the GameReady.* names) - clean, organize, tune and theme this PC.
# Runs as admin (relaunches itself elevated). Long tasks run in a background runspace so the window stays responsive.

param([switch]$Prepared, [switch]$UpdateFailed)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

# ---- self-elevate
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
$selfTest = $env:GAMEREADY_SELFTEST -eq '1'   # opens the window briefly without elevation, for testing only
if (-not $selfTest -and -not $Prepared) {
    Import-Module (Join-Path $here 'GameReady.Update.psm1') -DisableNameChecking
    try { Set-GRShortcut } catch { Write-Warning $_.Exception.Message }
    $failedCheck = $false
    $changed = Invoke-GRUpdate -SkipIfBusy -Failed ([ref]$failedCheck)
    $UpdateFailed = $failedCheck
    if ($null -eq $changed) { return }
    if ($isAdmin -and $changed) {
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Prepared')
        return
    }
}
if (-not $isAdmin -and -not $selfTest) {
    $launch = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Prepared'
    if ($UpdateFailed) { $launch += ' -UpdateFailed' }
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList $launch
    return
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -TypeDefinition @'
public class GRRow {
    public System.Windows.Media.ImageSource CategoryIcon { get; set; }
    public bool Selected { get; set; }
    public string Id { get; set; }
    public string Name { get; set; }
    public string Size { get; set; }
    public long Bytes { get; set; }
    public string Info { get; set; }
    public string Note { get; set; }
    public string Url { get; set; }
    public string Action { get; set; }
}

public static class GRMsg {
    public static System.Windows.Window Owner;
    public static string AutoAnswer;   // self-test only: answer dialogs without showing them
    public static string LastText;
    public static string Show(string text) { return Show(text, "PC Tuner", "OK", "Information"); }
    public static string Show(string text, string caption, string buttons, string icon) {
        LastText = text;
        if (AutoAnswer != null) { return buttons == "OK" ? "OK" : AutoAnswer; }
        var b = (System.Windows.MessageBoxButton)System.Enum.Parse(typeof(System.Windows.MessageBoxButton), buttons);
        var i = (System.Windows.MessageBoxImage)System.Enum.Parse(typeof(System.Windows.MessageBoxImage), icon);
        var r = Owner != null ? System.Windows.MessageBox.Show(Owner, text, caption, b, i) : System.Windows.MessageBox.Show(text, caption, b, i);
        return r.ToString();
    }
}
'@ -ReferencedAssemblies PresentationFramework, PresentationCore, WindowsBase, System.Xaml

Import-Module (Join-Path $here 'GameReady.Core.psm1') -Force -DisableNameChecking

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PC Tuner - clean, organize, tune and theme your PC" Width="1100" Height="760" Background="#1E1E1E" Foreground="#EEEEEE"
        FontFamily="Segoe UI" FontSize="13" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Padding" Value="14,6"/><Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Background" Value="#3A3A3A"/><Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#555555"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="#252526"/><Setter Property="Foreground" Value="#EEEEEE"/>
      <Setter Property="RowBackground" Value="#252526"/><Setter Property="AlternatingRowBackground" Value="#2D2D30"/>
      <Setter Property="GridLinesVisibility" Value="None"/><Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="BorderBrush" Value="#3F3F46"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#333337"/><Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Padding" Value="6,4"/>
    </Style>
    <Style TargetType="TabItem">
      <Setter Property="Padding" Value="16,6"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#DDDDDD"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="Box" Width="18" Height="18" Background="#1E1E1E" BorderBrush="#9A9A9A" BorderThickness="1.5" CornerRadius="3" VerticalAlignment="Center">
                <Path x:Name="Tick" Data="M 3,9 L 7,13 L 15,4" Stroke="{DynamicResource GRAccent}" StrokeThickness="2.5" Visibility="Collapsed"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"/>
              </Border>
              <ContentPresenter Margin="6,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource GRAccent}"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Box" Property="BorderBrush" Value="{DynamicResource GRBright}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <DockPanel Margin="12">
    <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,10">
      <TextBlock Name="AppTitle" Text="PC Tuner" FontSize="22" FontWeight="SemiBold" Margin="0,0,20,0"/>
      <TextBlock Name="StatusText" VerticalAlignment="Center" Foreground="#BBBBBB"/>
    </WrapPanel>
    <Border Name="ProgPanel" DockPanel.Dock="Top" Visibility="Collapsed" Background="#252526" BorderBrush="#3F3F46" BorderThickness="1" Padding="10,8" Margin="0,0,0,10">
      <StackPanel>
        <DockPanel>
          <TextBlock Name="ProgPct" DockPanel.Dock="Right" FontWeight="SemiBold" Margin="10,0,0,0"/>
          <TextBlock Name="ProgText" FontSize="14" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
        <ProgressBar Name="ProgBar" Height="18" Margin="0,6,0,0" Minimum="0" Maximum="100" Foreground="#3B8EEA" Background="#333337"/>
      </StackPanel>
    </Border>
    <StatusBar DockPanel.Dock="Bottom" Background="#2D2D30" Foreground="#DDDDDD">
      <StatusBarItem><TextBlock Name="BusyText" Text="Ready"/></StatusBarItem>
    </StatusBar>
    <TabControl Name="Tabs" Background="#1E1E1E">
      <TabItem Header="Clean &amp; Optimize">
        <DockPanel Margin="8" TextElement.Foreground="#EEEEEE">
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button Name="BoostBtn" Content="GAME BOOST" Background="#2E6B30" FontWeight="SemiBold" Margin="0,0,8,4"/>
            <Button Name="UnboostBtn" Content="Undo boost" Margin="0,0,8,4"/>
            <Button Name="LeanBtn" Content="Disable unneeded services" Margin="0,0,8,4" Visibility="Collapsed"/>
            <Button Name="UnleanBtn" Content="Restore services" Margin="0,0,8,4" Visibility="Collapsed"/>
            <Button Name="UnstartBtn" Content="Restore startup apps" Margin="0,0,8,4"/>
            <Button Name="PingBtn" Content="Network test" Margin="0,0,16,4"/>
            <CheckBox Name="AutoBoostChk" Content="Auto boost at login" VerticalAlignment="Center" Margin="0,0,16,4"/>
            <CheckBox Name="AutoMaintChk" Content="Weekly auto-maintenance" ToolTip="Sundays at 19:00. Cleans old temporary files and the delivery cache, then checks for drivers." VerticalAlignment="Center" Margin="0,0,0,4"/>
          </WrapPanel>
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button Name="ScanAllBtn" Content="Scan all drives"/>
            <CheckBox Name="DeepScanChk" Content="Deep Windows check" VerticalAlignment="Center" Margin="4,0,10,0" ToolTip="Include Windows component store analysis (DISM). This can take several minutes."/>
            <Button Name="RecBtn" Content="Tick recommended"/>
            <Button Name="NoneBtn" Content="Untick all"/>
            <Button Name="OpenBtn" Content="Open location"/>
            <TextBlock Name="MainTotal" VerticalAlignment="Center" Margin="10,0,0,0" Foreground="#FF5A5A" FontWeight="SemiBold"/>
            <Button Name="MainGoBtn" Content="Clean selected" Background="#2EA043" Foreground="White" BorderBrush="#3FB950" FontWeight="SemiBold" Padding="18,6" Margin="12,0,0,0" Cursor="Hand" Visibility="Collapsed"/>
          </WrapPanel>
          <TextBlock Name="OptInfo" DockPanel.Dock="Bottom" TextWrapping="Wrap" Foreground="#AAAAAA" Margin="0,6,0,0"
            Text="Review the selected items before cleaning. PC Tuner asks for confirmation and offers a restore point. Keep any files, apps and game data you still use."/>
          <StackPanel DockPanel.Dock="Bottom">
            <Expander Header="Windows gaming settings (Game Mode, power, windowed games...)" Margin="0,6,0,0" Foreground="#EEEEEE">
              <DockPanel Margin="0,6,0,0">
                <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,6">
                  <Button Name="OptScanBtn" Content="Check settings"/>
                  <Button Name="OptUndoBtn" Content="Optimize all (guided)"/>
                  <Button Name="OptApplyBtn" Content="Open setting for selected row"/>
                </WrapPanel>
                <DataGrid Name="OptGrid" Height="200">
                  <DataGrid.Columns>
                    <DataGridTextColumn Header="Setting" Binding="{Binding Name}" Width="260" IsReadOnly="True"/>
                    <DataGridTextColumn Header="Now" Binding="{Binding Info}" Width="180" IsReadOnly="True"/>
                    <DataGridTextColumn Header="Recommended / why (source)" Binding="{Binding Note}" Width="*" IsReadOnly="True">
                      <DataGridTextColumn.ElementStyle><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></DataGridTextColumn.ElementStyle>
                    </DataGridTextColumn>
                  </DataGrid.Columns>
                </DataGrid>
              </DockPanel>
            </Expander>
            <Expander Header="Biggest folders on all drives" Margin="0,6,0,0" Foreground="#EEEEEE">
              <DockPanel Margin="0,6,0,0">
                <Button Name="BigFoldersBtn" DockPanel.Dock="Top" HorizontalAlignment="Left" Content="Find biggest folders (all drives)" Margin="0,0,0,6"/>
                <DataGrid Name="BigGrid" Height="200">
                  <DataGrid.Columns>
                    <DataGridTextColumn Header="Folder" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
                    <DataGridTextColumn Header="Size" Binding="{Binding Size}" Width="110" IsReadOnly="True"/>
                  </DataGrid.Columns>
                </DataGrid>
              </DockPanel>
            </Expander>
          </StackPanel>
          <DataGrid Name="MainGrid">
            <DataGrid.Columns>
              <DataGridTemplateColumn Header="Clean" Width="55"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center" VerticalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              <DataGridTextColumn Header="Type" Binding="{Binding Info}" Width="210" IsReadOnly="True"/>
              <DataGridTextColumn Header="Size" Binding="{Binding Size}" Width="85" IsReadOnly="True"/>
              <DataGridTextColumn Header="Item" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
              <DataGridTextColumn Header="Why" Binding="{Binding Note}" Width="330" IsReadOnly="True">
                <DataGridTextColumn.ElementStyle><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>
      <TabItem Header="Drivers">
        <DockPanel Margin="8" TextElement.Foreground="#EEEEEE">
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button Name="DrvScanBtn" Content="1. Scan for driver updates"/>
            <Button Name="DrvInstallBtn" Content="2. Install selected" IsEnabled="False" Visibility="Collapsed"/>
            <Button Name="LenovoOpenBtn" Content="Open selected Lenovo download" Visibility="Collapsed"/>
            <CheckBox Name="ShowToolsChk" Content="Show Lenovo tools/apps" VerticalAlignment="Center" Foreground="#DDDDDD"/>
            <TextBlock Name="DrvTotal" VerticalAlignment="Center" Margin="14,0,0,0" Foreground="#FF5A5A" FontWeight="SemiBold"/>
            <Button Name="DrvGoBtn" Content="Install selected" Background="#2EA043" Foreground="White" BorderBrush="#3FB950" FontWeight="SemiBold" Padding="18,6" Margin="12,0,0,0" Cursor="Hand" Visibility="Collapsed"/>
          </WrapPanel>
          <TextBlock Name="NvidiaText" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="2*"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Text="Windows Update driver updates:" Margin="0,0,0,4"/>
            <DataGrid Name="WuGrid" Grid.Row="1">
              <DataGrid.Columns>
                <DataGridTemplateColumn Header="Install" Width="60"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center" VerticalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
                <DataGridTextColumn Header="Update" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
                <DataGridTextColumn Header="Installed now" Binding="{Binding Info}" Width="140" IsReadOnly="True"/>
                <DataGridTextColumn Header="Note" Binding="{Binding Note}" Width="300" IsReadOnly="True"/>
              </DataGrid.Columns>
            </DataGrid>
            <WrapPanel Grid.Row="2" Orientation="Horizontal" Margin="0,10,0,4">
              <TextBlock Text="Lenovo's official list for Legion Pro 7 16IAX10H (83F5) - your installed versions compared:" VerticalAlignment="Center"/>
              <TextBlock Name="LenovoTotal" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="#FF5A5A" FontWeight="SemiBold"/>
              <Button Name="LenovoGoBtn" Content="Download" Background="#2EA043" Foreground="White" BorderBrush="#3FB950" FontWeight="SemiBold" Padding="18,4" Margin="12,0,0,0" Cursor="Hand" Visibility="Collapsed"/>
            </WrapPanel>
            <DataGrid Name="LenovoGrid" Grid.Row="3" SelectionMode="Single">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Status" Binding="{Binding Info}" Width="360" IsReadOnly="True"/>
                <DataGridTextColumn Header="Date" Binding="{Binding Size}" Width="90" IsReadOnly="True"/>
                <DataGridTextColumn Header="Download" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
                <DataGridTextColumn Header="Lenovo version" Binding="{Binding Note}" Width="200" IsReadOnly="True"/>
              </DataGrid.Columns>
            </DataGrid>
          </Grid>
        </DockPanel>
      </TabItem>
      <TabItem Header="Organize">
        <DockPanel Margin="8" TextElement.Foreground="#EEEEEE">
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button Name="OrgDeskBtn" Content="Preview: Desktop"/>
            <Button Name="OrgDlBtn" Content="Preview: Downloads"/>
            <Button Name="OrgColorBtn" Content="Preview: folder colors"/>
            <Button Name="OrgAllBtn" Content="Preview everything"/>
            <TextBlock Name="OrgTotal" VerticalAlignment="Center" Margin="10,0,0,0" Foreground="#FF5A5A" FontWeight="SemiBold"/>
            <Button Name="OrgGoBtn" Content="Organize" Background="#2EA043" Foreground="White" BorderBrush="#3FB950" FontWeight="SemiBold" Padding="18,6" Margin="12,0,0,0" Cursor="Hand" Visibility="Collapsed"/>
            <Button Name="OrgUndoBtn" Content="Undo last organize" Margin="16,0,0,0"/>
          </WrapPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <Button Name="ApplyIconsBtn" Content="Apply icons &amp; A-Z" FontWeight="SemiBold" BorderBrush="{DynamicResource GRAccent}" Background="{DynamicResource GRSelected}"/>
            <Button Name="RestoreIconsBtn" Content="Restore icons &amp; order"/>
            <Button Name="FindDuplicatesBtn" Content="Find duplicates"/>
            <TextBlock Name="IconsResult" VerticalAlignment="Center" Foreground="{DynamicResource GRBright}" TextWrapping="Wrap" Text="Applies your theme colors without moving files."/>
          </WrapPanel>
          <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <CheckBox Name="AutoDownloadsChk" Content="Auto-sort new downloads" VerticalAlignment="Center" Margin="2,0,16,0"
                ToolTip="Wait for new files to finish, then move them to folders inside Downloads. Existing files, folders and name conflicts stay put."/>
            <Button Name="UndoDownloadsBtn" Content="Undo auto-sort" ToolTip="Put the last automatic batch back in Downloads."/>
            <TextBlock Name="DownloadsStatus" VerticalAlignment="Center" Margin="6,0,0,0" TextWrapping="Wrap" Foreground="{DynamicResource GRBright}"/>
          </WrapPanel>
          <TextBlock DockPanel.Dock="Bottom" TextWrapping="Wrap" Foreground="#AAAAAA" Margin="0,6,0,0"
            Text="Preview everything includes Desktop, Downloads, Documents, Pictures, Videos and folder colors. Select the moves you want, then click Organize. Existing names are preserved. Undo reverses the last run."/>
          <DataGrid Name="OrgGrid">
            <DataGrid.Columns>
              <DataGridTemplateColumn Header="Do" Width="45"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center" VerticalAlignment="Center"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              <DataGridTextColumn Header="Action" Binding="{Binding Id}" Width="65" IsReadOnly="True"/>
              <DataGridTemplateColumn Header="Category" Width="145" IsReadOnly="True">
                <DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <StackPanel Orientation="Horizontal" Margin="4,1">
                    <Image Width="23" Height="23" Source="{Binding CategoryIcon}" Margin="0,0,6,0"/>
                    <TextBlock Text="{Binding Info}" VerticalAlignment="Center"/>
                  </StackPanel>
                </DataTemplate></DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTextColumn Header="Item" Binding="{Binding Name}" Width="*" IsReadOnly="True"/>
              <DataGridTextColumn Header="Goes to" Binding="{Binding Url}" Width="300" IsReadOnly="True"/>
              <DataGridTextColumn Header="Why" Binding="{Binding Note}" Width="250" IsReadOnly="True"/>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>
      <TabItem Header="Themes">
        <DockPanel Margin="10" TextElement.Foreground="#EEEEEE">
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,10">
            <TextBlock Name="ThemeStatus" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center" Text="Current theme: ..."/>
            <Button Name="ThemeDefaultBtn" Content="Windows default (undo themes)" Margin="20,0,0,0" Padding="12,4"/>
            <CheckBox Name="FullscreenChk" Content="Hide taskbar in fullscreen" Margin="16,0,0,0" VerticalAlignment="Center"
              ToolTip="Keeps regular apps clear of the taskbar on each display. Fullscreen video, borderless fullscreen apps and fullscreen games cover the taskbar."/>
            <CheckBox Name="YouTubeChk" Content="Auto-skip YouTube ads in Firefox" Margin="16,0,0,0" VerticalAlignment="Center"
              ToolTip="Press Skip as soon as it appears in the selected tab of a visible Firefox window. Ads without Skip play normally. Runs at sign-in while enabled. No extension or playback speed changes."/>
          </WrapPanel>
          <TextBlock DockPanel.Dock="Top" Name="ThemeStyler" TextWrapping="Wrap" Foreground="#AAAAAA" Margin="0,0,0,8"/>
          <TextBlock DockPanel.Dock="Bottom" TextWrapping="Wrap" Foreground="#888888" Margin="0,8,0,0"
            Text="Each theme includes original wallpaper for each screen, PC Tuner styling, a live system panel, folder and Recycle Bin icons, Windows accents and Terminal colors. Applying a theme restarts Explorer and closes open folder windows. Use Windows default to restore your saved look."/>
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <WrapPanel Name="ThemeCards"/>
          </ScrollViewer>
        </DockPanel>
      </TabItem>
      <TabItem Header="Tuning">
        <DockPanel Margin="8" TextElement.Foreground="#EEEEEE">
          <WrapPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button Name="TuneRefreshBtn" Content="Refresh status"/>
            <Button Name="TuneStockBtn" Content="Reset saved tuning"/>
            <Button Name="TuneRestoreBtn" Content="Restore my tuning"/>
            <CheckBox Name="ReminderChk" Content="Weekly reminder (Sundays 19:00)" VerticalAlignment="Center" Foreground="#DDDDDD" Margin="10,0,0,0"/>
          </WrapPanel>
          <TextBlock DockPanel.Dock="Bottom" TextWrapping="Wrap" Foreground="#AAAAAA" Margin="0,8,0,0"
            Text="Back up and reset saved CPU offsets and GPU startup settings where available. PC Tuner uses the Afterburner defaults or asks before using profile 1. Restore brings back the last backup. The weekly reminder only shows a popup."/>
          <DataGrid Name="TuneGrid">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Item" Binding="{Binding Name}" Width="260" IsReadOnly="True"/>
              <DataGridTextColumn Header="Status" Binding="{Binding Info}" Width="320" IsReadOnly="True"/>
              <DataGridTextColumn Header="Details" Binding="{Binding Note}" Width="*" IsReadOnly="True">
                <DataGridTextColumn.ElementStyle><Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style></DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>
      </TabItem>
      <TabItem Header="Log">
        <TextBox Name="LogBox" Margin="8" IsReadOnly="True" VerticalScrollBarVisibility="Auto" FontFamily="Consolas"
                 Background="#151515" Foreground="#CCCCCC" TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto"/>
      </TabItem>
    </TabControl>
  </DockPanel>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
[GRMsg]::Owner = $window
function Get-GRCategoryIcon([string]$Name) {
    if ($Name -in 'Pictures','Images','Screenshots','FujiPhotos') { $Name = 'Photos' }
    if ($Name -eq 'Mobile Devices') { $Name = 'Mobile' }
    if ($Name -notmatch '^[A-Za-z0-9 ]+$') { $Name = 'Other' }
    $folder = Join-Path $here Icons
    $theme = $script:iconTheme
    if ($theme -match '^[A-Za-z0-9]+$' -and [IO.File]::Exists((Join-Path $folder "Palettes\$theme\$Name.ico"))) {
        $folder = Join-Path $folder "Palettes\$theme"
    }
    $file = Join-Path $folder "$Name.ico"
    if (-not [IO.File]::Exists($file)) { $file = Join-Path $folder 'Other.ico' }
    if (-not $script:categoryIcons.ContainsKey($file) -and [IO.File]::Exists($file)) {
        $frame = [Windows.Media.Imaging.BitmapFrame]::Create([uri]$file,'IgnoreImageCache','OnLoad')
        $image = $frame.Decoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
        $image.Freeze()
        $script:categoryIcons[$file] = $image
    }
    $script:categoryIcons[$file]
}
$script:categoryIcons = @{}
# Any error inside a button action is logged instead of failing silently.
$window.Dispatcher.Add_UnhandledException({ Write-GRLog "UI ERROR: $($_.Exception.Message)" | Out-Null; [GRMsg]::Show("Something went wrong: $($_.Exception.Message)`nDetails are in the Log tab.") | Out-Null; $_.Handled = $true })
$xaml.SelectNodes('//*[@Name]') | ForEach-Object { $ui[$_.Name] = $window.FindName($_.Name) }

$mainRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$bigRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$wuRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$lenovoRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$optRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$tuneRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$orgRows = New-Object System.Collections.ObjectModel.ObservableCollection[GRRow]
$ui.MainGrid.ItemsSource = $mainRows; $ui.BigGrid.ItemsSource = $bigRows
$ui.WuGrid.ItemsSource = $wuRows; $ui.LenovoGrid.ItemsSource = $lenovoRows; $ui.OptGrid.ItemsSource = $optRows; $ui.TuneGrid.ItemsSource = $tuneRows; $ui.OrgGrid.ItemsSource = $orgRows
$script:lenovoAll = @()

# ---- background work
$script:jobs = New-Object System.Collections.ArrayList
$script:progLabel = ''
$script:failedJob = ''
function Set-GRWorkFailed([string]$Label) {
    $script:failedJob = $Label
    $ui.ProgBar.IsIndeterminate = $false
    $ui.ProgBar.Value = 100
    $ui.ProgBar.Foreground = '#FF7373'
    $ui.ProgPct.Text = 'Failed'
    $ui.ProgText.Text = "$Label - see Log for details"
}
function Stop-GRFailedJob($Job, $Reason) {
    Write-GRLog "ERROR in $($Job.Label): $Reason" | Out-Null
    foreach ($key in $Job.Unlock) { $ui[$key].IsEnabled = $true }
    Set-GRWorkFailed $Job.Label
    if ($Job.OnError) { try { & $Job.OnError } catch { Write-GRLog "Recovery error: $_" | Out-Null } }
}
function Start-GRWork {
    param([string]$Label, [scriptblock]$Script, [object[]]$Arguments = @(), [scriptblock]$OnDone,
          [string[]]$Modules = @(), [string[]]$Unlock = @(), [scriptblock]$OnError)
    if (-not $script:jobs.Count) { $script:failedJob = '' }
    $progress = [hashtable]::Synchronized(@{ Step = 0; Total = 0; Text = '' })
    $j = @{ Label=$Label; OnDone=$OnDone; OnError=$OnError; Unlock=$Unlock; Progress=$progress; Clock=[Diagnostics.Stopwatch]::StartNew() }
    $rs = $ps = $null
    try {
        $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
        $rs.SessionStateProxy.SetVariable('GRProgress', $progress)
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        # Run imports on the worker, in the same pipeline as the actual task.
        foreach ($name in @('Core') + $Modules) {
            $module = Join-Path $here "GameReady.$name.psm1"
            [void]$ps.AddCommand('Import-Module').AddParameter('Name',$module).AddParameter('DisableNameChecking').AddParameter('ErrorAction','Stop').AddStatement()
        }
        [void]$ps.AddScript($Script)
        foreach ($a in $Arguments) { [void]$ps.AddArgument($a) }
        $j.PS = $ps; $j.Runspace = $rs; $j.Handle = $ps.BeginInvoke()
        [void]$script:jobs.Add($j)
    } catch {
        if ($ps) { $ps.Dispose() }; if ($rs) { $rs.Dispose() }
        $ui.ProgPanel.Visibility = 'Visible'
        Stop-GRFailedJob $j $_
        return
    }
    $script:progLabel = $Label
    $ui.BusyText.Text = "Working: $Label ..."
    $ui.ProgBar.Foreground = $window.Resources['GRAccent']; $ui.ProgBar.IsIndeterminate = $true; $ui.ProgPct.Text = ''
    $ui.ProgText.Text = "Working: $Label ..."; $ui.ProgPanel.Visibility = 'Visible'
}

function Get-GRFixedDrives {
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.DriveType -ne 'Fixed' -or -not $drive.IsReady) { continue }
        try {
            [pscustomobject]@{ DriveLetter=$drive.Name.Substring(0,1); SizeRemaining=$drive.AvailableFreeSpace; Size=$drive.TotalSize }
        } catch { continue }
    }
}

function Update-GRStatus {
    $parts = foreach ($v in Get-GRFixedDrives) {
        '{0}: {1} free of {2}' -f $v.DriveLetter, (Format-GRSize $v.SizeRemaining), (Format-GRSize $v.Size)
    }
    $ui.StatusText.Text = ($parts -join '    |    ')
}

function Update-GRLogView {
    if (-not $ui.LogBox.IsVisible) { return }
    $logFile = Join-Path $here ("Logs\GameReady_{0:yyyyMMdd}.log" -f (Get-Date))
    try {
        $file = [IO.FileInfo]::new($logFile)
        if (-not $file.Exists) { return }
        $stamp = "$($file.Name)|$($file.LastWriteTimeUtc.Ticks)|$($file.Length)"
        if ($script:logStamp -eq $stamp) { return }
        $stream = [IO.File]::Open($logFile,'Open','Read','ReadWrite')
        try {
            $reader = [IO.StreamReader]::new($stream,[Text.Encoding]::UTF8)
            try { $ui.LogBox.Text = $reader.ReadToEnd() } finally { $reader.Dispose() }
        } finally { $stream.Dispose() }
        $ui.LogBox.ScrollToEnd()
        $script:logStamp = $stamp
    } catch { } # retry next tick if a writer has the log exclusively
}
$ui.LogBox.Add_IsVisibleChanged({ Update-GRLogView })
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    $finished = $false
    foreach ($j in @($script:jobs)) {
        if (-not $j.Handle.IsCompleted) { continue }
        $script:jobs.Remove($j); $finished = $true
        $result = $failure = $null
        try {
            $result = $j.PS.EndInvoke($j.Handle)
            if ($j.PS.Streams.Error.Count) { $failure = $j.PS.Streams.Error -join ' | ' }
        } catch { $failure = $_.Exception.Message }
        finally { $j.PS.Dispose(); $j.Runspace.Dispose() }
        Write-GRLog "$($j.Label) elapsed: $($j.Clock.ElapsedMilliseconds) ms" | Out-Null
        if (-not $failure -and $j.OnDone) {
            try { & $j.OnDone $result } catch { $failure = $_.Exception.Message }
        }
        if ($failure) { Stop-GRFailedJob $j $failure }
    }
    if ($finished) { Update-GRStatus }
    if ($script:jobs.Count -gt 0) {
        $current = $script:jobs[-1]
        $script:progLabel = $current.Label
        $ui.BusyText.Text = "Working: $script:progLabel ..."
        $ui.ProgBar.Foreground = $window.Resources['GRAccent']
        $p = $current.Progress
        if ($p.Total -gt 0) {
            $pct = [math]::Min(100, [math]::Round(100.0 * $p.Step / $p.Total))
            $ui.ProgBar.IsIndeterminate = $false; $ui.ProgBar.Value = $pct; $ui.ProgPct.Text = "$pct%"
            $ui.ProgText.Text = "$($p.Text)   (step $([math]::Min($p.Step + 1, $p.Total)) of $($p.Total))"
        } else { $ui.ProgBar.IsIndeterminate = $true; $ui.ProgPct.Text = ''; $ui.ProgText.Text = "Working: $script:progLabel ..." }
    } elseif ($finished) {
        $ui.BusyText.Text = 'Ready'
        if ($script:failedJob) { Set-GRWorkFailed $script:failedJob }
        else {
            $ui.ProgBar.IsIndeterminate = $false; $ui.ProgBar.Value = 100; $ui.ProgBar.Foreground = '#3FB950'
            $ui.ProgPct.Text = 'Done'; $ui.ProgText.Text = [string][char]0x2713 + " Done: $script:progLabel"
        }
    }
    Update-GRLogView
})

function Confirm-GR([string]$Message) {
    [GRMsg]::Show($Message, 'PC Tuner', 'YesNo', 'Warning') -eq 'Yes'
}

function New-GRRestorePoint([string]$Reason) {
    # Windows allows one restore point per 24 h by default; failure is reported, not fatal.
    try {
        Checkpoint-Computer -Description "PC Tuner: $Reason" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-GRLog "Restore point created: $Reason" | Out-Null; $true
    } catch {
        Write-GRLog "Restore point NOT created: $($_.Exception.Message)" | Out-Null
        Confirm-GR "A restore point could not be created:`n$($_.Exception.Message)`n`nContinue anyway?"
    }
}

# ---- Drivers tab
function Show-GRLenovoRows {
    $lenovoRows.Clear()
    foreach ($r in $script:lenovoAll) {
        if ($r.IsToolOrApp -and -not $ui.ShowToolsChk.IsChecked) { continue }
        $row = New-Object GRRow; $row.Name = $r.Title; $row.Size = $r.Date; $row.Info = $r.Status; $row.Note = $r.Version; $row.Url = $r.Url
        $lenovoRows.Add($row)
    }
}
$ui.ShowToolsChk.Add_Click({ Show-GRLenovoRows })

$ui.DrvScanBtn.Add_Click({
    $ui.DrvScanBtn.IsEnabled = $false; $ui.DrvInstallBtn.IsEnabled = $false
    $wuRows.Clear(); $lenovoRows.Clear(); $script:lenovoAll = @()
    $script:wuError = 'Checking Windows Update...'
    $ui.LenovoTotal.Text = 'Checking catalog...'; $ui.NvidiaText.Text = ''
    Update-GRDrvTotal
    Write-GRLog 'Driver scan started' | Out-Null
    Start-GRWork -Modules 'Drivers' -Unlock 'DrvScanBtn' -OnError { $script:wuError = 'Scan failed. See Log.'; $ui.LenovoTotal.Text = ''; Update-GRDrvTotal } -Label 'checking drivers' -Script {
        $r = @{ WU=@(); Lenovo=@(); Nvidia=$null; WUError='' }
        try { $r.WU = @(Get-GRWindowsUpdateDrivers -ErrorAction Stop) }
        catch { $r.WUError = 'Windows Update unavailable. Try again.'; Write-GRLog "Windows Update search failed: $_" | Out-Null }
        try { $r.Lenovo = @(Get-GRLenovoDriverList) } catch { Write-GRLog "Lenovo catalog failed: $_" | Out-Null }
        try { $r.Nvidia = Get-GRNvidiaDriver } catch { Write-GRLog "NVIDIA query failed: $_" | Out-Null }
        $r
    } -OnDone {
        param($res)
        $r = $res[0]
        $script:wuError = $r.WUError
        if ($script:wuError) { Set-GRWorkFailed 'Windows Update search failed' }
        $wuRows.Clear()
        foreach ($u in $r.WU) {
            $row = New-Object GRRow; $row.Selected = [bool]$u.Default; $row.Id = $u.UpdateId; $row.Name = $u.Title
            $row.Info = $u.InstalledVersion; $row.Note = $u.Note; $wuRows.Add($row)
        }
        $script:lenovoAll = $r.Lenovo | Sort-Object @{ e = { -not $_.UpdateAvailable } }, Title
        $n = @($r.Lenovo | Where-Object UpdateAvailable).Count
        $ui.LenovoTotal.Text = $(if (-not $r.Lenovo) { 'Catalog unavailable or different PC model' } elseif ($n) { "$n update(s) available from Lenovo" } else { 'No newer matching drivers found' })
        $ui.LenovoTotal.Foreground = $(if (-not $r.Lenovo) { '#CCCCCC' } elseif ($n) { '#FF5A5A' } else { '#3FB950' })
        Show-GRLenovoRows
        $n = $r.Nvidia
        $ui.NvidiaText.Text = if ($n.NvidiaVersion) { "NVIDIA: $($n.Name)  driver $($n.NvidiaVersion)  (Windows version $($n.WindowsDriverVersion), VBIOS $($n.VBIOS)). $($n.Note)" }
            elseif ($n.Name) { "NVIDIA: $($n.Name). $($n.Note)" } else { 'NVIDIA driver details unavailable.' }
        $ui.DrvScanBtn.IsEnabled = $true; $ui.DrvInstallBtn.IsEnabled = ($wuRows.Count -gt 0)
        Update-GRDrvTotal
        Write-GRLog ("Driver scan finished: {0} Windows Update driver(s), {1} Lenovo items" -f $wuRows.Count, @($r.Lenovo).Count) | Out-Null
    }
})

function Update-GRDrvTotal {
    $sel = @($wuRows | Where-Object Selected)
    $ui.DrvTotal.Text = $(if ($script:wuError) { $script:wuError } elseif ($wuRows.Count -eq 0) { 'No driver updates waiting' } elseif ($sel.Count) { "$($sel.Count) ticked" } else { 'Nothing ticked' })
    $ui.DrvTotal.Foreground = $(if ($script:wuError) { '#CCCCCC' } elseif ($wuRows.Count -eq 0) { '#3FB950' } else { '#FF5A5A' })
    $ui.DrvGoBtn.Content = 'Install {0} driver(s)' -f $sel.Count
    $ui.DrvGoBtn.Visibility = $(if ($sel.Count -gt 0 -and $ui.DrvInstallBtn.IsEnabled) { 'Visible' } else { 'Collapsed' })
}
foreach ($grid in $ui.MainGrid,$ui.WuGrid,$ui.OrgGrid) {
    $grid.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent,[Windows.RoutedEventHandler]{
        param($sender,$eventArgs)
        if ($eventArgs.OriginalSource -isnot [Windows.Controls.CheckBox]) { return }
        switch ($sender.Name) {
            'MainGrid' { Update-GRMainTotal }
            'WuGrid' { Update-GRDrvTotal }
            'OrgGrid' { Update-GROrgTotal }
        }
    },$true)
}
$ui.DrvGoBtn.Add_Click({ $ui.DrvInstallBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })

$ui.DrvInstallBtn.Add_Click({
    $sel = @($wuRows | Where-Object Selected)
    if (-not $sel) { [GRMsg]::Show('Nothing is ticked.') | Out-Null; return }
    $list = ($sel | ForEach-Object { " - $($_.Name)" }) -join "`n"
    if (-not (Confirm-GR "Install these driver updates from Windows Update?`n`n$list")) { return }
    if (-not (New-GRRestorePoint 'before driver install')) { return }
    $ui.DrvInstallBtn.IsEnabled = $false; $ui.DrvGoBtn.Visibility = 'Collapsed'
    $ids = @($sel | ForEach-Object Id)
    $ui.DrvScanBtn.IsEnabled = $false; $ui.WuGrid.IsEnabled = $false
    $wuRows.Clear(); $script:wuError = 'Installing selected drivers...'; Update-GRDrvTotal
    Start-GRWork -Modules 'Drivers' -Unlock 'DrvScanBtn','WuGrid' -OnError { $script:wuError = 'Install failed. Scan again.'; Update-GRDrvTotal } -Label 'installing drivers' -Script { param($ids) Install-GRWindowsUpdateDrivers -UpdateIds $ids } -Arguments (, $ids) -OnDone {
        param($res)
        $r = $res[-1]
        $ui.DrvScanBtn.IsEnabled = $true; $ui.WuGrid.IsEnabled = $true
        $script:wuError = "Installed $($r.Installed), failed $($r.Failed). Scan again to refresh."
        if ($r.Failed) { Set-GRWorkFailed 'Driver installation incomplete' }
        Update-GRDrvTotal
        [GRMsg]::Show("$script:wuError Restart required: $($r.RebootRequired). See Log for details.") | Out-Null
    }
})

$ui.LenovoGrid.Add_SelectionChanged({
    $row = $ui.LenovoGrid.SelectedItem
    if ($row -and $row.Url) {
        $ui.LenovoGoBtn.Content = 'Download: ' + (($row.Name -replace ' for Windows 11.*$', '') -replace '^(.{45}).+$', '$1...')
        $ui.LenovoGoBtn.Visibility = 'Visible'
    } else { $ui.LenovoGoBtn.Visibility = 'Collapsed' }
})
$ui.LenovoGoBtn.Add_Click({ $ui.LenovoOpenBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) })

$ui.LenovoOpenBtn.Add_Click({
    $row = $ui.LenovoGrid.SelectedItem
    if (-not $row -or -not $row.Url) { [GRMsg]::Show('Select a Lenovo row that has a download first.') | Out-Null; return }
    Start-Process $row.Url
})

. (Join-Path $here 'GameReady.TuningUI.ps1')
. (Join-Path $here 'GameReady.MainUI.ps1')
. (Join-Path $here 'GameReady.OrganizeUI.ps1')
. (Join-Path $here 'GameReady.ThemesUI.ps1')
if (-not $selfTest -and $isAdmin) {
    Repair-GRExplorerGlass
    Update-GRThemeStatus
    try {
        Import-Module (Join-Path $here 'GameReady.FileIcons.psm1') -DisableNameChecking
        Repair-GRDocumentHandlers | Out-Null
    } catch { Write-GRLog "DOCUMENTS repair unavailable - $_" | Out-Null }
}
$window.Title = 'PC Tuner ' + [IO.File]::ReadAllText((Join-Path $here VERSION)).Trim()
if ($UpdateFailed) { $window.Title += '   |   Update failed. Retrying next launch. See Log.' }

function Start-GRIconWork([bool]$Restore) {
    if ($script:jobs.Count) { [GRMsg]::Show('Wait for the current task to finish first.') | Out-Null; return }
    $message = if ($Restore) { 'Restore the saved folder and file icons and Explorer sorting?' }
        else { 'Apply custom folder and file icons and sort Explorer folders by name, A-Z? This saves your previous settings and leaves your files and default apps in place.' }
    if (-not (Confirm-GR $message)) { return }
    $ui.Tabs.IsEnabled = $false
    Start-GRWork -Modules 'Themes' -Unlock 'Tabs' -OnError { $ui.IconsResult.Text = 'Update failed. See Log for details.' } -Label 'Explorer icons and order' -Script { param($undo) Set-GRExplorerLook -Restore:$undo } -Arguments @($Restore) -OnDone {
        param($res)
        $ui.Tabs.IsEnabled = $true
        $ui.IconsResult.Text = if ($res) { [string]$res[-1] } else { 'Update incomplete. See the Log tab.' }
        $orgRows.Clear(); Update-GROrgTotal
        Update-GRThemeStatus
    }
}
$ui.ApplyIconsBtn.Add_Click({ Start-GRIconWork $false })
$ui.RestoreIconsBtn.Add_Click({ Start-GRIconWork $true })

Update-GRStatus
Write-GRLog 'PC Tuner started' | Out-Null
$timer.Start()
if ($selfTest) {
    # Clicks only the read-only scan buttons, waits for the background jobs, logs row counts, then closes.
    $window.Add_ContentRendered({
        Write-GRLog "SELFTEST UI OK: tabs=$($ui.Tabs.Items.Count) mainCols=$($ui.MainGrid.Columns.Count) optButton='$($ui.OptApplyBtn.Content)'" | Out-Null
        $click = [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent
        foreach ($b in 'ScanAllBtn', 'OptScanBtn', 'DrvScanBtn', 'OrgAllBtn') { $ui[$b].RaiseEvent((New-Object System.Windows.RoutedEventArgs $click)) }
        $script:selfTestStart = Get-Date
        $st = New-Object System.Windows.Threading.DispatcherTimer
        $st.Interval = [TimeSpan]::FromSeconds(1)
        $st.Add_Tick({
            if ($script:jobs.Count -eq 0 -or ((Get-Date) - $script:selfTestStart).TotalSeconds -gt 900) {
                $this.Stop()
                Write-GRLog ("SELFTEST rows: org=$($orgRows.Count) [$($ui.OrgTotal.Text)] tuning=$($tuneRows.Count) main={0} [$($ui.MainTotal.Text)] go=$($ui.MainGoBtn.Visibility) drv=[$($ui.DrvTotal.Text)] opt={1} wu={2} lenovo={3} pendingJobs={4} nvidia='{5}'" -f $mainRows.Count, $optRows.Count, $wuRows.Count, $lenovoRows.Count, $script:jobs.Count, $ui.NvidiaText.Text) | Out-Null
                # Clean button path with the confirmation auto-answered "No" - nothing is deleted.
                [GRMsg]::AutoAnswer = 'No'
                Write-GRLog ("SELFTEST ticked={0}" -f @($mainRows | Where-Object Selected).Count) | Out-Null
                $ui.MainGoBtn.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
                Write-GRLog ("SELFTEST confirm dialog text: " + (([GRMsg]::LastText) -replace "`n", ' / ')) | Out-Null
                # Progress panel check: a dummy job reports 5 steps; sample what the panel shows, then the final "Done" state.
                Start-GRWork -Label 'progress demo' -Script { for ($k = 0; $k -lt 5; $k++) { Set-GRProgress $k 5 "Demo step $k"; Start-Sleep -Milliseconds 900 } }
                $script:samples = New-Object System.Collections.ArrayList
                $pt = New-Object System.Windows.Threading.DispatcherTimer
                $pt.Interval = [TimeSpan]::FromMilliseconds(1000)
                $pt.Add_Tick({
                    [void]$script:samples.Add("$($ui.ProgText.Text) | $($ui.ProgPct.Text)")
                    if ($ui.ProgPct.Text -eq 'Done') {
                        $this.Stop()
                        Write-GRLog ("SELFTEST progress samples: " + ($script:samples -join '  ||  ')) | Out-Null
                        $script:renderQueue = New-Object System.Collections.Queue
                        $script:renderQueue.Enqueue(@(0, 'selftest_render.png')); $script:renderQueue.Enqueue(@(1, 'selftest_drivers.png')); $script:renderQueue.Enqueue(@(2, 'selftest_organize.png')); $script:renderQueue.Enqueue(@(3, 'selftest_themes.png'))
                        $script:pendingShot = $null
                        $rt = New-Object System.Windows.Threading.DispatcherTimer; $rt.Interval = [TimeSpan]::FromMilliseconds(700)
                        $rt.Add_Tick({
                            if ($script:pendingShot) {
                                $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$window.ActualWidth), ([int]$window.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
                                $rtb.Render($window)
                                $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
                                $fs = [IO.File]::Create((Join-Path (Join-Path $here 'Logs') $script:pendingShot)); $enc.Save($fs); $fs.Close()
                                $script:pendingShot = $null
                            }
                            if ($script:renderQueue.Count -gt 0) { $t = $script:renderQueue.Dequeue(); $ui.Tabs.SelectedIndex = $t[0]; $script:pendingShot = $t[1] }
                            else { $this.Stop(); $window.Close() }
                        })
                        $rt.Start()
                    }
                })
                $pt.Start()
            }
        })
        $st.Start()
    })
}
if ($selfTest) { $window.WindowStartupLocation = 'Manual'; $window.Left = -32000; $window.Top = -32000; $window.ShowInTaskbar = $false; $window.ShowActivated = $false }
[void]$window.ShowDialog()
$timer.Stop()
