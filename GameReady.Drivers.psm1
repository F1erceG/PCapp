# GameReady driver functions: Windows Update driver scan/install, Lenovo support list check, NVIDIA version.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

$script:LenovoProductId = 'LAPTOPS-AND-NETBOOKS/LEGION-SERIES/LEGION-PRO-7-16IAX10H/83F5'
$script:LenovoReferer = 'https://pcsupport.lenovo.com/us/en/products/laptops-and-netbooks/legion-series/legion-pro-7-16iax10h/83f5/downloads/driver-list'

function Get-GRInstalledDrivers {
    # The Windows Update and Lenovo lists are assembled in the same scan worker.
    if (-not $script:DriversAt -or ((Get-Date)-$script:DriversAt).TotalSeconds -gt 30) {
        try {
            $script:Drivers = @(Get-CimInstance Win32_PnPSignedDriver -Property DeviceName,DriverVersion,DriverProviderName,HardWareID,DriverDate -ErrorAction Stop |
                Where-Object DeviceName | Select-Object DeviceName,DriverVersion,DriverProviderName,HardWareID,
                    @{ n='DriverDate'; e={ if ($_.DriverDate -is [DateTime]) { $_.DriverDate.ToString('yyyy-MM-dd') } } })
            $script:DriversAt = Get-Date
        } catch { Write-GRLog "DRIVERS installed versions unavailable: $_" | Out-Null; return }
    }
    $script:Drivers
}

function New-GRDriverSession { New-Object -ComObject Microsoft.Update.Session -ErrorAction Stop }
function New-GRDriverCollection { New-Object -ComObject Microsoft.Update.UpdateColl -ErrorAction Stop }

function Search-GRDriverUpdates($Session) {
    $result = $Session.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Driver'")
    if ($result.ResultCode -ne 2) {
        throw "Windows Update search did not complete successfully (result code $($result.ResultCode))."
    }
    foreach ($update in $result.Updates) { $update }
}

function Get-GRWindowsUpdateDrivers {
    $updates = @(Search-GRDriverUpdates (New-GRDriverSession))
    if (-not $updates) { return }
    $versions = @{}
    foreach ($driver in Get-GRInstalledDrivers) {
        foreach ($id in $driver.HardWareID) {
            if ($id -and $driver.DriverVersion -and -not $versions.ContainsKey($id)) { $versions[$id]=$driver.DriverVersion }
        }
    }
    foreach ($u in $updates) {
        $isPhone = $u.DriverModel -match 'Android|Apple Mobile|ADB'
        [pscustomobject]@{
            Title=$u.Title; Model=$u.DriverModel; Class=$u.DriverClass
            NewVersion = $(if ($u.Title -match '\(([\d\.]+)\)\s*$') { $Matches[1] } else { '' })
            InstalledVersion = [string]$versions[[string]$u.DriverHardwareID]
            Default = -not $isPhone
            Note = $(if ($isPhone) { 'Phone-connection driver. Select only if needed.' } else { '' })
            UpdateId = $u.Identity.UpdateID
        }
    }
}

