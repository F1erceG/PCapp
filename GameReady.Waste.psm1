# GameReady waste finder: duplicate files (by content hash), games installed twice, and leftover installers/folders.
# Read-only. Deletion happens only through Remove-GRWasteItems after the user confirms the exact list.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

function Get-GRFileHash {
    param([string]$Path, [int]$PartialBytes = 0)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    try {
        if ($PartialBytes -gt 0) {
            $buf = New-Object byte[] ([math]::Min($PartialBytes, $fs.Length))
            [void]$fs.Read($buf, 0, $buf.Length)
            [BitConverter]::ToString($sha.ComputeHash($buf))
        } else { [BitConverter]::ToString($sha.ComputeHash($fs)) }
    } finally { $fs.Dispose(); $sha.Dispose() }
}

function Find-GRDuplicateFiles {
    # Groups identical files: same size, then same first 1 MB, then same full SHA-256.
    param([string[]]$Roots, [long]$MinSize = 1MB, [string[]]$ExcludeLike = @())
    $todo = New-Object 'System.Collections.Generic.Stack[string]'
    $seen = @{}
    foreach ($r in $Roots) { if ($r) { $todo.Push($r) } }
    $files = while ($todo.Count) {
        $r = $todo.Pop()
        if ($seen[$r] -or $r -eq $PSScriptRoot -or $r -match '\\(\.git|node_modules|\.venv|AppData)(\\|$)') { continue }
        $seen[$r] = $true
        if (-not [IO.Directory]::Exists($r)) { continue }
        foreach ($item in Get-ChildItem -LiteralPath $r -ErrorAction SilentlyContinue) {
            if ($item.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Offline -bor [IO.FileAttributes]::System)) { continue }
            if ($item.PSIsContainer) { $todo.Push($item.FullName); continue }
            if ($item.Length -lt $MinSize -or $item.Name -in 'desktop.ini','Thumbs.db') { continue }
            $f = $item.FullName
            if ($ExcludeLike -and ($ExcludeLike | Where-Object { $f -like $_ })) { continue }
            $item
        }
    }
    $groups = @()
    foreach ($sizeGroup in ($files | Group-Object Length | Where-Object Count -gt 1)) {
        $partial = $sizeGroup.Group | ForEach-Object {
            try { [pscustomobject]@{ File = $_; Key = Get-GRFileHash $_.FullName -PartialBytes 1MB } } catch { }
        } | Group-Object Key | Where-Object Count -gt 1
        foreach ($pg in $partial) {
            $full = $pg.Group | ForEach-Object {
                try { [pscustomobject]@{ File = $_.File; Key = Get-GRFileHash $_.File.FullName } } catch { }
            } | Group-Object Key | Where-Object Count -gt 1
            foreach ($fg in $full) {
                # keep the oldest copy, offer the others
                # keep copies outside Downloads (Desktop/Pictures/Documents) first, then the oldest
                $sorted = @($fg.Group | ForEach-Object File |
                    Sort-Object @{ e = { if ($_.FullName -like '*\Downloads\*') { 1 } else { 0 } } }, CreationTime)
                $groups += [pscustomobject]@{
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
    $entries = foreach ($l in $libs) {
        if (Test-Path -LiteralPath $l) {
            Get-ChildItem -LiteralPath $l -Directory -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notin 'Steamworks Shared', 'GameSave' } |
                ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.FullName } }
        }
    }
    $entries | Group-Object Name | Where-Object Count -gt 1 | ForEach-Object {
        [pscustomobject]@{ Game = $_.Name; Copies = @($_.Group | ForEach-Object {
            [pscustomobject]@{ Path = $_.Path; Bytes = (Get-GRDirectorySizeFast $_.Path) } }) }
    }
}

