# GameReady tuning status, back-to-stock / restore, and the weekly reminder task.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

# ThrottleStop is portable: use the running copy, else look in <drive>:\ThrottleStop and Program Files on every drive.
$script:TSExe = @(@((Get-Process ThrottleStop -ErrorAction SilentlyContinue | Select-Object -First 1).Path) +
    @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.Root 'ThrottleStop\ThrottleStop.exe' }) +
    @("$env:ProgramFiles\ThrottleStop\ThrottleStop.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) }) | Select-Object -First 1
if (-not $script:TSExe) { $script:TSExe = Join-Path $env:SystemDrive 'ThrottleStop\ThrottleStop.exe' }   # not installed: paths simply won't exist
$script:TSDir = Split-Path $script:TSExe
$script:TSIni = Join-Path $script:TSDir 'ThrottleStop.ini'
$script:ABExe = "${env:ProgramFiles(x86)}\MSI Afterburner\MSIAfterburner.exe"
# Afterburner keeps one profile per graphics card: take the main card's (NVIDIA/AMD first)
$script:ABCfg = @(Get-ChildItem "${env:ProgramFiles(x86)}\MSI Afterburner\Profiles" -Filter 'VEN_*.cfg' -ErrorAction SilentlyContinue |
    Sort-Object { $_.Name -notmatch '^VEN_(10DE|1002)' }, { -$_.Length }) | Select-Object -First 1 -ExpandProperty FullName
if (-not $script:ABCfg) { $script:ABCfg = "${env:ProgramFiles(x86)}\MSI Afterburner\Profiles\none.cfg" }
$script:BackupDir = Join-Path $PSScriptRoot 'TuningBackup'
$script:ReminderTask = 'GameReady weekly reminder'

function ConvertFrom-GRFivr {
    # ThrottleStop stores offsets in Intel's format: bits 31..21 = signed offset in 1/1024 V.
    param([string]$Hex)
    $v = [Convert]::ToUInt32(($Hex -replace '^0x', ''), 16) -shr 21
    if ($v -ge 1024) { $v -= 2048 }
    [math]::Round($v / 1.024, 1)
}

function Get-GRIniValue([string]$Text, [string]$Key) {
    if ($Text -match "(?m)^$([regex]::Escape($Key))=(.*)$") { $Matches[1].Trim() }
}

function Get-GRAfterburnerSection([string]$Text, [string]$Name) {
    $m = [regex]::Match($Text, "\[$Name\]\r?\n(.*?)(?=\r?\n\[|\z)", 'Singleline')
    if ($m.Success) { $m.Groups[1].Value }
}

function Get-GRCurveMax([string]$SectionText) {
    if ($SectionText -notmatch 'VFCurve=([0-9A-Fa-f]+)') { return $null }
    $hex = $Matches[1]
    $b = New-Object byte[] ($hex.Length / 2)
    for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16) }
    $n = [BitConverter]::ToUInt32($b, 4); $max = 0
    for ($i = 0; $i -lt $n; $i++) {
        $f = [BitConverter]::ToSingle($b, 12 + $i * 12 + 4) + [BitConverter]::ToSingle($b, 12 + $i * 12 + 8)
        if ($f -gt $max) { $max = $f }
    }
    [math]::Round($max)
}

