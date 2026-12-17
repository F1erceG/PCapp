# PC Tuner waste finder. Scans are read-only. Actions always recheck their targets.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

function Get-GRWasteLibraries {
    if (Get-Command Get-GRLibraryFolders -CommandType Function -ErrorAction SilentlyContinue) { return Get-GRLibraryFolders }
    $dirs = @{}
    foreach ($pair in @(@('DesktopDirectory','Desktop'),@('MyDocuments','Documents'),@('MyPictures','Photos'),@('MyVideos','Videos'),@('MyMusic','Music'))) {
        $path = [Environment]::GetFolderPath($pair[0], 'DoNotVerify')
        if ($path) { $dirs[$path] = $pair[1] }
    }
    $download = [Microsoft.Win32.Registry]::GetValue('HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders', '{374DE290-123F-4565-9164-39C4925E467B}', '')
    if (-not $download) { $download = Join-Path $env:USERPROFILE Downloads }
    $dirs[$download] = 'Downloads'
    $dirs
}

function Test-GRProtectedPath([string]$Path, [switch]$ScanParent) {
    if (-not $Path -or $Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':')) { return $true }
    try { $p = [IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return $true }
    if ($p.Length -lt 4) { return $true }
    if ($p -eq $PSScriptRoot -or $p.StartsWith("$PSScriptRoot\", [StringComparison]::OrdinalIgnoreCase) -or
        (-not $ScanParent -and $PSScriptRoot.StartsWith("$p\", [StringComparison]::OrdinalIgnoreCase))) { return $true }
    if ($p -match '\\(\.git|\.svn|node_modules|\.venv|\.ssh|\.gnupg|\.codex|PC Tuner( Publisher)?|GameReady|OrganizeJournal|Windows(\.old)?|WindowsApps|Recovery|System Volume Information|\$Recycle\.Bin)(\\|$)') { return $true }
    if ($p -match '\\(DLCBuild|Unreal Projects|My Games|Mods?|[a-z0-9 _-]*mods|Vortex|Wabbajack|SaveGames?|GameSaves?|Saved Games|Saves?|SaveData|Profiles\\Saves|Saved\\(SaveGames?|Config)|[a-f0-9]{40})(\\|$)') { return $true }
    if ($p -match '\\(desktop\.ini|Thumbs\.db|NTUSER\.DAT.*|.*\.(dpapi|pfx|pem|key|sav|crdownload|part|partial))$') { return $true }
    $false
}

function Test-GRWasteAvailable([string]$Path) {
    # Never traverse or clean a junction, a symbolic link or an offline cloud placeholder.
    try {
        $p = [IO.Path]::GetFullPath($Path)
        while ($p -and $p.Length -gt 3) {
            if ([IO.File]::GetAttributes($p) -band 0x441400) { return $false } # reparse, offline or recall
            $p = [IO.Path]::GetDirectoryName($p)
        }
        $true
    } catch { $false }
}

function Get-GRPersonalFiles {
    param([string[]]$Roots, [long]$MinSize, [string[]]$ExcludeLike = @())
    $todo = New-Object 'System.Collections.Generic.Stack[string]'
    $seen = @{}
    foreach ($root in $Roots) {
        if (-not $root -or $root -notmatch '^[a-z]:\\') { continue }
        try { $dir = [IO.Path]::GetFullPath($root).TrimEnd('\') } catch { continue }
        if ($dir.Length -gt 3 -and (Test-GRWasteAvailable $dir)) { $todo.Push($dir) }
    }
    while ($todo.Count) {
        $dir = $todo.Pop()
        if ($seen[$dir] -or $dir -match '\\(AppData|Program Files( \(x86\))?|ProgramData|steamapps|XboxGames)(\\|$)' -or (Test-GRProtectedPath $dir -ScanParent)) { continue }
        $seen[$dir] = $true
        if ($ExcludeLike -and ($ExcludeLike | Where-Object { $dir -like $_ })) { continue }
        try {
            if ([IO.File]::GetAttributes($dir) -band 0x441406) { continue }
            $items = [IO.DirectoryInfo]::new($dir).GetFileSystemInfos()
        } catch { continue }
        foreach ($item in $items) {
            if ($item.Attributes -band 0x441406) { continue } # also skip hidden and system entries
            if ($item -is [IO.DirectoryInfo]) { $todo.Push($item.FullName); continue }
            if ($item.Length -lt $MinSize -or (Test-GRProtectedPath $item.FullName)) { continue }
            if ($ExcludeLike -and ($ExcludeLike | Where-Object { $item.FullName -like $_ })) { continue }
            $item
        }
    }
}

function Get-GRFileHash {
    param([string]$Path, [int]$PartialBytes = 0)
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = $null
    try {
        $fs = [IO.File]::Open($Path, 'Open', 'Read', 'Read')
        if ($PartialBytes -gt 0) {
            $buf = New-Object byte[] ([math]::Min([long]$PartialBytes, $fs.Length))
            $count = 0
            while ($count -lt $buf.Length) {
                $read = $fs.Read($buf, $count, $buf.Length - $count)
                if (-not $read) { throw 'File changed during scan' }
                $count += $read
            }
            [BitConverter]::ToString($sha.ComputeHash($buf))
        } else { [BitConverter]::ToString($sha.ComputeHash($fs)) }
    } finally { if ($fs) { $fs.Dispose() }; $sha.Dispose() }
}

function Find-GRDuplicateFiles {
    param([string[]]$Roots, [long]$MinSize = 1MB, [string[]]$ExcludeLike = @())
    $libraries = Get-GRWasteLibraries
    $downloads = $libraries.Keys | Where-Object { $libraries[$_] -eq 'Downloads' } | Select-Object -First 1
    $files = Get-GRPersonalFiles -Roots $Roots -MinSize ([math]::Max(1L,$MinSize)) -ExcludeLike $ExcludeLike
    $groups = foreach ($sizeGroup in ($files | Group-Object Length | Where-Object Count -gt 1)) {
        # Files up to a megabyte need only one hash. Larger files use a prefix filter first.
        $partial = $sizeGroup.Group | ForEach-Object {
            try {
                if ((Get-Item -LiteralPath $_.FullName -Force -ErrorAction Stop).LinkType) { return }
                [pscustomobject]@{ File = $_; Key = Get-GRFileHash $_.FullName -PartialBytes 1MB }
            } catch { }
        } | Group-Object Key | Where-Object Count -gt 1
        foreach ($pg in $partial) {
            $full = $pg.Group | ForEach-Object {
                try {
                    if ($_.File.Length -le 1MB) { $_ }
                    else { [pscustomobject]@{ File = $_.File; Key = Get-GRFileHash $_.File.FullName } }
                } catch { }
            } | Group-Object Key | Where-Object Count -gt 1
            foreach ($fg in $full) {
                $sorted = @($fg.Group | ForEach-Object File | Sort-Object @{
                    e = { if ($_.FullName.StartsWith("$downloads\", [StringComparison]::OrdinalIgnoreCase) -or $_.FullName -match '\\Downloads\\') { 1 } else { 0 } }
                }, CreationTimeUtc, FullName)
                [pscustomobject]@{
                    Keep = $sorted[0].FullName; Duplicates = @($sorted | Select-Object -Skip 1 | ForEach-Object FullName)
                    EachBytes = $sorted[0].Length; WastedBytes = $sorted[0].Length * ($sorted.Count - 1)
                }
            }
        }
    }
    $groups | Sort-Object WastedBytes -Descending
}

function Find-GRDuplicateGames {
    # Same game folder name in more than one game library (Steam libraries, XboxGames, drive roots).
    $libs = @(Get-GRSteamLibraries | ForEach-Object { Join-Path $_ 'steamapps\common' })
    foreach ($d in Get-GRFixedDriveLetters) { $libs += "$d`:\XboxGames"; $libs += "$d`:\Program Files\Epic Games" }
    $entries = foreach ($l in ($libs | Sort-Object -Unique)) {
        if (Test-GRWasteAvailable $l) {
            Get-ChildItem -LiteralPath $l -Directory -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notin 'Steamworks Shared', 'GameSave' -and -not ($_.Attributes -band 0x441406) } |
                ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.FullName } }
        }
    }
    $entries | Group-Object Name | Where-Object Count -gt 1 | ForEach-Object {
        [pscustomobject]@{ Game = $_.Name; Copies = @($_.Group | ForEach-Object {
            [pscustomobject]@{ Path = $_.Path; Bytes = (Get-GRDirectorySizeFast $_.Path) } }) }
    }
}

function Find-GRLeftovers {
    $libs = Get-GRWasteLibraries
    $roots = @($libs.Keys | Where-Object { $libs[$_] -in 'Downloads','Desktop' })
    foreach ($item in Get-GRPersonalFiles -Roots $roots -MinSize 20MB) {
        if ($item.Extension -notin '.exe','.msi','.zip','.7z','.rar','.iso') { continue }
        [pscustomobject]@{ Path=$item.FullName; Bytes=$item.Length; Modified=$item.LastWriteTime.ToString('yyyy-MM-dd') }
    }
}

function Get-GRSteamManifest {
    foreach ($lib in Get-GRSteamLibraries) {
        $base = Join-Path $lib 'steamapps'
        if (-not (Test-GRWasteAvailable $base)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $base -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue) {
            if ($file.Name -notmatch '^appmanifest_([1-9][0-9]{0,9})\.acf$' -or ($file.Attributes -band 0x441406) -or $file.Length -gt 4MB) { continue }
            $id = $Matches[1]
            try {
                $text = [IO.File]::ReadAllText($file.FullName)
                if ($text -notmatch '"appid"\s+"([0-9]+)"' -or $Matches[1] -ne $id -or [long]$id -gt [uint32]::MaxValue) { continue }
                $name = [regex]::Match($text, '"name"\s+"([^"]+)"').Groups[1].Value
                $folder = [regex]::Match($text, '"installdir"\s+"([^"]+)"').Groups[1].Value
                if (-not $name -or -not $folder -or $folder -match '[\\/:]|^\.+$') { continue }
                $size = [long][regex]::Match($text, '"SizeOnDisk"\s+"(\d+)"').Groups[1].Value
                $last = [long][regex]::Match($text, '"LastPlayed"\s+"(\d+)"').Groups[1].Value
                [pscustomobject]@{ Id=$id; Name=$name; Library=$lib; Folder=$folder; Bytes=$size; LastPlayed=$last }
            } catch { continue }
        }
    }
}

function Get-GRSteamInstalledDirs { Get-GRSteamManifest | ForEach-Object Folder }

function Get-GRWasteList {
    $rows = New-Object System.Collections.ArrayList
    $reserved = @{}
    function Add-Row($Category, $Path, $Bytes, $Why, $Kind, $Command = '') {
        if ($reserved[$Path]) { return }
        $reserved[$Path] = $true
        [void]$rows.Add([pscustomobject]@{ Category=$Category; Path=$Path; Bytes=[long]$Bytes; Why=$Why; Default=$false; Kind=$Kind; Command=$Command })
    }
    $libs = Get-GRWasteLibraries
    # Reserve both sides before looking for archives or old downloads. A keeper must never be selectable for deletion.
    foreach ($g in Find-GRDuplicateFiles -Roots @($libs.Keys) -MinSize 1MB) {
        $reserved[$g.Keep] = $true
        foreach ($d in $g.Duplicates) {
            Add-Row 'Duplicate file' $d $g.EachBytes "Identical to $($g.Keep). Rechecked before recycling." 'duplicate' $g.Keep
        }
    }
    foreach ($l in Find-GRLeftovers) {
        $parent = [IO.Path]::GetDirectoryName($l.Path)
        if ($libs[$parent] -notin 'Downloads','Desktop') {
            Add-Row 'Project archive or installer' $l.Path $l.Bytes 'Review this file in its folder. It may still be needed.' 'review'
        } else {
            Add-Row 'Archive or installer' $l.Path $l.Bytes 'Check that you have finished installing or extracting this file.' 'path'
        }
    }

    $manifests = @(Get-GRSteamManifest)
    foreach ($lib in Get-GRSteamLibraries) {
        $common = Join-Path $lib 'steamapps\common'
        if (-not (Test-GRWasteAvailable $common)) { continue }
        $installed = @($manifests | Where-Object Library -eq $lib | ForEach-Object Folder)
        foreach ($d in Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue) {
            if ($d.Name -in $installed -or $d.Name -in 'Steamworks Shared','Steam Controller Configs' -or ($d.Attributes -band 0x441406) -or (Test-GRProtectedPath $d.FullName)) { continue }
            Add-Row 'Check game folder' $d.FullName (Get-GRDirectorySizeFast $d.FullName) 'No matching Steam manifest. Open in Explorer to inspect saves or other data.' 'review'
        }
    }
    foreach ($g in Find-GRDuplicateGames) {
        foreach ($c in $g.Copies) {
            if (Test-GRProtectedPath $c.Path) { continue }
            Add-Row 'Matching game folder name' $c.Path $c.Bytes 'The name occurs in another library. Check both installations in Explorer.' 'review'
        }
    }
    $pg = "$env:LOCALAPPDATA\Google\Play Games"
    if (Test-GRWasteAvailable $pg) {
        Add-Row 'Optional app' 'Google Play Games' (Get-GRDirectorySizeFast $pg) 'Review the installed app in Settings.' 'settings' 'ms-settings:appsfeatures'
    }
    foreach ($x in Get-GRWasteExtras -Manifests $manifests) {
        if ($reserved[$x.Path]) { continue }
        $reserved[$x.Path] = $true
        [void]$rows.Add($x)
    }
    $rows | Sort-Object @{ e='Default'; Descending=$true }, @{ e='Bytes'; Descending=$true }, Path
}

function Get-GRInstalledPrograms {
    $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } |
        Select-Object @{ n = 'Key'; e = { $_.PSChildName } }, DisplayName, Publisher, EstimatedSize
}

function Get-GRFolderAgeSplit {
    param([string[]]$Paths, [int]$Days)
    $cut = (Get-Date).AddDays(-$Days)
    $bytes = 0L
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    foreach ($path in $Paths) { if (Test-GRWasteAvailable $path) { $pending.Push($path) } }
    while ($pending.Count) {
        $base = $pending.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $base -Force -ErrorAction SilentlyContinue) {
            if ($item.Attributes -band 0x441404) { continue }
            if ($item.PSIsContainer) { $pending.Push($item.FullName) }
            elseif ($item.LastWriteTime -lt $cut) { $bytes += $item.Length }
        }
    }
    $bytes
}

function Get-GRWasteCachePlan {
    # Only disposable cache contents are eligible for removal. Core owns browser caches and NVIDIA shader caches.
    $L = $env:LOCALAPPDATA; $R = $env:APPDATA; $PD = $env:ProgramData
    $seen = @{}
    function Cache($App, $Path, [bool]$Default = $true, [int]$Days = 0) {
        if ($seen[$Path] -or -not [IO.Directory]::Exists($Path) -or (Test-GRProtectedPath $Path) -or -not (Test-GRWasteAvailable $Path)) { return }
        $seen[$Path] = $true
        [pscustomobject]@{ Path=$Path; App=$App; Default=$Default; Days=$Days }
    }
    Cache 'NVIDIA App updates' "$PD\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts" $true 30
    Cache 'Logitech updates' "$PD\LGHUB\cache" $true 30
    Cache 'NVIDIA App logs' "$PD\NVIDIA Corporation\NVIDIA App\Logs" $false
    Cache 'Star Citizen crashes' "$L\star citizen\crashes" $false
    Cache 'Unreal Editor build cache' "$L\UnrealEngine\Common\DerivedDataCache" $false
    foreach ($prof in Get-ChildItem -LiteralPath "$L\Google\Chrome\User Data" -Directory -ErrorAction SilentlyContinue) {
        if ($prof.Name -eq 'Default' -or $prof.Name -like 'Profile *') {
            foreach ($c in 'DawnGraphiteCache','DawnWebGPUCache') { Cache Chrome (Join-Path $prof.FullName $c) }
        }
    }
    foreach ($c in 'GrShaderCache','ShaderCache','component_crx_cache') { Cache Chrome "$L\Google\Chrome\User Data\$c" }
    foreach ($prof in Get-ChildItem -LiteralPath "$L\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue) {
        foreach ($c in 'startupCache','jumpListCache') { Cache Firefox (Join-Path $prof.FullName $c) }
    }
    foreach ($c in 'Cache','Code Cache','GPUCache','DawnGraphiteCache','DawnWebGPUCache') { Cache Discord "$R\discord\$c" }
    foreach ($c in 'Cache','CachedData','Code Cache','GPUCache','CachedExtensionVSIXs') { Cache 'VS Code' "$R\Code\$c" }
    Cache 'VS Code logs' "$R\Code\logs" $false
    if (-not (Get-Process steam -ErrorAction SilentlyContinue)) {
        $pf = [Environment]::GetFolderPath('ProgramFilesX86')
        foreach ($c in 'appcache\httpcache','logs','dumps') { Cache Steam "$pf\Steam\$c" $false }
    }
    foreach ($w in Get-ChildItem -LiteralPath "$L\EpicGamesLauncher\Saved" -Directory -Filter 'webcache*' -ErrorAction SilentlyContinue) { Cache Epic $w.FullName }
    Cache 'Epic logs' "$L\EpicGamesLauncher\Saved\Logs" $false
    Cache Python "$L\pip\cache"
    foreach ($g in Get-ChildItem -LiteralPath $L -Directory -ErrorAction SilentlyContinue) {
        if ($g.Attributes -band 0x441406) { continue }
        foreach ($s in 'Saved\Crashes','Saved\Logs') { Cache "$($g.Name) reports" (Join-Path $g.FullName $s) $false }
    }
}

function Get-GRWasteExtras {
    param([object[]]$Manifests = @(Get-GRSteamManifest))
    $L = $env:LOCALAPPDATA; $R = $env:APPDATA
    $out = New-Object System.Collections.ArrayList
    function Add-X($Category, $Path, $Bytes, $Why, [bool]$Default, $Kind, $Command = '') {
        if ($Kind -in 'path','olderthan','review' -and ($Bytes -lt 1MB -or (Test-GRProtectedPath $Path))) { return }
        [void]$out.Add([pscustomobject]@{ Category=$Category; Path=$Path; Bytes=[long]$Bytes; Why=$Why; Default=$Default; Kind=$Kind; Command=$Command })
    }
    function Size($p) {
        if (-not (Test-GRProtectedPath $p) -and (Test-GRWasteAvailable $p)) { Get-GRDirectorySizeFast $p } else { 0 }
    }
    foreach ($cache in Get-GRWasteCachePlan) {
        if ($cache.Days) {
            Add-X 'Old update downloads' $cache.Path (Get-GRFolderAgeSplit $cache.Path $cache.Days) "$($cache.App) older than $($cache.Days) days." $cache.Default 'olderthan' $cache.Days
        } else {
            Add-X 'App cache or reports' $cache.Path (Size $cache.Path) "$($cache.App). Clear the contents of this folder. Locked files stay in place." $cache.Default 'path'
        }
    }

    # 6. Leftover AppData from apps that are no longer installed
    $installed = Get-GRInstalledPrograms
    $names = ((($installed | ForEach-Object { "$($_.DisplayName) $($_.Publisher)" }) -join ' ').ToLower()) -replace '[^a-z0-9]', ''
    $procs = (Get-Process | ForEach-Object ProcessName) -join ' '
    $skip = 'Microsoft', 'Packages', 'Temp', 'Programs', 'Comms', 'ConnectedDevicesPlatform', 'D3DSCache', 'CrashDumps', 'Publishers', 'PeerDistRepub',
            'Google', 'Mozilla', 'NVIDIA', 'NVIDIA Corporation', 'Intel', 'Lenovo', 'Apple', 'Apple Computer', 'Adobe', 'UnrealEngine', 'EpicGamesLauncher',
            'star citizen', 'CapCut', 'Discord', 'Code', 'npm', 'pip', 'GitHubDesktop', 'GitHub Desktop', 'Signal', 'Zoom', 'EA', 'Electronic Arts',
            'Steam', 'GOG.com', 'Ubisoft', 'Ubisoft Game Launcher', 'Battle.net', 'LGHUB', 'Logitech', 'Python', 'Gemini', 'iloader', 'SquareEnix',
            'EasyAntiCheat', 'EasyAntiCheat_EOS', 'BattlEye', 'PunkBuster', 'Vortex', 'vortex-updater', 'Wabbajack'
    foreach ($root in $L, $R) {
        foreach ($d in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue) {
            if ($skip -contains $d.Name -or (Test-Path -LiteralPath (Join-Path $d.FullName 'Saved'))) { continue }
            $token = ($d.Name -replace '[^A-Za-z0-9]', '').ToLower()
            if ($token.Length -lt 4) { continue }
            if ($token -match 'claude|anthropic|codex|openai|copilot|mod') { continue }   # assistants and anything mod-related are never offered
            $core = $token -replace '(updater|update|data|launcher|cache)$', ''
            if ($names.Contains($token) -or ($core.Length -ge 4 -and $names.Contains($core)) -or $procs.ToLower().Contains($token)) { continue }
            $b = Size $d.FullName
            if ($b -ge 50MB) { Add-X 'Check app data' $d.FullName $b 'No matching installed program found. Inspect settings and saves in Explorer.' $false 'review' }
        }
    }

    $cut = [DateTimeOffset]::Now.AddDays(-180).ToUnixTimeSeconds()
    $seen = @{}
    foreach ($m in $Manifests) {
        if ($m.Bytes -lt 500MB -or $m.Name -match 'Redistributables|3DMark' -or $m.LastPlayed -ge $cut -or $seen[$m.Id]) { continue }
        $dir = Join-Path $m.Library "steamapps\common\$($m.Folder)"
        if (-not (Test-GRWasteAvailable $dir)) { continue }
        if ($m.LastPlayed -eq 0 -and [IO.Directory]::GetCreationTime($dir) -gt (Get-Date).AddDays(-180)) { continue }
        $seen[$m.Id] = $true
        $when = if ($m.LastPlayed) { [DateTimeOffset]::FromUnixTimeSeconds($m.LastPlayed).ToString('yyyy-MM-dd') } else { 'unknown' }
        Add-X 'Older Steam game' "$($m.Name) ($($m.Library))" $m.Bytes "Last played $when. Opens the Steam uninstall prompt. Back up saves first." $false 'uninstall' "steam://uninstall/$($m.Id)"
    }
    foreach ($p in $installed) {
        if ($p.DisplayName -match 'Microsoft Teams|Solitaire|Zoom|Star Wars Genesis|iTour|Opera|CertsUpdater') {
            $bytes = 0L
            if ("$($p.EstimatedSize)" -match '^\d{1,12}$') { $bytes = [long]$p.EstimatedSize * 1KB }
            Add-X 'Optional app' $p.DisplayName $bytes 'Inspect or uninstall this app from Windows Settings.' $false 'settings' 'ms-settings:appsfeatures'
        }
    }
    $removedBefore = '^(Microsoft\.XboxGamingOverlay|Microsoft\.XboxSpeechToTextOverlay|MicrosoftWindows\.Client\.WebExperience|Microsoft\.StartExperiencesApp|Microsoft\.BingWeather|Microsoft\.BingSearch|Microsoft\.GetHelp|Microsoft\.MicrosoftSolitaireCollection|MSTeams|Microsoft\.Windows\.DevHome|McAfeeWPSSparsePackage|AppUp\.IntelArcSoftware|AppUp\.IntelGraphicsExperience)$'
    $optional = '^(Microsoft\.Edge\.GameAssist|Microsoft\.BingNews|Clipchamp\.Clipchamp|Microsoft\.MicrosoftOfficeHub|Microsoft\.Getstarted|Microsoft\.People|Microsoft\.WindowsFeedbackHub|Microsoft\.Copilot|Microsoft\.OutlookForWindows|Microsoft\.Todos|Microsoft\.WindowsMaps|Microsoft\.YourPhone|MicrosoftWindows\.CrossDevice)$'
    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        foreach ($pkg in Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { ($_.Name -match $removedBefore -or $_.Name -match $optional) -and -not $_.NonRemovable }) {
            $b = Size (Join-Path $L "Packages\$($pkg.PackageFamilyName)")
            Add-X 'Optional Windows app' $pkg.Name $b 'Review or uninstall this app from Windows Settings.' $false 'settings' 'ms-settings:appsfeatures'
        }
    }
    $libs = Get-GRWasteLibraries
    foreach ($root in $libs.Keys | Where-Object { $libs[$_] -eq 'Downloads' }) {
        if (-not (Test-GRWasteAvailable $root)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $root -File -ErrorAction SilentlyContinue) {
            if ($f.Length -ge 50MB -and $f.LastWriteTime -lt (Get-Date).AddDays(-180) -and -not ($f.Attributes -band 0x441406)) {
                Add-X 'Old download' $f.FullName $f.Length 'Check whether you still need this download before recycling it.' $false 'path'
            }
        }
    }
    $out
}

function Test-GRSteamAppInstalled([string]$AppId) {
    if ($AppId -notmatch '^[1-9][0-9]{0,9}$') { return $false }
    foreach ($lib in Get-GRSteamLibraries) {
        if ([IO.File]::Exists((Join-Path $lib "steamapps\appmanifest_$AppId.acf"))) { return $true }
    }
    $false
}

function Send-GRFileToRecycleBin([string]$Path) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Path, 'OnlyErrorDialogs', 'SendToRecycleBin', 'ThrowException')
}

function Test-GRPersonalFile([string]$Path, $Libraries) {
    if ((Test-GRProtectedPath $Path) -or -not [IO.File]::Exists($Path) -or -not (Test-GRWasteAvailable $Path)) { return $false }
    $f = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($f.LinkType -or ($f.Attributes -band 0x441406)) { return $false }
    foreach ($root in $Libraries.Keys) {
        if ($f.FullName.StartsWith($root.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $false
}

function Invoke-GRWasteActions {
    param([object[]]$Items)
    $ErrorActionPreference = 'Stop'
    $i = 0
    $libs = Get-GRWasteLibraries
    $keepers = @{}
    $seen = @{}
    $caches = $null
    foreach ($it in $Items) {
        if ($it.Kind -eq 'duplicate' -and $it.Command) {
            try { $keepers[[IO.Path]::GetFullPath($it.Command)] = $true } catch { }
        }
    }
    foreach ($it in $Items) {
        Set-GRProgress $i $Items.Count "Working on $($it.Path)"; $i++
        try {
            if (-not $it.Path) { throw 'Missing target' }
            if ($seen[$it.Path]) { continue }
            $seen[$it.Path] = $true
            if ($it.Kind -in 'path','olderthan','duplicate','review') {
                if ((Test-GRProtectedPath $it.Path) -or -not (Test-GRWasteAvailable $it.Path) -or
                    $keepers[[IO.Path]::GetFullPath($it.Path)]) { throw 'Protected, unavailable, linked or retained path' }
            }
            switch ($it.Kind) {
                'duplicate' {
                    if (-not (Test-GRPersonalFile $it.Path $libs) -or -not (Test-GRPersonalFile $it.Command $libs) -or
                        (Get-GRFileHash $it.Command) -ne (Get-GRFileHash $it.Path)) { throw 'Duplicate changed or original missing' }
                    Send-GRFileToRecycleBin $it.Path
                }
                { $_ -in 'path','olderthan' } {
                    if ([IO.File]::Exists($it.Path)) {
                        $file = Get-Item -LiteralPath $it.Path -Force
                        $location = $libs[$file.DirectoryName]
                        $archive = $file.Length -ge 20MB -and $file.Extension -in '.exe','.msi','.zip','.7z','.rar','.iso'
                        $old = $location -eq 'Downloads' -and $file.Length -ge 50MB -and $file.LastWriteTime -lt (Get-Date).AddDays(-180)
                        if ($it.Kind -ne 'path' -or $location -notin 'Desktop','Downloads' -or -not ($archive -or $old) -or
                            -not (Test-GRPersonalFile $it.Path $libs)) { throw 'File is no longer eligible for review' }
                        Send-GRFileToRecycleBin $it.Path
                    } else {
                        if ($null -eq $caches) {
                            $caches = @{}
                            foreach ($entry in Get-GRWasteCachePlan) { $caches[$entry.Path] = $entry }
                        }
                        $plan = $caches[$it.Path]
                        if (-not $plan -or ([bool]$plan.Days -ne ($it.Kind -eq 'olderthan')) -or
                            ($plan.Days -and $plan.Days -ne [int]$it.Command)) { throw 'Unrecognized cache folder or age' }
                        $r = Remove-GRFolderContents -Path $it.Path -MinAgeDays $plan.Days
                        if (-not $r -or $r.Skipped) { throw 'Some cache files could not be removed' }
                    }
                }
                'review' {
                    if ([IO.Directory]::Exists($it.Path)) { Start-Process explorer.exe "`"$($it.Path)`"" }
                    else { Start-Process explorer.exe "/select,`"$($it.Path)`"" }
                }
                'uninstall' {
                    if ($it.Command -notmatch '\Asteam://uninstall/([1-9][0-9]{0,9})\z') { throw 'Unknown Steam action' }
                    $appId = $Matches[1]
                    $game = Get-GRSteamManifest | Where-Object { $_.Id -eq $appId -and "$($_.Name) ($($_.Library))" -eq $it.Path } | Select-Object -First 1
                    if (-not $game) { throw 'Missing matching Steam manifest' }
                    Start-Process -FilePath "steam://uninstall/$appId"
                    Set-GRProgress ($i - 1) $Items.Count "Confirm the uninstall in Steam for $($it.Path)"
                    for ($w = 0; $w -lt 600 -and (Test-GRSteamAppInstalled $appId); $w++) { Start-Sleep -Milliseconds 500 }
                    if (Test-GRSteamAppInstalled $appId) { throw 'Steam uninstall was cancelled or timed out' }
                }
                'settings' {
                    if ($it.Command -ne 'ms-settings:appsfeatures') { throw 'Unknown Settings action' }
                    Start-Process -FilePath 'ms-settings:appsfeatures'
                }
                default { throw 'Unsupported waste action' }
            }
            Write-GRLog "WASTE completed $($it.Kind): $($it.Path)" | Out-Null
        } catch {
            Write-GRLog "WASTE error: $($it.Path) : $($_.Exception.Message)" | Out-Null
            [pscustomobject]@{ GRFailed = $it.Path }
        }
    }
    Set-GRProgress $Items.Count $Items.Count 'Finished'
}

function Remove-GRWasteItems {
    param([string[]]$Paths, [switch]$NoProgress)
    $items = @(foreach ($path in $Paths) { [pscustomobject]@{ Path=$path; Kind='path'; Command='' } })
    Invoke-GRWasteActions -Items $items
}

Export-ModuleMember -Function *-GR*
