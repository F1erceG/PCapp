# GameReady themes: one click sets wallpaper (per screen), accent color, taskbar (Windhawk Taskbar Styler + Windows settings),
# Recycle Bin icon, File Explorer folder-icon colors, Windows Terminal colors and the desktop icon layout.
# The first apply saves what you had, so "Windows default" puts it all back.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Icons.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.FileIcons.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Explorer.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Update.psm1') -DisableNameChecking

$script:ThemeDir = Join-Path $PSScriptRoot 'Themes'
$script:BackupFile = Join-Path $script:ThemeDir 'backup_original.json'
$script:CurrentFile = Join-Path $script:ThemeDir 'current.json'
$script:RecycleKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\DefaultIcon'
$script:WhKey = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\windows-11-taskbar-styler'
$script:WhExplorerKey = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods\windows-11-file-explorer-styler'
$script:ExplorerStyle = 'Translucent Explorer11'   # File Explorer Styler theme used with every GameReady theme
$script:ExplorerBackup = Join-Path $script:ThemeDir 'backup_explorer_glass.json'
$script:TerminalSettings = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'

$script:Themes = [ordered]@{
    'Vesper' = @{ Desc = 'A purple eclipse casts violet light across a mountain lake.'
        Accent = '#B179FF'; TaskbarAl = 1; Align = 'Left'; Palette = 'Vesper'
        Term = @{ name = 'GR Vesper'; background = '#0D071A'; foreground = '#EAE1FF'; cursorColor = '#B179FF'; selectionBackground = '#442571'
            black = '#0D071A'; red = '#FF779E'; green = '#73D4B0'; yellow = '#FFC983'; blue = '#879BFF'; purple = '#B179FF'; cyan = '#76D9F9'; white = '#EAE1FF'
            brightBlack = '#76649A'; brightRed = '#FF9FBB'; brightGreen = '#9AF2D5'; brightYellow = '#FFE0B4'; brightBlue = '#AFBDFF'; brightPurple = '#DBAEFF'; brightCyan = '#A4EDFF'; brightWhite = '#FCFAFF' } }
    'Aurora' = @{ Desc = 'Mint and jade ribbons of light above a frozen ridgeline.'
        Accent = '#37E5B1'; TaskbarAl = 1; Align = 'Left'; Palette = 'Aurora'
        Term = @{ name = 'GR Aurora'; background = '#051318'; foreground = '#D5F9EE'; cursorColor = '#37E5B1'; selectionBackground = '#184D49'
            black = '#051318'; red = '#FA807E'; green = '#37E5B1'; yellow = '#E0D985'; blue = '#79B3EC'; purple = '#BC9AE6'; cyan = '#4ED9F2'; white = '#D5F9EE'
            brightBlack = '#548582'; brightRed = '#FFA79B'; brightGreen = '#93FFD4'; brightYellow = '#F9EEA7'; brightBlue = '#9BD7F9'; brightPurple = '#D8C0FF'; brightCyan = '#8FF6FF'; brightWhite = '#F6FFFC' } }
    'Outrun' = @{ Desc = 'Coral sunset over violet hills and still water.'
        Accent = '#FF5298'; TaskbarAl = 1; Align = 'Left'; Palette = 'Outrun'
        Term = @{ name = 'GR Outrun'; background = '#15091F'; foreground = '#FDE2F3'; cursorColor = '#FF5298'; selectionBackground = '#612347'
            black = '#15091F'; red = '#FF6E74'; green = '#68F7BC'; yellow = '#FFBE71'; blue = '#9291FF'; purple = '#FF5298'; cyan = '#55DEFF'; white = '#FDE2F3'
            brightBlack = '#976995'; brightRed = '#FF9495'; brightGreen = '#9CFFD5'; brightYellow = '#FFE4A0'; brightBlue = '#C5ABFF'; brightPurple = '#FF94D0'; brightCyan = '#90F6FF'; brightWhite = '#FFFAFC' } }
    'Abyss' = @{ Desc = 'Electric blue filaments weave through deep water.'
        Accent = '#32C7FA'; TaskbarAl = 1; Align = 'Left'; Palette = 'Abyss'
        Term = @{ name = 'GR Abyss'; background = '#030D1D'; foreground = '#DBEFFF'; cursorColor = '#32C7FA'; selectionBackground = '#114472'
            black = '#030D1D'; red = '#FF7C8C'; green = '#51DEBF'; yellow = '#F2D18B'; blue = '#649FFF'; purple = '#A99CFF'; cyan = '#32C7FA'; white = '#DBEFFF'
            brightBlack = '#527C96'; brightRed = '#FFA2A6'; brightGreen = '#89F2CD'; brightYellow = '#FFE7A3'; brightBlue = '#95C3FF'; brightPurple = '#C8B3FF'; brightCyan = '#96F6FF'; brightWhite = '#F5FDFF' } }
    'Solstice' = @{ Desc = 'A flock crosses the amber sun over rippling sand dunes.'
        Accent = '#FFAA49'; TaskbarAl = 1; Align = 'Left'; Palette = 'Solstice'
        Term = @{ name = 'GR Solstice'; background = '#170E12'; foreground = '#F7E7D7'; cursorColor = '#FFAA49'; selectionBackground = '#60321E'
            black = '#170E12'; red = '#FF7958'; green = '#ACD784'; yellow = '#FFAA49'; blue = '#7EB0EE'; purple = '#D69BEA'; cyan = '#70D1D0'; white = '#F7E7D7'
            brightBlack = '#9A7664'; brightRed = '#FFA082'; brightGreen = '#C9EFAD'; brightYellow = '#FFD290'; brightBlue = '#AACFFF'; brightPurple = '#F8C0FF'; brightCyan = '#A1EEEA'; brightWhite = '#FFFBF4' } }
    'Terminal' = @{ Desc = 'A precise red dot grid on black with live PC stats.'
        Accent = '#E5484D'; TaskbarAl = 1; Align = 'Left'; Palette = 'Terminal'
        Term = @{ name = 'GR Terminal'; background = '#08080A'; foreground = '#D4D4D8'; cursorColor = '#E5484D'; selectionBackground = '#3A1215'
            black = '#08080A'; red = '#E5484D'; green = '#7FB685'; yellow = '#D9B36C'; blue = '#7C8FA6'; purple = '#B07C9E'; cyan = '#7FA9B0'; white = '#D4D4D8'
            brightBlack = '#4A4A52'; brightRed = '#FF6369'; brightGreen = '#9CCFA1'; brightYellow = '#EBCB8B'; brightBlue = '#9FB1C6'; brightPurple = '#CC9BBB'; brightCyan = '#9CC5CB'; brightWhite = '#F4F4F5' } }
    'Obsidian' = @{ Desc = 'Soft copper light on a warm black background.'
        Accent = '#C8794A'; TaskbarAl = 1; Align = 'Left'; Palette = 'Obsidian'
        Term = @{ name = 'GR Obsidian'; background = '#0B0908'; foreground = '#E2D6CC'; cursorColor = '#C8794A'; selectionBackground = '#3A2618'
            black = '#0B0908'; red = '#CC6B5A'; green = '#9DAF7F'; yellow = '#D9A66C'; blue = '#8A9BB0'; purple = '#B08AA0'; cyan = '#8FB0A8'; white = '#E2D6CC'
            brightBlack = '#4D433C'; brightRed = '#E08776'; brightGreen = '#B6C79A'; brightYellow = '#EBBE88'; brightBlue = '#A5B4C7'; brightPurple = '#C7A3B8'; brightCyan = '#A9C7C0'; brightWhite = '#F5EEE8' } }
    'Midnight' = @{ Desc = 'Cool indigo light against a black background.'
        Accent = '#5B7CFA'; TaskbarAl = 1; Align = 'Left'; Palette = 'Midnight'
        Term = @{ name = 'GR Midnight'; background = '#07080F'; foreground = '#D5DAF0'; cursorColor = '#5B7CFA'; selectionBackground = '#1E2650'
            black = '#07080F'; red = '#E0697A'; green = '#7CC4A0'; yellow = '#D8C07A'; blue = '#5B7CFA'; purple = '#9D7CF5'; cyan = '#62B6D9'; white = '#D5DAF0'
            brightBlack = '#3A3F5C'; brightRed = '#F08596'; brightGreen = '#98D9B8'; brightYellow = '#E8D394'; brightBlue = '#7F9BFF'; brightPurple = '#B59BFF'; brightCyan = '#84CCEA'; brightWhite = '#F2F4FC' } }
    'Stealth'  = @{ Desc = 'Graphite contour lines and muted silver icons.'
        Accent = '#6B7280'; TaskbarAl = 1; Align = 'Left'; Palette = 'Stealth'
        Term = @{ name = 'GR Stealth'; background = '#0A0B0D'; foreground = '#C5CBD3'; cursorColor = '#8A96A3'; selectionBackground = '#2A3038'
            black = '#0A0B0D'; red = '#B05A5A'; green = '#7FA37F'; yellow = '#B8B08A'; blue = '#6F8AA6'; purple = '#8F7FA6'; cyan = '#7FA0A6'; white = '#C5CBD3'
            brightBlack = '#3A4048'; brightRed = '#C97A7A'; brightGreen = '#9CC29C'; brightYellow = '#D1C9A1'; brightBlue = '#8FA8C2'; brightPurple = '#AC9CC2'; brightCyan = '#9CBEC2'; brightWhite = '#EEF1F4' } }
}

