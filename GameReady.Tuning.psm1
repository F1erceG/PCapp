# Saved settings are optional. Resolve them only when Tuning is used, not on every worker import.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking
$script:BackupDir = Join-Path $PSScriptRoot 'TuningBackup'
$script:ReminderTask = 'GameReady weekly reminder'

function Initialize-GRTuningPaths {
    if ($script:PathsReady) { return }
    $ts = (Get-Process ThrottleStop -ErrorAction Ignore | Select-Object -First 1).Path
    $ab = (Get-Process MSIAfterburner -ErrorAction Ignore | Select-Object -First 1).Path
    $dirs = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
    if (-not $ts) {
        $roots = @([IO.DriveInfo]::GetDrives() | Where-Object DriveType -eq Fixed | ForEach-Object Name) + @($dirs)
        $ts = $roots | ForEach-Object { Join-Path $_ 'ThrottleStop\ThrottleStop.exe' } |
            Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
    }
    if (-not $ab) {
        $ab = $dirs | ForEach-Object { Join-Path $_ 'MSI Afterburner\MSIAfterburner.exe' } |
            Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
    }
    $script:TSExe = $ts
    $script:ABExe = $ab
    if ($ts) { $script:TSIni = Join-Path (Split-Path $ts) 'ThrottleStop.ini' }
    if ($ab) {
        $dir = Join-Path (Split-Path $ab) Profiles
        $script:ABCfg = Get-ChildItem -LiteralPath $dir -File -Filter 'VEN_*.cfg' -ErrorAction Ignore |
            Sort-Object { $_.Name -notmatch '^VEN_(10DE|1002)' }, { -$_.Length } | Select-Object -First 1 -ExpandProperty FullName
    }
    $script:PathsReady = $true
}

function ConvertFrom-GRFivr([string]$Hex) {
    if ($Hex -notmatch '^(0x)?[0-9a-f]{1,8}$') { return $null }
    $v = [int]([Convert]::ToUInt32(($Hex -replace '^0x', ''),16) -shr 21)
    if ($v -ge 1024) { $v -= 2048 }
    [math]::Round($v / 1.024, 1)
}

function Get-GRIniValue([string]$Text, [string]$Key) {
    if ($Text -match "(?m)^[ \t]*$([regex]::Escape($Key))[ \t]*=[ \t]*([^\r\n]*)") { $Matches[1].Trim() }
}

function Find-GRSection([string]$Text,[string]$Name) {
    # Keep header and line endings outside the captured body. Never replace a similar profile elsewhere.
    $pattern = '(?im)^[ \t]*\[' + [regex]::Escape($Name) + '\][ \t]*\r?\n(?<body>[\s\S]*?)(?=^[ \t]*\[|\z)'
    $m = [regex]::Matches($Text,$pattern)
    if ($m.Count -eq 1) { $m[0].Groups['body'] }
}

function Get-GRAfterburnerSection([string]$Text,[string]$Name) {
    $section = Find-GRSection $Text $Name
    if ($section) { $section.Value.TrimEnd([char[]]"`r`n") }
}

function Get-GRCurveMax([string]$SectionText) {
    $hex = Get-GRIniValue $SectionText 'VFCurve'
    if ($hex.Length -lt 48 -or $hex.Length -gt 98328 -or $hex.Length % 2 -or $hex -notmatch '^[0-9a-f]+$') { return $null }
    $b = New-Object byte[] ($hex.Length / 2)
    for ($i=0; $i -lt $b.Length; $i++) { $b[$i]=[Convert]::ToByte($hex.Substring($i*2,2),16) }
    $n = [BitConverter]::ToUInt32($b,4)
    if ($n -lt 1 -or $n -gt ($b.Length-12)/12) { return $null }
    $max = 0
    for ($i=0; $i -lt $n; $i++) {
        $f = [BitConverter]::ToSingle($b,16+$i*12) + [BitConverter]::ToSingle($b,20+$i*12)
        if ([double]::IsInfinity($f) -or [double]::IsNaN($f)) { return $null }
        if ($f -gt $max) { $max = $f }
    }
    if ($max -gt 0) { [math]::Round($max) }
}

# One-to-one byte mapping preserves comments and original encoding outside the ASCII settings.
function Read-GRTuningText([string]$Path) {
    $text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($Path))
    if ($text.Contains([char]0)) { throw "Unsupported binary or UTF-16 settings file: $Path" }
    $text
}

