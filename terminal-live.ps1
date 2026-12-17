# Every theme: the live system readout in the bottom-right corner of the desktop.
# The <PC name> / SYSTEM / CPU / GPU / MEMORY / STORAGE block, drawn on a see-through, click-through window that sits behind
# every other window. MEMORY (in use) and STORAGE (free per drive) refresh every 2 seconds. It follows the theme's accent color and closes when Windows default is restored.
# Started (as the signed-in user, at sign-in) by the "GameReady terminal readout" task that applying a theme registers.
param([int]$RefreshSeconds = 2)
$ErrorActionPreference = 'Stop'
$started = [Diagnostics.Process]::GetCurrentProcess().StartTime
$mutex = New-Object Threading.Mutex($false, 'Local\GameReadyTerminalReadout')
try { if (-not $mutex.WaitOne(0)) { return } } catch [Threading.AbandonedMutexException] { } # previous instance was stopped

$currentFile = Join-Path $PSScriptRoot 'Themes\current.json'
$accents = @{ Terminal = '#E5484D'; Obsidian = '#C8794A'; Midnight = '#5B7CFA'; Stealth = '#8A96A3' }
function Get-ReadoutAccent {
    # Older installs saved only the name. Never interpret arbitrary text as a WPF brush.
    if (-not [IO.File]::Exists($currentFile)) { return }
    $current = [IO.File]::ReadAllText($currentFile) | ConvertFrom-Json
    if (-not $current.Name) { return }
    if ($current.Accent -match '^#[a-f0-9]{6}$') { return $current.Accent }
    if ($accents[$current.Name]) { return $accents[$current.Name] }
    '#E5484D'
}
$accent = Get-ReadoutAccent
if (-not $accent) { $mutex.ReleaseMutex(); return }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic
Add-Type -Namespace '' -Name GRReadout -MemberDefinition @'
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
[DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
public static void PinToBack(IntPtr h) {
    // tool window (no taskbar / Alt+Tab), never activates, clicks pass through to the desktop
    SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80 | 0x08000000 | 0x20);
    SetWindowPos(h, new IntPtr(1) /*HWND_BOTTOM*/, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010 /*NOSIZE|NOMOVE|NOACTIVATE*/);
}
// A sleeping disk, locked volume or unavailable drive must never delay painting the desktop.
public static System.Threading.Tasks.Task<long[][]> ScanDrives() {
    return System.Threading.Tasks.Task.Run(() => {
        var disks = new System.Collections.Generic.List<long[]>();
        foreach (var d in System.IO.DriveInfo.GetDrives()) {
            try {
                if (d.DriveType == System.IO.DriveType.Fixed && d.IsReady)
                    disks.Add(new long[] { d.Name[0], d.AvailableFreeSpace, d.TotalSize });
            } catch (System.IO.IOException) { } catch (UnauthorizedAccessException) { }
        }
        return disks.ToArray();
    });
}
'@
$driveScan = [GRReadout]::ScanDrives()
$drives = @()

$label = '#83838C'; $fg = '#CDCDD2'; $head = '#EBEBEE'
$bc = New-Object Windows.Media.BrushConverter
$font = New-Object Windows.Media.FontFamily('Cascadia Mono, Consolas')

# Windows populates these local hardware keys during boot. WMI can still be starting at sign-in.
function Get-Spec([scriptblock]$Get) {
    try { "$(& $Get)".Trim() -replace '\s+', ' ' } catch { '' }
}
$hw = 'HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System'
$sysName = Get-Spec {
    $vendor = [Microsoft.Win32.Registry]::GetValue("$hw\BIOS", 'SystemManufacturer', '')
    $model = [Microsoft.Win32.Registry]::GetValue("$hw\BIOS", 'SystemProductName', '')
    $version = [Microsoft.Win32.Registry]::GetValue("$hw\BIOS", 'SystemVersion', '')
    if ($vendor -eq 'LENOVO') { "$vendor $version $model" } else { "$vendor $model" }
}
$cpuName = Get-Spec {
    [Microsoft.Win32.Registry]::GetValue("$hw\CentralProcessor\0", 'ProcessorNameString', '') -replace '\(R\)|\(TM\)|\s+Processor'
}
function Get-DisplayName {
    $map = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('HARDWARE\DEVICEMAP\VIDEO')
    if (-not $map) { return }
    try {
        $fallback = ''
        foreach ($name in $map.GetValueNames()) {
            if ($name -notmatch '^\\Device\\Video\d+$') { continue }
            $path = $map.GetValue($name) -replace '^\\Registry\\Machine\\', 'HKEY_LOCAL_MACHINE\'
            if ($path -notlike 'HKEY_LOCAL_MACHINE\*') { continue }
            $gpu = [Microsoft.Win32.Registry]::GetValue($path, 'DriverDesc', '') -replace '\(R\)|\(TM\)'
            if ($gpu -match 'NVIDIA|Radeon RX|Arc') { return $gpu }
            if (-not $fallback) { $fallback = $gpu }
        }
        $fallback
    } finally { $map.Dispose() }
}
$gpuName = Get-Spec { Get-DisplayName }

$win = New-Object Windows.Window
$win.WindowStyle = 'None'; $win.AllowsTransparency = $true; $win.Background = [Windows.Media.Brushes]::Transparent
$win.ShowInTaskbar = $false; $win.Topmost = $false; $win.ShowActivated = $false; $win.Focusable = $false
$win.SizeToContent = 'WidthAndHeight'; $win.WindowStartupLocation = 'Manual'; $win.Left = -10000; $win.Top = -10000; $win.ResizeMode = 'NoResize'; $win.Title = 'GameReady readout'

