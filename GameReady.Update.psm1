# All machines use the same public GitHub release. Only the publisher has the signing key.
$script:Releases = 'https://github.com/F1erceG/PCapp/releases'

function Get-GRPackageFiles([string]$Root) {
    # Never recursively package the working folder. It may contain private backup and log files.
    'GameReady.ps1','GameReady.Install.ps1','GameReady.Update.psm1','terminal-live.ps1','theme-finish.ps1',
        'Start PC Tuner.cmd','Install PC Tuner.cmd','README.txt','update-key.xml'
    foreach ($module in 'Boost','Core','Desktop','Downloads','Drivers','Explorer','FileIcons','Fullscreen','Icons','Optimize','Organize','Themes','Tuning','Waste','YouTube') {
        "GameReady.$module.psm1"
    }
    foreach ($view in 'MainUI','OrganizeUI','ThemesUI','TuningUI','Style','Helper') { "GameReady.$view.ps1" }
    foreach ($icon in 'AI','Apps','Archives','Certificates','Default','Desktop','Dev','Documents','Downloads',
        'GameReady','Games','Installers','Launchers','Military','Mobile','Mods','Music','Other','PC Tools','Photos','Saves','Videos') {
        "Icons\$icon.ico"
    }
    foreach ($theme in 'Terminal','Obsidian','Midnight','Stealth','Vesper','Aurora','Outrun','Abyss','Solstice') {
        foreach ($asset in 'wall_2560x1600.png','wall_2880x1620.png','preview.png','recycle_empty.ico','recycle_full.ico','recycle_empty.png','recycle_full.png') {
            "Themes\$theme\$asset"
        }
    }
    'VERSION'
}

function Set-GRShortcut {
    param([string]$Root = $PSScriptRoot, [string]$Desktop = [Environment]::GetFolderPath('DesktopDirectory'))
    $ErrorActionPreference = 'Stop'
    if (-not $Desktop) { throw 'Windows could not locate the desktop.' }
    [void][IO.Directory]::CreateDirectory($Desktop)
    $ws = New-Object -ComObject WScript.Shell
    $launch = Join-Path $Root 'GameReady.ps1'
    $icon = Join-Path $Root 'Icons\GameReady.ico'
    try {
        $theme = ([IO.File]::ReadAllText((Join-Path $Root 'Themes\current.json')) | ConvertFrom-Json).Name
        if ($theme -match '^[a-z0-9]+$') {
            $candidate = Join-Path $Root "Icons\Palettes\$theme\GameReady.ico"
            if ([IO.File]::Exists($candidate)) { $icon = $candidate }
        }
    } catch { }
    $link = Join-Path $Desktop 'PC Tuner.lnk'
    if ([IO.File]::Exists($link)) {
        $existing = $ws.CreateShortcut($link)
        if ($existing.Arguments -notmatch 'GameReady\.ps1' -and $existing.TargetPath -notmatch 'Start PC Tuner\.cmd$') {
            throw 'A shortcut for a different program already uses the name PC Tuner.'
        }
    }
    $sc = $ws.CreateShortcut($link)
    $exe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $arguments = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $launch + '"'
    if ($sc.TargetPath -ne $exe -or $sc.Arguments -ne $arguments -or $sc.IconLocation -ne "$icon,0" -or $sc.WorkingDirectory -ne $Root) {
        $sc.TargetPath = $exe
        $sc.Arguments = $arguments
        $sc.IconLocation = "$icon,0"
        $sc.WorkingDirectory = $Root
        $sc.Description = 'PC Tuner'
        $sc.Save()
    }
    foreach ($oldName in 'GameReady.lnk','RigPrime.lnk') {
        $old = Join-Path $Desktop $oldName
        if ([IO.File]::Exists($old) -and $ws.CreateShortcut($old).Arguments.Contains($launch) -and [IO.File]::Exists($link)) {
            Remove-Item -LiteralPath $old
        }
    }
}

function Write-GRUpdateLog([string]$Line) {
    try {
        $folder = [IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot 'Logs'))
        $path = Join-Path $folder.FullName ('GameReady_{0:yyyyMMdd}.log' -f (Get-Date))
        [IO.File]::AppendAllText($path, ('{0:yyyy-MM-dd HH:mm:ss}  UPDATE {1}' -f (Get-Date), $Line) + [Environment]::NewLine)
    } catch {}
}

function Get-GRAssetDigest([string]$Root) {
    # Bind the compact package to the exact bundled art, excluding runtime files.
    $entries = foreach ($name in Get-GRPackageFiles $Root) {
        if ($name -notmatch '^(Icons|Themes)\\') { continue }
        $file = Join-Path $Root $name
        if (-not [IO.File]::Exists($file)) { return '' }
        $name + '|' + (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash
    }
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(($entries -join '|')))).Replace('-','') }
    finally { $hash.Dispose() }
}