function Install-GRWindowsUpdateDrivers {
    param([string[]]$UpdateIds)
    $ErrorActionPreference = 'Stop'
    $ids = @($UpdateIds | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
    $summary = [pscustomobject]@{ Installed=0; Failed=0; RebootRequired=$false }
    if (-not $ids) { Write-GRLog 'DRIVER no updates selected' | Out-Null; return $summary }
    Set-GRProgress 0 1 'Searching Windows Update'
    $available = @{}
    try {
        $session = New-GRDriverSession
        foreach ($u in Search-GRDriverUpdates $session) { $available[$u.Identity.UpdateID]=$u }
    } catch {
        $summary.Failed = $ids.Count
        Write-GRLog "DRIVER recheck failed. No drivers installed. $_" | Out-Null
        return $summary
    }

    $steps = $ids.Count*2; $step = 0
    foreach ($id in $ids) {
        $u = $available[$id]
        if (-not $u) {
            Write-GRLog "DRIVER $id no longer offered by Windows Update. Skipped." | Out-Null
            $summary.Failed++; $step += 2; continue
        }
        try {
            $phase = 'download'
            Set-GRProgress $step $steps "Downloading $($u.Title)"
            $collection = New-GRDriverCollection
            [void]$collection.Add($u)
            $downloader = $session.CreateUpdateDownloader()
            $downloader.Updates = $collection
            $download = $downloader.Download()
            if ($download.ResultCode -ne 2) { throw "result code $($download.ResultCode)" }
            $detail = $download.GetUpdateResult(0)
            if ($detail.ResultCode -ne 2) { throw "result code $($detail.ResultCode), HRESULT $($detail.HResult)" }
            Write-GRLog "DRIVER downloaded $($u.Title)" | Out-Null

            $phase = 'install'
            Set-GRProgress ($step+1) $steps "Installing $($u.Title)"
            $installer = $session.CreateUpdateInstaller()
            $installer.Updates = $collection
            $installed = $installer.Install()
            if ($installed.RebootRequired) { $summary.RebootRequired=$true }
            if ($installed.ResultCode -ne 2) { throw "result code $($installed.ResultCode)" }
            $detail = $installed.GetUpdateResult(0)
            if ($detail.RebootRequired) { $summary.RebootRequired=$true }
            if ($detail.ResultCode -ne 2) { throw "result code $($detail.ResultCode), HRESULT $($detail.HResult)" }
            $summary.Installed++
            Write-GRLog "DRIVER installed $($u.Title)" | Out-Null
        } catch {
            $summary.Failed++
            Write-GRLog "DRIVER $phase failed for $($u.Title): $_" | Out-Null
        } finally { $step += 2 }
    }
    Set-GRProgress $steps $steps 'Finished checking selected drivers'
    Write-GRLog "DRIVER installed $($summary.Installed), failed or unavailable $($summary.Failed), restart required $($summary.RebootRequired)" | Out-Null
    $summary
}

function Test-GRLenovoDriverUrl([string]$Url) {
    # Only an unambiguous HTTPS path on a Lenovo host can reach the shell.
    $uri = $null
    [bool]($Url -match '^https://(?:[a-z0-9][a-z0-9-]*\.)+lenovo\.com/[a-z0-9_./%+~-]+\.exe\z' -and
        [uri]::TryCreate($Url,[UriKind]::Absolute,[ref]$uri) -and $uri.Host.EndsWith('.lenovo.com') -and
        $uri.AbsolutePath -match '\.exe\z' -and $Url -notmatch '/\.\.?/|%(?!20)')
}

function Get-GRLenovoDriverList {
    # Lenovo's official download list for this machine type, compared with installed driver versions.
    # Only for the Legion Pro 7 16IAX10H (83F5) - on any other PC there is nothing to compare, so the list stays empty.
    $product = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction Ignore
    $mt = [string]$product.Name
    if ($mt -notmatch '^83F5[A-Z0-9]*$' -or ($product.Vendor -and $product.Vendor -notlike '*Lenovo*')) { Write-GRLog "DRIVERS Lenovo list skipped (this PC is '$mt', the list is for 83F5)" | Out-Null; return }
    $url = 'https://pcsupport.lenovo.com/us/en/api/v4/downloads/drivers?productId=' + [uri]::EscapeDataString($script:LenovoProductId)
    $headers = @{ Referer = $script:LenovoReferer; 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' }
    try { $resp = Invoke-RestMethod -Uri $url -Headers $headers -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop }
    catch { Write-GRLog "Lenovo catalog unavailable: $($_.Exception.Message)" | Out-Null; return }
    if (-not $resp.body.DownloadItems) { Write-GRLog 'Lenovo returned an empty catalog.' | Out-Null; return }
    $drivers = @(Get-GRInstalledDrivers)
    $programs = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction Ignore | Where-Object { $_.DisplayName -and $_.DisplayVersion })
    $bios = (Get-CimInstance Win32_BIOS -ErrorAction Ignore).SMBIOSBIOSVersion
    $meFw = (Get-CimInstance -Namespace root\Intel_ME -ClassName ME_System -ErrorAction Ignore | Select-Object -First 1).FWVersion
    $vbios = (Get-GRNvidiaSmi).VBIOS

    foreach ($it in $resp.body.DownloadItems) {
        $date = ''
        if ($it.Date.Unix) { try { $date = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$it.Date.Unix).ToString('yyyy-MM-dd') } catch { } }
        $vers = @($it.Files | Where-Object { $_.Version } | ForEach-Object { $_.Version }) | Select-Object -Unique
        $category = [string]$it.Category.Name
        $title = [string]$it.Title
        $lenovoTokens = @($vers | ForEach-Object { [regex]::Matches($_, '\d+(\.\d+){1,3}') | ForEach-Object Value }) | Select-Object -Unique
        $installed = $null; $what = ''

        # 1. which installed thing does this download update?
        $map = Get-GRLenovoTarget $title
        if ($title -match '\b(?:16IAX10|83F4[a-z0-9]*)\b' -and $title -notmatch '\b(?:16IAX10H|83F5[a-z0-9]*)\b') { $map = [pscustomobject]@{ Kind = 'othermodel'; Pattern = '' } }
        if ($map.Kind -eq 'bios') {
            $installed = $bios; $what = 'BIOS'
        } elseif ($map.Kind -eq 'device') {
            $dev = $drivers | Where-Object { $_.DeviceName -match $map.Pattern -and $_.DriverVersion } | Select-Object -First 1
            if ($dev) { $installed = $dev.DriverVersion; $what = $dev.DeviceName }
        } elseif ($map.Kind -eq 'program') {
            $prog = $programs | Where-Object { $_.DisplayName -match $map.Pattern } | Select-Object -First 1
            if ($prog) { $installed = $prog.DisplayVersion; $what = $prog.DisplayName }
        } elseif ($map.Kind -eq 'mefw') {
            $installed = $meFw; $what = 'Intel ME firmware'
        } elseif ($map.Kind -eq 'vbios') {
            $installed = $vbios; $what = 'GPU VBIOS'
        }

        # 2. compare
        $status = if ($map.Kind -eq 'othermodel') { 'For a different model (16IAX10 / 83F4) - not for your laptop' }
            elseif ($map.Kind -eq 'skip') { 'Tool / not installed software' }
            elseif ($map.Kind -eq 'vbios') { "Installed VBIOS $installed - Lenovo's readme lists which versions it updates; open the download to check" }
            elseif ($map.Kind -eq 'mefw') { "Installed $installed (Lenovo lists package $($vers -join ', ') - no version number to compare)" }
            elseif (-not $installed) { 'Not installed (no matching device or app found)' }
            elseif ($map.Kind -eq 'bios') {
                $lv = @($vers | Where-Object { $_ -match '^[A-Z0-9]{4}\d{2}WW$' })[0]
                if (-not $lv -or $installed -notmatch '^[A-Z0-9]{4}\d{2}WW$' -or $installed.Substring(0,4) -ne $lv.Substring(0,4)) { "Installed $installed (BIOS versions cannot be compared)" }
                else { switch (Compare-GRBiosVersion $installed $lv) { 0 { "Up to date ($installed)" } 1 { "Newer installed ($installed vs $lv)" } -1 { "UPDATE AVAILABLE ($installed -> $lv)" } } }
            } else {
                $lv = Select-GRClosestVersion $installed $lenovoTokens
                if (-not $lv) { "Installed $installed (Lenovo lists no comparable version)" }
                else {
                    switch (Compare-GRVersion $installed $lv) {
                        0 { "Up to date ($installed)" }
                        1 { "Newer installed ($installed vs Lenovo $lv)" }
                        -1 { "UPDATE AVAILABLE ($installed -> $lv)" }
                    }
                }
            }
        [pscustomobject]@{
            Category = $category; Title = $title; Date = $date
            IsToolOrApp = ($category -match 'Diagnostic|Tool|Software and Utilities') -and $map.Kind -in 'skip', 'program' -and -not $installed
            Version = ($vers -join '; '); Status = $status; Installed = $installed; InstalledWhat = $what
            UpdateAvailable = $status -like 'UPDATE AVAILABLE*'
            Url = $(if ($map.Kind -ne 'othermodel') { ($it.Files | Where-Object { Test-GRLenovoDriverUrl $_.URL } | Select-Object -First 1).URL })
        }
    }
}

