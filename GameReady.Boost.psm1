# GameReady "Game Boost": temporarily stops background services/apps that games don't need.
# Services are STOPPED, never disabled - they come back after a restart or with Undo-GRBoost.
# Anything with an open window, tuning tools, audio, network, security, Xbox/launchers are never touched.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

$script:StateFile = Join-Path $PSScriptRoot 'boost_state.json'

# Service name (or wildcard) -> why it is safe to pause while gaming
$script:BoostServices = [ordered]@{
    'DiagTrack'                       = 'Windows telemetry'
    'WSearch'                         = 'Search indexing (search still works; indexing resumes after)'
    'Spooler'                         = 'Printing'
    'PcaSvc'                          = 'Program Compatibility Assistant'
    'TrkWks'                          = 'Distributed link tracking'
    'lfsvc'                           = 'Geolocation'
    'PhoneSvc'                        = 'Phone/telephony service'
    'CDPSvc'                          = 'Connected Devices Platform (Phone Link)'
    'CDPUserSvc_*'                    = 'Connected Devices Platform user service'
    'SSDPSRV'                         = 'Network device discovery'
    'DoSvc'                           = 'Delivery Optimization (update sharing)'
    'UsoSvc'                          = 'Update Orchestrator (no update scans while playing)'
    'wuauserv'                        = 'Windows Update (no downloads while playing)'
    'BITS'                            = 'Background transfers used by Windows Update'
    'Apple Mobile Device Service'     = 'Apple device sync'
    'Bonjour Service'                 = 'Apple network discovery'
    'GooglePlayGamesServices-*'       = 'Google Play Games background service'
    'IntelTraceAgentService'          = 'Intel diagnostic tracing'
    'IntelGraphicsSoftwareService'    = 'Intel graphics app (Intel GPU unused in Discrete mode)'
    'LGHUBUpdaterService'             = 'Logitech G HUB updater (G HUB itself keeps running)'
    'UDCService'                      = 'Lenovo Universal Device Client (telemetry/messaging)'
}

# Background processes (no window) -> why
$script:BoostProcesses = [ordered]@{
    'PhoneExperienceHost'        = 'Phone Link'
    'CrossDeviceService'         = 'Phone Link / cross-device'
    'WidgetBoard'                = 'Widgets'
    'WidgetService'              = 'Widgets'
    'MicrosoftStartFeedProvider' = 'Start/News feed'
    'EdgeGameAssist'             = 'Edge Game Assist overlay'
    'GeminiAppLauncher'          = 'Gemini launcher'
    'GeminiCrashpadHandler'      = 'Gemini crash handler'
    'CoreTelemetryPlugin'        = 'Lenovo telemetry plugin'
    'MessagingPlugin'            = 'Lenovo messaging plugin'
    'msedge'                     = 'Edge running in the background (skipped if Edge has a window open)'
}

# Never touched, even if they appear above by mistake
$script:Protected = 'claude', 'Code', 'bash', 'copilot-runtime', 'node', 'ThrottleStop', 'MSIAfterburner', 'RTSS', 'RTSSHooksLoader64',
    'LegionSpace', 'nvcontainer', 'Discord', 'firefox', 'steam', 'EpicGamesLauncher', 'GalaxyClient', 'XboxPcAppFT', 'lghub', 'lghub_agent', 'powershell'

function Get-GRBoostPlan {
    # What Boost would do right now (read-only).
    $plan = @()
    foreach ($pattern in $script:BoostServices.Keys) {
        foreach ($s in Get-Service -Name $pattern -ErrorAction SilentlyContinue) {
            if ($s.Status -eq 'Running') { $plan += [pscustomobject]@{ Kind = 'Service'; Name = $s.Name; Display = $s.DisplayName; Why = $script:BoostServices[$pattern] } }
        }
    }
    $edgeHasWindow = [bool](Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
    foreach ($name in $script:BoostProcesses.Keys) {
        if ($script:Protected -contains $name) { continue }
        if ($name -eq 'msedge' -and $edgeHasWindow) { continue }
        $procs = @(Get-Process -Name $name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -eq 0 })
        if ($procs) { $plan += [pscustomobject]@{ Kind = 'App'; Name = $name; Display = "$name ($($procs.Count) process(es))"; Why = $script:BoostProcesses[$name] } }
    }
    $plan
}

