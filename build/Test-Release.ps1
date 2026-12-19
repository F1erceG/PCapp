param([Parameter(Mandatory)][string]$Zip,[Parameter(Mandatory)][string]$Metadata)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$parent = [IO.Path]::GetTempPath().TrimEnd('\')
$stage = Join-Path $parent ('PC-Tuner-Test-' + [guid]::NewGuid().ToString('N'))
$source = Join-Path $stage 'PC Tuner'
$installed = Join-Path $stage "Someone's PC\PC Tuner"
$desktop = Join-Path $stage 'Redirected Desktop'
$meta = [IO.File]::ReadAllText($Metadata) | ConvertFrom-Json
function Assert-Release($condition,$text) { if (-not $condition) { throw $text } }
try {
    Import-Module (Join-Path $root 'GameReady.Update.psm1') -Force -DisableNameChecking
    $update = Get-Module GameReady.Update
    $files = @(& $update { param($m,$zipPath,$dir) Expand-GRRelease $m $zipPath $dir } $meta $Zip $source)
    Assert-Release (-not (Compare-Object -ReferenceObject @(Get-GRPackageFiles $root) -DifferenceObject $files)) 'Non-distributable files found.'
    Assert-Release (-not ($files -match '(?i)(backup|journal|^logs|\.reg$|\.json$|\.dpapi$|current\.|\.lnk$)')) 'Private data in release.'
    $bad = [IO.File]::ReadAllText($Metadata) | ConvertFrom-Json
    $bad.version = '99.99.99'
    Assert-Release (-not (& $update { param($m) Test-GRReleaseSignature $m } $bad)) 'Forged metadata accepted.'
    foreach ($file in $files -match '\.psm?1$') {
        $tokens=$errors=$null
        [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $source $file),[ref]$tokens,[ref]$errors)
        if ($errors) { throw "$file failed parser checks. $errors" }
    }
    $setup = Join-Path $source 'GameReady.Install.ps1'
    & $setup -NoLaunch -Destination $installed -Desktop $desktop
    $ws = New-Object -ComObject WScript.Shell
    $link = Join-Path $desktop 'PC Tuner.lnk'
    Assert-Release ([IO.File]::Exists($link) -and $ws.CreateShortcut($link).Arguments.Contains((Join-Path $installed 'GameReady.ps1'))) 'No functioning desktop shortcut.'
    $current = Join-Path $installed 'Themes\current.json'
    [IO.File]::WriteAllText($current,'{"Name":"Vesper"}')
    $protected = Join-Path $installed 'Themes\backup_original.json'
    [IO.File]::WriteAllText($protected,'original')
    [IO.File]::WriteAllText((Join-Path $installed 'README.txt'),'outdated')
    & $setup -NoLaunch -Destination $installed -Desktop $desktop
    Assert-Release (@(Get-ChildItem -LiteralPath $desktop -Filter '*.lnk').Count -eq 1) 'Duplicate shortcut.'
    Assert-Release ([IO.File]::ReadAllText((Join-Path $installed 'README.txt')) -ne 'outdated') 'Repair did not replace app file.'
    $versionPath = Join-Path $installed 'VERSION'
    [IO.File]::WriteAllText($versionPath,'0.0.1')
    $app = Join-Path $installed 'GameReady.ps1'
    [IO.File]::WriteAllText($app,'outdated')
    $um = Import-Module (Join-Path $installed 'GameReady.Update.psm1') -PassThru -Force -DisableNameChecking
    & $um {
        param($metadataPath, $zipPath)
        $script:testMeta = $metadataPath; $script:testZip = $zipPath
        $script:testCompact = Join-Path (Split-Path $zipPath) 'PC-Tuner-update.pkg'
        $script:checks = 0; $script:full = 0; $script:small = 0
        function script:Receive-GRFile($uri,$path,$maxBytes,$timeout) {
            if (-not $path) {
                $script:checks++
                if ($script:checks -eq 1) { throw 'Transient connection failure' }
                return [IO.File]::ReadAllText($script:testMeta)
            }
            if ($uri -like '*/PC-Tuner-update.pkg') {
                $script:small++
                [IO.File]::Copy($script:testCompact,$path)
            } else {
                $script:full++
                [IO.File]::Copy($script:testZip,$path)
            }
        }
    } $Metadata $Zip
    $busy = [IO.File]::Open((Join-Path $installed '.pc-update.lock'),'OpenOrCreate','ReadWrite','None')
    try {
        Assert-Release ($null -eq (Invoke-GRUpdate -Quiet -SkipIfBusy)) 'Second launch ran during update.'
        Assert-Release ([IO.File]::ReadAllText($app) -eq 'outdated') 'Busy updater changed files.'
    } finally { $busy.Dispose() }
    if (-not (Invoke-GRUpdate -Quiet)) { throw (Get-Content (Join-Path $installed 'Logs\*.log') -Tail 1) }
    Assert-Release ([IO.File]::ReadAllText($app) -ne 'outdated' -and [IO.File]::ReadAllText($versionPath).Trim() -eq $meta.version) 'Update did not install.'
    Assert-Release (& $um { $script:checks -eq 2 -and $script:small -eq 1 -and $script:full -eq 0 }) 'Retry or compact update failed.'
    $wrong = [IO.File]::ReadAllText($Metadata) | ConvertFrom-Json
    $wrong.compact.assets = '0' * 64
    Assert-Release (-not (& $um { param($m) Test-GRReleaseSignature $m -Compact } $wrong.compact)) 'Altered asset list accepted.'
    $art = Join-Path $installed 'Themes\Stealth\preview.png'
    $originalArt = (Get-FileHash -LiteralPath $art).Hash
    [IO.File]::WriteAllText($art,'corrupt')
    [IO.File]::WriteAllText($versionPath,'0.0.1')
    Assert-Release (Invoke-GRUpdate -Quiet) 'Full update fallback failed.'
    Assert-Release ((Get-FileHash -LiteralPath $art).Hash -eq $originalArt -and (& $um { $script:full -eq 1 })) 'Missing artwork was not repaired.'
    Write-Host 'Verified automatic retry, compact update, signed asset checks and full fallback.'
    Assert-Release (-not (Invoke-GRUpdate -Quiet)) 'Duplicate update attempted.'
    Assert-Release ([IO.File]::ReadAllText($protected) -eq 'original' -and [IO.File]::ReadAllText($current) -eq '{"Name":"Vesper"}') 'Lost local state.'
    $before = [IO.File]::ReadAllText($app)
    $themes = Import-Module (Join-Path $installed 'GameReady.Themes.psm1') -Force -PassThru -DisableNameChecking
    & $themes {
        function Set-GRFolderPalette($Palette) { if ($Palette -notin 'Default','Standard','Vesper') { throw $Palette }; 12 }
        function Set-GRFileIcons($Name) { 49 }
        function Restore-GRFileIcons { 49 }
        function Set-GRExplorerOrder([switch]$Restore) { 5 }
        function Update-GRShellIcons { }
        if ((Set-GRExplorerLook) -notmatch 'File types 49' -or (Set-GRExplorerLook -Restore) -notmatch 'Explorer views 5') { throw 'Explorer integration failed.' }
        if ($script:Themes.Count -ne 9 -or @($script:Themes.Values | Where-Object { $_.ContainsKey('Taskbar') }).Count) { throw 'Unexpected per-theme glass override.' }
        if (@($script:Themes.Values | Where-Object { $_.Align -ne 'Left' }).Count) { throw 'Desktop icons must start on the left.' }
        function Get-ItemProperty { [pscustomobject]@{ Wallpaper = 'original.png' } }
        function Write-GRLog {}
        $fallback = Get-GRScreens -screens @()
        if ($fallback.Id -or $fallback.W -le 0 -or $fallback.H -le 0 -or $fallback.Wallpaper -ne 'original.png') { throw 'Wallpaper fallback failed.' }
        $dual = @(Get-GRScreens -screens @('first|1920|1080|a.png','second|2560|1600|b.png'))
        if ($dual.Count -ne 2 -or $dual[1].W -ne 2560 -or $dual[0].Wallpaper -ne 'a.png') { throw 'Per-display wallpaper parsing failed.' }
        if ($script:WhMods['windows-11-taskbar-styler'] -ne 'SimplyTransparent' -or
            $script:WhMods['windows-11-start-menu-styler'] -ne 'TranslucentStartMenu' -or
            $script:WhMods['windows-11-notification-center-styler'] -ne 'TranslucentShell' -or
            $script:WhMods['windows-11-file-explorer-styler'] -ne 'Translucent Explorer11') { throw 'Unexpected shared glass settings.' }
    }
    [IO.File]::WriteAllText($app,'original')
    [IO.File]::WriteAllText($versionPath,'0.0.1')
    $locked = [IO.File]::Open($versionPath,'Open','Read','Read')
    try {
        $failed = $false
        try { Install-GRFiles $source $installed @('GameReady.ps1','VERSION') } catch { $failed = $true }
        Assert-Release ($failed -and [IO.File]::ReadAllText($app) -eq 'original') 'Rollback failed on a locked destination.'
    } finally { $locked.Dispose() }
    [IO.File]::WriteAllText($app,$before)
    & $um { function script:Receive-GRFile { throw 'Offline' } }
    $offline = $false
    Assert-Release (-not (Invoke-GRUpdate -Quiet -Failed ([ref]$offline)) -and $offline) 'Offline status missing.'
    Write-Host "Verified $($files.Count) package entries, signatures, installer, reinstallation, updater, offline startup and rollback."
} finally {
    if ([IO.Path]::GetDirectoryName($stage) -eq $parent -and [IO.Path]::GetFileName($stage) -like 'PC-Tuner-Test-*' -and [IO.Directory]::Exists($stage)) {
        Remove-Item -LiteralPath $stage -Force -Recurse
    }
}
