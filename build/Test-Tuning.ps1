# Windows PowerShell fixture suite. Never invoke a real tuning app or change tasks/services.
$ErrorActionPreference='Stop'
$root = Split-Path $PSScriptRoot
$stage = Join-Path ([IO.Path]::GetTempPath()) ("PCTuner-fixture's "+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
function Assert-Check($ok,[string]$message) { if (-not $ok) { throw $message } }
try {
    foreach ($module in 'Tuning','Boost') {
        Copy-Item -LiteralPath (Join-Path $root "GameReady.$module.psm1") -Destination $stage
    }
    'function Write-GRLog([string]$Message) { $Message }; function Set-GRProgress {}' | Set-Content -LiteralPath (Join-Path $stage 'GameReady.Core.psm1')
    Import-Module (Join-Path $stage 'GameReady.Tuning.psm1') -DisableNameChecking -Force
    Import-Module (Join-Path $stage 'GameReady.Boost.psm1') -DisableNameChecking -Force
    $tasks = {
        param($getter,$setter)
        $script:task = $null
        function Get-ScheduledTask { $script:task }
        function New-ScheduledTaskAction { param($Execute,$Argument) $script:argsText=$Argument; 'action' }
        function New-ScheduledTaskTrigger { [pscustomobject]@{Delay=''} }
        function New-ScheduledTaskPrincipal { 'principal' }
        function New-ScheduledTaskSettingsSet { 'settings' }
        function Register-ScheduledTask { $script:task = [pscustomobject]@{State='Ready'} }
        function Unregister-ScheduledTask { $script:task = $null }
        Assert-Check (-not (& $getter)) 'Missing task reported active'
        & $setter $true
        Assert-Check (& $getter) 'Task did not activate'
        $command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($script:argsText -split ' ')[-1]))
        [void][scriptblock]::Create($command)
        Assert-Check ($command.Contains("fixture''s")) 'Unquoted install path'
        $script:task.State = 'Disabled'
        Assert-Check (-not (& $getter)) 'Disabled task reported active'
        & $setter $false
        Assert-Check (-not $script:task) 'Task not removed'
    }
    $tuning = Get-Module GameReady.Tuning
    $boost = Get-Module GameReady.Boost
    & $tuning $tasks Get-GRWeeklyReminder Set-GRWeeklyReminder
    & $boost $tasks Get-GRAutoBoost Set-GRAutoBoost
    & $boost $tasks Get-GRAutoMaintenance Set-GRAutoMaintenance
    & $tuning {
        param($dir)
        function Get-Process { if ($script:fakeRunning) { [pscustomobject]@{ Path=$script:TSExe } } }
        function Start-Process { throw 'Unexpected app launch' }
        function Stop-Process { throw 'Unexpected process stop' }
        function Start-ScheduledTask { throw 'Unexpected task start' }
        function Get-ScheduledTask {}
        function Get-WinEvent($LogName,$FilterXPath) {
            if ($LogName -ne 'System' -or ([regex]::Matches($FilterXPath,'Provider\[@Name=')).Count -ne 5) { throw 'Incorrect provider filter' }
            [pscustomobject]@{ ProviderName='Microsoft-Windows-Kernel-Power'; TimeCreated=Get-Date }
            [pscustomobject]@{ ProviderName='nvlddmkm'; TimeCreated=Get-Date }
        }
        $script:PathsReady=$true
        $script:TSExe=Join-Path $dir 'ThrottleStop.exe'
        $script:TSIni=Join-Path $dir 'ThrottleStop.ini'
        $script:ABExe=Join-Path $dir 'MSIAfterburner.exe'
        $script:ABCfg=Join-Path $dir 'VEN_Test.cfg'
        Assert-Check (-not (Get-GRTuningPlan)) 'Missing tools should have no actions'
        Assert-Check ((Get-GRTuningStatus | Where-Object Status -eq 'Not detected').Count -eq 2) 'Missing tools status'
        $check = Get-GRTuningStatus | Select-Object -Last 1
        Assert-Check ($check.Status -match 'unexpected restarts' -and $check.Status -match 'NVIDIA driver events') 'System event provider filter'
        Assert-Check ((ConvertFrom-GRFivr 0x0) -eq 0) 'FIVR zero'
        Assert-Check ((ConvertFrom-GRFivr '0xFFE00000') -eq -1) 'FIVR negative'
        Assert-Check ($null -eq (Get-GRCurveMax 'VFCurve=00A')) 'Truncated curve'
        [IO.File]::WriteAllText($script:ABExe,'fixture')
        foreach ($nl in "`r`n","`n") {
            $inputText = @('[Startup]','CoreClkBoost=400000','[Profile1]','CoreClkBoost=900000','[Defaults]','CoreClkBoost=0') -join $nl
            [IO.File]::WriteAllText($script:ABCfg,$inputText)
            $stamp=Set-GRTuningStock
            Assert-Check ($stamp -is [string]) 'Expected a single timestamp'
            Assert-Check ([IO.File]::ReadAllText($script:ABCfg) -ceq $inputText.Replace('400000','0')) 'Incorrect startup replacement'
            Assert-Check (-not (Get-GRTuningPlan)) 'Already reset settings should not offer reset'
            Assert-Check (Restore-GRTuning) 'GPU restore'
            Assert-Check ([IO.File]::ReadAllText($script:ABCfg) -ceq $inputText) 'GPU restore bytes'
        }
        [IO.File]::WriteAllText($script:ABCfg,"[Profile1]`r`nCoreClkBoost=0`r`n[Startup]`r`nCoreClkBoost=100000")
        $denied=$false
        try { Set-GRTuningStock } catch { $denied=$true }
        Assert-Check $denied 'Unconfirmed profile 1'
        Set-GRTuningStock -AllowProfile1 | Out-Null
        Assert-Check ([IO.File]::ReadAllText($script:ABCfg).EndsWith('CoreClkBoost=0')) 'Startup at end of file'
        [IO.File]::WriteAllText($script:TSExe,'fixture')
        $ini="FIVRVoltage00=0x10000000`r`nFIVRVoltage20=0xFFE00000`r`nKeep=42`r`n"
        [IO.File]::WriteAllText($script:TSIni,$ini)
        Set-GRTuningStock | Out-Null
        Assert-Check ([IO.File]::ReadAllText($script:TSIni) -ceq ($ini -replace '0x[0-9A-F]{8}','0x00000000')) 'CPU reset'
        Assert-Check (@(Get-GRTuningBackup).Count -eq 1) 'Mixed timestamps'
        Restore-GRTuning | Out-Null
        Assert-Check ([IO.File]::ReadAllText($script:TSIni) -ceq $ini) 'CPU restore'
        $script:fakeRunning = $true
        $stopFailure = $false
        try { Set-GRTuningStock } catch { $stopFailure = $_.Exception.Message -like '*Unexpected process stop*' }
        Assert-Check ($stopFailure -and [IO.File]::ReadAllText($script:TSIni) -ceq $ini) 'Failed stop must leave the CPU config untouched'
    } $stage
    & $boost {
        function Get-Service($Name) {
            if ($Name -in 'WSearch','DiagTrack','Spooler') {
                [pscustomobject]@{ Name=$Name; Status='Running'; CanStop=($Name -ne 'WSearch')
                    DependentServices=if ($Name -eq 'Spooler') { [pscustomobject]@{Status='Running'} } }
            }
        }
        function Get-Process {}
        $planned = @(Get-GRBoostPlan)
        Assert-Check ($planned.Count -eq 1 -and $planned[0].Name -eq 'DiagTrack') 'Skip busy services and running dependencies'
        function Get-ScheduledTask {}
        function Start-ScheduledTask { throw 'Unexpected task start' }
        function Get-Process { [pscustomobject]@{ MainWindowHandle=0 } }
        function Stop-Process { throw 'Blocked' }
        function Get-Service { [pscustomobject]@{ Status='Stopped' } }
        function Stop-Service {}
        function Start-Service { if ($script:blocked) { throw 'Blocked' } }
        function Get-CimInstance { [pscustomobject]@{ StartMode='Manual'; State='Running' } }
        function Set-Service {}
        function New-ItemProperty { if ($script:blocked) { throw 'Blocked' } }
        function Get-GRBoostPlan {
            [pscustomobject]@{ Kind='Service'; Name='WSearch'; Display='test' }
            [pscustomobject]@{ Kind='App'; Name='PhoneExperienceHost'; Display='test' }
        }
        $r=Invoke-GRBoost
        Assert-Check ($r.Services -eq 1 -and $r.Apps -eq 0 -and $r.Failed -eq 1) 'Boost totals'
        $script:blocked=$true
        Assert-Check ((Undo-GRBoost).Failed -eq 1) 'Failed undo count'
        $script:blocked=$false
        Assert-Check ((Undo-GRBoost).Changed -eq 1) 'Retry undo'
        Assert-Check ((Set-GRLeanServices).Changed -eq $script:LeanServices.Count) 'Lean totals'
        $script:blocked=$true
        Assert-Check ((Undo-GRLeanServices).Failed -eq $script:LeanServices.Count) 'Lean failures'
        $script:blocked=$false
        Assert-Check ((Undo-GRLeanServices).Changed -eq $script:LeanServices.Count) 'Lean retry'
        Save-GRBoostData @(@{Key=$script:RunKeys[0];Name='Steam';Value='fixture'}) $script:StartupFile
        $script:blocked=$true
        Assert-Check ((Restore-GRStartupApps).Failed -eq 1) 'Startup failures'
        $script:blocked=$false
        Assert-Check ((Restore-GRStartupApps).Changed -eq 1) 'Startup retry'
    }
    'PASS tuning, automation, boost and undo fixtures'
} finally {
    $resolved = (Resolve-Path -LiteralPath $stage).Path
    if ($resolved -eq $stage -and [IO.Path]::GetFileName($resolved) -match "^PCTuner-fixture's [a-f0-9]{32}$") {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