function Get-GRTuningPlan {
    Initialize-GRTuningPaths
    if ([IO.File]::Exists($script:TSExe) -and [IO.File]::Exists($script:TSIni)) {
        $text = Read-GRTuningText $script:TSIni
        $pattern = '(?im)^(FIVRVoltage(?:00|20)[ \t]*=[ \t]*)(?:0x)?[0-9a-f]{1,8}(?=[ \t]*\r?$)'
        $new = [regex]::Replace($text,$pattern,'${1}0x00000000')
        if ($text -cne $new) {
            [pscustomobject]@{ Tool='ThrottleStop'; Path=$script:TSIni; Original=$text; Text=$new; Action='CPU offsets to 0 mV' }
        }
    }
    if ([IO.File]::Exists($script:ABExe) -and [IO.File]::Exists($script:ABCfg)) {
        $text = Read-GRTuningText $script:ABCfg
        $st = Find-GRSection $text Startup
        if (-not $st) { return }
        foreach ($source in 'Defaults','Profile1') {
            $body = Get-GRAfterburnerSection $text $source
            if (-not $body -or $body -notmatch '(?im)^(?:CoreClkBoost|MemClkBoost|CoreClock|MemoryClock|VFCurve)[ \t]*=[ \t]*[-+0-9a-f]') { continue }
            $curve = Get-GRIniValue $body VFCurve
            if ($curve -and -not (Get-GRCurveMax $body)) { continue }
            if ($source -eq 'Defaults' -and ($body -match '(?im)^(CoreClkBoost|MemClkBoost)=[+-]?[1-9]')) { continue }
            $nl = if ($text[$st.Index-2] -eq "`r") { "`r`n" } else { "`n" }
            $replacement = ($body -replace '\r?\n',$nl)
            if ($st.Value.EndsWith("`n") -or $st.Index+$st.Length -lt $text.Length) { $replacement += $nl }
            $new = $text.Remove($st.Index,$st.Length).Insert($st.Index,$replacement)
            if ($new -cne $text) {
                [pscustomobject]@{ Tool='Afterburner'; Path=$script:ABCfg; Original=$text; Text=$new; Action="GPU startup from $source"; Source=$source }
            }
            break
        }
    }
}

function Get-GRTuningBackup {
    if (-not [IO.Directory]::Exists($script:BackupDir)) { return }
    $items = @(Get-ChildItem -LiteralPath $script:BackupDir -File | Where-Object Name -Match '^(ThrottleStop|Afterburner)_\d{8}_\d{6,13}\.(ini|cfg)$')
    if (-not $items) { return }
    $stamp = $items | ForEach-Object { $_.BaseName.Split('_',2)[1] } | Sort-Object -Descending | Select-Object -First 1
    $items | Where-Object { $_.BaseName.EndsWith("_$stamp") }
}