function Get-GRThemeList {
    foreach ($k in $script:Themes.Keys) {
        $theme = $script:Themes[$k]
        [pscustomobject]@{ Name = $k; Desc = $theme.Desc; Accent = $theme.Accent; Preview = (Join-Path $script:ThemeDir "$k\preview.png") }
    }
}
function Get-GRCurrentTheme { if (Test-Path $script:CurrentFile) { (Get-Content $script:CurrentFile -Raw | ConvertFrom-Json).Name } else { 'Windows default' } }
function Get-GRThemeAlign { 'Left' }

# ---------------------------------------------------------------- wallpaper per screen
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class GRWall {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [ComImport, Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDesktopWallpaper {
        void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID, [MarshalAs(UnmanagedType.LPWStr)] string wallpaper);
        [return: MarshalAs(UnmanagedType.LPWStr)] string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID);
        [return: MarshalAs(UnmanagedType.LPWStr)] string GetMonitorDevicePathAt(uint monitorIndex);
        uint GetMonitorDevicePathCount();
        RECT GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string monitorID);
        void SetBackgroundColor(uint color);
        uint GetBackgroundColor();
        void SetPosition(int position);
        int GetPosition();
    }
    [ComImport, Guid("C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD")] class DesktopWallpaperClass { }
    static IDesktopWallpaper W() { return (IDesktopWallpaper)new DesktopWallpaperClass(); }
    // "monitorId|width|height|currentWallpaper" per screen
    public static string[] Screens() {
        var result = new System.Collections.Generic.List<string>();
        for (int attempt=0; attempt<3; attempt++) {
            if (attempt>0) System.Threading.Thread.Sleep(150);
            result.Clear();
            try {
                IDesktopWallpaper w = W();
                uint n = w.GetMonitorDevicePathCount();
                bool retry = false;
                for (uint i=0; i<n; i++) {
                    try {
                        string id = w.GetMonitorDevicePathAt(i);
                        if (String.IsNullOrEmpty(id)) continue;
                        RECT rc = w.GetMonitorRECT(id);
                        if (rc.R<=rc.L || rc.B<=rc.T) continue;
                        result.Add(id + "|" + (rc.R-rc.L) + "|" + (rc.B-rc.T) + "|" + w.GetWallpaper(id));
                    } catch (COMException) { retry = true; }
                }
                if (!retry && result.Count>0) break;
            } catch (COMException) { }
        }
        return result.ToArray();
    }
    [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool SystemParametersInfo(uint action,uint param,string value,uint flags);
    public static void Set(string monitorId, string path) {
        if (String.IsNullOrEmpty(monitorId)) {
            if (!SystemParametersInfo(20,0,path,3)) throw new System.ComponentModel.Win32Exception();
            return;
        }
        IDesktopWallpaper w = W(); w.SetPosition(4 /*Fill*/); w.SetWallpaper(monitorId, path);
    }
    public static void SetColor(uint bgr) { W().SetBackgroundColor(bgr); }
}
'@