function Test-GRReleaseSignature($Manifest, [switch]$Compact) {
    if ($Manifest.version -cnotmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}$' -or
        $Manifest.sha256 -cnotmatch '^[A-F0-9]{64}$' -or
        ([long]$Manifest.size -lt 1 -or [long]$Manifest.size -gt 250MB)) { return $false }
    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    $rsa.PersistKeyInCsp = $false
    try {
        $rsa.FromXmlString([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'update-key.xml')))
        $message = "PCapp|$($Manifest.version)|$($Manifest.size)|$($Manifest.sha256)"
        if ($Compact) {
            if ($Manifest.assets -cnotmatch '^[A-F0-9]{64}$') { return $false }
            $message += "|assets|$($Manifest.assets)"
        }
        $bytes = [Text.Encoding]::ASCII.GetBytes($message)
        $rsa.VerifyData($bytes, 'SHA256', [Convert]::FromBase64String($Manifest.signature))
    } finally { $rsa.Dispose() }
}

function Receive-GRFile([string]$Uri, [string]$Path, [int]$MaxBytes, [int]$Timeout) {
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $client = [Net.Http.HttpClient]::new()
    $client.DefaultRequestHeaders.UserAgent.ParseAdd('PC-Tuner/1')
    $client.DefaultRequestHeaders.CacheControl = [Net.Http.Headers.CacheControlHeaderValue]::new()
    $client.DefaultRequestHeaders.CacheControl.NoCache = $true
    $client.MaxResponseContentBufferSize = $MaxBytes
    $client.Timeout = [TimeSpan]::FromSeconds($Timeout)
    try {
        $pending = $client.GetByteArrayAsync($Uri)
        if (-not $pending.Wait([TimeSpan]::FromSeconds($Timeout))) { throw 'GitHub timed out.' }
        $bytes = $pending.GetAwaiter().GetResult()
        if ($Path) { [IO.File]::WriteAllBytes($Path, $bytes) }
        else { [Text.Encoding]::UTF8.GetString($bytes) }
    } finally { $client.Dispose() }
}

function Receive-GRUpdateFile([string]$Uri, [string]$Path, [int]$MaxBytes, [int]$Timeout) {
    try { Receive-GRFile $Uri $Path $MaxBytes $Timeout }
    catch {
        Write-GRUpdateLog 'Download interrupted. Retrying once.'
        Start-Sleep -Milliseconds 400
        Receive-GRFile $Uri $Path $MaxBytes $Timeout
    }
}