function Get-GRLenovoTarget {
    # Maps a Lenovo download title to the installed device driver / app / firmware it updates.
    param([string]$Title)
    $rules = @(
        @('VBIOS', 'vbios', ''), @('^BIOS Update', 'bios', ''), @('Management Engine .*Firmware', 'mefw', ''),
        @('NVIDIA VGA', 'device', '^NVIDIA GeForce'), @('Intel VGA', 'device', '^Intel\(R\) Graphics$'),
        @('Realtek Audio', 'device', '^Realtek High Definition Audio'), @('Bluetooth Driver', 'device', 'Intel\(R\) Wireless Bluetooth|Realtek Bluetooth|MediaTek Bluetooth'),
        @('WLAN', 'device', 'Wi-Fi|Wireless LAN|WLAN'), @('LAN Driver', 'device', 'Ethernet Controller'),
        @('Camera', 'device', '^Integrated Camera'), @('Chipset', 'device', '^(Intel\(R\) )?SPI \(flash\) Controller|LPC Controller'),
        @('Serial IO', 'device', 'Serial IO'), @('Management Engine Interface', 'device', 'Management Engine Interface'),
        @('Dynamic Platform and Thermal|DPTF', 'device', '^Intel\(R\) Dynamic Tuning Technology$'), @('Platform Monitoring', 'device', 'Platform Monitoring Technology'),
        @('Smart Sound', 'device', 'Smart Sound Technology'), @('Movidius|VPU', 'device', '^Intel\(R\) AI Boost'),
        @('Platform Power Management', 'device', 'PPM Provisioning'), @('Dispatcher', 'device', '^Lenovo Dispatcher'),
        @('Fn and Function Keys', 'device', '^Lenovo Fn and function keys'), @('Energy Management', 'device', 'Virtual Power Controller'),
        @('Studio Effects', 'device', 'Studio Effects Driver'), @('T-Con|Sunia', 'device', 'Sunia|T-Con|TcnPeripheral'),
        @('Legion Space', 'program', '^Legion Space'), @('NVIDIA GeForce Experience|NVIDIA App', 'program', '^NVIDIA App \d'),
        @('Dolby Vision', 'program', '^Dolby Vision'), @('X-Rite', 'program', 'X-Rite|Color Assistant')
    )
    foreach ($r in $rules) { if ($Title -match $r[0]) { return [pscustomobject]@{ Kind = $r[1]; Pattern = $r[2] } } }
    [pscustomobject]@{ Kind = 'skip'; Pattern = '' }
}

