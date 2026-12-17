# Windows PowerShell. Use only a temporary profile, with recycling and process launch replaced by test doubles.
$ErrorActionPreference = 'Stop'
$app = Split-Path $PSScriptRoot
$parent = Split-Path $app
$root = Join-Path $parent ('WasteTest-' + [guid]::NewGuid().ToString('N'))
$paths = $env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData
$junction = Join-Path $root 'Sync\Downloads\link'
try {
    $env:LOCALAPPDATA = Join-Path $root 'Local'
    $env:APPDATA = Join-Path $root 'Roaming'
    $env:ProgramData = Join-Path $root 'Shared'
    foreach ($sub in 'Tool','Sync\My Docs','Sync\Downloads','Sync\Downloads\Mods','Sync\Downloads\excluded',
        'Sync\My Docs\SaveGames','Local\Google\Chrome\User Data\Default\Cache','Local\Google\Chrome\User Data\Default\Code Cache',
        'Local\Google\Chrome\User Data\Default\GPUCache','Local\Mozilla\Firefox\Profiles\one\cache2','Local\NVIDIA\GLCache',
        'Local\NVIDIA\DXCache','Roaming\discord\Cache','Shared\LGHUB\cache','Steam\steamapps\common\One',
        'Steam\steamapps\common\Unsure','Outside\child') {
        [void][IO.Directory]::CreateDirectory((Join-Path $root $sub))
    }
    foreach ($m in 'Core','Waste') { Copy-Item -LiteralPath "$app\GameReady.$m.psm1" -Destination "$root\Tool" }
    $module = Import-Module "$root\Tool\GameReady.Waste.psm1" -Force -PassThru -DisableNameChecking
    New-Item -ItemType Junction -Path $junction -Target "$root\Outside" | Out-Null
    & $module {
        param($root,$junction)
        $docs = "$root\Sync\My Docs"
        $download = "$root\Sync\Downloads"
        $source = "$docs\keep.zip"
        $copy = "$download\copy.zip"
        function Assert-Waste($test,$name) { if (-not $test) { throw $name }; Write-Host "PASS $name" }
        function Get-GRLibraryFolders { @{ $docs='Documents'; $download='Downloads' } }
        function Get-GRSteamLibraries { "$root\Steam" }
        function Get-GRFixedDriveLetters { }
        function Get-GRInstalledPrograms { [pscustomobject]@{DisplayName='Zoom'; Publisher='Sample'; EstimatedSize=2048; UninstallString='unexpected-command'} }
        function Get-AppxPackage { }
        function Get-Process { [pscustomobject]@{ ProcessName='steam' } }
        function Get-GRDirectorySizeFast { 3MB }
        function Test-GRSteamAppInstalled { $false }
        function Start-Process($FilePath,$ArgumentList) { $script:opened += $FilePath }
        function Send-GRFileToRecycleBin($path) { $script:recycled += $path }
        function Remove-GRFolderContents($Path,$MinAgeDays) { $script:cleaned += $MinAgeDays; @{ Freed=2MB; Skipped=$script:skip } }
        $script:opened = @(); $script:recycled = @(); $script:cleaned = @(); $script:skip = 0

        $bytes = [byte[]]::new(20MB)
        foreach ($p in $source, $copy) { [IO.File]::WriteAllBytes($p,$bytes) }
        $bytes[-1] = 77
        [IO.File]::WriteAllBytes("$download\other.zip",$bytes)
        $bytes = $null
        foreach ($p in "$download\a.txt","$docs\b.txt","$download\Mods\protected.txt","$docs\SaveGames\protected.txt",
            "$root\Outside\child\hidden.txt","$download\excluded\ignore.txt") { [IO.File]::WriteAllText($p, 'equal') }
        $matchesFound = @(Find-GRDuplicateFiles -Roots "$root\Sync","$download\",$docs,"$junction\child" -MinSize 1 -ExcludeLike '*\excluded*')
        Assert-Waste ($matchesFound.Count -eq 2 -and $matchesFound[0].Keep -eq $source -and $matchesFound[0].Duplicates.Count -eq 1 -and $matchesFound[0].Duplicates[0] -eq $copy) 'SHA-256 verifies full contents even with identical first MB'
        Assert-Waste ($matchesFound[1].Duplicates.Count -eq 1 -and $matchesFound[1].Duplicates[0] -eq "$download\a.txt") 'Overlapping roots, exclusions, saves, mods and junction descendants'
        $manifest = '"appid" "321" "name" "One" "installdir" "One" "LastPlayed" "1" "SizeOnDisk" "1000000000"'
        [IO.File]::WriteAllText("$root\Steam\steamapps\appmanifest_321.acf",$manifest)
        [IO.File]::WriteAllText("$root\Steam\steamapps\appmanifest_333.acf",$manifest)
        Assert-Waste (@(Get-GRSteamManifest).Count -eq 1) 'Steam ID must match manifest filename'
        $rows = @(Get-GRWasteList)
        Assert-Waste ($source -notin $rows.Path -and @($rows | Where-Object Path -eq $copy).Count -eq 1 -and ($rows|Where-Object Path -eq $copy).Kind -eq 'duplicate') 'No duplicate archive row or selectable keeper'
        Assert-Waste (@($rows | Where-Object { $_.Path -match '\\(Google|Mozilla|NVIDIA)\\' }).Count -eq 0) 'No duplicate core browser or shader cache targets'
        Assert-Waste (@($rows | Where-Object Default).Count -eq 1 -and ($rows|Where-Object Default).Path -like '*\discord\Cache') 'Only known disposable cache preselected'
        Assert-Waste (($rows|Where-Object Path -like '*\Unsure').Kind -eq 'review') 'Unrecognized Steam folders only open for review'
        $game = $rows | Where-Object Kind -eq 'uninstall'
        $appRow = $rows | Where-Object Path -eq 'Zoom'
        Assert-Waste ($game.Command -eq 'steam://uninstall/321' -and $appRow.Kind -eq 'settings') 'Uninstall targets contain only validated Steam URI or Settings'
        [void](Invoke-GRWasteActions -Items @($game,$appRow))
        Assert-Waste (($script:opened -join ',') -eq 'steam://uninstall/321,ms-settings:appsfeatures') 'No arbitrary uninstaller launched'
        $dup = $rows | Where-Object Path -eq $copy
        [void](Invoke-GRWasteActions -Items @($dup,$dup))
        Assert-Waste ($script:recycled.Count -eq 1 -and $script:recycled[0] -eq $copy) 'Repeated row only recycled once'
        [IO.File]::WriteAllText($copy,'changed')
        $bad = @($dup, @{ Kind='duplicate'; Path=$source; Command=$source }, @{ Kind='path'; Path="$download\Mods" },
            @{ Kind='path'; Path=$junction }, @{ Kind='settings'; Path='fake'; Command='bad' },
            @{ Kind='uninstall'; Path='not Steam'; Command='steam://uninstall/321 extra' },
            @{ Kind='olderthan'; Path="$root\Shared\LGHUB\cache"; Command='1' }, @{ Kind='path'; Path="$root\Sync" })
        $fail = @(Invoke-GRWasteActions -Items $bad)
        Assert-Waste ($fail.Count -eq $bad.Count -and $script:recycled.Count -eq 1 -and $script:opened.Count -eq 2 -and $script:cleaned.Count -eq 0) 'Unsafe, changed and invalid rows all return GRFailed'
        $script:skip = 1
        $result = Invoke-GRWasteActions -Items @(@{ Kind='olderthan'; Path="$root\Shared\LGHUB\cache"; Command='30' })
        Assert-Waste ($result.GRFailed -eq "$root\Shared\LGHUB\cache" -and $script:cleaned[0] -eq 30) 'Age filter passed to Core and locked files reported'
    } $root $junction
} finally {
    $env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData = $paths
    if ($module) { Remove-Module $module }
    $resolved = [IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($resolved) -ne $parent -or [IO.Path]::GetFileName($resolved) -notmatch '^WasteTest-[0-9a-f]{32}$') { throw 'Unexpected test folder' }
    if ([IO.Directory]::Exists($junction)) { [IO.Directory]::Delete($junction,$false) }
    if ([IO.Directory]::Exists($resolved)) { [IO.Directory]::Delete($resolved,$true) }
}