function Get-GRScreens([string[]]$screens = [GRWall]::Screens()) {
    if (-not $screens) {
        Add-Type -AssemblyName System.Windows.Forms
        $bounds = [Windows.Forms.Screen]::PrimaryScreen.Bounds
        $wallpaper = (Get-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -ErrorAction Stop).WallPaper
        Write-GRLog 'THEME per-display wallpaper unavailable. Using the Windows desktop wallpaper setting.' | Out-Null
        return [pscustomobject]@{ Id = ''; W = $bounds.Width; H = $bounds.Height; Wallpaper = $wallpaper }
    }
    foreach ($s in $screens) {
        $p = $s -split '\|', 4
        [pscustomobject]@{ Id = $p[0]; W = [int]$p[1]; H = [int]$p[2]; Wallpaper = $p[3] }
    }
}

function Set-GRThemeWallpapers([string]$Name) {
    $files = @(Get-ChildItem (Join-Path $script:ThemeDir $Name) -Filter 'wall_*.png' | ForEach-Object {
        if ($_.BaseName -match 'wall_(\d+)x(\d+)') { [pscustomobject]@{ Path = $_.FullName; W = [int]$Matches[1]; H = [int]$Matches[2] } } })
    foreach ($s in Get-GRScreens) {
        # the file closest in shape and size to this screen
        $best = $files | Sort-Object { [math]::Abs($_.W / $_.H - $s.W / [math]::Max(1, $s.H)) * 10 + [math]::Abs($_.W - $s.W) / 10000 } | Select-Object -First 1
        if ($best) { [GRWall]::Set($s.Id, $best.Path) }
    }
}

# ---------------------------------------------------------------- accent color
function ConvertTo-GRRgb([string]$Hex) { $c = [System.Drawing.ColorTranslator]::FromHtml($Hex); @($c.R, $c.G, $c.B) }
function Set-GRAccent([string]$Hex) {
    Add-Type -AssemblyName System.Drawing
    $rgb = ConvertTo-GRRgb $Hex
    $shade = { param($f) @($rgb | ForEach-Object { [int][math]::Max(0, [math]::Min(255, $(if ($f -ge 0) { $_ + (255 - $_) * $f } else { $_ * (1 + $f) }))) }) }
    $pal = New-Object byte[] 32; $i = 0
    foreach ($f in 0.6, 0.4, 0.2, 0, -0.25, -0.45, -0.65, -0.8) { $c = & $shade $f; $pal[$i] = $c[0]; $pal[$i + 1] = $c[1]; $pal[$i + 2] = $c[2]; $pal[$i + 3] = 0; $i += 4 }
    $abgr = { param($c) [BitConverter]::ToInt32([byte[]]@($c[0], $c[1], $c[2], 255), 0) }
    $accent = & $abgr $rgb; $dark = & $abgr (& $shade -0.45)
    $ak = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    if (-not (Test-Path $ak)) { New-Item $ak -Force | Out-Null }
    Set-ItemProperty $ak AccentPalette $pal -Type Binary
    Set-ItemProperty $ak AccentColorMenu $accent -Type DWord
    Set-ItemProperty $ak StartColorMenu $dark -Type DWord
    $dwm = 'HKCU:\Software\Microsoft\Windows\DWM'
    Set-ItemProperty $dwm AccentColor $accent -Type DWord
    Set-ItemProperty $dwm ColorizationColor ([BitConverter]::ToInt32([byte[]]@($rgb[2], $rgb[1], $rgb[0], 0xC4), 0)) -Type DWord
    Set-ItemProperty $dwm ColorPrevalence 0 -Type DWord   # no accent color on title bars / window borders (no red frame around Explorer)
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' ColorPrevalence 1 -Type DWord
    Set-ItemProperty 'HKCU:\Control Panel\Desktop' AutoColorization 0 -Type DWord
}

# ---------------------------------------------------------------- taskbar
function Test-GRTaskbarStyler { Test-Path $script:WhKey }
function Set-GRTaskbar($T) {
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-ItemProperty $adv TaskbarAl $T.TaskbarAl -Type DWord
    Set-ItemProperty $adv ShowTaskViewButton 0 -Type DWord
    Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' SearchboxTaskbarMode 0 -Type DWord
    try { Set-ItemProperty $adv TaskbarDa 0 -Type DWord -ErrorAction Stop } catch { }   # Widgets button (Windows may protect this one)
    # (the Taskbar Styler look is set with the other Windhawk mods in Set-GRWindhawkMods)
}

