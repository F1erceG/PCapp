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
        foreach ($s in Get-Service -Name $pattern -ErrorAction Ignore) {
            if ($s.Status -ne 'Running' -or -not $s.CanStop) { continue }
            if ($s.DependentServices | Where-Object Status -ne 'Stopped') { continue }
            $plan += [pscustomobject]@{ Kind = 'Service'; Name = $s.Name; Display = $s.DisplayName; Why = $script:BoostServices[$pattern] }
        }
    }
    $edgeHasWindow = [bool](Get-Process msedge -ErrorAction Ignore | Where-Object { $_.MainWindowHandle -ne 0 })
    foreach ($name in $script:BoostProcesses.Keys) {
        if ($script:Protected -contains $name) { continue }
        if ($name -eq 'msedge' -and $edgeHasWindow) { continue }
        $procs = @(Get-Process -Name $name -ErrorAction Ignore | Where-Object { $_.MainWindowHandle -eq 0 })
        if ($procs) { $plan += [pscustomobject]@{ Kind = 'App'; Name = $name; Display = "$name ($($procs.Count) process(es))"; Why = $script:BoostProcesses[$name] } }
    }
    $plan
}

function Save-GRBoostData($Data,[string]$Path) {
    $text = ConvertTo-Json -InputObject $Data -Depth 5
    $tmp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($tmp,$text,[Text.Encoding]::UTF8)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($tmp,$Path,[NullString]::Value) }
        else { [IO.File]::Move($tmp,$Path) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

function Invoke-GRBoost {
    $failed = 0; $apps = 0; $stopped = 0
    if (-not (Get-Process ThrottleStop -ErrorAction Ignore)) {
        $task = Get-ScheduledTask -TaskName 'ThrottleStop' -ErrorAction Ignore
        if ($task -and $task.State -eq 'Ready') {
            try {
                Start-ScheduledTask -TaskName 'ThrottleStop' -ErrorAction Stop
                Write-GRLog 'BOOST requested ThrottleStop startup' | Out-Null
            } catch { $failed++; Write-GRLog "BOOST ThrottleStop startup failed: $_" | Out-Null }
        }
    }
    if (Test-Path -LiteralPath $script:StartupFile) { Remove-GRStartupApps | Out-Null }
    $services = @()
    if ([IO.File]::Exists($script:StateFile)) {
        $services = @(([IO.File]::ReadAllText($script:StateFile) | ConvertFrom-Json -ErrorAction Stop).Services | Where-Object { $_ })
    }
    $plan = @(Get-GRBoostPlan)
    $i = 0
    foreach ($p in $plan) {
        Set-GRProgress $i $plan.Count "Game Boost: pausing $($p.Display)"; $i++
        try {
            if ($p.Kind -eq 'Service') {
                # Write the undo record before changing a service. Do not cascade into dependent services.
                $services = @($services + $p.Name | Select-Object -Unique)
                Save-GRBoostData @{Services=$services;Time=(Get-Date).ToString('s')} $script:StateFile
                Stop-Service -Name $p.Name -ErrorAction Stop
                $stopped++
            } else {
                $procs = @(Get-Process -Name $p.Name -ErrorAction Ignore)
                if (-not $procs -or ($procs | Where-Object MainWindowHandle -ne 0)) { continue }
                $procs | Stop-Process -Force -ErrorAction Stop
                $apps++
            }
            Write-GRLog "BOOST paused $($p.Name)" | Out-Null
        } catch { $failed++; Write-GRLog "BOOST could not pause $($p.Name): $_" | Out-Null }
    }
    Set-GRProgress $plan.Count $plan.Count 'Game Boost finished'
    Write-GRLog "BOOST paused $stopped services, closed $apps apps, $failed failures" | Out-Null
    [pscustomobject]@{ Services=$stopped; Apps=$apps; Failed=$failed }
}

function Undo-GRBoost {
    $changed = 0; $pending = @()
    if ([IO.File]::Exists($script:StateFile)) {
        $names = @(([IO.File]::ReadAllText($script:StateFile) | ConvertFrom-Json -ErrorAction Stop).Services | Where-Object { $_ })
        foreach ($name in $names) {
            Set-GRProgress $changed $names.Count "Restarting $name"
            try {
                if ($name -match '[\*\?\[\]]' -or -not ($script:BoostServices.Keys | Where-Object { $name -like $_ })) { throw 'Unexpected service in undo state' }
                if ((Get-Service -Name $name -ErrorAction Stop).Status -ne 'Running') {
                    Start-Service -Name $name -ErrorAction Stop
                    $changed++
                }
            } catch { $pending += $name; Write-GRLog "BOOST undo failed for $name : $_" | Out-Null }
        }
        if ($pending) { Save-GRBoostData @{Services=$pending} $script:StateFile }
        else { Remove-Item -LiteralPath $script:StateFile -Force -ErrorAction Stop }
    }
    [pscustomobject]@{Changed=$changed;Failed=$pending.Count}
}

$script:AutoTask = 'GameReady auto boost'
$script:MaintTask = 'GameReady weekly maintenance'
function Test-GRBoostTask([string]$Name) {
    $t = Get-ScheduledTask -TaskName $Name -ErrorAction Ignore
    [bool]($t -and $t.State -ne 'Disabled')
}
function Get-GRAutoBoost { Test-GRBoostTask $script:AutoTask }
function Get-GRAutoMaintenance { Test-GRBoostTask $script:MaintTask }
function Set-GRAutoBoost([bool]$On) { Set-GRBoostTask $script:AutoTask $On }
function Set-GRAutoMaintenance([bool]$On) { Set-GRBoostTask $script:MaintTask $On }
function Set-GRBoostTask([string]$Name,[bool]$On) {
    $ErrorActionPreference = 'Stop'
    if ($On) {
        $user = "$env:USERDOMAIN\$env:USERNAME"
        if ($Name -eq $script:AutoTask) {
            $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
            $trigger.Delay = 'PT2M'
            $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
            $command = 'Invoke-GRBoost | Out-Null'
        } else {
            $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '19:00'
            $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
            $command = 'Invoke-GRAutoMaintenance'
        }
        $mod = $PSCommandPath.Replace("'","''")
        $log = (Join-Path $PSScriptRoot 'Logs\automation.log').Replace("'","''")
        $cmd = "`$ErrorActionPreference='Stop'; try { Import-Module '$mod' -DisableNameChecking; $command } catch { Add-Content -LiteralPath '$log' -Value ((Get-Date -Format s) + ' ' + `$_.Exception.Message); exit 1 }"
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $encoded"
        $principal = New-ScheduledTaskPrincipal -UserId $user -RunLevel Highest -LogonType Interactive
        Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "PC Tuner $Name" -Force | Out-Null
    } elseif (Get-ScheduledTask -TaskName $Name -ErrorAction Ignore) {
        Unregister-ScheduledTask -TaskName $Name -Confirm:$false
    }
    if ((Test-GRBoostTask $Name) -ne $On) { throw "$Name state did not change." }
    Write-GRLog "$Name enabled: $On" | Out-Null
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
            Save-GRBoostData $backup $script:StartupFile
            try { Remove-ItemProperty -Path $key -Name $p.Name -ErrorAction Stop; $removed++; Write-GRLog "STARTUP removed: $($p.Name)" | Out-Null }
            catch { Write-GRLog "STARTUP could not remove $($p.Name): $($_.Exception.Message)" | Out-Null }
        }
    }
    if ($backup) { Save-GRBoostData $backup $script:StartupFile }
    $removed
}

