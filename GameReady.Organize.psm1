# PC Tuner organizer. Preview reads only. Confirmed moves and folder colors are journaled separately from theme changes.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Icons.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Desktop.psm1') -DisableNameChecking

$script:JournalDir = Join-Path $PSScriptRoot 'OrganizeJournal'
$script:ThemeIconBackup = Join-Path $PSScriptRoot 'Themes\backup_folder_icons.json'
$script:Profile = $env:USERPROFILE
$script:PublicDesktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
function Get-GRUserFolder([string]$Id, [string]$Fallback) {
    # Use Windows' actual paths, including OneDrive and folders relocated to another drive.
    if ($Id -eq 'Downloads') {
        $p = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders', '{374DE290-123F-4565-9164-39C4925E467B}', '')
    } else { $p = [Environment]::GetFolderPath($Id, 'DoNotVerify') }
    if ($p -and [IO.Path]::IsPathRooted($p)) { return [IO.Path]::GetFullPath($p) }
    Join-Path $script:Profile $Fallback
}
$script:Desktop = Get-GRUserFolder DesktopDirectory Desktop
$script:Downloads = Get-GRUserFolder Downloads Downloads
$script:Documents = Get-GRUserFolder MyDocuments Documents
$script:Pictures = Get-GRUserFolder MyPictures Pictures
$script:Videos = Get-GRUserFolder MyVideos Videos
$script:Music = Get-GRUserFolder MyMusic Music

function Test-GRUnavailable($Item) {
    # Cloud sync uses reparse points for local items too. Avoid recalls, links and junctions.
    if (-not $Item -or ($Item.Attributes -band 0x441000)) { return $true } # Offline, RecallOnOpen, RecallOnDataAccess
    if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        if ($Item.LinkType) { return $true }
        foreach ($root in $env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial) {
            if ($root -and $Item.FullName.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) { return $false }
        }
        return $true
    }
    $false
}

# Shared by manual organizing and the optional Downloads watcher.
$script:FileTypes = @{}
foreach ($group in @(
    'Documents:pdf doc docx xls xlsx xlsm ppt pptx txt rtf odt ods odp csv tsv md epub pages numbers'
    'Pictures:jpg jpeg jfif png heic heif avif raf gif bmp tif tiff webp svg raw cr2 cr3 nef dng arw orf rw2'
    'Videos:mp4 mov mkv avi m4v webm wmv mpg mpeg mts m2ts flv 3gp'
    'Music:mp3 wav flac aac ogg opus m4a wma aif aiff mid midi'
    'Installers:exe msi msix msixbundle appx appxbundle msu cab iso'
    'Mobile Devices:ipa apk aab apks xapk deb'
    'Archives:zip 7z rar tar gz bz2 xz tgz zst'
    'Dev:bat cmd ps1 py js ts sh'
)) {
    $category,$types = $group.Split(':')
    foreach ($extension in $types.Split(' ')) { $script:FileTypes[".$extension"] = $category }
}
function Get-GRFileCategory([string]$Extension) {
    if ($script:FileTypes[$Extension]) { return $script:FileTypes[$Extension] }
    'Other'
}
function Get-GRDownloadTypes {
    $script:FileTypes.Clone()
}

function New-GRPlanRow($Action, $Source, $Dest, $Category, $Why, [bool]$Default = $true) {
    [pscustomobject]@{ Action = $Action; Source = $Source; Dest = $Dest; Category = $Category; Why = $Why; Default = $Default }
}

# ---------------------------------------------------------------- desktop
function Get-GRShortcutInfo([string]$Path) {
    $sh = New-Object -ComObject WScript.Shell
    if ($Path -like '*.url') {
        $url = ((Get-Content -LiteralPath $Path -ErrorAction SilentlyContinue) | Where-Object { $_ -like 'URL=*' } | Select-Object -First 1) -replace '^URL=', ''
        return [pscustomobject]@{ Target = $url; Args = ''; Icon = '' }
    }
    $l = $sh.CreateShortcut($Path)
    [pscustomobject]@{ Target = $l.TargetPath; Args = $l.Arguments; Icon = $l.IconLocation }
}

$script:AIName = '^(Claude|ChatGPT|Gemini|Microsoft Copilot|Copilot|Codex|Perplexity|LM Studio|Ollama|Grok|Cline)\b'

