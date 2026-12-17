# Windows PowerShell driver suite. Use fixture-only search, download and install objects.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$stage = Join-Path ([IO.Path]::GetTempPath()) ('PCTuner-drivers-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
function Assert-Driver($ok,[string]$message) { if (-not $ok) { throw $message } }
try {
    $source = [IO.File]::ReadAllText((Join-Path $root 'GameReady.Drivers.psm1'))
    # Disallow real COM even if a future change misses the factory mock.
    $source = $source.Replace('New-Object -ComObject Microsoft.Update.', 'Throw-UnexpectedCom ')
    Set-Content -LiteralPath (Join-Path $stage 'GameReady.Drivers.psm1') -Value $source -Encoding UTF8
    'function Write-GRLog([string]$Message) { $Message }; function Set-GRProgress {}' | Set-Content -LiteralPath (Join-Path $stage 'GameReady.Core.psm1')
    Import-Module (Join-Path $stage 'GameReady.Drivers.psm1') -DisableNameChecking -Force
    & (Get-Module GameReady.Drivers) {
        function Throw-UnexpectedCom { throw 'Real Windows Update access blocked in fixture' }
        $script:enumerations=0
        $script:searchResult=[pscustomobject]@{ ResultCode=2; Updates=@() }
        $script:installCalls=@()
        function Get-GRInstalledDrivers {
            $script:enumerations++
            [pscustomobject]@{ DeviceName='Test'; HardwareID=@('X','ABC'); DriverVersion='2.1' }
        }
        function New-GRDriverCollection { return ,([System.Collections.ArrayList]::new()) }
        function New-GRDriverSession {
            $s=[pscustomobject]@{ Updates=$null }
            $s | Add-Member ScriptMethod CreateUpdateSearcher { $this }
            $s | Add-Member ScriptMethod CreateUpdateDownloader { $this }
            $s | Add-Member ScriptMethod CreateUpdateInstaller { $this }
            $s | Add-Member ScriptMethod Search { $script:searchResult }
            $s | Add-Member ScriptMethod Download {
                $id = $this.Updates[0].Identity.UpdateID
                if ($id -eq 'throw') { throw 'Network unavailable' }
                $r = [pscustomobject]@{ ResultCode=$(if ($id -eq 'denied') {4} else {2}); Id=$id }
                $r | Add-Member ScriptMethod GetUpdateResult { [pscustomobject]@{ ResultCode=$(if ($this.Id -eq 'bad') {3} else {2}) } }
                $r
            }
            $s | Add-Member ScriptMethod Install {
                $id = $this.Updates[0].Identity.UpdateID
                $script:installCalls += $id
                $r = [pscustomobject]@{ ResultCode=$(if ($id -eq 'aborted') {5} else {2}); Id=$id; RebootRequired=($id -eq 'ok') }
                $r | Add-Member ScriptMethod GetUpdateResult { [pscustomobject]@{ ResultCode=$(if ($this.Id -eq 'partial') {4} else {2}) } }
                $r
            }
            $s
        }
        Assert-Driver (@(Get-GRWindowsUpdateDrivers).Count -eq 0 -and $script:enumerations -eq 0) 'No offers should skip installed enumeration'
        $script:searchResult.ResultCode=3
        $caught=$false
        try { Get-GRWindowsUpdateDrivers } catch { $caught=$_.Exception.Message -like '*result code 3*' }
        Assert-Driver $caught 'Partial search should fail'
        Assert-Driver ((Install-GRWindowsUpdateDrivers @('a','b')).Failed -eq 2) 'Failed recheck'
        $script:searchResult.ResultCode=2
        foreach ($id in 'bad','denied','throw','ok','aborted','partial') {
            $script:searchResult.Updates += [pscustomobject]@{ Identity=@{UpdateID=$id}; DriverModel='Android'; Title=$id; DriverHardwareID='abc' }
        }
        $rows = @(Get-GRWindowsUpdateDrivers)
        Assert-Driver ($rows.Count -eq 6 -and $rows[0].InstalledVersion -eq '2.1' -and -not $rows[0].Default) 'Phone defaults and hardware ID matching'
        $r = Install-GRWindowsUpdateDrivers @('missing','denied','throw','bad','aborted','partial','ok','ok')
        Assert-Driver ($r.Installed -eq 1 -and $r.Failed -eq 6 -and $r.RebootRequired) 'Mixed result totals'
        Assert-Driver (($script:installCalls -join ',') -eq 'aborted,ok,partial') 'Bad downloads must skip installation'
        $r = Install-GRWindowsUpdateDrivers @()
        Assert-Driver ($r.Failed -eq 0 -and $r.Installed -eq 0 -and -not $r.RebootRequired) 'Empty selection'

        $good='https://download.lenovo.com/test/example.exe'
        Assert-Driver (Test-GRLenovoDriverUrl $good) 'Expected Lenovo URL'
        foreach ($url in 'http://download.lenovo.com/a.exe','https://badlenovo.com/a.exe','https://download.lenovo.com.invalid/a.exe',
            'https://download.lenovo.com@invalid.com/x.exe','https://download.lenovo.com/file.zip','https://download.lenovo.com/a.exe?foo=.exe',
            'https://download.lenovo.com/../tool.exe','https://download.lenovo.com/a%2ftool.exe','file:///c:/run.exe','') {
            Assert-Driver (-not (Test-GRLenovoDriverUrl $url)) "Should reject $url"
        }
        $script:product='Other'
        $script:requests=0
        function Get-CimInstance { param($ClassName)
            if ($ClassName -eq 'Win32_ComputerSystemProduct') { [pscustomobject]@{ Name=$script:product; Vendor='Lenovo' } }
            if ($ClassName -eq 'Win32_VideoController') { [pscustomobject]@{ Name='NVIDIA test'; DriverVersion='1.0' } }
        }
        function Get-ItemProperty {}
        function Get-Command {}
        function Invoke-RestMethod {
            $script:requests++
            $files=@(@{ URL='https://invalid.com/test.exe';Version='4.4' },@{ URL='https://download.lenovo.com/test/example.exe';Version='4.4' })
            @{body=@{DownloadItems=@(@{Title='Legion Pro 7 16IAX10'; Files=$files},@{Title='Legion Pro 7 16IAX10H'; Files=$files})}}
        }
        Assert-Driver (@(Get-GRLenovoDriverList).Count -eq 0 -and $script:requests -eq 0) 'Unsupported hardware'
        $script:product='83F5'
        $list = @(Get-GRLenovoDriverList)
        Assert-Driver ($list.Count -eq 2 -and -not $list[0].Url -and $list[1].Url -eq $good) 'Only matching model can offer executable'
        Assert-Driver ((Get-GRNvidiaDriver).Note -like '*unavailable*') 'Missing NVIDIA tool'
        Assert-Driver (-not (ConvertFrom-GRNvidiaSmi @('error'))) 'Bad NVIDIA output'
        Assert-Driver ((ConvertFrom-GRNvidiaSmi @('551.23, 94.12.45.20.BA')).Driver -eq '551.23') 'Valid NVIDIA output'
    }
    'PASS driver fixtures'
} finally {
    $resolved = (Resolve-Path -LiteralPath $stage).Path
    if ($resolved -eq $stage -and [IO.Path]::GetFileName($resolved) -match '^PCTuner-drivers-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
