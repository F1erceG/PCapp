# GameReady driver functions: Windows Update driver scan/install, Lenovo support list check, NVIDIA version.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

$script:LenovoProductId = 'LAPTOPS-AND-NETBOOKS/LEGION-SERIES/LEGION-PRO-7-16IAX10H/83F5'
$script:LenovoReferer = 'https://pcsupport.lenovo.com/us/en/products/laptops-and-netbooks/legion-series/legion-pro-7-16iax10h/83f5/downloads/driver-list'

function Get-GRInstalledDrivers {
    Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName } |
        Select-Object DeviceName, DriverVersion, DriverProviderName, HardWareID,
            @{ n = 'DriverDate'; e = { if ($_.DriverDate) { $_.DriverDate.ToString('yyyy-MM-dd') } } }
}

function Get-GRWindowsUpdateDrivers {
    # Read-only search of Windows Update for driver updates not yet installed.
    $searcher = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $result = $searcher.Search("IsInstalled=0 and Type='Driver'")
    $installed = Get-GRInstalledDrivers
    foreach ($u in $result.Updates) {
        $cur = $installed | Where-Object { $_.HardWareID -eq $u.DriverHardwareID } | Select-Object -First 1
        $isPhone = $u.DriverModel -match 'Android|Apple Mobile|ADB'
        [pscustomobject]@{
            Title = $u.Title; Model = $u.DriverModel; Class = $u.DriverClass
            NewVersion = $(if ($u.Title -match '\(([\d\.]+)\)\s*$') { $Matches[1] } else { '' })
            InstalledVersion = $(if ($cur) { $cur.DriverVersion } else { '' })
            Default = -not $isPhone
            Note = $(if ($isPhone) { 'Phone-connection driver; only needed if you connect that phone.' } else { '' })
            UpdateId = $u.Identity.UpdateID
        }
    }
}

function Install-GRWindowsUpdateDrivers {
    param([string[]]$UpdateIds)
    Set-GRProgress 0 1 'Searching Windows Update'
    $session = New-Object -ComObject Microsoft.Update.Session
    $result = $session.CreateUpdateSearcher().Search("IsInstalled=0 and Type='Driver'")
    $todo = @(foreach ($u in $result.Updates) { if ($UpdateIds -contains $u.Identity.UpdateID) { $u } })
    if ($todo.Count -eq 0) { Write-GRLog 'DRIVER: nothing selected'; return }
    # One driver at a time (download, then install) so progress can be shown per step.
    # Result codes per Microsoft OperationResultCode: 2 = succeeded, 3 = succeeded with errors, 4 = failed, 5 = aborted.
    $steps = $todo.Count * 2; $step = 0; $reboot = $false
    foreach ($u in $todo) {
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl; [void]$coll.Add($u)
        Set-GRProgress $step $steps "Downloading: $($u.Title)"; $step++
        $dl = $session.CreateUpdateDownloader(); $dl.Updates = $coll
        Write-GRLog ("DRIVER downloaded: {0} (result code {1})" -f $u.Title, $dl.Download().ResultCode)
        Set-GRProgress $step $steps "Installing: $($u.Title)"; $step++
        $inst = $session.CreateUpdateInstaller(); $inst.Updates = $coll
        $r = $inst.Install()
        Write-GRLog ("DRIVER installed: {0} (result code {1})" -f $u.Title, $r.GetUpdateResult(0).ResultCode)
        if ($r.RebootRequired) { $reboot = $true }
    }
    Set-GRProgress $steps $steps 'Finished'
    Write-GRLog "DRIVER reboot required: $reboot"
    [pscustomobject]@{ RebootRequired = $reboot }
}