function Expand-GRRelease($Manifest, [string]$Zip, [string]$Stage, [switch]$Compact) {
    $ErrorActionPreference = 'Stop'
    if (-not (Test-GRReleaseSignature $Manifest -Compact:$Compact)) { throw 'Invalid release signature.' }
    if ($Compact -and (Get-GRAssetDigest $PSScriptRoot) -cne $Manifest.assets) { throw 'Bundled artwork has changed.' }
    if ((Get-Item -LiteralPath $Zip).Length -ne $Manifest.size -or
        (Get-FileHash -LiteralPath $Zip -Algorithm SHA256).Hash -cne $Manifest.sha256) { throw 'Download failed verification.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($Zip)
    $files = @()
    try {
        $total = 0L
        foreach ($entry in $archive.Entries) {
            $path = $entry.FullName.Replace('\','/')
            if ($path -notmatch '^PC Tuner/((?:GameReady(?:\.[A-Za-z0-9]+)?\.psm?1|terminal-live\.ps1|theme-finish\.ps1|(?:Install|Start) PC Tuner\.cmd|README\.txt|update-key\.xml|VERSION|Icons/[A-Za-z0-9 ]+\.ico|Themes/[A-Za-z0-9]+/(?:preview\.png|wall_\d+x\d+\.png|recycle_(?:empty|full)\.(?:ico|png))))$') {
                throw 'Unexpected path in update.'
            }
            $name = $Matches[1].Replace('/','\')
            $total += $entry.Length
            if ($name -in $files -or $total -gt 400MB) { throw 'Invalid archive contents.' }
            $dest = Join-Path $Stage $name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$dest)
            $files += $name
        }
    } finally { $archive.Dispose() }
    foreach ($file in Get-GRPackageFiles $PSScriptRoot) {
        if ($Compact -and $file -match '^(Icons|Themes)\\') { continue }
        if ($file -notin $files) { throw "Missing $file in release." }
    }
    if ([IO.File]::ReadAllText((Join-Path $Stage VERSION)).Trim() -cne $Manifest.version) { throw 'Incorrect release version.' }
    $files
}

function Install-GRFiles([string]$Source, [string]$Destination, [string[]]$Files) {
    # Stage only application files on the destination volume. Commit VERSION last.
    $ErrorActionPreference = 'Stop'
    $root = [IO.Directory]::CreateDirectory($Destination).FullName
    $work = [IO.Directory]::CreateDirectory((Join-Path $root ('.pc-install-' + [guid]::NewGuid().ToString('N')))).FullName
    $written = [Collections.Generic.Stack[object]]::new()
    $keepBackup = $false
    try {
        $plans = foreach ($file in (@($Files | Where-Object { $_ -ne 'VERSION' }) + 'VERSION')) {
            $target = Join-Path $root $file
            $parent = [IO.Path]::GetDirectoryName($target)
            for ($dir = $parent; $dir -ne $root; $dir = [IO.Path]::GetDirectoryName($dir)) {
                if (-not $dir -or ([IO.Directory]::Exists($dir) -and ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint))) {
                    throw 'Unexpected installation directory.'
                }
            }
            $from = Join-Path $Source $file
            if ([IO.File]::Exists($target) -and (Get-FileHash -LiteralPath $from).Hash -eq (Get-FileHash -LiteralPath $target).Hash) { continue }
            $temp = Join-Path $work ([guid]::NewGuid().ToString('N'))
            [IO.File]::Copy($from, $temp)
            [pscustomobject]@{ File = $target; Temp = $temp; Backup = "$temp.bak" }
        }
        foreach ($p in $plans) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p.File))
            if ([IO.File]::Exists($p.File)) { [IO.File]::Replace($p.Temp,$p.File,$p.Backup) }
            else { [IO.File]::Move($p.Temp,$p.File) }
            $written.Push($p)
        }
    } catch {
        while ($written.Count) {
            $p = $written.Pop()
            try {
                if ([IO.File]::Exists($p.Backup)) { [IO.File]::Copy($p.Backup,$p.File,$true) }
                else { [IO.File]::Delete($p.File) }
            } catch { $keepBackup = $true }
        }
        if ($keepBackup) { throw "Rollback incomplete. Recovery files in $work" }
        throw
    } finally {
        if (-not $keepBackup -and [IO.Path]::GetDirectoryName($work) -eq $root) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-GRUpdate([switch]$Quiet, [switch]$SkipIfBusy, [ref]$Failed) {
    $ErrorActionPreference = 'Stop'
    if ($Failed) { $Failed.Value = $false }
    $lock = $null; $stage = $null; $notice = $null
    try {
        try {
            $lock = [IO.File]::Open((Join-Path $PSScriptRoot '.pc-update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -isnot [IO.IOException] -or ($cause.HResult -band 0xffff) -notin 32,33) { throw }
            Write-GRUpdateLog 'Another launch is already checking for updates.'
            if ($SkipIfBusy) { return $null }
            return $false
        }
        $version = [version][IO.File]::ReadAllText((Join-Path $PSScriptRoot 'VERSION')).Trim()
        $metadata = Receive-GRUpdateFile "$script:Releases/latest/download/update.json" '' 16384 6 | ConvertFrom-Json
        if (-not (Test-GRReleaseSignature $metadata)) { throw 'Untrusted release signature.' }
        if ([version]$metadata.version -le $version) { Write-GRUpdateLog "Up to date (v$version)."; return $false }
        $temp = [IO.Path]::GetTempPath()
        $stage = [IO.Directory]::CreateDirectory((Join-Path $temp ('PCapp-' + [guid]::NewGuid().ToString('N')))).FullName
        $zip = Join-Path $stage 'PC-Tuner-portable.zip'
        Write-GRUpdateLog "Downloading v$($metadata.version)."
        if (-not $Quiet) {
            try {
                Add-Type -AssemblyName System.Windows.Forms
                $notice = [Windows.Forms.NotifyIcon]::new()
                $notice.Icon = [Drawing.SystemIcons]::Information
                $notice.Visible = $true
                $notice.ShowBalloonTip(5000, 'PC Tuner', "Updating to v$($metadata.version). PC Tuner will open automatically.", 'Info')
            } catch { }
        }
        $base = "$script:Releases/download/v$($metadata.version)"
        $files = @()
        $small = $metadata.compact
        if ($small -and $small.version -ceq $metadata.version) {
            try {
                if (-not (Test-GRReleaseSignature $small -Compact)) { throw 'Invalid compact signature.' }
                $source = [IO.Directory]::CreateDirectory((Join-Path $stage 'compact')).FullName
                $patch = Join-Path $stage 'PC-Tuner-update.zip'
                Receive-GRUpdateFile "$base/PC-Tuner-update.pkg" $patch $small.size 45
                $files = @(Expand-GRRelease $small $patch $source -Compact)
                Write-GRUpdateLog 'Verified compact update. Reusing local artwork.'
            } catch {
                $files = @()
                Write-GRUpdateLog "Using full update. $($_.Exception.GetBaseException().Message)"
            }
        }
        if (-not $files.Count) {
            $source = [IO.Directory]::CreateDirectory((Join-Path $stage 'full')).FullName
            Receive-GRUpdateFile "$base/PC-Tuner-portable.zip" $zip $metadata.size 600
            $files = @(Expand-GRRelease $metadata $zip $source)
        }
        Install-GRFiles $source $PSScriptRoot $files
        Write-GRUpdateLog "Installed v$($metadata.version)."
        return $true
    } catch {
        if ($Failed) { $Failed.Value = $true }
        Write-GRUpdateLog "Using local version. $($_.Exception.GetBaseException().Message)"
        return $false
    } finally {
        if ($notice) { $notice.Dispose() }
        if ($stage -and [IO.Path]::GetDirectoryName($stage) -eq $temp.TrimEnd('\')) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        if ($lock) { $lock.Dispose() }
    }
}

Export-ModuleMember -Function Set-GRShortcut,Get-GRPackageFiles,Install-GRFiles,Invoke-GRUpdate