$stack = New-Object Windows.Controls.StackPanel
$header = New-Object Windows.Controls.DockPanel; $header.LastChildFill = $false
$who = New-Object Windows.Controls.TextBlock; $who.Text = $env:COMPUTERNAME.ToUpper(); $who.FontWeight = 'Bold'; $who.Foreground = $bc.ConvertFromString($head)
$online = New-Object Windows.Controls.StackPanel; $online.Orientation = 'Horizontal'; [Windows.Controls.DockPanel]::SetDock($online, 'Right')
$dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 7; $dot.Height = 7; $dot.Fill = $bc.ConvertFromString($accent); $dot.Margin = '0,0,8,0'; $dot.VerticalAlignment = 'Center'
$on = New-Object Windows.Controls.TextBlock; $on.Text = 'ONLINE'; $on.Foreground = $bc.ConvertFromString('#96969C')
[void]$online.Children.Add($dot); [void]$online.Children.Add($on)
[void]$header.Children.Add($who); [void]$header.Children.Add($online)
$rule = New-Object Windows.Shapes.Rectangle; $rule.Height = 1; $rule.Fill = $dot.Fill; $rule.Margin = '0,7,0,9'
$text = New-Object Windows.Controls.TextBlock; $text.LineHeight = 23
foreach ($t in $who, $on, $text) { $t.FontFamily = $font; $t.FontSize = 13 }
$text.Foreground = $bc.ConvertFromString($fg)
foreach ($x in $header, $rule, $text) { [void]$stack.Children.Add($x) }
$win.Content = $stack

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1TB) { '{0:N2} TB' -f ($Bytes / 1TB) } else { '{0:N1} GB' -f ($Bytes / 1GB) }
}
function Add-Run([string]$s, [string]$color) {
    $r = New-Object Windows.Documents.Run($s); $r.Foreground = $bc.ConvertFromString($color); $text.Inlines.Add($r)
}
function Add-Row([string]$key, [string]$value, [bool]$first = $false) {
    if (-not $first) { $text.Inlines.Add((New-Object Windows.Documents.LineBreak)) }
    Add-Run $key.PadRight(9) $label; Add-Run $value $fg
}

$ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
function Update-Readout {
    $text.Inlines.Clear()
    $total = [double]$ci.TotalPhysicalMemory; $used = $total - [double]$ci.AvailablePhysicalMemory
    $first = $true
    foreach ($kv in @(@('SYSTEM', $sysName), @('CPU', $cpuName), @('GPU', $gpuName))) { if ($kv[1]) { Add-Row $kv[0] $kv[1] $first; $first = $false } }
    Add-Row 'MEMORY' ('{0} used of {1}  ({2:N0}%)' -f (Format-Size $used), (Format-Size $total), ($used / $total * 100)) $first
    $first = $true
    if ($driveScan.IsCompleted) {
        if (-not $driveScan.IsFaulted) { $script:drives = $driveScan.Result }
        $script:driveScan = [GRReadout]::ScanDrives()
    }
    foreach ($d in $drives) {
        Add-Row $(if ($first) { 'STORAGE' } else { '' }) ('{0}  {1} free of {2}' -f [char]$d[0], (Format-Size $d[1]), (Format-Size $d[2]))
        $first = $false
    }
}

function Set-Corner {
    $wa = [Windows.SystemParameters]::WorkArea   # main screen, minus the taskbar
    $win.Left = $wa.Right - $win.ActualWidth - [math]::Round($wa.Width * 0.045); $win.Top = $wa.Bottom - $win.ActualHeight - [math]::Round($wa.Height * 0.06)
}

$win.Add_SourceInitialized({
    $script:handle = (New-Object Windows.Interop.WindowInteropHelper($win)).Handle
    [GRReadout]::PinToBack($script:handle)
})
$win.Add_ContentRendered({
    Set-Corner
    [GRReadout]::PinToBack($handle)
    if ($script:logged) { return }
    $script:logged = $true
    try {
        $ms = [int]([DateTime]::Now - $started).TotalMilliseconds
        $logs = [IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot 'Logs'))
        "$(Get-Date -Format s) first-render-ms=$ms" | Add-Content -LiteralPath (Join-Path $logs.FullName 'readout.log')
    } catch { } # An unavailable log directory must never hide the readout.
})
$win.Add_SizeChanged({ Set-Corner })
$win.Add_Activated({ [GRReadout]::PinToBack($handle) })

# The sign-in trigger can beat Explorer. Reposition while the taskbar and work area settle,
# then use only the ordinary refresh timer, including after any later Explorer restart.
$startup = New-Object Windows.Threading.DispatcherTimer
$startup.Interval = [TimeSpan]::FromMilliseconds(250)
$startup.Add_Tick({
    Set-Corner
    [GRReadout]::PinToBack($handle)
    if (([DateTime]::Now - $started).TotalSeconds -ge 15) { $startup.Stop() }
})

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds([math]::Max(1, $RefreshSeconds))
$timer.Add_Tick({
    try {
        $now = Get-ReadoutAccent
        if (-not $now) { $timer.Stop(); $startup.Stop(); $win.Close(); return }
        if ($now -ne $script:accent) {
            $script:accent = $now; $dot.Fill = $bc.ConvertFromString($now); $rule.Fill = $dot.Fill
        }
        if ($startup.IsEnabled -or -not $gpuName) { $script:gpuName = Get-Spec { Get-DisplayName } }
        Update-Readout
        Set-Corner
        [GRReadout]::PinToBack($handle)
    } catch { }
})

Update-Readout
$startup.Start()
$timer.Start()
[void]$win.ShowDialog()
$mutex.ReleaseMutex()