function Get-GRDesktopCategory([System.IO.FileSystemInfo]$Item) {
    # Returns @(category folder, subfolder or '', reason) - or $null to leave the item where it is.
    $n = $Item.Name; $ext = $Item.Extension.ToLower()
    if ($n -in 'GameReady.lnk', 'RigPrime.lnk', 'PC Tuner.lnk', 'desktop.ini') { return $null }
    if ($Item.PSIsContainer) {
        return $null   # your other folders (mods, photos) stay where they are; they only get an icon
    }
    if ($ext -in '.lnk', '.url') {
        $s = Get-GRShortcutInfo $Item.FullName
        $t = [string]$s.Target
        $iconFile = ($s.Icon -split ',')[0]
        if ($t -and $t -notmatch '^\w+://' -and -not (Test-Path -LiteralPath $t)) { return @('BROKEN', '', "Shortcut target no longer exists: $t") }
        if (-not $t -and $iconFile -and -not (Test-Path -LiteralPath $iconFile) -and $iconFile -match 'Play Games') { return @('BROKEN', '', 'Google Play Games shortcut - Play Games is uninstalled') }
        if ($n -match $script:AIName -or $t -match '\\(Claude|ChatGPT|Codex|Copilot|LM Studio|Ollama app|Perplexity)\.exe$') { return @('AI', '', 'AI app') }
        if ($n -match '3DMark') { return @('PC Tools', '', 'Benchmark') }
        if ($t -match '^steam://rungameid') { return @('Games', '', 'Steam game') }
        if ($n -match 'Witcher|Sea of Thieves|Battlefield|Clash of Clans|Destiny|Minecraft' -or $t -match '^[A-Z]:\\(Battlefield|The Witcher)') { return @('Games', '', 'Game') }
        if ($t -match '\\(steam|EALauncher|EpicGamesLauncher|GalaxyClient|UbisoftConnect|RSI Launcher)\.exe$') { return @('Launchers', '', 'Game launcher') }
        if ($t -match 'MSIAfterburner|ThrottleStop|LegionSpace|NVIDIA App|lghub|RTSS') { return @('PC Tools', '', 'Tuning / hardware tool') }
        if ($t -match '\\Code\.exe$|git-bash|GitHubDesktop|UnrealEditor|FModel|python') { return @('Dev', '', 'Development / modding tool') }
        if (-not $t) { return @('Games', '', 'Store app shortcut') }
        return @('Apps', '', 'App')
    }
    $cat = Get-GRFileCategory $ext
    if ($cat -eq 'Documents') {
        if ($n -match '^certificate|Certificate_of') { return @('Documents', 'Certificates', 'Certificate') }
        if ($n -match '^Military\b') { return @('Documents', 'Military', 'Military document') }
        return @('Documents', 'Personal', 'Document')
    }
    if ($cat -eq 'Pictures' -and $n -match '^DSCF') { return @('FujiPhotos', '', 'Fuji camera photo') }
    @($cat, '', "Loose $ext file on Desktop")
}

function Get-GRInternalDest([string]$Category, [string]$Sub) {
    switch ($Category) {
        'Documents'  { if ($Sub) { Join-Path $script:Documents $Sub } else { $script:Documents } }
        'FujiPhotos' { Join-Path $script:Pictures 'FujiPhotos' }
        'Pictures'   { $script:Pictures }
        'Videos'     { $script:Videos }
        'Music'      { $script:Music }
        'Installers' { Join-Path $script:Downloads 'Installers' }
        'Archives'   { Join-Path $script:Downloads 'Archives' }
        'Mobile Devices' { Join-Path $script:Downloads 'Mobile Devices' }
        'Dev'        { Join-Path $script:Documents 'Scripts' }
        default      { $script:Documents }
    }
}

function Get-GRLooseFiles([string]$Root) {
    $dir = Get-Item -LiteralPath $Root -Force -ErrorAction SilentlyContinue
    if ((Test-GRUnavailable $dir) -or $dir.FullName -eq $PSScriptRoot) { return }
    foreach ($f in Get-ChildItem -LiteralPath $Root -File -ErrorAction SilentlyContinue) {
        if ($f.Name -match '^(desktop\.ini|thumbs\.db|~\$.*)$|\.(crdownload|part|partial|tmp|download)$' -or ($f.Attributes -band [IO.FileAttributes]::System)) { continue }
        if (-not (Test-GRUnavailable $f)) { $f }
    }
}

function Get-GRDesktopPlan {
    foreach ($it in Get-GRLooseFiles $script:Desktop) {
        try { $c = Get-GRDesktopCategory $it } catch { continue }
        if (-not $c) { continue }
        if ($c[0] -eq 'BROKEN') { New-GRPlanRow 'Delete' $it.FullName '' 'Broken shortcut' $c[2] $false; continue }
        if ($it.Extension -in '.lnk', '.url') { continue }
        $dest = Get-GRInternalDest $c[0] $c[1]
        if ($dest -ne $it.DirectoryName) { New-GRPlanRow 'Move' $it.FullName $dest $c[0] $c[2] ($c[0] -ne 'Dev') }
    }
}

function Get-GRDesktopGroup([string]$Name) {
    # Which group a desktop icon belongs to when the Desktop is arranged.
    $leaf = Split-Path $Name -Leaf
    if ($Name -notmatch '\\' -or $leaf -in 'GameReady.lnk', 'RigPrime.lnk', 'PC Tuner.lnk', 'Downloads.lnk') { return 'System' }   # Recycle Bin, This PC, ...
    if (-not (Test-Path -LiteralPath $Name) -or (Get-Item -LiteralPath $Name -Force).PSIsContainer) { return 'Other' }
    $c = Get-GRDesktopCategory (Get-Item -LiteralPath $Name -Force)
    if ($c -and $c[0] -in 'Launchers', 'Games', 'PC Tools', 'Apps', 'AI', 'Dev') { return $c[0] }
    'Other'
}