function Invoke-GRBoost {
    # The CPU undervolt depends on ThrottleStop running; start it if it isn't.
    if (-not (Get-Process ThrottleStop -ErrorAction SilentlyContinue) -and (Get-ScheduledTask -TaskName 'ThrottleStop' -ErrorAction SilentlyContinue)) {
        Start-ScheduledTask -TaskName 'ThrottleStop'
        Write-GRLog 'BOOST: ThrottleStop was not running - started it (CPU undervolt)'
    }
    # Keep unwanted apps out of startup (some add themselves back after updates).
    if (Test-Path $script:StartupFile) { $n = Remove-GRStartupApps; if ($n) { Write-GRLog "BOOST: removed $n startup entr(ies) that came back" } }
    $plan = @(Get-GRBoostPlan)
    $stopped = @()
    $i = 0
    foreach ($p in $plan) {
        Set-GRProgress $i $plan.Count "Game Boost: pausing $($p.Display)"; $i++
        try {
            if ($p.Kind -eq 'Service') {
                Stop-Service -Name $p.Name -Force -ErrorAction Stop
                $stopped += $p.Name
                Write-GRLog "BOOST stopped service: $($p.Name) - $($p.Why)"
            } else {
                Get-Process -Name $p.Name -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -eq 0 } | Stop-Process -Force -ErrorAction Stop
                Write-GRLog "BOOST closed background app: $($p.Name) - $($p.Why)"
            }
        } catch { Write-GRLog "BOOST could not pause $($p.Name): $($_.Exception.Message)" }
    }
    $prev = if (Test-Path $script:StateFile) { @((Get-Content $script:StateFile -Raw | ConvertFrom-Json).Services) } else { @() }
    @{ Services = @($prev + $stopped | Select-Object -Unique); Time = (Get-Date).ToString('s') } | ConvertTo-Json | Set-Content $script:StateFile
    Set-GRProgress $plan.Count $plan.Count 'Game Boost finished'
    Write-GRLog ("BOOST done: {0} services stopped, {1} background apps closed" -f $stopped.Count, @($plan | Where-Object Kind -eq 'App').Count)
    [pscustomobject]@{ Services = $stopped.Count; Apps = @($plan | Where-Object Kind -eq 'App').Count }
}

function Undo-GRBoost {
    if (-not (Test-Path $script:StateFile)) { Write-GRLog 'BOOST undo: nothing to undo'; return 0 }
    $names = @((Get-Content $script:StateFile -Raw | ConvertFrom-Json).Services)
    $i = 0
    foreach ($n in $names) {
        Set-GRProgress $i $names.Count "Restarting $n"; $i++
        try { Start-Service -Name $n -ErrorAction Stop; Write-GRLog "BOOST undo started: $n" } catch { Write-GRLog "BOOST undo: $n did not start ($($_.Exception.Message)) - Windows starts it again when needed" }
    }
    Remove-Item $script:StateFile -Force
    Set-GRProgress $names.Count $names.Count 'Undo finished'
    Write-GRLog 'BOOST undo done (closed apps such as Widgets/Phone Link reopen when you use them)'
    $names.Count
}

# Optional: boost automatically 2 minutes after you log in.
$script:AutoTask = 'GameReady auto boost'
function Get-GRAutoBoost { [bool](Get-ScheduledTask -TaskName $script:AutoTask -ErrorAction SilentlyContinue) }
function Set-GRAutoBoost {
    param([bool]$On)
    if (-not $On) { Unregister-ScheduledTask -TaskName $script:AutoTask -Confirm:$false -ErrorAction SilentlyContinue; Write-GRLog 'Auto boost turned off'; return }
    $mod = Join-Path $PSScriptRoot 'GameReady.Boost.psm1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"Import-Module '$mod' -DisableNameChecking; Invoke-GRBoost | Out-Null`""
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $trigger.Delay = 'PT2M'
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -RunLevel Highest -LogonType Interactive
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    Register-ScheduledTask -TaskName $script:AutoTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
        -Description 'PC Tuner Game Boost at logon (stops, never disables, background services).' -Force | Out-Null
    Write-GRLog 'Auto boost turned on (2 minutes after logon)'
}

