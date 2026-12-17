param(
    [string]$Destination = (Join-Path $env:LOCALAPPDATA 'Programs\PC Tuner'),
    [string]$Desktop = [Environment]::GetFolderPath('DesktopDirectory'),
    [switch]$NoLaunch
)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'GameReady.Update.psm1') -Force -DisableNameChecking
$folder = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
# A previous portable copy can own scheduled tasks, wallpaper paths and undo history.
# Upgrade that copy in place when its shortcut or readout identifies it unambiguously.
if (-not $PSBoundParameters.ContainsKey('Destination') -and -not [IO.File]::Exists((Join-Path $folder 'GameReady.ps1'))) {
    $paths = @()
    $shell = New-Object -ComObject WScript.Shell
    foreach ($name in 'PC Tuner.lnk','GameReady.lnk','RigPrime.lnk') {
        $shortcut = Join-Path $Desktop $name
        if ([IO.File]::Exists($shortcut)) { $paths += $shell.CreateShortcut($shortcut).Arguments }
    }
    if (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue) {
        $paths += (Get-ScheduledTask -TaskName 'GameReady terminal readout' -ErrorAction SilentlyContinue).Actions.Arguments
    }
    foreach ($line in $paths) {
        if ($line -notmatch '\s-File\s+"?([A-Z]:\\[^"]+)\\(?:GameReady|terminal-live)\.ps1"?\s*$') { continue }
        $old = [IO.Path]::GetFullPath($Matches[1])
        if ($old -eq $PSScriptRoot -or $old.StartsWith([IO.Path]::GetTempPath(),[StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not $old.StartsWith("$env:USERPROFILE\",[StringComparison]::OrdinalIgnoreCase)) { continue }
        if (([IO.File]::Exists((Join-Path $old 'GameReady.Core.psm1'))) -and
            [IO.File]::Exists((Join-Path $old 'GameReady.Themes.psm1')) -and
            [IO.File]::Exists((Join-Path $old 'GameReady.ps1'))) {
            $folder = $old
            break
        }
    }
}
$installed = Join-Path $folder 'VERSION'
if ($folder -ne $PSScriptRoot) {
    $sourceVersion = [version][IO.File]::ReadAllText((Join-Path $PSScriptRoot VERSION)).Trim()
    if ([IO.File]::Exists($installed) -and [version][IO.File]::ReadAllText($installed).Trim() -gt $sourceVersion) {
        Write-Host 'Keeping the newer installed version.'
    } else {
        Write-Host "Installing PC Tuner $sourceVersion ..."
        Install-GRFiles $PSScriptRoot $folder @(Get-GRPackageFiles $PSScriptRoot)
    }
}
Set-GRShortcut -Root $folder -Desktop $Desktop
Write-Host "PC Tuner is ready. Desktop shortcut created for $folder"
if (-not $NoLaunch) {
    $app = Join-Path $folder 'GameReady.ps1'
    Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $app + '"')
}