if (-not ('GRAppLink' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Runtime.InteropServices.ComTypes;
public static class GRAppLink {
    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellLinkW {
        void GetPath(IntPtr a, int b, IntPtr c, int d); void GetIDList(out IntPtr p); void SetIDList(IntPtr p);
        void GetDescription(IntPtr a, int b); void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string s);
    }
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class ShellLink { }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHParseDisplayName(string name, IntPtr bc, out IntPtr pidl, uint sfgaoIn, out uint sfgaoOut);
    [DllImport("ole32.dll")] static extern void CoTaskMemFree(IntPtr p);
    // A real shortcut to a Start-menu app (Store apps too): it opens the app and shows the app's own icon.
    public static void Create(string appId, string lnkPath) {
        IntPtr pidl; uint o; int hr = SHParseDisplayName(@"shell:AppsFolder\" + appId, IntPtr.Zero, out pidl, 0, out o);
        if (hr != 0) Marshal.ThrowExceptionForHR(hr);
        try { IShellLinkW l = (IShellLinkW)new ShellLink(); l.SetIDList(pidl); ((IPersistFile)l).Save(lnkPath, true); }
        finally { CoTaskMemFree(pidl); }
    }
}
'@
}

function Add-GRAIShortcuts {
    # Puts a shortcut for each installed AI app (Claude, ChatGPT, Copilot, Gemini...) on the Desktop, once.
    # A name that was added before is never added again, so deleting one from the Desktop sticks.
    $desk = [Environment]::GetFolderPath('Desktop'); $pub = [Environment]::GetFolderPath('CommonDesktopDirectory')
    $doneFile = Join-Path $PSScriptRoot 'Themes\ai_shortcuts_added.txt'
    $done = @(if (Test-Path $doneFile) { Get-Content $doneFile })
    # earlier versions made Store-app shortcuts through explorer.exe, which shows a plain yellow folder - remake those
    $sh = New-Object -ComObject WScript.Shell
    foreach ($l in @(Get-ChildItem $desk -Filter *.lnk -ErrorAction SilentlyContinue)) {
        $sc = $sh.CreateShortcut($l.FullName)
        if ($sc.TargetPath -like '*\explorer.exe' -and $sc.Arguments -like 'shell:AppsFolder\*') {
            try { [GRAppLink]::Create($sc.Arguments.Substring(17), $l.FullName); Write-GRLog "DESKTOP fixed icon: $($l.BaseName)" | Out-Null } catch { }
        }
    }
    $have = @(Get-ChildItem $desk, $pub -Filter *.lnk -ErrorAction SilentlyContinue | ForEach-Object BaseName) + @(Get-ChildItem $desk, $pub -Filter *.url -ErrorAction SilentlyContinue | ForEach-Object BaseName)
    $menus = @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms'))
    $added = 0
    foreach ($a in @(Get-StartApps | Where-Object { $_.Name -match $script:AIName } | Sort-Object Name -Unique)) {
        if ($a.Name -in $have -or $a.Name -in $done) { continue }
        $safe = ($a.Name -replace '[\\/:*?"<>|]', ' ').Trim()
        $lnk = Get-ChildItem $menus -Recurse -Filter "$safe.lnk" -ErrorAction SilentlyContinue | Select-Object -First 1
        try {
            if ($lnk) { Copy-Item -LiteralPath $lnk.FullName (Join-Path $desk "$safe.lnk") -ErrorAction Stop }
            else { [GRAppLink]::Create($a.AppID, (Join-Path $desk "$safe.lnk")) }   # Store app
            Add-Content $doneFile $a.Name; $added++
            Write-GRLog "DESKTOP added AI shortcut: $($a.Name)" | Out-Null
        } catch { Write-GRLog "DESKTOP could not add $($a.Name): $($_.Exception.Message)" | Out-Null }
    }
    $added
}

function Repair-GRDesktopAlignment {
    # Migrate the previous Stealth layout once, without touching shortcuts or files on the desktop.
    $path = Join-Path $PSScriptRoot 'Themes\current.json'
    if (-not [IO.File]::Exists($path)) { return }
    $original = [IO.File]::ReadAllText($path)
    $theme = $original | ConvertFrom-Json -ErrorAction Stop
    if ($theme.Name -ne 'Stealth' -or $theme.Align -ne 'Right') { return }
    $count = Set-GRDesktopLayout -GroupOf { param($name) Get-GRDesktopGroup $name } -Align Left
    if ($count -gt 0 -and [IO.File]::ReadAllText($path) -ceq $original) {
        $theme.Align = 'Left'
        $theme | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path -Encoding UTF8
        Write-GRLog "DESKTOP aligned $count icons from the left" | Out-Null
    }
}

function Invoke-GRDesktopArrange {
    # Start on the left even when an older theme saved right alignment.
    # -Style List gives one vertical A-Z list with wider spacing instead.
    param([string]$Align, [ValidateSet('List', 'Groups')][string]$Style = 'Groups')
    if ($Align -notin 'Left', 'Center', 'Right') { $Align = 'Left' }
    try { if (Add-GRAIShortcuts) { Start-Sleep -Milliseconds 800 } } catch { Write-GRLog "DESKTOP AI shortcuts error: $($_.Exception.Message)" | Out-Null }
    for ($try = 0; $try -lt 20; $try++) { try { [void][GRDesk]::Info(); break } catch { Start-Sleep -Milliseconds 500 } }   # Explorer may still be starting
    try { $n = Set-GRDesktopLayout -GroupOf { param($n) Get-GRDesktopGroup $n } -Align $Align -Style $Style; Write-GRLog "DESKTOP arranged: $n icons" | Out-Null; $n }
    catch { Write-GRLog "DESKTOP arrange error: $($_.Exception.Message)" | Out-Null; 0 }
}

# ---------------------------------------------------------------- downloads (loose files only - folders are never moved)
function Get-GRDownloadsPlan {
    if ($script:Downloads -eq $script:Desktop) { return }
    foreach ($f in Get-GRLooseFiles $script:Downloads) {
        $cat = Get-GRFileCategory $f.Extension
        if ($f.Extension -eq '.lua' -or $f.Name -match 'Archmage|Nexus_|UEHelpers|^Character\.zip$') { $cat = 'Mods' }
        New-GRPlanRow 'Move' $f.FullName (Join-Path $script:Downloads $cat) $cat "Loose $($f.Extension) file in Downloads" ($cat -ne 'Dev')
    }
}

function Get-GRLibraryPlan {
    # Never preselect existing library files. Documents and media may be referenced by other applications.
    $seen = @{}
    foreach ($root in $script:Documents, $script:Pictures, $script:Videos) {
        if ($seen[$root] -or $root -in $script:Desktop, $script:Downloads) { continue }
        $seen[$root] = $true
        foreach ($f in Get-GRLooseFiles $root) {
            $cat = Get-GRFileCategory $f.Extension
            if ($root -eq $script:Documents -and $cat -eq 'Documents') {
                $sub = switch -Regex ($f.Extension) {
                    '^\.pdf$' { 'PDF'; break }
                    '^\.(xlsx?|xlsm|csv|tsv|ods|numbers)$' { 'Spreadsheets'; break }
                    '^\.(pptx?|odp)$' { 'Presentations'; break }
                    '^\.(txt|md|rtf)$' { 'Text'; break }
                    '^\.epub$' { 'Books'; break }
                    default { 'Word processing' }
                }
            } elseif ($root -eq $script:Pictures -and $cat -eq 'Pictures') {
                $sub = if ($f.BaseName -match '^(Screen[ _-]?shot|Screen capture|Bildschirmfoto|Snip)') { 'Screenshots' } else { $f.LastWriteTime.ToString('yyyy') }
            } elseif ($root -eq $script:Videos -and $cat -eq 'Videos') {
                $sub = $f.LastWriteTime.ToString('yyyy')
            } else { continue }
            New-GRPlanRow 'Move' $f.FullName (Join-Path $root $sub) $cat "Optional library sort into $sub" $false
        }
    }
}

# ---------------------------------------------------------------- folder colors
$script:NeverTouch = 'Windows', 'Program Files', 'Program Files (x86)', 'ProgramData', 'Users', 'WindowsApps', 'WpSystem', 'XboxGames', 'Recovery',
    'PerfLogs', 'inetpub', 'config', 'AppData', 'OneDrive', 'iCloudDrive', 'System Volume Information', 'Documents and Settings', 'Config.Msi'

function Get-GRLibraryFolders {
    $libs = @{}
    $libs[$script:Desktop] = 'Desktop'
    $libs[$script:Documents] = 'Documents'
    $libs[$script:Downloads] = 'Downloads'
    $libs[$script:Pictures] = 'Photos'
    $libs[$script:Videos] = 'Videos'
    $libs[$script:Music] = 'Music'
    $libs
}

function Get-GRFolderCategory([string]$Path) {
    $known = (Get-GRLibraryFolders)[$Path]
    if ($known) { return $known }
    $n = [IO.Path]::GetFileName($Path)
    switch -Regex ($n) {
        '^(My Games|Zomboid|.*save-backups|.*Saves?)$' { return 'Saves' }
        '^(Games|SteamLibrary|DuneAwakening|Battlefield|Helldivers|STAR WARS|The Witcher 3|Saved Games|Spiele)' { return 'Games' }
        '^(Launchers?|Steam|Epic Games|Ubisoft|GOG Galaxy)$' { return 'Launchers' }
        '^(PC Tools|Tools|Utilities|GPU[ -]Tuning|3DMark|ThrottleStop|Drivers|Treiber)$' { return 'PC Tools' }
        '^(Apps|Applications|MAXON|Zoom)$' { return 'Apps' }
        '^(\.claude|\.cline|\.codex|\.copilot|AI|ChatGPT|Claude|Cline|Copilot|Codex|Ollama)$' { return 'AI' }
        '^(\.vscode|\.vscode-shared|\.android|Dev|Development|Projects?|Repos|Source|Scripts?|GitHub|Code|DLCBuild|Unreal Projects|PowerShell|WindowsPowerShell|platform-tools.*)$' { return 'Dev' }
        '(?i)\bmods?\b|modding|witcher3coop|Archmage|Character' { return 'Mods' }
        '^(Documents|Dokumente|Personal|PDF|Spreadsheets|Presentations|Text|Word processing|Books|Work|Office|School)$' { return 'Documents' }
        '^Military$' { return 'Military' }
        '^Certificates$' { return 'Certificates' }
        '^(Pictures|Bilder|Photos|Fotos|Images|FujiPhotos|ansel|Screenshots|Wallpapers|Camera Roll|Saved Pictures|iCloud Photos)$' { return 'Photos' }
        '^(Videos|Movies|Films|Captures|Recordings|Clips)$' { return 'Videos' }
        '^(Music|Musik|Audio|Sounds|Songs|Podcasts)$' { return 'Music' }
        '^Downloads?$' { return 'Downloads' }
        '^(Installers?|Setups?|Packages)$' { return 'Installers' }
        '^(Archives?|Backups?|Zip)$' { return 'Archives' }
        '^(Mobile Devices|Mobile|Apple|Android|CrossDevice)$' { return 'Mobile' }
    }
    $parent = [IO.Path]::GetDirectoryName($Path)
    if ($parent -eq $script:Pictures) { return 'Photos' }
    if ($parent -eq $script:Videos) { return 'Videos' }
    if ($parent -eq $script:Music) { return 'Music' }
    if ($parent -eq $script:Documents) { return 'Documents' }
    'Other'
}

function Test-GRFolderPath([string]$Path) {
    # Never follow junctions out of a reviewed location, including on an undo or a delayed confirmation.
    $d = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $d -or -not $d.PSIsContainer -or ($d.FullName -eq $d.Root.FullName)) { return $false }
    if ($d.Name -match '^[.$]|^OneDrive( - |$)' -or $d.Name -in $script:NeverTouch -or $d.Name -in 'gamesaves','_coop-fix-backups') { return $false }
    if ($d.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) { return $false }
    if ($d.FullName -eq $PSScriptRoot -or $d.FullName.StartsWith("$PSScriptRoot\", [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if (Test-GRUnavailable $d) { return $false }
    for ($parent = $d.Parent; $parent; $parent = $parent.Parent) {
        if ($parent.Name -in 'Windows','ProgramData','Program Files','Program Files (x86)','AppData','WindowsApps','System Volume Information') { return $false }
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            if (Test-GRUnavailable (Get-Item -LiteralPath $parent.FullName -Force -ErrorAction SilentlyContinue)) { return $false }
        }
    }
    $true
}

function Test-GRManagedIcon([string]$Text) {
    # Older installs used InfoTip. The generated filename, not the install directory's name, identifies our icon.
    if ($Text -notmatch '(?im)^(; PC Tuner icon\b|InfoTip=GameReady:)') { return $false }
    $matched = $false
    foreach ($line in $Text -split '\r?\n') {
        if ($line -match '^\s*(; PC Tuner icon|\[\.ShellClassInfo\]|LocalizedResourceName=.*|InfoTip=GameReady: .*|InfoTip=@%SystemRoot%\\system32\\shell32\.dll,-?\d+|ConfirmFileOp=0|IconIndex=0)?\s*$') { continue }
        # A later hand-edited icon, section or other custom metadata takes precedence.
        if ($line -notmatch '^\s*Icon(File|Resource)\s*=.*\\Icons\\(?:Palettes\\[^\\]+\\)?([^\\]+)\.ico(?:,0)?\s*$' -or $Matches[2] -notin (Get-GRIconCategories)) { return $false }
        $matched = $true
    }
    $matched
}

function Test-GRFolderIconable([string]$Path) {
    if (-not (Test-GRFolderPath $Path)) { return 'protected folder, link or unavailable' }
    $ini = Join-Path $Path 'desktop.ini'
    if (-not [IO.File]::Exists($ini)) { return }
    $file = Get-Item -LiteralPath $ini -Force -ErrorAction SilentlyContinue
    if (-not $file -or $file.Length -gt 64KB -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-GRUnavailable $file)) { return 'unavailable folder settings' }
    try { $old = [IO.File]::ReadAllText($ini) } catch { return 'unreadable folder settings' }
    if (Test-GRManagedIcon $old) { return }
    $known = (Get-GRLibraryFolders).ContainsKey($Path)
    foreach ($line in $old -split '\r?\n') {
        if ($line -match '^\s*(\[\.ShellClassInfo\]|LocalizedResourceName=.*)?\s*$') { continue }
        if ($known -and $line -match '^\s*InfoTip=@%SystemRoot%\\system32\\shell32\.dll,-?\d+\s*$') { continue }
        if ($known -and $line -match '^\s*(Icon(Resource|File)=(%SystemRoot%|%windir%|[a-z]:\\Windows)\\system32\\(shell32|imageres)\.dll(,-?\d+)?|IconIndex=-?\d+)\s*$') { continue }
        return 'existing custom folder settings'
    }
}