# ---- Startup apps you chose not to start with Windows. Removed from the Run keys (documented startup location);
# re-applied at every auto boost because some apps add themselves back. Backed up so "Restore startup apps" can undo it.
$script:StartupFile = Join-Path $PSScriptRoot 'startup_backup.json'
$script:StartupBlock = 'ApplePhotoStreams', 'iCloudDrive', 'iCloudPhotos', 'iCloudServices', 'iTunesHelper', 'Sideloadly Daemon',
    'EADM', 'EpicGamesLauncher', 'GalaxyClient', 'GogGalaxy', 'Steam', 'Gemini', 'GoogleUpdaterTaskUser*', 'org.whispersystems.signal-desktop'
$script:RunKeys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'

function Remove-GRStartupApps {
    $backup = @()
    if (Test-Path $script:StartupFile) {
        $raw = Get-Content $script:StartupFile -Raw | ConvertFrom-Json
        if ($raw.PSObject.Properties.Name -contains 'value') { $raw = $raw.value }   # older wrapped format
        $backup = @($raw | ForEach-Object { $_ })
    }
    $removed = 0
    foreach ($key in $script:RunKeys) {
        if (-not (Test-Path $key)) { continue }
        $props = (Get-ItemProperty $key).PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }
        foreach ($p in $props) {
            if (-not ($script:StartupBlock | Where-Object { $p.Name -like $_ })) { continue }
            if (-not ($backup | Where-Object { $_.Key -eq $key -and $_.Name -eq $p.Name })) {
                $backup += [pscustomobject]@{ Key = $key; Name = $p.Name; Value = [string]$p.Value }
            }
            try { Remove-ItemProperty -Path $key -Name $p.Name -ErrorAction Stop; $removed++; Write-GRLog "STARTUP removed: $($p.Name)" | Out-Null }
            catch { Write-GRLog "STARTUP could not remove $($p.Name): $($_.Exception.Message)" | Out-Null }
        }
    }
    ConvertTo-Json -InputObject @($backup) | Set-Content $script:StartupFile
    $removed
}

function Restore-GRStartupApps {
    if (-not (Test-Path $script:StartupFile)) { Write-GRLog "STARTUP restore: nothing backed up" | Out-Null; return 0 }
    $raw = Get-Content $script:StartupFile -Raw | ConvertFrom-Json
    if ($raw.PSObject.Properties.Name -contains 'value') { $raw = $raw.value }   # older wrapped format
    $backup = @($raw | ForEach-Object { $_ })
    foreach ($b in $backup) {
        try { New-ItemProperty -Path $b.Key -Name $b.Name -Value $b.Value -PropertyType String -Force -ErrorAction Stop | Out-Null; Write-GRLog "STARTUP restored: $($b.Name)" | Out-Null }
        catch { Write-GRLog "STARTUP restore failed: $($b.Name): $($_.Exception.Message)" | Out-Null }
    }
    Remove-Item $script:StartupFile -Force
    $backup.Count
}

