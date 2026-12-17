# Windows PowerShell. No real service, cache, or component store is changed.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$parent = [IO.Path]::GetTempPath().TrimEnd('\')
$temp = Join-Path $parent ('PC-Tuner-Clean-Test-' + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory((Join-Path $temp 'cache\nested'))
    $file = Join-Path $temp 'GameReady.Core.psm1'
    Copy-Item -LiteralPath (Join-Path $root 'GameReady.Core.psm1') -Destination $file
    $mod = Import-Module $file -Force -PassThru -DisableNameChecking
    & $mod {
        function Get-GRSteamLibraries {}
        function Get-GRFixedDriveLetters { 'C' }
        $targets = @(Get-GRCleanTargets)
        foreach ($id in 'WER','Dumps','ComponentStore','WUDownload','RecycleBin_C','ShaderCache','ShaderCacheOld') {
            $t = @($targets | Where-Object Id -eq $id)
            if ($t.Count -ne 1 -or $t[0].Default) { throw "$id must be optional" }
        }
        $cache = Join-Path $script:LogDir '..\cache'
        $old = Join-Path $cache 'nested\old.txt'
        $recent = Join-Path $cache 'new.txt'
        [IO.File]::WriteAllText($old,'12345')
        [IO.File]::WriteAllText($recent,'new')
        [IO.File]::SetLastWriteTime($old,(Get-Date).AddDays(-10))
        function Get-GRCleanTargets {
            [pscustomobject]@{Id='UserTemp'; Name='Temp'; Default=$true; Paths=@($cache); MinAgeDays=7}
            [pscustomobject]@{Id='ComponentStore'; Name='Deep'; Default=$false}
            [pscustomobject]@{Id='WUDownload'; Name='WU'; Default=$false; Paths=@()}
        }
        function Test-GRAdmin { $true }
        function dism.exe {
            $script:dismCalls++
            $script:LASTEXITCODE = $script:mockExit
            'Actual Size of Component Store : 5 GB'
            'Number of Reclaimable Packages : 2'
            'Component Store Cleanup Recommended : Yes'
        }
        $script:dismCalls = 0; $script:mockExit = 0
        $rows = @(Invoke-GRCleanScan -SkipComponentStore)
        if ($script:dismCalls -ne 0 -or $rows.Count -ne 2 -or $rows[0].Bytes -ne 5 -or -not $rows[0].Default) { throw 'Fast scan failed' }
        $deep = Invoke-GRCleanScan | Where-Object Id -eq 'ComponentStore'
        if ($script:dismCalls -ne 1 -or $deep.Detail -notmatch 'packages: 2' -or $deep.Default) { throw 'Deep scan failed' }
        $clean = Remove-GRFolderContents -Path $cache -MinAgeDays 7
        if ($clean.Freed -ne 5 -or [IO.File]::Exists($old) -or -not [IO.File]::Exists($recent)) { throw 'Age cutoff failed' }
        $script:mockExit = 1
        if (-not (Invoke-GRClean -Ids 'ComponentStore' | Where-Object GRFailed -eq 'Deep')) { throw 'Failed DISM was marked done' }
        $script:events = @()
        function Get-Service($Name) { @{ Status = if ($Name -eq 'bits') { 'Stopped' } else { 'Running' } } }
        function Stop-Service($Name) { $script:events += "stop $Name" }
        function Start-Service($Name) { $script:events += "start $Name" }
        function Remove-GRFolderContents { throw 'Simulated cleanup failure' }
        if (-not (Invoke-GRClean -Ids 'WUDownload' | Where-Object GRFailed -eq 'WU')) { throw 'Failed cache cleanup was marked done' }
        if (($script:events -join ',') -ne 'stop wuauserv,start wuauserv') { throw 'Service state changed' }
    }
    'PASS cleanup defaults, fast and deep checks, file ages, failed DISM and service recovery'
} finally {
    if ($mod) { Remove-Module $mod }
    if ([IO.Path]::GetDirectoryName($temp) -eq $parent -and [IO.Path]::GetFileName($temp) -like 'PC-Tuner-Clean-Test-*' -and [IO.Directory]::Exists($temp)) {
        [IO.Directory]::Delete($temp,$true)
    }
}