function Find-GRLeftovers {
    # Large installers/archives in Downloads and Desktop, plus known leftover folders on drive roots.
    $rows = @()
    foreach ($dir in "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Desktop") {
        Get-ChildItem -LiteralPath $dir -Recurse -Force -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in '.exe', '.msi', '.zip', '.7z', '.rar', '.iso' -and $_.Length -ge 20MB } |
            ForEach-Object { $rows += [pscustomobject]@{ Path = $_.FullName; Bytes = $_.Length; Modified = $_.LastWriteTime.ToString('yyyy-MM-dd')
                Why = 'Installer/archive in ' + (Split-Path $dir -Leaf) + ' - usually not needed once installed or extracted' } }
    }
    $known = @{
        'C:\Drivers'   = 'Lenovo/OEM driver installer files extracted here; the drivers stay installed if this folder is removed - check the dates first'
        'C:\DLCBuild'  = 'Unknown folder on drive root - check what it is before deleting'
        'C:\$SysReset' = 'Logs from a previous Windows reset'
        'C:\Windows.old' = 'Previous Windows installation (removable via Disk Cleanup)'
    }
    foreach ($k in $known.Keys) {
        if (Test-Path -LiteralPath $k) {
            $item = Get-Item -LiteralPath $k -Force
            $rows += [pscustomobject]@{ Path = $k; Bytes = (Get-GRDirectorySizeFast $k); Modified = $item.LastWriteTime.ToString('yyyy-MM-dd'); Why = $known[$k] }
        }
    }
    $rows | Sort-Object Bytes -Descending
}

function Get-GRSteamInstalledDirs {
    # installdir of every game Steam has an appmanifest for (i.e. Steam considers it installed).
    foreach ($lib in Get-GRSteamLibraries) {
        Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue |
            ForEach-Object { (Select-String -LiteralPath $_.FullName -Pattern '"installdir"\s+"([^"]+)"' | Select-Object -First 1).Matches[0].Groups[1].Value }
    }
}

function Get-GRWasteList {
    # One row per deletable item. Default = pre-ticked (clear waste); others are the user's call.
    $rows = New-Object System.Collections.ArrayList
    function Add-Row($Category, $Path, $Bytes, $Why, [bool]$Default) {
        [void]$rows.Add([pscustomobject]@{ Category = $Category; Path = $Path; Bytes = [long]$Bytes; Why = $Why; Default = $Default; Kind = 'path'; Command = '' })
    }
    $u = $env:USERPROFILE

    # Installers and archives in Downloads / Desktop
    foreach ($l in Find-GRLeftovers) {
        if (Test-GRProtectedPath $l.Path) { continue }
        if ($l.Path -like "$u\Downloads\*" -or $l.Path -like "$u\Desktop\*") {
            $isTopLevel = (Split-Path $l.Path -Parent) -in "$u\Downloads", "$u\Desktop"
            $isInstaller = [IO.Path]::GetExtension($l.Path) -in '.exe', '.msi'
            if ($isInstaller -and $isTopLevel) { Add-Row 'Possible installer' $l.Path $l.Bytes 'Check whether you still use this program or need its installer.' $false }
            elseif ($isTopLevel) { Add-Row 'Archive' $l.Path $l.Bytes 'Archive in Downloads - may still be something you want.' $false }
            else { Add-Row 'Inside a project/mod folder' $l.Path $l.Bytes 'Part of a folder you extracted or work in - left unticked.' $false }
        } else {
            switch ($l.Path) {
                'C:\Drivers'   { Add-Row 'Driver files' $l.Path $l.Bytes $l.Why $false }
                'C:\$SysReset' { }   # protected by Windows - cannot be deleted
                'C:\DLCBuild'  { Add-Row 'Your project files' $l.Path $l.Bytes 'Unreal Engine cook output (mod build). Your call.' $false }
                default        { Add-Row 'Leftover folder' $l.Path $l.Bytes $l.Why $false }
            }
        }
    }
    # Duplicate files in personal folders
    $dups = Find-GRDuplicateFiles -Roots "$u\Documents", "$u\Downloads", "$u\Desktop", "$u\Pictures", "$u\Videos", "$u\Music" -MinSize 1MB
    foreach ($g in $dups) {
        foreach ($d in $g.Duplicates) {
            if ($rows | Where-Object Path -eq $d) { continue }
            if (Test-GRProtectedPath $d) { continue }
            # Pre-tick only loose copies sitting directly in Downloads/Desktop; copies inside project/mod/game folders are your call.
            $loose = (Split-Path $d -Parent) -in "$u\Downloads", "$u\Desktop"
            $why = "Exact copy (same content) of: $($g.Keep)"
            Add-Row $(if ($loose) { 'Duplicate file' } else { 'Duplicate (inside a project/mod/game folder)' }) $d $g.EachBytes $why $false
            $rows[-1].Kind = 'duplicate'; $rows[-1].Command = $g.Keep
        }
    }

    # Game folders that are not real installs
    $installed = @(Get-GRSteamInstalledDirs)
    foreach ($lib in Get-GRSteamLibraries) {
        $common = Join-Path $lib 'steamapps\common'
        Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($installed -notcontains $_.Name -and $_.Name -notin 'Steamworks Shared', 'Steam Controller Configs') {
                $b = Get-GRDirectorySizeFast $_.FullName
                $hasSaves = [bool](Get-ChildItem -LiteralPath $_.FullName -Recurse -Directory -Depth 3 -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '^(Saved|SaveGames|Saves?|SaveData|Profiles)$' } | Select-Object -First 1)
                if ($hasSaves) {
                    Add-Row 'Leftover game folder (contains saves)' $_.FullName $b 'Game is uninstalled, but this folder holds saves/settings. Your call.' $false
                } else {
                    Add-Row 'Leftover game folder' $_.FullName $b 'Steam has no install record for this game - leftovers from an uninstall.' ($b -lt 1GB)
                }
            }
        }
    }
    foreach ($g in Find-GRDuplicateGames) {
        $big = $g.Copies | Sort-Object Bytes -Descending | Select-Object -First 1
        foreach ($c in $g.Copies | Where-Object { $_.Path -ne $big.Path -and $_.Bytes -lt 500MB }) {
            if (-not ($rows | Where-Object Path -eq $c.Path)) {
                Add-Row 'Leftover game folder' $c.Path $c.Bytes "Stub/leftover - the real install is $($big.Path)." $true
            }
        }
    }

    # Big apps the user may not use (cannot be deleted as files - opens Apps settings)
    $pg = "$env:LOCALAPPDATA\Google\Play Games"
    if (Test-Path -LiteralPath $pg) {
        [void]$rows.Add([pscustomobject]@{ Category = 'App you may not need'; Path = 'Google Play Games (and its Android games)'; Bytes = (Get-GRDirectorySizeFast $pg)
            Why = 'Ticking opens Settings > Apps so you can uninstall it.'; Default = $false; Kind = 'settings'; Command = 'ms-settings:appsfeatures' })
    }
    foreach ($x in Get-GRWasteExtras) { if (-not ($rows | Where-Object Path -eq $x.Path)) { [void]$rows.Add($x) } }
    $rows | Sort-Object @{ e = 'Default'; Descending = $true }, @{ e = 'Bytes'; Descending = $true }
}