# ---------------------------------------------------------------- File Explorer (Windhawk "Windows 11 File Explorer Styler")
function Test-GRExplorerStyler { Test-Path $script:WhExplorerKey }

function Get-GRExplorerConfigKey {
    # Windhawk can store a per-user override beneath the machine-wide mod.
    $userKey = Join-Path $script:WhExplorerKey "Users\$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)"
    if ((Get-ItemProperty -LiteralPath $userKey -ErrorAction SilentlyContinue).UserScoped) { return $userKey }
    $script:WhExplorerKey
}

function Get-GRExplorerGlass {
    $key = Get-GRExplorerConfigKey
    $settings = Get-ItemProperty -LiteralPath (Join-Path $key Settings) -ErrorAction SilentlyContinue
    [pscustomobject]@{
        UserScoped = ($key -ne $script:WhExplorerKey)
        Disabled = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).Disabled
        theme = $settings.theme
        backgroundTranslucentEffect = $settings.backgroundTranslucentEffect
        backgroundTranslucentEffectRegion = $settings.backgroundTranslucentEffectRegion
    }
}

function Set-GRExplorerGlass([switch]$Restore) {
    $ErrorActionPreference = 'Stop'
    if (-not (Test-GRExplorerStyler)) { return }
    $key = Get-GRExplorerConfigKey
    $settings = Join-Path $key Settings
    if (Test-Path -LiteralPath $script:ExplorerBackup) {
        $values = Get-Content -LiteralPath $script:ExplorerBackup -Raw | ConvertFrom-Json
        if ($values.UserScoped -ne ($key -ne $script:WhExplorerKey)) {
            Write-GRLog 'Explorer Styler configuration scope changed. Saved glass settings left untouched.' | Out-Null
            return
        }
    } elseif ($Restore) {
        return
    } else {
        # A separate snapshot works for PCs that saved their original theme before this feature shipped.
        Get-GRExplorerGlass | ConvertTo-Json | Set-Content -LiteralPath $script:ExplorerBackup -Encoding UTF8
    }
    if (-not $Restore) {
        # The built-in theme defaults to thicker Windows Acrylic. Windhawk calls
        # AccentBlurBehind "acrylicblur" and uses an empty region for the full window.
        $values = @{ Disabled = 0; theme = $script:ExplorerStyle
            backgroundTranslucentEffect = 'acrylicblur'; backgroundTranslucentEffectRegion = '' }
    } else {
        $now = Get-GRExplorerGlass
        if ($now.Disabled -or $now.theme -ne $script:ExplorerStyle -or
            $now.backgroundTranslucentEffect -ne 'acrylicblur' -or $now.backgroundTranslucentEffectRegion) {
            Write-GRLog 'Explorer Styler was changed separately. Kept the current configuration.' | Out-Null
            return
        }
    }
    if (-not (Test-Path -LiteralPath $settings)) { New-Item -Path $settings | Out-Null }
    foreach ($name in 'theme', 'backgroundTranslucentEffect', 'backgroundTranslucentEffectRegion', 'Disabled') {
        $path = if ($name -eq 'Disabled') { $key } else { $settings }
        $kind = if ($name -eq 'Disabled') { 'DWord' } else { 'String' }
        if ($null -ne $values.$name) {
            Set-ItemProperty -LiteralPath $path -Name $name -Value $values.$name -Type $kind
        } elseif ($null -ne (Get-ItemProperty -LiteralPath $path).$name) {
            Remove-ItemProperty -LiteralPath $path -Name $name
        }
    }
    # Windhawk only reloads settings when this stamp changes, even for two writes in one second.
    $last = [long](Get-ItemProperty -LiteralPath $key).SettingsChangeTime
    $stamp = [math]::Max([DateTimeOffset]::UtcNow.ToUnixTimeSeconds(), $last + 1) -band 0x7fffffff
    Set-ItemProperty -LiteralPath $key -Name SettingsChangeTime -Value ([int]$stamp) -Type DWord
    if ($Restore) { Remove-Item -LiteralPath $script:ExplorerBackup }
}

function Repair-GRExplorerGlass {
    # Upgrade only the old PC Tuner preset once. Respect later manual changes in Windhawk.
    try {
        if (-not (Test-GRExplorerStyler) -or (Test-Path -LiteralPath $script:ExplorerBackup) -or
            -not $script:Themes.Contains((Get-GRCurrentTheme))) { return }
        $old = Get-GRExplorerGlass
        if ($old.Disabled -or $old.theme -ne $script:ExplorerStyle -or
            $old.backgroundTranslucentEffect -or $old.backgroundTranslucentEffectRegion) { return }
        Set-GRExplorerGlass
        Write-GRLog 'THEME enabled full-window blur in File Explorer Styler.' | Out-Null
    } catch { Write-GRLog "THEME Explorer glass upgrade failed: $($_.Exception.Message)" | Out-Null }
}