function Get-GRTuningStatus {
    $rows = @()
    $row = { param($Item, $Status, $Detail) [pscustomobject]@{ Item = $Item; Status = $Status; Detail = $Detail } }

    # ThrottleStop
    $tsRunning = [bool](Get-Process ThrottleStop -ErrorAction SilentlyContinue)
    $task = Get-ScheduledTask -TaskName 'ThrottleStop' -ErrorAction SilentlyContinue
    $rows += & $row 'ThrottleStop running' $(if ($tsRunning) { 'Yes' } else { 'NO - CPU undervolt may not be active' }) `
        $(if ($task) { "Startup task: $($task.State)" } else { 'Startup task missing' })
    if (Test-Path -LiteralPath $script:TSIni) {
        $ini = Get-Content -LiteralPath $script:TSIni -Raw
        $core = Get-GRIniValue $ini 'FIVRVoltage00'; $cache = Get-GRIniValue $ini 'FIVRVoltage20'
        $epp = if ((Get-GRIniValue $ini 'SSTEPP') -eq '1') { Get-GRIniValue $ini 'EnPerfPref0' } else { 'off' }
        $rows += & $row 'CPU undervolt (saved in ThrottleStop)' ('Core {0} mV, Cache {1} mV' -f (ConvertFrom-GRFivr $core), (ConvertFrom-GRFivr $cache)) "Speed Shift EPP: $epp. Applied each time ThrottleStop starts."
    }

    # MSI Afterburner
    $abRunning = [bool](Get-Process MSIAfterburner -ErrorAction SilentlyContinue)
    $rows += & $row 'MSI Afterburner running' $(if ($abRunning) { 'Yes' } else { 'NO' }) 'Applies the GPU curve at startup.'
    if (Test-Path -LiteralPath $script:ABCfg) {
        $cfg = Get-Content -LiteralPath $script:ABCfg -Raw
        $st = Get-GRAfterburnerSection $cfg 'Startup'
        $boost = [int](((Get-GRIniValue $st 'CoreClkBoost') -as [long]) / 1000)
        $max = Get-GRCurveMax $st
        $desc = if ($boost -eq 0 -and -not $max) { 'stock (nothing applied at startup)' } elseif ($boost -eq 0) { "stock curve, top {0} MHz" -f $max } else { "+{0} MHz curve, flat at about {1} MHz" -f $boost, $max }
        $rows += & $row 'GPU curve applied at startup' $desc 'From Afterburner''s saved startup settings.'
    }

    # Recent stability (last 7 days)
    $since = (Get-Date).AddDays(-7)
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $since } -ErrorAction SilentlyContinue |
        Where-Object { ($_.ProviderName -eq 'Microsoft-Windows-Kernel-Power' -and $_.Id -eq 41) -or $_.ProviderName -match 'WHEA' -or
                       ($_.ProviderName -eq 'Display' -and $_.Id -eq 4101) -or $_.ProviderName -eq 'nvlddmkm' -or
                       ($_.ProviderName -eq 'Microsoft-Windows-WER-SystemErrorReporting' -and $_.Id -eq 1001) }
    $summary = ($ev | Group-Object { switch -Regex ($_.ProviderName) { 'Kernel-Power' { 'unexpected restarts' } 'WHEA' { 'CPU/hardware errors (WHEA)' }
        '^Display$' { 'GPU driver resets' } 'nvlddmkm' { 'NVIDIA driver errors' } default { 'blue screens' } } } |
        ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '
    $last = ($ev | Select-Object -First 1).TimeCreated
    $rows += & $row 'Crashes / errors (last 7 days)' $(if ($ev) { $summary } else { 'None' }) $(if ($last) { "Most recent: $last" } else { 'If this starts showing problems, use Back to stock.' })
    $rows
}

function Backup-GRTuning {
    if (-not (Test-Path $script:BackupDir)) { New-Item -ItemType Directory -Path $script:BackupDir | Out-Null }
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    Copy-Item -LiteralPath $script:TSIni -Destination (Join-Path $script:BackupDir "ThrottleStop_$stamp.ini")
    Copy-Item -LiteralPath $script:ABCfg -Destination (Join-Path $script:BackupDir "Afterburner_$stamp.cfg")
    Write-GRLog "TUNING backup saved ($stamp)"
    $stamp
}

function Restart-GRThrottleStop {
    Get-Process ThrottleStop -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    Start-ScheduledTask -TaskName 'ThrottleStop'
}

function Restart-GRAfterburner {
    param([scriptblock]$WhileClosed)
    # Killed (not closed) so Afterburner does not overwrite its config on exit.
    Get-Process MSIAfterburner -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    if ($WhileClosed) { & $WhileClosed }
    Start-Process -FilePath $script:ABExe
}

function Set-GRTuningStock {
    Set-GRProgress 0 4 'Backing up your current settings'
    $stamp = Backup-GRTuning
    Set-GRProgress 1 4 'CPU: setting ThrottleStop offsets to 0 mV'
    # CPU: zero offsets, keep them "unlocked" so ThrottleStop actively applies 0 mV.
    $ini = Get-Content -LiteralPath $script:TSIni -Raw
    $ini = $ini -replace '(?m)^FIVRVoltage00=.*$', 'FIVRVoltage00=0x00000000' -replace '(?m)^FIVRVoltage20=.*$', 'FIVRVoltage20=0x00000000'
    Get-Process ThrottleStop -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    Set-Content -LiteralPath $script:TSIni -Value $ini -NoNewline
    Start-ScheduledTask -TaskName 'ThrottleStop'
    Write-GRLog 'TUNING CPU set to stock (0 mV) and ThrottleStop restarted'
    Set-GRProgress 2 4 'GPU: setting Afterburner startup curve to stock and restarting it'
    # GPU: startup settings = profile 1 (stock).
    Restart-GRAfterburner -WhileClosed {
        $cfg = Get-Content -LiteralPath $script:ABCfg -Raw
        $p1 = Get-GRAfterburnerSection $cfg 'Profile1'
        $st = Get-GRAfterburnerSection $cfg 'Startup'
        if ($p1 -and $st) { $cfg = $cfg.Replace("[Startup]`n$st", "[Startup]`n$p1"); Set-Content -LiteralPath $script:ABCfg -Value $cfg -NoNewline }
    }
    Write-GRLog 'TUNING GPU startup settings set to stock (profile 1) and Afterburner restarted'
    Set-GRProgress 4 4 'Finished'
    $stamp
}

function Restore-GRTuning {
    $ts = Get-ChildItem $script:BackupDir -Filter 'ThrottleStop_*.ini' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    $ab = Get-ChildItem $script:BackupDir -Filter 'Afterburner_*.cfg' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if (-not $ts -or -not $ab) { Write-GRLog 'TUNING restore: no backup found'; return $false }
    Set-GRProgress 0 2 'CPU: restoring ThrottleStop settings'
    Get-Process ThrottleStop -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    Copy-Item -LiteralPath $ts.FullName -Destination $script:TSIni -Force
    Start-ScheduledTask -TaskName 'ThrottleStop'
    Set-GRProgress 1 2 'GPU: restoring Afterburner settings'
    Restart-GRAfterburner -WhileClosed { Copy-Item -LiteralPath $ab.FullName -Destination $script:ABCfg -Force }
    Write-GRLog "TUNING restored from backup $($ts.Name) / $($ab.Name)"
    $true
}

# ---- weekly reminder (a popup only; it never cleans anything by itself)
function Get-GRWeeklyReminder { [bool](Get-ScheduledTask -TaskName $script:ReminderTask -ErrorAction SilentlyContinue) }

function Set-GRWeeklyReminder {
    param([bool]$On)
    if (-not $On) {
        Unregister-ScheduledTask -TaskName $script:ReminderTask -Confirm:$false -ErrorAction SilentlyContinue
        Write-GRLog 'Weekly reminder turned off'; return
    }
    $launcher = Join-Path $PSScriptRoot 'GameReady.ps1'
    $cmd = "`$r = (New-Object -ComObject WScript.Shell).Popup('Time for your weekly PC Tuner check (waste, cleanup, drivers, crashes). Open GameReady now?', 0, 'GameReady', 0x24); " +
           "if (`$r -eq 6) { Start-Process powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File','`"$launcher`"' }"
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ("-NoProfile -WindowStyle Hidden -Command `"$cmd`"")
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '19:00'
    $user = "$env:USERDOMAIN\$env:USERNAME"
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $script:ReminderTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
        -Description 'Popup reminder to run GameReady. Does not change anything by itself.' -Force | Out-Null
    Write-GRLog 'Weekly reminder turned on (Sundays 19:00, or at next logon if missed)'
}

Export-ModuleMember -Function *-GR*
