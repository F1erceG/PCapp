# Windows PowerShell 5.1. Real filesystem notifications and helper, fake Task
# Scheduler, disposable Downloads and application roots. No real task is created.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$parent = [IO.Path]::GetTempPath().TrimEnd('\')
$temp = Join-Path $parent ('PC-Tuner-Download-Checks-' + [guid]::NewGuid().ToString('N'))
$inbox = Join-Path $temp "Sam's Downloads"
$code = Join-Path $temp 'PC Tuner'
$history = Join-Path $code 'OrganizeJournal\Downloads'
function Assert-Downloads($Check,[string]$Label) {
    if (-not $Check) { throw "Download check failed - $Label" }
    Write-Output "PASS $Label"
}
function Wait-Downloads([string]$Path) {
    $time = [Diagnostics.Stopwatch]::StartNew()
    while (-not [IO.File]::Exists($Path)) {
        if ($time.Elapsed.TotalSeconds -gt 32) { throw "Timed out waiting for $Path" }
        Start-Sleep -Milliseconds 100
    }
}
try {
    foreach ($p in @($inbox,"$inbox\Documents","$code\Themes","$code\Icons\Palettes\Outrun")) {
        [void][IO.Directory]::CreateDirectory($p)
    }
    foreach ($mod in 'Downloads','Core','Desktop','Organize','Icons') {
        Copy-Item -LiteralPath (Join-Path $root "GameReady.$mod.psm1") -Destination $code
    }
    [IO.File]::WriteAllText("$code\Themes\current.json",'{"Name":"Outrun"}')
    [IO.File]::WriteAllText("$code\Icons\Palettes\Outrun\Photos.ico",'icon')
    [IO.File]::WriteAllText("$inbox\existing.txt",'stay')
    [IO.File]::WriteAllText("$inbox\Documents\same.pdf",'keep')
    [IO.File]::WriteAllText("$inbox\Documents\desktop.ini",'custom')
    $watch = Import-Module "$code\GameReady.Downloads.psm1" -DisableNameChecking -PassThru
    & $watch {
        param($inbox,$code)
        $script:Inbox = $inbox
        $script:HelperDir = Join-Path $code 'TestHelpers'
        $script:Channel = 'Local\PC-Tuner-Test-' + [guid]::NewGuid().ToString('N')
        $script:TaskName = 'Test-Only'
        function script:Get-GRUserFolder($Id,$Fallback) { if ($Id -eq 'Downloads') { $script:Inbox } else { 'not the desktop' } }
        function script:New-ScheduledTaskAction($Execute,$Argument) { @{ Execute=$Execute; Arguments=$Argument } }
        function script:New-ScheduledTaskTrigger([switch]$AtLogOn,$User) { if (-not $AtLogOn -or -not $User) {throw 'Expected login trigger'} }
        function script:New-ScheduledTaskPrincipal($UserId,$LogonType,$RunLevel) { if ($RunLevel -ne 'Limited') {throw 'Expected standard user'} }
        function script:New-ScheduledTaskSettingsSet { }
        function script:Register-ScheduledTask($Action) { $script:Task = @{ Actions=@($Action); State='Ready' } }
        function script:Get-ScheduledTask { $script:Task }
        function script:Unregister-ScheduledTask { $script:Task = $null }
        function script:Start-ScheduledTask {
            $action = $script:Task.Actions[0]
            if (-not $action.Execute.StartsWith($script:HelperDir + '\') -or -not $action.Arguments.Contains($script:Inbox)) { throw 'Fixture escaped' }
            $script:Child = Start-Process -FilePath $action.Execute -ArgumentList $action.Arguments -WindowStyle Hidden -PassThru
        }
    } $inbox $code
    Sync-GRDownloadWatcher
    Assert-Downloads (-not (Get-GRDownloadState).Enabled) 'No task until opt-in'
    $status = Set-GRDownloadWatcher $true
    $child = & $watch { $script:Child }
    Assert-Downloads ($status.Running -and $status.Enabled) 'Opt-in starts a single helper'
    Sync-GRDownloadWatcher
    Assert-Downloads ((& $watch { $script:Child.Id }) -eq $child.Id) 'Idempotent launch'
    [IO.File]::Move("$inbox\existing.txt","$inbox\renamed.txt")
    foreach ($name in 'new.jpg.crdownload','same.pdf','test.ps1','other.unknown','unready.zip.part','held.zip','later.txt','working.txt','zero.pdf','blocked.pdf','blocked.pdf.part','first.mp3','doc.pdf') {
        [IO.File]::WriteAllText((Join-Path $inbox $name),'new')
    }
    [IO.File]::WriteAllText("$inbox\zero.pdf",'')
    [IO.File]::Move("$inbox\new.jpg.crdownload","$inbox\new.jpg")
    $lock = [IO.File]::Open("$inbox\held.zip",'Open','ReadWrite','None')
    [void][IO.Directory]::CreateDirectory("$inbox\Example")
    [IO.File]::WriteAllText("$inbox\Example\nested.txt",'nested')
    foreach ($i in 1..160) { [IO.File]::WriteAllText("$inbox\bulk-$i.PNG",'data') }
    $child.Refresh()
    $busyCpu = $child.TotalProcessorTime
    Start-Sleep -Milliseconds 6500
    [IO.File]::AppendAllText("$inbox\working.txt",'more')
    Wait-Downloads "$inbox\Pictures\bulk-160.PNG"
    Start-Sleep -Milliseconds 400
    $child.Refresh()
    "Burst helper CPU $([int]($child.TotalProcessorTime-$busyCpu).TotalMilliseconds) ms"
    Assert-Downloads (@(Get-ChildItem "$inbox\Pictures" -Filter 'bulk-*.PNG').Count -eq 160) 'Burst of 160 files'
    Assert-Downloads ([IO.File]::Exists("$inbox\Music\first.mp3") -and [IO.File]::Exists("$inbox\Documents\doc.pdf") -and [IO.File]::Exists("$inbox\Pictures\new.jpg")) 'Browser rename and type mapping'
    Assert-Downloads ([IO.File]::ReadAllText("$inbox\Pictures\desktop.ini").Contains('Outrun\Photos.ico') -and [IO.File]::ReadAllText("$inbox\Documents\desktop.ini") -eq 'custom') 'Theme on new folders and preservation of old icons'
    foreach ($name in 'working.txt','held.zip','renamed.txt','same.pdf','test.ps1','other.unknown','unready.zip.part','blocked.pdf','zero.pdf','Example\nested.txt') {
        if (-not [IO.File]::Exists((Join-Path $inbox $name))) { throw "Unexpected move of $name" }
    }
    Assert-Downloads ([IO.File]::ReadAllText("$inbox\Documents\same.pdf") -eq 'keep') 'No overwrite, partial, busy, unknown, script or subfolder moves'
    $lock.Dispose()
    [IO.File]::Delete("$inbox\blocked.pdf.part")
    Wait-Downloads "$inbox\Archives\held.zip"
    Wait-Downloads "$inbox\Documents\working.txt"
    Wait-Downloads "$inbox\Documents\blocked.pdf"
    [IO.File]::Delete("$inbox\zero.pdf")
    [IO.File]::WriteAllText("$inbox\held.zip",'do not overwrite')
    [IO.File]::AppendAllText("$inbox\Documents\working.txt",'changed')
    [IO.File]::WriteAllText("$inbox\waiting.txt",'queued before undo')
    Start-Sleep -Milliseconds 150
    $result = Undo-GRDownloadBatch
    Assert-Downloads ([IO.File]::Exists("$inbox\Archives\held.zip") -and [IO.File]::ReadAllText("$inbox\held.zip") -eq 'do not overwrite' -and [IO.File]::Exists("$inbox\Documents\working.txt") -and [IO.File]::Exists("$inbox\blocked.pdf")) 'Undo preserves changed files and conflicting names'
    Assert-Downloads ((Get-GRDownloadState).Running) 'Watching continues after undo'
    Wait-Downloads "$inbox\Documents\waiting.txt"
    Assert-Downloads ($child.Id -eq (& $watch { $script:Child.Id })) 'Pending arrivals survive undo without restarting'
    $child = & $watch { $script:Child }
    Start-Sleep -Seconds 2
    $child.Refresh()
    $cpu = $child.TotalProcessorTime
    Start-Sleep -Seconds 10
    $child.Refresh()
    "Idle helper CPU $([int]($child.TotalProcessorTime-$cpu).TotalMilliseconds) ms over 10s, working set $([math]::Round($child.WorkingSet64 / 1MB,1)) MiB, private $([math]::Round($child.PrivateMemorySize64 / 1MB,1)) MiB"
    Assert-Downloads ([IO.File]::Exists("$inbox\blocked.pdf")) 'Undo stays undone'
    $status = Set-GRDownloadWatcher $false
    Assert-Downloads (-not $status.Enabled -and $child.WaitForExit(3000)) 'Disable exits worker and removes logon registration'
} finally {
    if ($lock) { $lock.Dispose() }
    if ($watch) {
        & $watch {
            if ($script:TaskName -eq 'Test-Only' -and $script:Child) {
                Stop-GRWatchProgram
                if (-not $script:Child.WaitForExit(3000)) { $script:Child.Kill(); $script:Child.WaitForExit() }
            }
        }
        Remove-Module $watch
    }
    if ([IO.Path]::GetDirectoryName($temp) -eq $parent -and [IO.Path]::GetFileName($temp) -like 'PC-Tuner-Download-Checks-*' -and [IO.Directory]::Exists($temp)) {
        Get-ChildItem -LiteralPath $temp -Force -Recurse | ForEach-Object { if ($_.Attributes -band 1) { $_.Attributes = $_.Attributes -band (-bnot 1) } }
        [IO.Directory]::Delete($temp,$true)
    }
}
