# GameReady optimize checks. Only settings with an authoritative source are included; each row cites it.
# Settings without a documented scripting method are not changed by script - the row opens the Windows Settings page instead.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

function New-GROptRow {
    param($Id, $Name, $Now, $Recommend, $Source, $SettingsUri = '', [string]$Action = '')
    [pscustomobject]@{ Id = $Id; Name = $Name; Now = $Now; Note = "$Recommend  [Source: $Source]"
        SettingsUri = $SettingsUri; Action = $Action }
}

function Get-GROptimizeStatus {
    $rows = @()

    # Power plan / power mode
    $scheme = (powercfg /getactivescheme) -replace '^.*\((.*)\).*$', '$1'
    $rows += New-GROptRow 'Power' 'Power plan / power mode' $scheme `
        'Plugged in: use "Best performance" (Settings > System > Power & battery). Microsoft: it "can help the CPU run at higher performance when needed" but laptops may "run warmer". If the mode cannot be changed, a custom plan is active.' `
        'support.microsoft.com - Change the power mode for your Windows PC; Tips to improve PC performance' 'ms-settings:powersleep' 'Under Power mode (plugged in), choose Best performance.'

    # Game Mode, HAGS, windowed games, background recording - no documented scripting method
    $rows += New-GROptRow 'GameMode' 'Game Mode' 'open Settings to check' `
        'Keep ON. Microsoft: it "Helps achieve a more stable frame rate" and stops Windows Update driver installs during play. On by default.' `
        'support.xbox.com - Use Game Mode while gaming on PC' 'ms-settings:gaming-gamemode' 'Make sure Game Mode is On.'
    $rows += New-GROptRow 'Windowed' 'Optimizations for windowed games' 'open Settings to check' `
        'Turn ON. Microsoft: "improves gaming performance for DirectX 10 and DirectX 11 games running in windowed and borderless windowed modes" and reduces frame latency.' `
        'support.microsoft.com - Optimizations for windowed games in Windows 11' 'ms-settings:display-advancedgraphics-default' 'Turn Optimizations for windowed games On.'
    $rows += New-GROptRow 'HAGS' 'Hardware-accelerated GPU scheduling' 'open Settings to check' `
        'Optional. Microsoft: "users should not notice any significant changes"; file feedback if you see regressions.' `
        'devblogs.microsoft.com/directx - Hardware Accelerated GPU Scheduling' 'ms-settings:display-advancedgraphics'
    $rows += New-GROptRow 'GameDVR' 'Background recording (Game Bar "Record last")' 'open Settings to check' `
        'Your choice. Turn OFF if you do not use instant replay. Microsoft does not publish a performance figure for it.' `
        'support.xbox.com - Record game clips with Game Bar' 'ms-settings:gaming-gamedvr' 'If you don''t use instant replay, turn off Record what happened / background recording.'

    # Startup apps (documented read via Win32_StartupCommand)
    $startup = @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue)
    $rows += New-GROptRow 'Startup' 'Startup apps' ("{0} entries" -f $startup.Count) `
        ('Turn off ones you do not need at boot. Microsoft: startup apps "can impact both the speed of your startup and the overall performance". Found: ' + (($startup | Select-Object -ExpandProperty Name -Unique) -join ', ')) `
        'support.microsoft.com - Configure startup applications in Windows' 'ms-settings:startupapps' 'Turn off apps you don''t need at startup (keep ThrottleStop''s task, MSI Afterburner, audio/driver tools).'

    # Memory integrity (documented read via Win32_DeviceGuard)
    $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
    $hvci = if ($dg -and ($dg.SecurityServicesRunning -contains 2)) { 'ON' } else { 'OFF' }
    $rows += New-GROptRow 'HVCI' 'Memory integrity (core isolation)' $hvci `
        'Info only - not changed by this app. It protects against malicious drivers; Microsoft says newer CPUs (Kaby Lake and later) have less performance impact.' `
        'learn.microsoft.com - Enable virtualization-based protection of code integrity' 'windowsdefender://coreisolation'

    # Network
    $nics = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up'
    $nicText = ($nics | ForEach-Object { "$($_.Name) ($($_.InterfaceDescription), $($_.LinkSpeed))" }) -join '; '
    if (-not $nicText) { $nicText = 'no connected adapter' }
    $rows += New-GROptRow 'Network' 'Network connection' $nicText `
        'Use the Network test button for ping/jitter. TCP "Nagle" tweaks are NOT applied: Microsoft "does not recommend changing the default value without careful study".' `
        'learn.microsoft.com - Registry entry to control TCP acknowledgment behavior' 'ms-settings:network-status'

    # RAM (info only)
    $os = Get-CimInstance Win32_OperatingSystem
    $usedPct = [math]::Round((1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize) * 100)
    $top = Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 5 |
        ForEach-Object { '{0} {1:N1} GB' -f $_.ProcessName, ($_.WorkingSet64 / 1GB) }
    $rows += New-GROptRow 'RAM' 'Memory (RAM)' ("{0}% in use of {1:N0} GB" -f $usedPct, ($os.TotalVisibleMemorySize / 1MB)) `
        ('Close heavy apps before gaming. No "RAM cleaner": no authoritative source shows clearing standby memory helps. Top users now: ' + ($top -join ', ')) `
        'none found for RAM cleaners (deliberately not included)' 'taskmgr'

    # Storage Sense
    $rows += New-GROptRow 'StorageSense' 'Storage Sense (automatic cleanup)' 'open Settings to check' `
        'Turn ON so Windows cleans temp files automatically. Microsoft: by default it runs "when disk space is running low".' `
        'learn.microsoft.com - Storage Sense' 'ms-settings:storagesense' 'Turn Storage Sense On (automatic temp cleanup).'

    $rows
}

function Invoke-GRNetworkTest {
    param([string[]]$Targets = @('1.1.1.1', '8.8.8.8'), [int]$Count = 20)
    foreach ($t in $Targets) {
        $times = @(); $lost = 0
        $p = New-Object System.Net.NetworkInformation.Ping
        try {
            for ($i = 0; $i -lt $Count; $i++) {
                try { $r = $p.Send($t, 1000); if ($r.Status -eq 'Success') { $times += $r.RoundtripTime } else { $lost++ } } catch { $lost++ }
                if ($i + 1 -lt $Count) { Start-Sleep -Milliseconds 200 }
            }
        } finally { $p.Dispose() }
        if ($times.Count -eq 0) { Write-GRLog "NETWORK $t - no replies, loss $lost/$Count"; continue }
        $avg = ($times | Measure-Object -Average).Average
        $jitter = 0
        if ($times.Count -gt 1) { $d = for ($k = 1; $k -lt $times.Count; $k++) { [math]::Abs($times[$k] - $times[$k - 1]) }; $jitter = ($d | Measure-Object -Average).Average }
        $line = '{0}: avg {1:N0} ms, min {2} ms, max {3} ms, jitter {4:N1} ms, loss {5}/{6}' -f $t, $avg,
            ($times | Measure-Object -Minimum).Minimum, ($times | Measure-Object -Maximum).Maximum, $jitter, $lost, $Count
        Write-GRLog "NETWORK $line"
    }
}

Export-ModuleMember -Function *-GR*