# The same Windhawk look for every theme. Mods that aren't installed on this PC are skipped.
$script:WhMods = [ordered]@{
    'windows-11-taskbar-styler'              = 'SimplyTransparent'   # see-through, and no line along the top edge
    'windows-11-start-menu-styler'           = 'TranslucentStartMenu'
    'windows-11-notification-center-styler'  = 'TranslucentShell'
    'windows-11-file-explorer-styler'        = $script:ExplorerStyle
    'taskbar-dock-animation'                 = ''   # no theme - just switched on
}
$script:WhModNames = @{
    'windows-11-taskbar-styler' = 'Windows 11 Taskbar Styler'; 'windows-11-start-menu-styler' = 'Windows 11 Start Menu Styler'
    'windows-11-notification-center-styler' = 'Windows 11 Notification Center Styler'; 'windows-11-file-explorer-styler' = 'Windows 11 File Explorer Styler'
    'taskbar-dock-animation' = 'Taskbar Dock Animation' }
function Get-GRWindhawkStatus {
    # Is Windhawk installed, and which of the mods the themes use are still missing (by their names in Windhawk's Explore page)
    $exe = @("$env:ProgramFiles\Windhawk\windhawk.exe", "${env:ProgramFiles(x86)}\Windhawk\windhawk.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    [pscustomobject]@{
        Installed = [bool]((Test-Path 'HKLM:\SOFTWARE\Windhawk') -or $exe); Exe = $exe
        Missing = @($script:WhMods.Keys | Where-Object { -not (Test-Path "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$_") } | ForEach-Object { $script:WhModNames[$_] })
    }
}
function Install-GRWindhawk {
    # Windhawk itself, from winget (Microsoft's package manager, built into Windows 11). Its mods can only be added inside Windhawk.
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { return 'winget not found' }
    $out = & winget.exe install --id RamenSoftware.Windhawk -e --silent --accept-source-agreements --accept-package-agreements 2>&1 | Out-String
    Write-GRLog "WINDHAWK install: $(($out -split "`n" | Where-Object { $_.Trim() } | Select-Object -Last 2) -join ' / ')" | Out-Null
    if ((Get-GRWindhawkStatus).Installed) { 'ok' } else { 'failed' }
}
function Set-GRWindhawkMods {
    $out = foreach ($id in $script:WhMods.Keys) {
        $k = "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$id"
        if (-not (Test-Path $k)) { "${id}: not installed"; continue }
        if ($id -eq 'windows-11-file-explorer-styler') {
            $current = Get-GRExplorerGlass
            if ($current.Disabled -or $current.theme -ne $script:ExplorerStyle -or
                $current.backgroundTranslucentEffect -ne 'acrylicblur' -or $current.backgroundTranslucentEffectRegion) {
                Set-GRExplorerGlass
            }
            "${id}: $script:ExplorerStyle (full-window blur)"
            continue
        }
        # All themes share the same glass. Leave matching mods and their extra custom settings untouched.
        $existing = Get-ItemProperty (Join-Path $k Settings) -ErrorAction SilentlyContinue
        if ($id -eq 'taskbar-dock-animation' -and -not (Get-ItemProperty $k).Disabled -and
            $existing.MaxScale -eq 115 -and $existing.DisableVerticalBounce -eq 1 -and $existing.DisableBounce -eq 1) {
            "${id}: on"
            continue
        }
        if (-not (Get-ItemProperty $k).Disabled -and $script:WhMods[$id] -and $existing.theme -eq $script:WhMods[$id] -and
            ($id -ne 'windows-11-taskbar-styler' -or ($existing.'controlStyles[0].styles[0]' -like '*WindhawkBlur*' -and
            $existing.'controlStyles[1].styles[0]' -like '*WindhawkBlur*'))) {
            "$($id): $($existing.theme)"
            continue
        }
        if ((Get-ItemProperty $k -ErrorAction SilentlyContinue).Disabled) { Set-ItemProperty $k Disabled 0 -Type DWord }
        if ($script:WhMods[$id]) {
            $sk = Join-Path $k 'Settings'; if (-not (Test-Path $sk)) { New-Item $sk -Force | Out-Null }
            Set-ItemProperty $sk theme $script:WhMods[$id] -Type String
            "${id}: $($script:WhMods[$id])"
        } else { "${id}: on" }
        if ($id -eq 'windows-11-taskbar-styler') {
            # the ^ hidden-icons pop-up and right-click menus: same frosted glass as the rest (the theme leaves them solid)
            $sk = Join-Path $k 'Settings'; $glass = 'Background:=<WindhawkBlur BlurAmount="18" TintColor="#25323232"/>'
            $cs = @(
                @('Border#OverflowFlyoutBackgroundBorder', @($glass, 'BorderThickness=0,0,0,0', 'CornerRadius=15', 'Margin=-2,-2,-2,-2')),
                @('MenuFlyoutPresenter > Border', @($glass, 'BorderThickness=0,0,0,0', 'CornerRadius=14', 'Padding=3,4,3,4')))
            for ($c = 0; $c -lt $cs.Count; $c++) {
                Set-ItemProperty $sk "controlStyles[$c].target" $cs[$c][0] -Type String
                for ($j = 0; $j -lt $cs[$c][1].Count; $j++) { Set-ItemProperty $sk "controlStyles[$c].styles[$j]" $cs[$c][1][$j] -Type String }
            }
        }
        if ($id -eq 'taskbar-dock-animation') {
            # keep the hover zoom inside the taskbar: grow from the middle, a little less, no idle bounce (was cut off at the top)
            $sk = Join-Path $k 'Settings'; if (-not (Test-Path $sk)) { New-Item $sk -Force | Out-Null }
            Set-ItemProperty $sk MaxScale 115 -Type DWord
            Set-ItemProperty $sk DisableVerticalBounce 1 -Type DWord
            Set-ItemProperty $sk DisableBounce 1 -Type DWord
        }
    }
    $out -join ', '
}

# ---------------------------------------------------------------- recycle bin
function Set-GRRecycleIcons([string]$Empty, [string]$Full) {
    if (-not (Test-Path $script:RecycleKey)) { New-Item $script:RecycleKey -Force | Out-Null }
    Set-ItemProperty $script:RecycleKey empty $Empty
    Set-ItemProperty $script:RecycleKey full $Full
    $hasItems = (New-Object -ComObject Shell.Application).Namespace(10).Items().Count -gt 0
    Set-ItemProperty $script:RecycleKey '(default)' $(if ($hasItems) { $Full } else { $Empty })
}

# ---------------------------------------------------------------- folder icon colors (Explorer only)
function Set-GRFolderPalette([string]$Palette) {
    # The same bounded discovery, category mapping and undo logic as the organizer, even on a new PC.
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Organize.psm1') -DisableNameChecking
    Set-GRThemeFolderIcons $Palette
}

function Set-GRExplorerLook([string]$Name = (Get-GRCurrentTheme), [switch]$Restore) {
    $ErrorActionPreference = 'Stop'
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Organize.psm1') -DisableNameChecking
    $palette = if ($Restore) { 'Default' } elseif ($Name -eq 'Windows default') { 'Standard' }
               elseif ($script:Themes[$Name]) { $script:Themes[$Name].Palette } else { throw 'Unknown palette.' }
    Set-GRProgress 0 3 'Folder colors'
    $folders = Set-GRFolderPalette $palette
    Set-GRProgress 1 3 'File icons'
    $files = if ($Restore) { Restore-GRFileIcons } else { Set-GRFileIcons -Name $Name }
    Set-GRProgress 2 3 'Explorer order'
    $views = Set-GRExplorerOrder -Restore:$Restore
    if ($folders -or $views) { Update-GRShellIcons }
    Set-GRProgress 3 3 'Finished'
    $msg = "Folders updated $folders   |   File types $files   |   Explorer views $views"
    Write-GRLog "EXPLORER restore=$Restore $msg" | Out-Null
    $msg
}

# ---------------------------------------------------------------- Windows Terminal colors
function Set-GRTerminalScheme($Scheme, [switch]$Restore) {
    if (-not [IO.File]::Exists($script:TerminalSettings)) { return 'Windows Terminal settings not found' }
    $raw = [IO.File]::ReadAllText($script:TerminalSettings)
    try { $j = $raw | ConvertFrom-Json -ErrorAction Stop } catch { return 'Terminal settings contain comments or invalid JSON, skipped' }
    if ($j.profiles -isnot [pscustomobject]) { return 'Terminal profiles unavailable, skipped' }
    $names = @($script:Themes.Values | ForEach-Object { $_.Term.name })
    $schemes = @($j.schemes | Where-Object { $_ -and $_.name -notin $names })
    $defaults = $j.profiles.defaults
    if ($Restore) {
        # Merge only our colors. Do not overwrite profiles or preferences edited since the first backup.
        $backup = Join-Path $script:ThemeDir 'backup_terminal_settings.json'
        if (-not [IO.File]::Exists($backup)) { return 'no Terminal backup' }
        try { $prior = [IO.File]::ReadAllText($backup) | ConvertFrom-Json -ErrorAction Stop } catch { return 'Terminal backup could not be read, skipped' }
        if ($prior.profiles -isnot [pscustomobject]) { return 'Terminal backup unavailable, skipped' }
        if ($defaults.colorScheme -in $names) {
            if ($prior.profiles.defaults.PSObject.Properties['colorScheme']) { $defaults.colorScheme = $prior.profiles.defaults.colorScheme }
            else { $defaults.PSObject.Properties.Remove('colorScheme') }
        }
        if ($j.PSObject.Properties['schemes']) {
            $schemes += @($prior.schemes | Where-Object { $_ -and $_.name -in $names })
            if (-not $schemes.Count -and -not $prior.PSObject.Properties['schemes']) { $j.PSObject.Properties.Remove('schemes') }
            else { $j.schemes = $schemes }
        }
    } else {
        foreach ($k in $script:Themes.Keys) { $schemes += [pscustomobject]$script:Themes[$k].Term }
        $j | Add-Member -NotePropertyName schemes -NotePropertyValue $schemes -Force
        if (-not $defaults) {
            $defaults = [pscustomobject]@{}
            $j.profiles | Add-Member -NotePropertyName defaults -NotePropertyValue $defaults -Force
        }
        $defaults | Add-Member -NotePropertyName colorScheme -NotePropertyValue $Scheme -Force
    }
    $updated = $j | ConvertTo-Json -Depth 50
    if ($raw -cne $updated) {
        $temp = "$script:TerminalSettings.$([guid]::NewGuid().ToString('N')).tmp"
        try {
            [IO.File]::WriteAllText($temp, $updated, [Text.UTF8Encoding]::new($false))
            [IO.File]::Replace($temp, $script:TerminalSettings, [NullString]::Value)
        } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    }
    'ok'
}

# ---------------------------------------------------------------- live memory / storage readout (every theme)
$script:ReadoutTask = 'GameReady terminal readout'
function Set-GRLiveReadout([bool]$On) {
    # On: registers terminal-live.ps1 to run as the signed-in user (not admin) at every sign-in, and starts it now.
    # Off: removes the task; a running readout notices the theme changed and closes itself within a few seconds.
    if (-not $On) { Unregister-ScheduledTask -TaskName $script:ReadoutTask -Confirm:$false -ErrorAction SilentlyContinue; return 'off' }
    try {
        $script = Join-Path $PSScriptRoot 'terminal-live.ps1'
        $user = (Get-CimInstance Win32_ComputerSystem).UserName
        # conhost --headless: no console window at all (with Windows Terminal as default, -WindowStyle Hidden still shows one)
        $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        # Normal priority prevents a busy sign-in queue from starving the first frame.
        $settings = New-ScheduledTaskSettingsSet -Priority 5 -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $script:ReadoutTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        # Restart only our task, never another shell whose command line mentions the script.
        if ((Get-ScheduledTask -TaskName $script:ReadoutTask).State -eq 'Running') {
            Stop-ScheduledTask -TaskName $script:ReadoutTask -ErrorAction Stop
            for ($i = 0; $i -lt 40 -and (Get-ScheduledTask -TaskName $script:ReadoutTask).State -eq 'Running'; $i++) {
                Start-Sleep -Milliseconds 50
            }
        }
        # Older conhost tasks can leave their PowerShell child alive holding the readout mutex.
        # Only retire the exact script in this interactive session, never another user's shell.
        $session = [Diagnostics.Process]::GetCurrentProcess().SessionId
        $pattern = '(?i)\s-File\s+"?' + [regex]::Escape($script) + '"?\s*$'
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe' AND SessionId=$session" |
            Where-Object { $_.CommandLine -match $pattern } | ForEach-Object {
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            }
        Start-ScheduledTask -TaskName $script:ReadoutTask
        'on'
    } catch { "error: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- backup / apply / restore
function Save-GRThemeBackup {
    if (Test-Path $script:BackupFile) {
        # Older builds could save an empty display list after a COM failure.
        $prior = Get-Content -LiteralPath $script:BackupFile -Raw | ConvertFrom-Json -ErrorAction Stop
        if ($prior -and $prior.PSObject.Properties['Screens'] -and -not $prior.Screens) {
            $prior.Screens = @(Get-GRScreens | ForEach-Object { @{ Id = $_.Id; Wallpaper = $_.Wallpaper } })
            $prior | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:BackupFile -Encoding UTF8
        }
        return
    }
    $g = { param($k, $v) (Get-ItemProperty $k -ErrorAction SilentlyContinue).$v }
    $palette = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' AccentPalette
    $b = [ordered]@{
        Screens = @(Get-GRScreens | ForEach-Object { @{ Id = $_.Id; Wallpaper = $_.Wallpaper } })
        AccentPalette = if ($palette) { [Convert]::ToBase64String([byte[]]$palette) } else { $null }
        AccentColorMenu = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' AccentColorMenu
        StartColorMenu = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' StartColorMenu
        AccentColor = & $g 'HKCU:\Software\Microsoft\Windows\DWM' AccentColor
        ColorizationColor = & $g 'HKCU:\Software\Microsoft\Windows\DWM' ColorizationColor
        DwmPrevalence = & $g 'HKCU:\Software\Microsoft\Windows\DWM' ColorPrevalence
        Prevalence = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' ColorPrevalence
        AutoColorization = & $g 'HKCU:\Control Panel\Desktop' AutoColorization
        TaskbarAl = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarAl
        ShowTaskViewButton = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' ShowTaskViewButton
        TaskbarDa = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarDa
        SearchboxTaskbarMode = & $g 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' SearchboxTaskbarMode
        RecycleDefault = & $g $script:RecycleKey '(default)'; RecycleEmpty = & $g $script:RecycleKey empty; RecycleFull = & $g $script:RecycleKey full
        WindhawkTheme = & $g (Join-Path $script:WhKey 'Settings') theme
    }
    if (Test-Path $script:TerminalSettings) { Copy-Item $script:TerminalSettings (Join-Path $script:ThemeDir 'backup_terminal_settings.json') -Force }
    $b | ConvertTo-Json -Depth 5 | Set-Content $script:BackupFile -Encoding UTF8
}

function Set-GRTheme {
    param([string]$Name)
    $steps = 9; $i = 0
    if ($Name -eq 'Windows default') { return Restore-GRTheme }
    $T = $script:Themes[$Name]; if (-not $T) { throw "Unknown theme: $Name" }
    Save-GRThemeBackup
    $td = Join-Path $script:ThemeDir $Name
    $sw = [Diagnostics.Stopwatch]::StartNew(); $times = New-Object System.Collections.Generic.List[string]; $st = @{ Last = 'start' }
    $prog = { param($Step, $Total, $Text)   # progress for the window, plus how long the previous step took (for the log)
        $times.Add(('{0} {1:N1}s' -f $st.Last, $sw.Elapsed.TotalSeconds)); $st.Last = $Text; $sw.Restart()
        Set-GRProgress $Step $Total $Text }
    & $prog ($i++) $steps 'Wallpaper';            Set-GRThemeWallpapers $Name
    & $prog ($i++) $steps 'Accent color';         Set-GRAccent $T.Accent
    & $prog ($i++) $steps 'Taskbar';              Set-GRTaskbar $T
    & $prog ($i++) $steps 'Windhawk mods';        $ex = Set-GRWindhawkMods
    & $prog ($i++) $steps 'Recycle Bin';          Set-GRRecycleIcons (Join-Path $td 'recycle_empty.ico') (Join-Path $td 'recycle_full.ico')
    & $prog ($i++) $steps 'Icons and A-Z order';  $nf = Set-GRExplorerLook -Name $Name
    & $prog ($i++) $steps 'Windows Terminal';     $tr = Set-GRTerminalScheme $T.Term.name
    @{ Name = $Name; Palette = $T.Palette; Align = $T.Align; Accent = $T.Accent; When = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content $script:CurrentFile -Encoding UTF8
    try { Set-GRShortcut } catch { Write-GRLog "SHORTCUT $($_.Exception.Message)" | Out-Null }
    & $prog ($i++) $steps 'Live readout';         $ro = Set-GRLiveReadout $true
    & $prog ($i++) $steps 'Restarting Explorer, Start and notifications';  Invoke-GRExplorerRefresh -Align $T.Align
    & $prog $steps $steps 'Finished'
    Write-GRLog "THEME applied: $Name (folders recolored: $nf, terminal: $tr, windhawk: $ex, live readout: $ro)" | Out-Null
    Write-GRLog "THEME timing: $(($times | Select-Object -Skip 1) -join ', ')" | Out-Null
    $Name
}

function Restore-GRTheme {
    if (-not (Test-Path $script:BackupFile)) { return 'nothing to restore' }
    $b = Get-Content $script:BackupFile -Raw | ConvertFrom-Json
    Set-GRProgress 0 5 'Wallpaper'
    foreach ($s in $b.Screens) { if ($s.Wallpaper) { try { [GRWall]::Set($s.Id, $s.Wallpaper) } catch { } } else { try { [GRWall]::Set($s.Id, '') } catch { } } }
    Set-GRProgress 1 5 'Colors and taskbar'
    $put = { param($k, $n, $v, $t) if ($null -eq $v -or "$v" -eq '') { Remove-ItemProperty $k $n -ErrorAction SilentlyContinue } else { if (-not (Test-Path $k)) { New-Item $k -Force | Out-Null }; Set-ItemProperty $k $n $v -Type $t } }
    $ak = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    if ($b.AccentPalette) { Set-ItemProperty $ak AccentPalette ([Convert]::FromBase64String($b.AccentPalette)) -Type Binary }
    elseif ($b.PSObject.Properties['AccentPalette']) { Remove-ItemProperty $ak AccentPalette -ErrorAction SilentlyContinue }
    & $put $ak AccentColorMenu $b.AccentColorMenu DWord; & $put $ak StartColorMenu $b.StartColorMenu DWord
    & $put 'HKCU:\Software\Microsoft\Windows\DWM' AccentColor $b.AccentColor DWord
    & $put 'HKCU:\Software\Microsoft\Windows\DWM' ColorizationColor $b.ColorizationColor DWord
    & $put 'HKCU:\Software\Microsoft\Windows\DWM' ColorPrevalence $b.DwmPrevalence DWord
    & $put 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' ColorPrevalence $b.Prevalence DWord
    & $put 'HKCU:\Control Panel\Desktop' AutoColorization $b.AutoColorization DWord
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    & $put $adv TaskbarAl $b.TaskbarAl DWord; & $put $adv ShowTaskViewButton $b.ShowTaskViewButton DWord
    try { & $put $adv TaskbarDa $b.TaskbarDa DWord } catch { }
    & $put 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' SearchboxTaskbarMode $b.SearchboxTaskbarMode DWord
    if (Test-GRTaskbarStyler) { & $put (Join-Path $script:WhKey 'Settings') theme $b.WindhawkTheme String }
    Set-GRExplorerGlass -Restore
    Set-GRProgress 2 5 'Recycle Bin'
    if ($b.RecycleEmpty -or $b.RecycleFull) { & $put $script:RecycleKey empty $b.RecycleEmpty String; & $put $script:RecycleKey full $b.RecycleFull String; & $put $script:RecycleKey '(default)' $b.RecycleDefault String }
    else { Remove-Item $script:RecycleKey -Recurse -Force -ErrorAction SilentlyContinue }
    Set-GRProgress 3 5 'Folder colors'
    Set-GRExplorerLook -Restore | Out-Null
    Set-GRTerminalScheme -Restore | Out-Null
    Remove-Item $script:CurrentFile -ErrorAction SilentlyContinue
    try { Set-GRShortcut } catch { Write-GRLog "SHORTCUT $($_.Exception.Message)" | Out-Null }
    Set-GRLiveReadout $false | Out-Null
    Set-GRProgress 4 5 'Restarting Explorer, Start and notifications'
    Invoke-GRExplorerRefresh -Align 'Left'
    Set-GRProgress 5 5 'Finished'
    Write-GRLog 'THEME restored: Windows default (your original settings)' | Out-Null
    'Windows default'
}

# ---------------------------------------------------------------- Explorer refresh (runs as you, not as admin)
function Invoke-GRExplorerRefresh([string]$Align = 'Left') {
    # Tells apps the colors changed, then lays out the desktop and restarts Explorer through a task that runs as the
    # signed-in user (an Explorer started from this admin window would itself run as admin).
    if (-not ('GRBroadcast' -as [type])) {
        Add-Type -Namespace '' -Name GRBroadcast -MemberDefinition '[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, string l, uint f, uint t, out UIntPtr r);'
    }
    $r = [UIntPtr]::Zero
    foreach ($l in 'ImmersiveColorSet', 'WindowsThemeElement', 'TraySettings') { [GRBroadcast]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, $l, 2, 3000, [ref]$r) | Out-Null }
    $script = Join-Path $PSScriptRoot 'theme-finish.ps1'
    $user = (Get-CimInstance Win32_ComputerSystem).UserName
    $tn = 'GameReady theme finish'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Align $Align"
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $tn -Action $action -Principal $principal -Force | Out-Null
    Start-ScheduledTask -TaskName $tn
    for ($k = 0; $k -lt 60; $k++) { Start-Sleep -Milliseconds 500; if ((Get-ScheduledTask -TaskName $tn).State -ne 'Running' -and $k -gt 2) { break } }
}

Export-ModuleMember -Function *-GR*