function Restore-GRStartupApps {
    $changed = 0; $pending = @()
    if ([IO.File]::Exists($script:StartupFile)) {
        $raw = [IO.File]::ReadAllText($script:StartupFile) | ConvertFrom-Json -ErrorAction Stop
        if ($raw.PSObject.Properties.Name -contains 'value') { $raw = $raw.value }
        foreach ($b in $raw) {
            try {
                if ($b.Key -notin $script:RunKeys -or -not ($script:StartupBlock | Where-Object { $b.Name -like $_ })) { throw 'Unrecognized startup entry' }
                New-ItemProperty -LiteralPath $b.Key -Name $b.Name -Value $b.Value -PropertyType String -Force -ErrorAction Stop | Out-Null
                $changed++
            } catch { $pending += $b; Write-GRLog "STARTUP restore failed for $($b.Name): $_" | Out-Null }
        }
        if ($pending) { Save-GRBoostData $pending $script:StartupFile }
        else { Remove-Item -LiteralPath $script:StartupFile -Force -ErrorAction Stop }
    }
    [pscustomobject]@{Changed=$changed;Failed=$pending.Count}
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
    $backup = if ([IO.File]::Exists($script:LeanFile)) { [IO.File]::ReadAllText($script:LeanFile) | ConvertFrom-Json -ErrorAction Stop } else { [pscustomobject]@{} }
    $i = 0; $changed = 0; $failed = 0
    foreach ($name in $script:LeanServices.Keys) {
        Set-GRProgress $i $script:LeanServices.Count "Disabling $name"; $i++
        try {
            $svc = Get-CimInstance Win32_Service -Filter "Name='$name'" -ErrorAction Stop
            if (-not $svc -or $svc.StartMode -eq 'Disabled') { continue }
            if (-not $backup.PSObject.Properties[$name]) {
                $backup | Add-Member -NotePropertyName $name -NotePropertyValue ([pscustomobject]@{ Mode=$svc.StartMode; Running=($svc.State -eq 'Running') })
            }
            Save-GRBoostData $backup $script:LeanFile
            if ($svc.State -eq 'Running') { Stop-Service -Name $name -ErrorAction Stop }
            Set-Service -Name $name -StartupType Disabled -ErrorAction Stop
            $changed++
            Write-GRLog "LEAN disabled $name ($($script:LeanServices[$name]))" | Out-Null
        } catch { $failed++; Write-GRLog "LEAN could not disable $name : $_" | Out-Null }
    }
    [pscustomobject]@{Changed=$changed;Failed=$failed}
}
function Undo-GRLeanServices {
    $changed = 0; $pending = @{}
    if ([IO.File]::Exists($script:LeanFile)) {
        $backup = [IO.File]::ReadAllText($script:LeanFile) | ConvertFrom-Json -ErrorAction Stop
        foreach ($p in $backup.PSObject.Properties) {
            try {
                if (-not $script:LeanServices.Contains($p.Name)) { throw 'Unexpected service in backup' }
                if ($p.Value -is [string]) { $mode=$p.Value; $running=$mode -eq 'Auto' }
                else { $mode=$p.Value.Mode; $running=$p.Value.Running }
                if ($mode -eq 'Auto') { $mode='Automatic' }
                if ($mode -notin 'Automatic','Manual','Disabled') { throw 'Unknown startup type' }
                Set-Service -Name $p.Name -StartupType $mode -ErrorAction Stop
                if ($running) { Start-Service -Name $p.Name -ErrorAction Stop }
                $changed++
            } catch { $pending[$p.Name]=$p.Value; Write-GRLog "LEAN restore failed for $($p.Name): $_" | Out-Null }
        }
        if ($pending.Count) { Save-GRBoostData $pending $script:LeanFile }
        else { Remove-Item -LiteralPath $script:LeanFile -Force -ErrorAction Stop }
    }
    [pscustomobject]@{Changed=$changed;Failed=$pending.Count}
}
function Get-GRLeanStatus {
    foreach ($name in $script:LeanServices.Keys) {
        $s = Get-CimInstance Win32_Service -Filter "Name='$name'" -ErrorAction SilentlyContinue
        if ($s) { [pscustomobject]@{ Name = $name; StartMode = $s.StartMode; State = $s.State; Why = $script:LeanServices[$name] } }
    }
}

# ---- Weekly auto-maintenance: safe cleanup by itself, popup only when drivers need a decision.
function Invoke-GRAutoMaintenance {
    Import-Module (Join-Path $PSScriptRoot 'GameReady.Drivers.psm1') -DisableNameChecking
    Write-GRLog 'AUTO maintenance started'
    Invoke-GRClean -Ids 'UserTemp', 'WinTemp', 'DeliveryOpt'
    $drivers = @(Get-GRWindowsUpdateDrivers | Where-Object Default)
    Write-GRLog ("AUTO maintenance finished; driver updates available: {0}" -f $drivers.Count)
    if ($drivers.Count -gt 0) {
        $list = ($drivers | ForEach-Object { " - $($_.Title)" }) -join "`n"
        $r = (New-Object -ComObject WScript.Shell).Popup("PC Tuner weekly check: $($drivers.Count) driver update(s) available:`n`n$list`n`nOpen PC Tuner to install?", 0, 'PC Tuner', 0x24)
        if ($r -eq 6) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$(Join-Path $PSScriptRoot 'GameReady.ps1')`"" }
    }
}
Export-ModuleMember -Function *-GR*