function Compare-GRVersion {
    # -1 if A < B, 0 if equal, 1 if A > B (numeric, part by part).
    param([string]$A, [string]$B)
    $pa = @($A -split '\.' | ForEach-Object { [long]($_ -replace '\D', '0') })
    $pb = @($B -split '\.' | ForEach-Object { [long]($_ -replace '\D', '0') })
    for ($i = 0; $i -lt [math]::Max($pa.Count, $pb.Count); $i++) {
        $x = if ($i -lt $pa.Count) { $pa[$i] } else { 0 }; $y = if ($i -lt $pb.Count) { $pb[$i] } else { 0 }
        if ($x -lt $y) { return -1 }; if ($x -gt $y) { return 1 }
    }
    0
}

function Compare-GRBiosVersion {
    # Lenovo BIOS names: 4 letters/digits + build number + WW (e.g. Q7CN83WW). Same family -> compare build number.
    param([string]$A, [string]$B)
    if ($A -notmatch '^[A-Z0-9]{4}\d{2}WW$' -or $B -notmatch '^[A-Z0-9]{4}\d{2}WW$' -or $A.Substring(0,4) -ne $B.Substring(0,4)) { return $null }
    [math]::Sign([int]$A.Substring(4, 2) - [int]$B.Substring(4, 2))
}