function Get-GRTuningStatus {
    Initialize-GRTuningPaths
    $row = { param($Item,$Status,$Detail) [pscustomobject]@{Item=$Item;Status=$Status;Detail=$Detail} }
    foreach ($tool in 'ThrottleStop','MSI Afterburner') {
        $cpu = $tool -eq 'ThrottleStop'
        $exe = if ($cpu) { $script:TSExe } else { $script:ABExe }
        $path = if ($cpu) { $script:TSIni } else { $script:ABCfg }
        if (-not [IO.File]::Exists($exe)) {
            & $row $tool 'Not detected' 'Optional tool. No settings will be changed.'
            continue
        }
        $process = [IO.Path]::GetFileNameWithoutExtension($exe)
        $status = if (Get-Process -Name $process -ErrorAction Ignore) { 'Running' } else { 'Stopped' }
        if (-not [IO.File]::Exists($path)) { & $row $tool $status 'No settings file found.'; continue }
        $text = Read-GRTuningText $path
        if ($cpu) {
            $task = Get-ScheduledTask -TaskName 'ThrottleStop' -ErrorAction Ignore
            & $row $tool $status $(if ($task) { "Startup task: $($task.State)" } else { 'No startup task' })
            $offsets = foreach ($key in 'FIVRVoltage00','FIVRVoltage20') {
                $mV = ConvertFrom-GRFivr (Get-GRIniValue $text $key)
                if ($null -ne $mV) { "$mV mV" } else { 'unknown' }
            }
            $epp = if ((Get-GRIniValue $text SSTEPP) -eq '1') { Get-GRIniValue $text EnPerfPref0 } else { 'off' }
            & $row 'Saved CPU offsets' "Core $($offsets[0]), cache $($offsets[1])" "Speed Shift EPP: $epp"
        } else {
            & $row $tool $status ([IO.Path]::GetFileName($path))
            $st = Get-GRAfterburnerSection $text Startup
            $boost = Get-GRIniValue $st CoreClkBoost
            $max = Get-GRCurveMax $st
            $detail = if ($max) { "Saved curve maximum: $max MHz" } else { 'No readable curve' }
            $offset = if ($boost -match '^[+-]?\d{1,12}$') { "$([double]$boost/1000) MHz offset" } else { 'Unknown offset' }
            & $row 'Saved GPU startup profile' $offset $detail
        }
    }
    $plan = @(Get-GRTuningPlan)
    $info = if ($plan) { $plan.Action -join ', ' } else { 'No eligible changes' }
    [pscustomobject]@{ Item='Reset available'; Status=$info; Detail='Only supported saved settings can be reset.'
        CanReset=[bool]$plan; Profile1=[bool]($plan | Where-Object Source -eq 'Profile1'); CanRestore=[bool](Get-GRTuningBackup) }

    # Let the event service filter seven days of system events before creating PowerShell objects.
    $filter = "*[System[TimeCreated[timediff(@SystemTime) <= 604800000] and ((Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=41) or Provider[@Name='Microsoft-Windows-WHEA-Logger'] or (Provider[@Name='Display'] and EventID=4101) or Provider[@Name='nvlddmkm'] or (Provider[@Name='Microsoft-Windows-WER-SystemErrorReporting'] and EventID=1001))]]"
    try { $ev = @(Get-WinEvent -LogName System -FilterXPath $filter -ErrorAction Stop) }
    catch {
        if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { & $row 'Crashes / errors (last 7 days)' 'Unavailable' $_.Exception.Message; return }
        $ev = @()
    }
    $summary = ($ev | Group-Object { switch -Regex ($_.ProviderName) { 'Kernel-Power' { 'unexpected restarts' } 'WHEA' { 'hardware events' }
        '^Display$' { 'GPU driver resets' } 'nvlddmkm' { 'NVIDIA driver events' } default { 'bug checks' } } } |
        ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '
    & $row 'Crashes / errors (last 7 days)' $(if ($ev) { $summary } else { 'None' }) $(if ($ev) { "Most recent: $($ev[0].TimeCreated)" } else { 'No matching system events.' })
}

function Backup-GRTuning([object[]]$Plan = @(Get-GRTuningPlan)) {
    if (-not $Plan) { throw 'No supported tuning settings were found.' }
    [void][IO.Directory]::CreateDirectory($script:BackupDir)
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmssfffffff'
    foreach ($item in $Plan) {
        $dest = Join-Path $script:BackupDir ($item.Tool + '_' + $stamp + [IO.Path]::GetExtension($item.Path))
        [IO.File]::Copy($item.Path,$dest)
        if ($item.Tool -eq 'Afterburner') { [IO.File]::WriteAllText("$dest.card",[IO.Path]::GetFileName($item.Path)) }
    }
    Write-GRLog "TUNING backup saved ($stamp)" | Out-Null
    $stamp
}

function Invoke-GRTuningRestart([string]$Tool,[string]$Exe,[scriptblock]$WhileClosed) {
    $proc = @(Get-Process -Name $Tool -ErrorAction Ignore)
    if ($proc.Count -gt 1 -or ($proc -and $proc[0].Path -ne $Exe)) { throw "Cannot identify the running $Tool instance." }
    if ($proc) {
        $proc[0] | Stop-Process -Force -ErrorAction Stop
        if (-not $proc[0].WaitForExit(5000)) { throw "$Tool did not stop." }
    }
    try { if ($WhileClosed) { & $WhileClosed } }
    finally {
        if ($proc) {
            # Restart only the exact copy that was running. Idle tools stay idle.
            Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -WindowStyle Hidden -ErrorAction Stop
        }
    }
}
function Restart-GRThrottleStop([scriptblock]$WhileClosed) {
    Initialize-GRTuningPaths
    Invoke-GRTuningRestart 'ThrottleStop' $script:TSExe $WhileClosed
}
function Restart-GRAfterburner([scriptblock]$WhileClosed) {
    Initialize-GRTuningPaths
    Invoke-GRTuningRestart 'MSIAfterburner' $script:ABExe $WhileClosed
}

function Write-GRTuningPlan([object[]]$Plan) {
    $i = 0
    foreach ($item in $Plan) {
        Set-GRProgress $i $Plan.Count $item.Action
        $write = {
            if ((Read-GRTuningText $item.Path) -cne $item.Original) { throw "Settings changed since the scan. Refresh and retry." }
            $tmp = "$($item.Path).$([guid]::NewGuid().ToString('N')).tmp"
            try {
                [IO.File]::WriteAllBytes($tmp,[Text.Encoding]::GetEncoding(28591).GetBytes($item.Text))
                [IO.File]::Replace($tmp,$item.Path,[NullString]::Value)
            } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
            if ((Read-GRTuningText $item.Path) -cne $item.Text) { throw "Could not verify $($item.Tool) settings." }
        }
        if ($item.Tool -eq 'ThrottleStop') { Restart-GRThrottleStop $write } else { Restart-GRAfterburner $write }
        Write-GRLog "TUNING saved $($item.Action)" | Out-Null
        $i++
    }
    Set-GRProgress $i $i 'Saved settings verified'
}

function Set-GRTuningStock([switch]$AllowProfile1) {
    $plan = @(Get-GRTuningPlan)
    if (-not $plan) { throw 'Nothing to reset. Check the detected tools and profiles.' }
    if (-not $AllowProfile1 -and ($plan | Where-Object Source -eq 'Profile1')) { throw 'Afterburner defaults unavailable. Confirm profile 1 before using it.' }
    $stamp = Backup-GRTuning -Plan $plan
    Write-GRTuningPlan $plan
    $stamp
}

function Restore-GRTuning {
    Initialize-GRTuningPaths
    $items = @(Get-GRTuningBackup)
    if (-not $items) { throw 'No tuning backup found.' }
    $plan = @(foreach ($file in $items) {
        $tool = $file.Name.Split('_')[0]
        if ($tool -eq 'ThrottleStop') { $path=$script:TSIni; $exe=$script:TSExe }
        else {
            $path=$script:ABCfg; $exe=$script:ABExe
            $card = "$($file.FullName).card"
            if ([IO.File]::Exists($card) -and [IO.File]::ReadAllText($card) -ne [IO.Path]::GetFileName($path)) { throw 'Afterburner backup belongs to a different graphics card.' }
        }
        if (-not [IO.File]::Exists($exe) -or -not [IO.File]::Exists($path)) { throw "Cannot restore $tool without its original installation." }
        $saved = Read-GRTuningText $file.FullName
        if (-not $saved) { throw "Empty tuning backup: $($file.Name)" }
        [pscustomobject]@{ Tool=$tool; Path=$path; Original=(Read-GRTuningText $path); Text=$saved; Action="Restore $tool" }
    })
    Write-GRTuningPlan $plan
    $true
}

function Get-GRWeeklyReminder {
    $task = Get-ScheduledTask -TaskName $script:ReminderTask -ErrorAction Ignore
    [bool]($task -and $task.State -ne 'Disabled')
}
function Set-GRWeeklyReminder([bool]$On) {
    $ErrorActionPreference = 'Stop'
    if ($On) {
        $launcher = (Join-Path $PSScriptRoot 'GameReady.ps1').Replace("'","''")
        $cmd = "`$r = (New-Object -ComObject WScript.Shell).Popup('Time for your weekly PC Tuner check. Open PC Tuner?', 0, 'PC Tuner', 0x24); " +
               "if (`$r -eq 6) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList '-NoProfile -ExecutionPolicy Bypass -STA -File `"$launcher`"' }"
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -EncodedCommand $encoded"
        $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '19:00'
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        Register-ScheduledTask -TaskName $script:ReminderTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Weekly PC Tuner reminder' -Force | Out-Null
    } elseif (Get-ScheduledTask -TaskName $script:ReminderTask -ErrorAction Ignore) {
        Unregister-ScheduledTask -TaskName $script:ReminderTask -Confirm:$false
    }
    if ((Get-GRWeeklyReminder) -ne $On) { throw 'Weekly reminder state did not change.' }
    Write-GRLog "Weekly reminder enabled: $On" | Out-Null
}
Export-ModuleMember -Function *-GR*