function Get-GRColorDriveRoots {
    [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object Name
}

function Get-GRFolderColorPlan([switch]$Theme) {
    # Bounded discovery: known folders, their children, profile and fixed-drive roots. No filesystem walk.
    # Only the explicit Organizer preview can add untouched drive-root folders.
    $libs = Get-GRLibraryFolders
    $seen = @{}
    $roots = @($libs.Keys) + @($script:Profile)
    foreach ($path in $libs.Keys) {
        if (Test-GRFolderIconable $path) { continue }
        $seen[$path] = $true
        New-GRPlanRow 'Icon' $path '' $libs[$path] 'Windows library folder'
    }
    $drives = @(Get-GRColorDriveRoots)
    foreach ($root in ($roots + $drives)) {
        $base = Get-Item -LiteralPath $root -Force -ErrorAction SilentlyContinue
        if (Test-GRUnavailable $base) { continue }
        foreach ($d in Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue) {
            $path = $d.FullName
            if ($seen[$path]) { continue }; $seen[$path] = $true
            if ($Theme -and $root -in $drives -and -not [IO.File]::Exists((Join-Path $path 'desktop.ini'))) { continue }
            if (Test-GRFolderIconable $path) { continue }
            if ($Theme -and $root -in $drives) {
                try { if (-not (Test-GRManagedIcon ([IO.File]::ReadAllText((Join-Path $path 'desktop.ini'))))) { continue } }
                catch { continue }
            }
            $cat = Get-GRFolderCategory $path
            New-GRPlanRow 'Icon' $path '' $cat "Color folder as $cat"
            if ($root -ne $script:Documents -or $cat -in 'AI','Dev','Mods','Games','Saves','Apps','PC Tools' -or $libs.ContainsKey($path)) { continue }
            foreach ($child in Get-ChildItem -LiteralPath $path -Directory -ErrorAction SilentlyContinue) {
                if ($seen[$child.FullName] -or (Test-GRFolderIconable $child.FullName)) { continue }
                $seen[$child.FullName] = $true
                $sub = Get-GRFolderCategory $child.FullName
                if ($sub -eq 'Other') { $sub = $cat }
                New-GRPlanRow 'Icon' $child.FullName '' $sub "Color folder as $sub"
            }
        }
    }
}

function Get-GRActivePalette {
    try {
        $current = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Themes\current.json')) | ConvertFrom-Json
        if ($current.Palette) { return $current.Palette }
        if ($current.Name) { return $current.Name }
    } catch { }
    'Default'
}

function Get-GRIconSnapshot([string]$Folder) {
    $ini = Join-Path $Folder 'desktop.ini'
    $attrs = [IO.File]::GetAttributes($Folder)
    $state = [pscustomobject]@{
        Action = 'Icon'; Path = $Folder; HadReadOnly = [bool]($attrs -band [IO.FileAttributes]::ReadOnly)
        OriginalBytes = $null; IniAttributes = $null
    }
    if ([IO.File]::Exists($ini)) {
        $state.OriginalBytes = [Convert]::ToBase64String([IO.File]::ReadAllBytes($ini))
        $state.IniAttributes = [int][IO.File]::GetAttributes($ini)
    }
    $state
}

function Write-GRIconFile([string]$Path, [byte[]]$Bytes, [IO.FileAttributes]$Attributes) {
    # Swap a complete file in place, rather than truncating an existing desktop.ini.
    $tmp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    $backup = "$tmp.bak"
    try {
        [IO.File]::WriteAllBytes($tmp, $Bytes)
        if ([IO.File]::Exists($Path)) {
            $before = [IO.File]::GetAttributes($Path)
            if ($before -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked desktop.ini' }
            try {
                [IO.File]::SetAttributes($Path, 'Normal')
                [IO.File]::Replace($tmp, $Path, $backup)
            } catch {
                if ([IO.File]::Exists($Path)) { [IO.File]::SetAttributes($Path, $before) }
                throw
            }
        } else { [IO.File]::Move($tmp, $Path) }
        [IO.File]::SetAttributes($Path, $Attributes)
        if ([IO.File]::Exists($backup)) { [IO.File]::Delete($backup) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

function Get-GRFolderIconText([string]$Old, [string]$Icon) {
    $keep = @($Old -split '\r?\n' | Where-Object { $_ -match '^\s*(LocalizedResourceName=|InfoTip=@%SystemRoot%\\)' })
    (@('[.ShellClassInfo]') + $keep + @('; PC Tuner icon', "IconResource=$Icon,0", "IconFile=$Icon", 'IconIndex=0', '')) -join "`r`n"
}

function Test-GRFolderIconCurrent([string]$Folder, [string]$Category, [string]$Palette) {
    # Preview is strictly read-only. Missing artwork or lost shell attributes need a repair.
    $icon = Get-GRIconPath $Category $Palette
    $ini = Join-Path $Folder 'desktop.ini'
    if (-not [IO.File]::Exists($icon) -or -not [IO.File]::Exists($ini)) { return $false }
    try {
        $text = [IO.File]::ReadAllText($ini)
        (([IO.File]::GetAttributes($Folder) -band [IO.FileAttributes]::ReadOnly) -and
            (([IO.File]::GetAttributes($ini) -band 6) -eq 6) -and
            $text -ceq (Get-GRFolderIconText $text $icon))
    } catch { $false }
}

function Set-GRFolderIcon([string]$Folder, [string]$Category, [string]$IconDir) {
    if (Test-GRFolderIconable $Folder) { return }
    if ($Category -notin (Get-GRIconCategories)) { $Category = 'Other' }
    if (-not $IconDir) { $IconDir = Update-GRIconPalette (Get-GRActivePalette) }
    $icon = Join-Path $IconDir "$Category.ico"
    if (-not [IO.File]::Exists($icon)) { throw "Missing $Category icon" }
    $ini = Join-Path $Folder 'desktop.ini'
    $old = if ([IO.File]::Exists($ini)) { [IO.File]::ReadAllText($ini) } else { '' }
    $text = Get-GRFolderIconText $old $icon
    $attrs = [IO.File]::GetAttributes($Folder)
    if ($text -ceq $old -and ($attrs -band [IO.FileAttributes]::ReadOnly) -and ([IO.File]::GetAttributes($ini) -band 6) -eq 6) { return }
    $state = Get-GRIconSnapshot $Folder
    $bytes = [Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($text)
    [IO.File]::SetAttributes($Folder, ($attrs -bor [IO.FileAttributes]::ReadOnly))
    try { Write-GRIconFile $ini $bytes 'Hidden, System' } catch {
        [IO.File]::SetAttributes($Folder, $attrs)
        throw
    }
    $state
}

function Restore-GRFolderIcon($State) {
    if (-not (Test-GRFolderPath $State.Path)) { return $false }
    $ini = Join-Path $State.Path 'desktop.ini'
    if (-not [IO.File]::Exists($ini)) { return $false }
    if ((Test-GRFolderIconable $State.Path) -or -not (Test-GRManagedIcon ([IO.File]::ReadAllText($ini)))) { return $false }
    if ($null -ne $State.OriginalBytes) {
        Write-GRIconFile $ini ([Convert]::FromBase64String($State.OriginalBytes)) $State.IniAttributes
    } elseif ($State.OriginalIni) {
        # Journals from earlier versions contain text only.
        Write-GRIconFile $ini ([Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($State.OriginalIni)) 'Hidden, System'
    } else {
        [IO.File]::SetAttributes($ini, 'Normal')
        [IO.File]::Delete($ini)
    }
    if (-not $State.HadReadOnly) {
        $attrs = [IO.File]::GetAttributes($State.Path)
        [IO.File]::SetAttributes($State.Path, ($attrs -band (-bnot [IO.FileAttributes]::ReadOnly)))
    }
    $true
}

function Set-GRThemeFolderIcons([string]$Palette) {
    $dir = Update-GRIconPalette $Palette
    $original = @{}
    if ([IO.File]::Exists($script:ThemeIconBackup)) {
        $saved = [IO.File]::ReadAllText($script:ThemeIconBackup) | ConvertFrom-Json
        foreach ($s in $saved) { $original[$s.Path] = $s }
    }
    $plan = @(Get-GRFolderColorPlan -Theme)
    $oldCount = $original.Count
    $n = 0
    if ($Palette -ne 'Default') {
        # Save the pre-theme state before the first write. Keep it across theme changes.
        foreach ($row in $plan) {
            $p = $row.Source
            if ($original.ContainsKey($p)) { continue }
            $ini = Join-Path $p 'desktop.ini'
            try {
                if ([IO.File]::Exists($ini) -and (Test-GRManagedIcon ([IO.File]::ReadAllText($ini)))) { continue }
                $original[$p] = Get-GRIconSnapshot $p
            } catch { $row.Default = $false }
        }
        if ($original.Count -ne $oldCount) {
            $json = ConvertTo-Json -InputObject @($original.Values) -Depth 4
            Write-GRIconFile $script:ThemeIconBackup ([Text.Encoding]::UTF8.GetBytes($json)) 'Normal'
        }
    }
    foreach ($row in $plan) {
        if (-not $row.Default) { continue }
        $p = $row.Source
        try {
            if ($Palette -eq 'Default') {
                if ($original.ContainsKey($p)) { continue }
                $ini = Join-Path $p 'desktop.ini'
                if (-not [IO.File]::Exists($ini) -or -not (Test-GRManagedIcon ([IO.File]::ReadAllText($ini)))) { continue }
            }
            if (Set-GRFolderIcon $p $row.Category $dir) { $n++ }
        } catch { Write-GRLog "THEME folder skipped: $p ($($_.Exception.Message))" | Out-Null }
    }
    if ($Palette -eq 'Default' -and [IO.File]::Exists($script:ThemeIconBackup)) {
        foreach ($p in @($original.Keys)) {
            try {
                if (-not [IO.Directory]::Exists($p)) { continue }
                if (-not (Test-GRFolderPath $p)) { continue }
                if (Test-GRFolderIconable $p) { continue }
                if (Restore-GRFolderIcon $original[$p]) { $n++ }
                $original.Remove($p)
            } catch { Write-GRLog "THEME folder restore skipped: $p ($($_.Exception.Message))" | Out-Null }
        }
        if ($original.Count) {
            $json = ConvertTo-Json -InputObject @($original.Values) -Depth 4
            Write-GRIconFile $script:ThemeIconBackup ([Text.Encoding]::UTF8.GetBytes($json)) 'Normal'
        } else { [IO.File]::Delete($script:ThemeIconBackup) }
    }
    $n
}

# ---------------------------------------------------------------- run / undo
function Get-GRUniqueDestination([string]$Source, [string]$Dest) {
    $file = Get-Item -LiteralPath $Source -Force -ErrorAction Stop
    if ($file.PSIsContainer -or (Test-GRUnavailable $file) -or $file.DirectoryName -eq $Dest) { return }
    $target = Join-Path $Dest $file.Name
    $k = 2
    $hash = $null
    while (Test-Path -LiteralPath $target) {
        $other = Get-Item -LiteralPath $target -Force -ErrorAction Stop
        if (-not $other.PSIsContainer -and $file.Length -eq $other.Length -and -not (Test-GRUnavailable $other)) {
            if (-not $hash) { $hash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256 -ErrorAction Stop).Hash }
            if ($hash -eq (Get-FileHash -LiteralPath $target -Algorithm SHA256 -ErrorAction Stop).Hash) { return }
        }
        $target = Join-Path $Dest ('{0} ({1}){2}' -f $file.BaseName, $k, $file.Extension)
        $k++
    }
    $target
}

function Get-GROrganizePlan([string]$Which) {
    $rows = @()
    if ($Which -in 'Desktop', 'everything') { $rows += @(Get-GRDesktopPlan) }
    if ($Which -in 'Downloads', 'everything') { $rows += @(Get-GRDownloadsPlan) }
    if ($Which -eq 'everything') { $rows += @(Get-GRLibraryPlan) }
    if ($Which -in 'folder colors','everything') { $rows += @(Get-GRFolderColorPlan) }
    $seen = @{}
    $palette = Get-GRActivePalette
    $distinct = foreach ($row in $rows) {
        if ($seen[$row.Source]) { continue }
        $seen[$row.Source] = $true
        if ($row.Action -eq 'Icon' -and (Test-GRFolderIconCurrent $row.Source $row.Category $palette)) { continue }
        if ($row.Action -eq 'Move') {
            try { if (-not (Get-GRUniqueDestination $row.Source $row.Dest)) { continue } } catch { continue }
        }
        $row
    }
    $distinct | Sort-Object { [IO.Path]::GetFileName($_.Source) }, Source
}

function Invoke-GROrganize {
    param([object[]]$Rows)
    if (-not $Rows) { return 0 }
    [void][IO.Directory]::CreateDirectory($script:JournalDir)
    $dir = Update-GRIconPalette (Get-GRActivePalette)
    $journal = New-Object System.Collections.ArrayList
    $created = @{}
    $seen = @{}
    $i = 0
    $ordered = @($Rows | Where-Object Action -ne 'Icon') + @($Rows | Where-Object Action -eq 'Icon')
    foreach ($r in $ordered) {
        if ($seen[$r.Source]) { continue }
        $seen[$r.Source] = $true
        Set-GRProgress $i $ordered.Count ("{0}: {1}" -f $r.Action, (Split-Path $r.Source -Leaf)); $i++
        try {
            switch ($r.Action) {
                'Move' {
                    $target = Get-GRUniqueDestination $r.Source $r.Dest
                    if (-not $target) { continue }
                    $new = @(); $d = $r.Dest
                    while ($d -and -not [IO.Directory]::Exists($d)) { $new = @($d) + $new; $d = Split-Path $d -Parent }
                    if (-not $d -or (Test-GRUnavailable (Get-Item -LiteralPath $d -Force))) { continue }
                    if ($new.Count) {
                        [void][IO.Directory]::CreateDirectory($r.Dest)
                        foreach ($n in $new) {
                            [void]$journal.Add([pscustomobject]@{ Action = 'MkDir'; Path = $n })
                            $created[$n] = $true
                        }
                    }
                    Move-Item -LiteralPath $r.Source -Destination $target -ErrorAction Stop
                    [void]$journal.Add([pscustomobject]@{ Action = 'Move'; From = $r.Source; To = $target })
                    Write-GRLog "ORGANIZE moved: $($r.Source) -> $target" | Out-Null
                }
                'Delete' {
                    # A confirmed broken shortcut goes to the undo journal. Never remove a regular file.
                    if ([IO.Path]::GetExtension($r.Source) -notin '.lnk','.url') { continue }
                    $bak = Join-Path $script:JournalDir ('deleted_' + [Guid]::NewGuid().ToString('N') + '_' + (Split-Path $r.Source -Leaf))
                    Move-Item -LiteralPath $r.Source -Destination $bak -ErrorAction Stop
                    [void]$journal.Add([pscustomobject]@{ Action = 'Move'; From = $r.Source; To = $bak })
                }
                'Icon' {
                    $res = Set-GRFolderIcon $r.Source $r.Category $dir
                    if ($res) { [void]$journal.Add($res) }
                }
            }
        } catch { Write-GRLog "ORGANIZE error: $($r.Source): $($_.Exception.Message)" | Out-Null }
    }
    foreach ($path in $created.Keys) {
        if ($seen[$path]) { continue }
        try {
            $res = Set-GRFolderIcon $path (Get-GRFolderCategory $path) $dir
            if ($res) { [void]$journal.Add($res) }
        } catch { Write-GRLog "ORGANIZE folder icon skipped: $path ($($_.Exception.Message))" | Out-Null }
    }
    if ($journal.Count) {
        $file = Join-Path $script:JournalDir ('journal_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fffffff') + '.json')
        ConvertTo-Json -InputObject @($journal) -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8 -ErrorAction Stop
        Update-GRShellIcons
    }
    if (@($journal | Where-Object { $_.Action -eq 'Move' -and [IO.Path]::GetDirectoryName($_.From) -eq $script:Desktop }).Count) { Invoke-GRDesktopArrange | Out-Null }
    Set-GRProgress $ordered.Count $ordered.Count 'Finished'
    Write-GRLog "ORGANIZE done: $($journal.Count) changes" | Out-Null
    $journal.Count
}

function Undo-GROrganize {
    $file = Get-ChildItem -LiteralPath $script:JournalDir -Filter 'journal_*.json' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if (-not $file) { Write-GRLog 'ORGANIZE undo: nothing to undo' | Out-Null; return 0 }
    $entries = @((Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json) | ForEach-Object { $_ })
    [array]::Reverse($entries)
    $i = 0; $count = 0
    $pending = New-Object System.Collections.ArrayList
    foreach ($e in $entries) {
        Set-GRProgress $i $entries.Count "Undoing: $($e.Action)"; $i++
        try {
            switch ($e.Action) {
                'Move' {
                    if (-not [IO.File]::Exists($e.To)) { continue }
                    if (Test-Path -LiteralPath $e.From) {
                        # Preserve both files and keep the conflict available for a later retry.
                        $pending.Insert(0, $e)
                        continue
                    }
                    Move-Item -LiteralPath $e.To -Destination $e.From -ErrorAction Stop
                    $count++
                }
                'RmDir' {
                    if (-not (Test-Path -LiteralPath $e.Path)) {
                        [void][IO.Directory]::CreateDirectory($e.Path)
                        $count++
                    }
                }
                'MkDir' {
                    # Delete only an actually empty folder we made. A subsequent user file always wins.
                    if ((Test-Path -LiteralPath $e.Path) -and -not (Get-ChildItem -LiteralPath $e.Path -Force -ErrorAction Stop)) {
                        [IO.Directory]::Delete($e.Path, $false)
                        $count++
                    } elseif (@($pending | Where-Object { $_.To -and [IO.Path]::GetDirectoryName($_.To) -eq $e.Path }).Count) {
                        $pending.Insert(0, $e)
                    }
                }
                'Icon' { if (Restore-GRFolderIcon $e) { $count++ } }
            }
        } catch {
            $pending.Insert(0, $e)
            Write-GRLog "ORGANIZE undo error: $($_.Exception.Message)" | Out-Null
        }
    }
    if ($pending.Count) {
        $json = ConvertTo-Json -InputObject @($pending) -Depth 4
        Write-GRIconFile $file.FullName ([Text.Encoding]::Unicode.GetPreamble() + [Text.Encoding]::Unicode.GetBytes($json)) 'Normal'
    } else {
        Rename-Item -LiteralPath $file.FullName -NewName ($file.Name -replace '^journal_', 'undone_') -ErrorAction Stop
    }
    if ($count) { Update-GRShellIcons }
    Set-GRProgress $entries.Count $entries.Count 'Finished'
    Write-GRLog "ORGANIZE undo done: $count changes reversed, $($pending.Count) pending" | Out-Null
    $count
}

function Update-GRShellIcons {
    # Tell Explorer that icons changed (SHChangeNotify, SHCNE_ASSOCCHANGED) so it redraws them.
    if (-not ('GRShell' -as [type])) {
        Add-Type -Namespace '' -Name GRShell -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, uint f, IntPtr a, IntPtr b);'
    }
    [GRShell]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
}

Export-ModuleMember -Function *-GR*