function Select-GRClosestVersion {
    # Lenovo multi-vendor packages list several versions (Intel / Realtek / MediaTek...). Pick the one from the
    # same family as what is installed: same number of parts and the same first number, else same first number.
    param([string]$Installed, [string[]]$Candidates)
    if ($Installed -notmatch '^\d{1,12}(?:\.\d{1,12}){1,4}$') { return $null }
    $Candidates = @($Candidates | Where-Object { $_ -match '^\d{1,12}(?:\.\d{1,12}){1,4}$' })
    $ip = $Installed -split '\.'
    $same = @($Candidates | Where-Object { ($_ -split '\.')[0] -eq $ip[0] -and ($_ -split '\.').Count -eq $ip.Count })
    if ($same) { return $same[0] }
    $same = @($Candidates | Where-Object { ($_ -split '\.')[0] -eq $ip[0] })
    if ($same) { return $same[0] }
    # one candidate with the same shape (e.g. app 2.1.11.33 vs Lenovo 1.9.11.5): compare against it
    $shape = @($Candidates | Where-Object { ($_ -split '\.').Count -eq $ip.Count })
    if ($shape.Count -eq 1) { return $shape[0] }
    $null
}

function Get-GRNvidiaSmi {
    if ($script:SmiChecked) { return $script:SmiData }
    $script:SmiChecked = $true
    $tool = Get-Command nvidia-smi.exe -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $tool) { return }
    try {
        $output = @(& $tool.Source --query-gpu=driver_version,vbios_version --format=csv,noheader 2>$null)
        if ($LASTEXITCODE -ne 0) { return }
        $script:SmiData = ConvertFrom-GRNvidiaSmi $output
        $script:SmiData
    } catch { Write-GRLog "NVIDIA query failed: $_" | Out-Null }
}
function ConvertFrom-GRNvidiaSmi([string[]]$Lines) {
    foreach ($line in $Lines) {
        if ($line -match '^\s*(\d{2,4}\.\d{1,4})\s*,\s*([0-9a-f.]+|N/A|\[N/A\])\s*$') {
            return [pscustomobject]@{ Driver=$Matches[1]; VBIOS=$(if ($Matches[2] -like '*N/A*') { '' } else { $Matches[2] }) }
        }
    }
}

function Get-GRNvidiaDriver {
    $gpu = Get-CimInstance Win32_VideoController -ErrorAction Ignore | Where-Object { $_.Name -match 'NVIDIA' } | Select-Object -First 1
    if (-not $gpu) {
        return [pscustomobject]@{ Name='Unavailable'; Note='No NVIDIA adapter detected.'; NvidiaVersion=''; WindowsDriverVersion=''; VBIOS='' }
    }
    $smi = Get-GRNvidiaSmi
    $note = if (-not $smi) { 'NVIDIA version data unavailable. Check Drivers in the NVIDIA App.' }
        elseif (-not $smi.VBIOS) { 'VBIOS version unavailable. Check Drivers in the NVIDIA App for updates.' }
        else { 'Check Drivers in the NVIDIA App for updates.' }
    [pscustomobject]@{ Name=$gpu.Name; WindowsDriverVersion=$gpu.DriverVersion; NvidiaVersion=$smi.Driver; VBIOS=$smi.VBIOS; Note=$note }
}

Export-ModuleMember -Function *-GR*
