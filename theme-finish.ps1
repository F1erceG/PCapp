# Last step of a theme switch, run as the signed-in user (not admin) by the "GameReady theme finish" task:
# restarts Explorer (clearing the icon/thumbnail caches so new icons show), then lays the desktop icons out for the theme.
param([string]$Align = 'Left')
$log = Join-Path $PSScriptRoot 'Logs\theme-finish.log'
try {
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Organize.psm1') -DisableNameChecking
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Desktop.psm1') -DisableNameChecking
    $before = 0; try { $before = @(Get-GRDesktopIcons).Count } catch { }
    Add-Type -Namespace '' -Name GRTrayF -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string w);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
'@
    [GRTrayF]::PostMessage([GRTrayF]::FindWindow('Shell_TrayWnd', $null), 0x5B4, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null   # ask Explorer to exit; after 4 s it is closed by force
    for ($i = 0; $i -lt 16 -and (Get-Process explorer -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 250 }
    $graceful = -not (Get-Process explorer -ErrorAction SilentlyContinue)
    if (-not $graceful) { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep 1 }
    $d = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'; $c = 0
    Get-ChildItem $d -Force | Where-Object { $_.Name -like 'iconcache_*.db' -or $_.Name -like 'thumbcache_*.db' } |
        ForEach-Object { try { Remove-Item $_.FullName -Force -ErrorAction Stop; $c++ } catch { } }
    # After a forced close Windows brings the shell back on its own; starting explorer.exe while the shell is up opens a
    # File Explorer window instead, so in that case only start it if the taskbar hasn't come back within 3 s.
    if (-not $graceful) { for ($i = 0; $i -lt 12 -and [GRTrayF]::FindWindow('Shell_TrayWnd', $null) -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 250 } }
    $started = [GRTrayF]::FindWindow('Shell_TrayWnd', $null) -eq [IntPtr]::Zero
    if ($started) { Start-Process explorer.exe }
    # lay the icons out in the new Explorer once its desktop has loaded (so a forced close can't lose the positions)
    for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 250; try { if (@(Get-GRDesktopIcons).Count -ge $before) { break } } catch { } }
    $n = Invoke-GRDesktopArrange -Align $Align
    # Start menu and notification center run in their own processes; Windows restarts them, now with the new Windhawk styles
    Stop-Process -Name StartMenuExperienceHost, ShellExperienceHost, ShellHost -Force -ErrorAction SilentlyContinue
    "$(Get-Date -Format s) align=$Align arranged=$n graceful=$graceful caches=$c shellStarted=$started" | Add-Content $log
} catch {
    "$(Get-Date -Format s) error: $($_.Exception.Message)" | Add-Content $log
    Start-Sleep 3
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
}
