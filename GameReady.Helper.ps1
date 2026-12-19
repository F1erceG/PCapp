# Each module supplies its own worker, channel, task name and preference.
# Build once per source version and run at sign-in without elevation.
function Test-GRHelperEnabled {
    [IO.File]::Exists($script:Preference) -ne $script:DefaultOn
}
function Set-GRHelperPreference([bool]$On) {
    if ($On -eq $script:DefaultOn) {
        if ([IO.File]::Exists($script:Preference)) { [IO.File]::Delete($script:Preference) }
    } elseif (-not [IO.File]::Exists($script:Preference)) {
        [IO.File]::WriteAllText($script:Preference,[string]$On)
    }
}
function Get-GRHelperProgram([switch]$Build) {
    $source=(Get-GRHelperSource).Replace("`r`n","`n")
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source))).Replace('-','').Substring(0,16) }
    finally { $sha.Dispose() }
    $exe=Join-Path $script:HelperDir "PC-Tuner-$($script:HelperName)-$hash.exe"
    if ($Build -and -not [IO.File]::Exists($exe)) {
        [void][IO.Directory]::CreateDirectory($script:HelperDir)
        $tmp=Join-Path $script:HelperDir ([guid]::NewGuid().ToString('N')+'.exe')
        try {
            $params=@{}
            if ($script:HelperRefs) { $params.ReferencedAssemblies=$script:HelperRefs }
            Add-Type @params -TypeDefinition $source -Language CSharp -OutputAssembly $tmp -OutputType WindowsApplication -ErrorAction Stop
            [IO.File]::Move($tmp,$exe)
        } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    }
    $exe
}
function Test-GRHelperReady {
    try {
        $ready=[Threading.EventWaitHandle]::OpenExisting($script:Channel+'-ready')
        try { $ready.WaitOne(0) } finally { $ready.Dispose() }
    } catch { $false }
}
function Stop-GRHelperProgram {
    if (-not (Test-GRHelperReady)) { return }
    $stop=[Threading.EventWaitHandle]::OpenExisting($script:Channel+'-stop')
    try { [void]$stop.Set() } finally { $stop.Dispose() }
    for ($i=0;$i -lt 100;$i++) {
        # A reset event can still be open. The next helper needs to create it.
        try {
            $existing=[Threading.EventWaitHandle]::OpenExisting($script:Channel+'-ready')
            $existing.Dispose()
        } catch [Threading.WaitHandleCannotBeOpenedException] { return }
        Start-Sleep -Milliseconds 50
    }
    throw "The $script:HelperName helper did not exit."
}
function Get-GRHelperState {
    $running=Test-GRHelperReady
    [pscustomobject]@{ Enabled=($running -or (Test-GRHelperEnabled)); Running=$running
        Current=($running -and [IO.File]::Exists((Get-GRHelperProgram))) }
}
function Set-GRHelper([bool]$On) {
    $ErrorActionPreference='Stop'
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Ignore
    if ($task -and ($task.Actions.Count -ne 1 -or
        [IO.Path]::GetDirectoryName($task.Actions[0].Execute) -ne $script:HelperDir -or
        [IO.Path]::GetFileName($task.Actions[0].Execute) -notmatch "^PC-Tuner-$($script:HelperName)-[A-F0-9]{16}\.exe$")) {
        throw "A different task already uses the $script:HelperName helper name."
    }
    if (-not $On) {
        [void][IO.Directory]::CreateDirectory($script:HelperDir)
        Stop-GRHelperProgram
        if ($task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false }
        Set-GRHelperPreference $false
        return Get-GRHelperState
    }
    $program=Get-GRHelperProgram -Build
    $changed=$false
    if (-not $task -or $task.Actions[0].Execute -ne $program -or $task.Actions[0].Arguments -ne $script:Channel -or $task.State -eq 'Disabled') {
        $user=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        $trigger=New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal=New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        $action=New-ScheduledTaskAction -Execute $program -Argument $script:Channel
        $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
        Stop-GRHelperProgram
        Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description $script:HelperDescription -Force | Out-Null
        $changed=$true
    }
    if (-not (Test-GRHelperReady)) {
        try {
            if ($changed -or $task.State -ne 'Running') { Start-ScheduledTask -TaskName $script:TaskName }
            for ($i=0;$i -lt 100;$i++) {
                if (Test-GRHelperReady) { break }
                # IgnoreNew can drop the start request while the previous task finishes.
                if ($i -eq 12 -and (Get-ScheduledTask -TaskName $script:TaskName).State -eq 'Ready') {
                    Start-ScheduledTask -TaskName $script:TaskName
                }
                Start-Sleep -Milliseconds 80
            }
            if (-not (Test-GRHelperReady)) { throw "$script:HelperName helper did not start." }
        } catch {
            if (-not $task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false -ErrorAction Ignore }
            throw
        }
    }
    Set-GRHelperPreference $true
    Get-GRHelperState
}
function Sync-GRHelper {
    if (-not (Test-GRHelperEnabled)) { return Get-GRHelperState }
    Set-GRHelper $true
}