# ---------------------------------------------------------------- extended waste categories
# Paths the scan must never offer: your mods, projects and game saves.
function Test-GRProtectedPath {
    param([string]$Path)
    $u = $env:USERPROFILE
    if ($Path.StartsWith("$PSScriptRoot\", [StringComparison]::OrdinalIgnoreCase) -or
        $PSScriptRoot.StartsWith("$Path\", [StringComparison]::OrdinalIgnoreCase) -or $Path -eq $PSScriptRoot) { return $true }
    if ($Path -match '\\(PC Tuner Publisher|PC Tuner\\FileIcons)(\\|$)' -or $Path -eq "$env:LOCALAPPDATA\PC Tuner") { return $true }
    if ($Path -match '\\Downloads\\[a-f0-9]{40}') { return $true }
    $protect = @("$u\Documents\Unreal Projects*", "$u\Documents\My Games*", "$u\Downloads\*mods*",
                 'C:\DLCBuild*', '*\Mods\*', '*\SaveGames*', '*\Saved\SaveGames*')
    foreach ($p in $protect) { if ($Path -like $p) { return $true } }
    $false
}

function Get-GRInstalledPrograms {
    $keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } |
        Select-Object @{ n = 'Key'; e = { $_.PSChildName } }, DisplayName, Publisher, UninstallString, InstallLocation, EstimatedSize
}

function Get-GRFolderAgeSplit {
    # Bytes of files not modified in $Days days, for the given folders (and the folders those files are in).
    param([string[]]$Paths, [int]$Days)
    $cut = (Get-Date).AddDays(-$Days); $bytes = 0L
    foreach ($p in $Paths) {
        Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cut } | ForEach-Object { $bytes += $_.Length }
    }
    $bytes
}

function Get-GRWasteExtras {
    # Returns rows: Category, Path, Bytes, Why, Default, Kind (path|olderthan|uninstall|settings), Command
    $L = $env:LOCALAPPDATA; $R = $env:APPDATA; $PD = $env:ProgramData; $u = $env:USERPROFILE
    $out = New-Object System.Collections.ArrayList
    function Add-X($Category, $Path, $Bytes, $Why, [bool]$Default, $Kind = 'path', $Command = '') {
        if ($Kind -in 'path', 'olderthan' -and (Test-GRProtectedPath $Path)) { return }
        if ($Kind -in 'path', 'olderthan' -and $Bytes -lt 1MB) { return }
        [void]$out.Add([pscustomobject]@{ Category = $Category; Path = $Path; Bytes = [long]$Bytes; Why = $Why; Default = $Default; Kind = $Kind; Command = $Command })
    }
    function Size($p) { if (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue) { Get-GRDirectorySizeFast $p } else { 0 } }

    # 1. Star Citizen: shader caches for game versions you no longer have
    $scLocal = "$L\star citizen"
    if (Test-Path -LiteralPath $scLocal) {
        $current = @()
        foreach ($ch in Get-ChildItem 'C:\Program Files\Roberts Space Industries\StarCitizen' -Directory -ErrorAction SilentlyContinue) {
            $m = Join-Path $ch.FullName 'build_manifest.id'
            if (Test-Path $m) { $b = [regex]::Match((Get-Content $m -Raw), '"Branch"\s*:\s*"([^"]+)"').Groups[1].Value; if ($b) { $current += $b } }
        }
        foreach ($d in Get-ChildItem -LiteralPath $scLocal -Directory -ErrorAction SilentlyContinue) {
            if ($d.Name -eq 'crashes') { Add-X 'Game crash reports' $d.FullName (Size $d.FullName) 'Star Citizen crash reports.' $true; continue }
            if ($d.Name -match '\((sc-[^)]+)\)') {
                $ver = $Matches[1]
                if ($current -and $current -notcontains $ver) {
                    Add-X 'Old game-version shader cache' $d.FullName (Size $d.FullName) "Star Citizen shader cache for $ver. You have $($current -join ', ') installed; this old version's cache is never used again." $true
                }
            }
        }
    }

    # 2. Update downloads / caches of apps that re-download what they need
    $nvOta = "$PD\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts"
    if (Test-Path -LiteralPath $nvOta) { Add-X 'Old update downloads' $nvOta (Get-GRFolderAgeSplit $nvOta 30) 'NVIDIA App update packages not touched in 30+ days (recent ones are kept).' $true 'olderthan' '30' }
    Add-X 'Logs' "$PD\NVIDIA Corporation\NVIDIA App\Logs" (Size "$PD\NVIDIA Corporation\NVIDIA App\Logs") 'NVIDIA App log files.' $true
    $lg = "$PD\LGHUB\cache"
    if (Test-Path -LiteralPath $lg) { Add-X 'Old update downloads' $lg (Get-GRFolderAgeSplit $lg 30) 'Logitech G HUB download cache not touched in 30+ days (installed parts in "depots" are not touched).' $true 'olderthan' '30' }
    Add-X 'Launcher update files' "$PD\Ubisoft\Ubisoft Game Launcher\patch" (Size "$PD\Ubisoft\Ubisoft Game Launcher\patch") 'Ubisoft Connect self-update files (updated today - may be in use). Your call.' $false

    # 3. App caches that rebuild themselves (files in use are skipped)
    $caches = @()
    foreach ($prof in Get-ChildItem "$L\Google\Chrome\User Data" -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) {
        foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'DawnGraphiteCache', 'DawnWebGPUCache') { $caches += , @('Chrome', (Join-Path $prof.FullName $c)) }
    }
    foreach ($c in 'GrShaderCache', 'ShaderCache', 'component_crx_cache') { $caches += , @('Chrome', "$L\Google\Chrome\User Data\$c") }
    foreach ($prof in Get-ChildItem "$L\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue) {
        foreach ($c in 'cache2', 'startupCache', 'jumpListCache') { $caches += , @('Firefox', (Join-Path $prof.FullName $c)) }
    }
    foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'DawnGraphiteCache', 'DawnWebGPUCache') { $caches += , @('Discord', "$R\discord\$c") }
    foreach ($c in 'Cache', 'CachedData', 'Code Cache', 'GPUCache', 'logs', 'CachedExtensionVSIXs') { $caches += , @('VS Code', "$R\Code\$c") }
    $caches += , @('Steam', 'C:\Program Files (x86)\Steam\appcache\httpcache')
    if (-not (Get-Process steam -ErrorAction SilentlyContinue)) { $caches += , @('Steam', 'C:\Program Files (x86)\Steam\logs') }   # Steam errors if its logs vanish while it runs
    $caches += , @('Steam', 'C:\Program Files (x86)\Steam\dumps')
    foreach ($w in Get-ChildItem "$L\EpicGamesLauncher\Saved" -Directory -Filter 'webcache*' -ErrorAction SilentlyContinue) { $caches += , @('Epic', $w.FullName) }
    $caches += , @('Epic', "$L\EpicGamesLauncher\Saved\Logs")
    $caches += , @('NVIDIA', "$R\NVIDIA\ComputeCache")
    $caches += , @('NVIDIA', "$R\NVIDIA\GLCache")
    $caches += , @('Python', "$L\pip\cache")
    foreach ($c in $caches) { Add-X 'App cache (rebuilds itself)' $c[1] (Size $c[1]) "$($c[0]) cache - the app recreates it. Files in use are skipped." $true }

    # 4. Game crash reports and logs (never saves or mods)
    foreach ($g in Get-ChildItem $L -Directory -ErrorAction SilentlyContinue) {
        foreach ($s in 'Saved\Crashes', 'Saved\Logs') {
            $p = Join-Path $g.FullName $s
            if (Test-Path -LiteralPath $p) { Add-X 'Game crash reports / logs' $p (Size $p) "$($g.Name): crash reports and log files only (saves and configs are not touched)." $true }
        }
    }
    Add-X 'Game crash reports / logs' "$L\CrashReportClient" (Size "$L\CrashReportClient") 'Unreal Engine crash reporter files.' $true

    # 5. Unreal Engine global cache (you build mods - rebuilding it takes time)
    Add-X 'Unreal Engine cache' "$L\UnrealEngine\Common\DerivedDataCache" (Size "$L\UnrealEngine\Common\DerivedDataCache") 'Shared Unreal Editor cache. Rebuilds itself but makes the editor slow the next time. Your call.' $false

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
            if ($b -ge 50MB) { Add-X 'Leftover from uninstalled app?' $d.FullName $b "No installed program or running app matches '$($d.Name)'. Check before deleting - could be game saves or settings." $false }
        }
    }

    # 6b. Mod manager settings can still be in use.
    foreach ($m in "$R\Vortex", "$L\vortex-updater", "$L\Wabbajack") {
        Add-X 'Mod manager data' $m (Size $m) 'Includes Vortex/Wabbajack settings. Keep if in use.' $false
    }
    foreach ($d in Get-GRFixedDriveLetters) {
        $xv = "$d`:\XboxGames\Vortex"
        if ((Test-Path -LiteralPath $xv) -and -not (Get-ChildItem -LiteralPath $xv -Recurse -Force -File -ErrorAction SilentlyContinue | Select-Object -First 1)) {
            [void]$out.Add([pscustomobject]@{ Category = 'Empty leftover folder'; Path = $xv; Bytes = 0; Why = 'Empty folder left by an old install.'; Default = $true; Kind = 'path'; Command = '' })
        }
    }

    # 7. Steam games you have not played in 6+ months (uninstall through Steam - never deleted as files)
    $cut = [DateTimeOffset]::Now.AddDays(-180).ToUnixTimeSeconds()
    foreach ($lib in Get-GRSteamLibraries) {
        foreach ($m in Get-ChildItem (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue) {
            $t = Get-Content $m.FullName -Raw
            $appid = [regex]::Match($t, '"appid"\s+"(\d+)"').Groups[1].Value
            $name = [regex]::Match($t, '"name"\s+"([^"]+)"').Groups[1].Value
            $lp = [long]([regex]::Match($t, '"LastPlayed"\s+"(\d+)"').Groups[1].Value + '0') / 10
            $size = [long]([regex]::Match($t, '"SizeOnDisk"\s+"(\d+)"').Groups[1].Value + '0') / 10
            if ($size -lt 500MB -or $name -match 'Redistributables|3DMark') { continue }
            $dir = Join-Path $lib ('steamapps\common\' + [regex]::Match($t, '"installdir"\s+"([^"]+)"').Groups[1].Value)
            if ($lp -eq 0 -and (Test-Path -LiteralPath $dir) -and (Get-Item -LiteralPath $dir).CreationTime -gt (Get-Date).AddDays(-180)) { continue }   # installed recently, just not launched yet
            if ($lp -eq 0 -or $lp -lt $cut) {
                $when = if ($lp -eq 0) { 'never (according to Steam)' } else { [DateTimeOffset]::FromUnixTimeSeconds($lp).ToString('yyyy-MM-dd') }
                $un = ($installed | Where-Object { $_.Key -eq "Steam App $appid" } | Select-Object -First 1).UninstallString
                Add-X 'Game not played in 6+ months' "$name ($lib)" $size "Last played: $when. Ticking opens Steam's uninstall prompt - saves in the Steam Cloud stay." $false 'uninstall' $un
            }
        }
    }

    # 8. Apps you may not need (uninstall the normal way)
    $maybe = 'Microsoft Teams', 'Solitaire', 'Zoom', 'Star Wars Genesis', 'iTour', 'Opera', 'CertsUpdater'
    foreach ($p in $installed) {
        foreach ($m in $maybe) {
            if ($p.DisplayName -like "*$m*" -and $p.UninstallString) {
                Add-X 'App you may not need' $p.DisplayName ([long]$p.EstimatedSize * 1KB) 'Ticking runs its normal uninstaller.' $false 'uninstall' $p.UninstallString
            }
        }
    }
    # Optional software is always opt-in across machines.
    $removedBefore = '^(Microsoft\.XboxGamingOverlay|Microsoft\.XboxSpeechToTextOverlay|MicrosoftWindows\.Client\.WebExperience|Microsoft\.StartExperiencesApp|Microsoft\.BingWeather|Microsoft\.BingSearch|Microsoft\.GetHelp|Microsoft\.MicrosoftSolitaireCollection|MSTeams|Microsoft\.Windows\.DevHome|McAfeeWPSSparsePackage|AppUp\.IntelArcSoftware|AppUp\.IntelGraphicsExperience)$'
    $optional = '^(Microsoft\.Edge\.GameAssist|Microsoft\.BingNews|Clipchamp\.Clipchamp|Microsoft\.MicrosoftOfficeHub|Microsoft\.Getstarted|Microsoft\.People|Microsoft\.WindowsFeedbackHub|Microsoft\.Copilot|Microsoft\.OutlookForWindows|Microsoft\.Todos|Microsoft\.WindowsMaps|Microsoft\.YourPhone|MicrosoftWindows\.CrossDevice)$'
    foreach ($pkg in Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { ($_.Name -match $removedBefore -or $_.Name -match $optional) -and -not $_.NonRemovable }) {
        $b = Size (Join-Path $L "Packages\$($pkg.PackageFamilyName)")
        $why = "Optional Windows app $($pkg.Name). Ticking removes it for your account."
        Add-X 'Built-in app you may not need' $pkg.Name ([math]::Max($b, 1MB)) $why $false 'appx' $pkg.PackageFullName
    }

    # 9. Old big files in Downloads you have not touched in 6+ months
    Get-ChildItem "$u\Downloads" -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Length -ge 50MB -and $_.LastWriteTime -lt (Get-Date).AddDays(-180) } |
        ForEach-Object { Add-X 'Old download' $_.FullName $_.Length "Not changed since $($_.LastWriteTime.ToString('yyyy-MM-dd')). Your call." $false }
    $out
}