# ---- Lean services: permanently DISABLE services you don't need (Undo restores the original startup types).
# Source for "OK to disable": Microsoft Learn, "Security guidelines for system services in Windows Server 2016" (closest official guidance).
$script:LeanFile = Join-Path $PSScriptRoot 'lean_services_backup.json'
$script:LeanServices = [ordered]@{
    'dmwappushservice' = 'Device management push (MDM) - Microsoft: OK to disable'
    'MapsBroker'       = 'Downloaded maps - Microsoft: OK to disable'
    'lfsvc'            = 'Geolocation (apps lose location; automatic time zone stops) - Microsoft: OK to disable'
    'PcaSvc'           = 'Program Compatibility Assistant - Microsoft: OK to disable'
    'WalletService'    = 'Wallet - Microsoft: OK to disable'
    'icssvc'           = 'Mobile hotspot - Microsoft: OK to disable'
    'lltdsvc'          = 'Network Map discovery - Microsoft: OK to disable'
    'DiagTrack'        = 'Telemetry - Microsoft gives no guidance; disabled because you asked for no background telemetry'
}
function Set-GRLeanServices {
    $backup = if (Test-Path $script:LeanFile) { Get-Content $script:LeanFile -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
    $i = 0
    foreach ($name in $script:LeanServices.Keys) {
        Set-GRProgress $i $script:LeanServices.Count "Disabling $name"; $i++
        $svc = Get-CimInstance Win32_Service -Filter "Name='$name'" -ErrorAction SilentlyContinue
        if (-not $svc) { Write-GRLog "LEAN $name not present"; continue }
        if (-not ($backup.PSObject.Properties.Name -contains $name)) { $backup | Add-Member -NotePropertyName $name -NotePropertyValue $svc.StartMode }
        try {
            Stop-Service -Name $name -Force -ErrorAction SilentlyContinue
            Set-Service -Name $name -StartupType Disabled -ErrorAction Stop
            Write-GRLog "LEAN disabled: $name ($($script:LeanServices[$name])); was $($svc.StartMode)"
        } catch { Write-GRLog "LEAN could not disable $name : $($_.Exception.Message)" }
    }
    $backup | ConvertTo-Json | Set-Content $script:LeanFile
    Set-GRProgress $script:LeanServices.Count $script:LeanServices.Count 'Finished'
}
function Undo-GRLeanServices {
    if (-not (Test-Path $script:LeanFile)) { Write-GRLog 'LEAN undo: nothing to restore'; return }
    $backup = Get-Content $script:LeanFile -Raw | ConvertFrom-Json
    foreach ($p in $backup.PSObject.Properties) {
        $mode = switch ($p.Value) { 'Auto' { 'Automatic' } 'Manual' { 'Manual' } 'Disabled' { 'Disabled' } default { 'Manual' } }
        try { Set-Service -Name $p.Name -StartupType $mode -ErrorAction Stop; if ($mode -eq 'Automatic') { Start-Service -Name $p.Name -ErrorAction SilentlyContinue }; Write-GRLog "LEAN restored: $($p.Name) -> $mode" } catch { Write-GRLog "LEAN restore failed: $($p.Name) : $($_.Exception.Message)" }
    }
    Remove-Item $script:LeanFile -Force
}
function Get-GRLeanStatus {
    foreach ($name in $script:LeanServices.Keys) {
        $s = Get-CimInstance Win32_Service -Filter "Name='$name'" -ErrorAction SilentlyContinue
        if ($s) { [pscustomobject]@{ Name = $name; StartMode = $s.StartMode; State = $s.State; Why = $script:LeanServices[$name] } }
    }
}

# ---- Weekly auto-maintenance: safe cleanup by itself, popup only when drivers need a decision.
$script:MaintTask = 'GameReady weekly maintenance'
function Invoke-GRAutoMaintenance {
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Drivers.psm1') -DisableNameChecking
    Write-GRLog 'AUTO maintenance started'
    Invoke-GRClean -Ids 'UserTemp', 'WinTemp', 'DeliveryOpt', 'WER'
    $drivers = @(Get-GRWindowsUpdateDrivers | Where-Object Default)
    Write-GRLog ("AUTO maintenance finished; driver updates available: {0}" -f $drivers.Count)
    if ($drivers.Count -gt 0) {
        $list = ($drivers | ForEach-Object { " - $($_.Title)" }) -join "`n"
        $r = (New-Object -ComObject WScript.Shell).Popup("PC Tuner weekly check: $($drivers.Count) driver update(s) available:`n`n$list`n`nOpen GameReady to install?", 0, 'GameReady', 0x24)
        if ($r -eq 6) { Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$(Join-Path $PSScriptRoot 'GameReady.ps1')`"" }
    }
}
function Get-GRAutoMaintenance { [bool](Get-ScheduledTask -TaskName $script:MaintTask -ErrorAction SilentlyContinue) }
function Set-GRAutoMaintenance {
    param([bool]$On)
    if (-not $On) { Unregister-ScheduledTask -TaskName $script:MaintTask -Confirm:$false -ErrorAction SilentlyContinue; Write-GRLog 'Weekly auto-maintenance turned off'; return }
    $mod = Join-Path $PSScriptRoot 'GameReady.Boost.psm1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"Import-Module '$mod' -DisableNameChecking; Invoke-GRAutoMaintenance`""
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '19:00'
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -RunLevel Highest -LogonType Interactive
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
    Register-ScheduledTask -TaskName $script:MaintTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
        -Description 'PC Tuner: weekly safe cleanup (temp >7 days, Delivery Optimization cache, error reports) and driver check.' -Force | Out-Null
    Write-GRLog 'Weekly auto-maintenance turned on (Sundays 19:00, or at next logon if missed)'
}

Export-ModuleMember -Function *-GR*