function Get-GRLenovoDriverList {
    # Lenovo's official download list for this machine type, compared with installed driver versions.
    # Only for the Legion Pro 7 16IAX10H (83F5) - on any other PC there is nothing to compare, so the list stays empty.
    $mt = try { [string](Get-CimInstance Win32_ComputerSystemProduct).Name } catch { '' }
    if ($mt -notlike '83F5*') { Write-GRLog "DRIVERS Lenovo list skipped (this PC is '$mt', the list is for 83F5)" | Out-Null; return }
    $url = 'https://pcsupport.lenovo.com/us/en/api/v4/downloads/drivers?productId=' + [uri]::EscapeDataString($script:LenovoProductId)
    $headers = @{ Referer = $script:LenovoReferer; 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' }
    try { $resp = Invoke-RestMethod -Uri $url -Headers $headers -UseBasicParsing -TimeoutSec 15 -ErrorAction Stop }
    catch { Write-GRLog "Lenovo catalog unavailable: $($_.Exception.Message)" | Out-Null; return }
    if (-not $resp.body.DownloadItems) { Write-GRLog 'Lenovo returned an empty catalog.' | Out-Null; return }
    $drivers = @(Get-GRInstalledDrivers)
    $programs = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and $_.DisplayVersion })
    $bios = (Get-CimInstance Win32_BIOS).SMBIOSBIOSVersion
    $meFw = (Get-CimInstance -Namespace root\Intel_ME -ClassName ME_System -ErrorAction SilentlyContinue | Select-Object -First 1).FWVersion
    $vbios = if (Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue) { (& nvidia-smi.exe --query-gpu=vbios_version --format=csv,noheader 2>$null) | Select-Object -First 1 }

    foreach ($it in $resp.body.DownloadItems) {
        $date = if ($it.Date.Unix) { [DateTimeOffset]::FromUnixTimeMilliseconds([long]$it.Date.Unix).ToString('yyyy-MM-dd') } else { '' }
        $vers = @($it.Files | Where-Object { $_.Version } | ForEach-Object { $_.Version }) | Select-Object -Unique
        $category = [string]$it.Category.Name
        $title = [string]$it.Title
        $lenovoTokens = @($vers | ForEach-Object { [regex]::Matches($_, '\d+(\.\d+){1,3}') | ForEach-Object Value }) | Select-Object -Unique
        $installed = $null; $what = ''

        # 1. which installed thing does this download update?
        $map = Get-GRLenovoTarget $title
        if ($title -match 'Legion Pro 7 16IAX10\s*$') { $map = [pscustomobject]@{ Kind = 'othermodel'; Pattern = '' } }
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
                if (-not $lv) { "Installed $installed" }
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
            Url = ($it.Files | Where-Object { $_.URL -match '\.exe$' } | Select-Object -First 1).URL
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
    if ($A.Substring(0, 4) -ne $B.Substring(0, 4)) { return 0 }
    [math]::Sign([int]$A.Substring(4, 2) - [int]$B.Substring(4, 2))
}

function Select-GRClosestVersion {
    # Lenovo multi-vendor packages list several versions (Intel / Realtek / MediaTek...). Pick the one from the
    # same family as what is installed: same number of parts and the same first number, else same first number.
    param([string]$Installed, [string[]]$Candidates)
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

function Get-GRNvidiaDriver {
    $gpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -match 'NVIDIA' } | Select-Object -First 1
    if (-not $gpu -or -not (Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue)) {
        return [pscustomobject]@{ Name='Unavailable'; Note='NVIDIA tools not detected. Windows Update results are shown above.' }
    }
    $smi = (& nvidia-smi.exe --query-gpu=driver_version,vbios_version --format=csv,noheader 2>$null) -split ',\s*'
    [pscustomobject]@{ Name = $gpu.Name; WindowsDriverVersion = $gpu.DriverVersion
        NvidiaVersion = $smi[0]; VBIOS = $smi[1]
        Note = 'NVIDIA does not offer a lookup this app can use reliably; check the NVIDIA App > Drivers for newer versions.' }
}

Export-ModuleMember -Function *-GR*