function Invoke-GRWasteActions {
    # Carries out exactly the ticked rows: delete files/folders, delete old files only, run uninstallers, remove Store apps.
    param([object[]]$Items)
    $i = 0
    foreach ($it in $Items) {
        Set-GRProgress $i $Items.Count ("Working on: " + (Split-Path $it.Path -Leaf)); $i++
        try {
            switch ($it.Kind) {
                'duplicate' {
                    if ($it.Path -eq $it.Command -or (Test-GRProtectedPath $it.Path) -or
                        -not [IO.File]::Exists($it.Command) -or -not [IO.File]::Exists($it.Path) -or
                        (Get-GRFileHash $it.Command) -ne (Get-GRFileHash $it.Path)) { throw 'Duplicate changed or original missing. Skipped.' }
                    Add-Type -AssemblyName Microsoft.VisualBasic
                    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($it.Path,'OnlyErrorDialogs','SendToRecycleBin','ThrowException')
                    Write-GRLog "DUPLICATE recycled: $($it.Path)" | Out-Null
                }
                'path'      { Remove-GRWasteItems -Paths @($it.Path) -NoProgress }
                'olderthan' {
                    $cut = (Get-Date).AddDays(-[int]$it.Command); $freed = 0L; $n = 0
                    foreach ($f in Get-ChildItem -LiteralPath $it.Path -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut }) {
                        try { $len = $f.Length; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $freed += $len; $n++ } catch { }
                    }
                    Get-ChildItem -LiteralPath $it.Path -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending |
                        ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } }
                    Write-GRLog ("WASTE deleted {0} old files from {1} ({2})" -f $n, $it.Path, (Format-GRSize $freed))
                }
                'uninstall' {
                    $appid = [regex]::Match([string]$it.Command, 'steam://uninstall/(\d+)').Groups[1].Value
                    if (-not $it.Command) { Write-GRLog "WASTE no uninstaller found for: $($it.Path)" | Out-Null; [pscustomobject]@{ GRFailed = $it.Path } }
                    elseif ($appid) {
                        # Steam shows one uninstall prompt at a time and ignores the rest, so do one game at a time and wait
                        # until Steam really removed it (its appmanifest is gone) before starting the next.
                        Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', $it.Command -WindowStyle Hidden
                        Set-GRProgress ($i - 1) $Items.Count ("Confirm the uninstall in Steam: " + $it.Path)
                        $gone = $false
                        for ($w = 0; $w -lt 600 -and -not $gone; $w++) { Start-Sleep -Milliseconds 500; $gone = -not (Test-GRSteamAppInstalled $appid) }
                        if ($gone) { Write-GRLog "WASTE Steam uninstalled: $($it.Path)" | Out-Null }
                        else { Write-GRLog "WASTE still installed (Steam prompt cancelled or not answered in 5 min): $($it.Path)" | Out-Null; [pscustomobject]@{ GRFailed = $it.Path } }
                    }
                    else { Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', $it.Command -WindowStyle Hidden -Wait; Write-GRLog "WASTE ran uninstaller: $($it.Path)" | Out-Null }
                }
                'appx'      { Remove-AppxPackage -Package $it.Command -ErrorAction Stop; Write-GRLog "WASTE removed Store app: $($it.Path)" }
                'settings'  { Start-Process $it.Command; Write-GRLog "WASTE opened Settings for: $($it.Path)" }
            }
        } catch { Write-GRLog "WASTE error: $($it.Path) : $($_.Exception.Message)" | Out-Null; [pscustomobject]@{ GRFailed = $it.Path } }
    }
    Set-GRProgress $Items.Count $Items.Count 'Finished'
}

function Test-GRSteamAppInstalled([string]$AppId) {
    foreach ($lib in Get-GRSteamLibraries) { if (Test-Path -LiteralPath (Join-Path $lib "steamapps\appmanifest_$AppId.acf")) { return $true } }
    $false
}

function Remove-GRWasteItems {
    # Deletes exactly the listed files/folders (used only after the user confirmed the list).
    param([string[]]$Paths, [switch]$NoProgress)
    $i = 0
    foreach ($p in $Paths) {
        if (-not $NoProgress) { Set-GRProgress $i $Paths.Count ("Deleting: " + (Split-Path $p -Leaf)) }; $i++
        try {
            $len = if (Test-Path -LiteralPath $p -PathType Container) { Get-GRDirectorySizeFast $p } else { (Get-Item -LiteralPath $p -Force).Length }
            Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop
            Write-GRLog ("WASTE deleted: {0} ({1})" -f $p, (Format-GRSize $len))
        } catch { Write-GRLog "WASTE error: $p : $($_.Exception.Message)" }
    }
}

Export-ModuleMember -Function *-GR*
