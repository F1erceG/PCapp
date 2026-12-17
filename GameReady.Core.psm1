# GameReady core functions. The GUI (GameReady.ps1) runs these in a background runspace.
# Every destructive function is only called after the user ticks an item and confirms.

$script:LogDir = Join-Path $PSScriptRoot 'Logs'
if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir | Out-Null }
$script:LogFile = Join-Path $script:LogDir ("GameReady_{0:yyyyMMdd}.log" -f (Get-Date))
# keep 30 days of logs
Get-ChildItem -LiteralPath $script:LogDir -Filter 'GameReady_*.log' -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -Force -ErrorAction SilentlyContinue

function Write-GRLog {
    param([string]$Message)
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Message
    # the window and background jobs log at the same time: shared append + retry, and never let logging throw
    for ($try = 0; $try -lt 20; $try++) {
        try {
            $fs = [IO.File]::Open($script:LogFile, 'Append', 'Write', 'ReadWrite')
            $bytes = [Text.Encoding]::UTF8.GetBytes($line + "`r`n"); $fs.Write($bytes, 0, $bytes.Length); $fs.Close()
            break
        } catch { Start-Sleep -Milliseconds 25 }
    }
    $line
}

function Set-GRProgress {
    # Reports progress to the window (the GUI passes in a shared GRProgress table).
    param([int]$Step, [int]$Total, [string]$Text)
    if ($global:GRProgress) { $global:GRProgress.Step = $Step; $global:GRProgress.Total = $Total; $global:GRProgress.Text = $Text }
}

function Test-GRAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-GRFolderSize {
    param([string[]]$Path, [string]$Filter = '*')
    $total = 0L; $count = 0
    foreach ($p in $Path) {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $item = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        if ($item -and -not $item.PSIsContainer) { $total += $item.Length; $count++; continue }
        Get-ChildItem -LiteralPath $p -Filter $Filter -Recurse -Force -File -ErrorAction SilentlyContinue |
            ForEach-Object { $total += $_.Length; $count++ }
    }
    [pscustomobject]@{ Bytes = $total; Files = $count }
}

function Format-GRSize {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { '{0:N2} GB' -f ($Bytes / 1GB) }
    elseif ($Bytes -ge 1MB) { '{0:N0} MB' -f ($Bytes / 1MB) }
    else { '{0:N0} KB' -f ($Bytes / 1KB) }
}

# ---------------------------------------------------------------- Clean targets
# Kind: Folder = delete contents of the listed folders; Custom = use the Clean scriptblock.
function Get-GRCleanTargets {
    $local = $env:LOCALAPPDATA
    @(
        [pscustomobject]@{ Id = 'UserTemp'; Name = 'Your temp files (older than 7 days)'; Default = $true; Kind = 'Folder'
            Paths = @($env:TEMP); MinAgeDays = 7
            Note = 'Microsoft: "You can safely delete temporary files that haven''t been modified within the last week." Files in use are skipped.' }
        [pscustomobject]@{ Id = 'WinTemp'; Name = 'Windows temp files (older than 7 days)'; Default = $true; Kind = 'Folder'
            Paths = @("$env:windir\Temp"); MinAgeDays = 7
            Note = 'Same Microsoft guidance as above, for C:\Windows\Temp. Files in use are skipped.' }
        [pscustomobject]@{ Id = 'WUDownload'; Name = 'Windows Update download cache'; Default = $false; Kind = 'Custom'
            Paths = @("$env:windir\SoftwareDistribution\Download")
            Note = 'Off by default: Microsoft lists clearing this as a Windows Update troubleshooting step, not routine cleanup. Update services are stopped first and restarted after.' }
        [pscustomobject]@{ Id = 'DeliveryOpt'; Name = 'Delivery Optimization cache'; Default = $true; Kind = 'Custom'
            Paths = @("$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache",
                      "$env:windir\SoftwareDistribution\DeliveryOptimization")
            Note = 'Update pieces kept for sharing. Cleared with Microsoft''s Delete-DeliveryOptimizationCache (pinned files are kept).' }
        [pscustomobject]@{ Id = 'WER'; Name = 'Error reports'; Default = $false; Kind = 'Folder'
            Paths = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue",
                      "$local\Microsoft\Windows\WER\ReportArchive", "$local\Microsoft\Windows\WER\ReportQueue")
            Note = 'Off by default: reports for past app crashes. No Microsoft cleanup guidance found.' }
        [pscustomobject]@{ Id = 'Dumps'; Name = 'Crash dumps'; Default = $false; Kind = 'Folder'
            Paths = @("$env:windir\Minidump", "$env:windir\MEMORY.DMP", "$env:windir\LiveKernelReports", "$local\CrashDumps")
            Note = 'Off by default: blue-screen and driver crash dumps, useful for diagnosing crashes.' }
        [pscustomobject]@{ Id = 'ComponentStore'; Name = 'Windows component store cleanup (DISM)'; Default = $true; Kind = 'Custom'
            Paths = @(); Note = 'DISM /StartComponentCleanup (Microsoft-supported). Old versions of updated Windows components are deleted immediately. Takes several minutes. /ResetBase is NOT used, so updates stay uninstallable.' }
        [pscustomobject]@{ Id = 'ShaderCacheOld'; Name = 'Old NVIDIA shader cache (not changed in 30+ days)'; Default = $false; Kind = 'Custom'
            Paths = @("$local\NVIDIA\DXCache"); MinAgeDays = 30
            Note = 'Off by default. A game you still play may stutter once while its shaders rebuild.' }
        [pscustomobject]@{ Id = 'ShaderCache'; Name = 'ALL game shader caches (NVIDIA / DirectX)'; Default = $false; Kind = 'Folder'
            Paths = @("$local\NVIDIA\DXCache", "$local\NVIDIA\GLCache", "$local\D3DSCache")
            Note = 'Off by default: games rebuild these, which causes stutter the next time you play.' }
    )
    # Browser caches (Chrome, Edge, Brave, Firefox - every profile). Pages and logins are not touched; files in use are skipped.
    $bc = @(foreach ($b in 'Google\Chrome', 'Microsoft\Edge', 'BraveSoftware\Brave-Browser') {
            foreach ($prof in Get-ChildItem (Join-Path $local "$b\User Data") -Directory -ErrorAction SilentlyContinue) {
                foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { $x = Join-Path $prof.FullName $c; if (Test-Path -LiteralPath $x) { $x } } } }
        Get-ChildItem (Join-Path $local 'Mozilla\Firefox\Profiles') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'cache2' } |
            Where-Object { Test-Path -LiteralPath $_ })
    if ($bc) {
        [pscustomobject]@{ Id = 'BrowserCache'; Name = 'Browser caches'; Default = $true; Kind = 'Folder'; Paths = $bc
            Note = 'Cached web files for Chrome / Edge / Brave / Firefox. Sites load a little slower once; logins, history and bookmarks stay.' }
    }
    # Per-drive items, for every fixed drive on this PC.
    foreach ($d in Get-GRFixedDriveLetters) {
        [pscustomobject]@{ Id = "RecycleBin_$d"; Name = "Recycle Bin ($d`:)"; Default = $false; Kind = 'Custom'; Drive = $d
            Paths = @("$d`:\`$Recycle.Bin"); Note = "Permanently deletes what is in the Recycle Bin on $d`:. Not ticked by default - check nothing you want back is in there first." }
    }
    foreach ($lib in Get-GRSteamLibraries) {
        [pscustomobject]@{ Id = "SteamLeftovers_$($lib.Substring(0,1))"; Name = "Steam unfinished downloads ($lib)"; Default = $false; Kind = 'Folder'
            Paths = @((Join-Path $lib 'steamapps\downloading'), (Join-Path $lib 'steamapps\temp'))
            Note = 'Off by default. Partly downloaded game updates. Close Steam first; Steam downloads again anything it still needs. (No Valve documentation found.)' }
    }
}

function Get-GRFixedDriveLetters {
    Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 0 } |
        Sort-Object DriveLetter | ForEach-Object { [string]$_.DriveLetter }
}

function Get-GRSteamLibraries {
    # Steam lists every library folder (on any drive) in libraryfolders.vdf.
    $vdfs = @("${env:ProgramFiles(x86)}\Steam\steamapps\libraryfolders.vdf", "$env:ProgramFiles\Steam\steamapps\libraryfolders.vdf")
    $libs = foreach ($v in $vdfs) {
        if (Test-Path -LiteralPath $v) {
            Select-String -LiteralPath $v -Pattern '"path"\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' }
        }
    }
    $libs | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique
}

function Get-GRDirectorySizeFast {
    # Uses robocopy's list-only mode: fast on big trees and does not follow junctions.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue)) { return 0L }
    $out = robocopy $Path 'C:\__gr_nonexistent__' /L /S /NJH /BYTES /FP /NC /NDL /XJ /R:0 /W:0 /NFL 2>$null
    $line = $out | Where-Object { $_ -match '^\s*Bytes\s*:' } | Select-Object -First 1
    if ($line -match 'Bytes\s*:\s*(\d+)') { [long]$Matches[1] } else { 0L }
}

function Invoke-GRCleanScan {
    $results = foreach ($t in Get-GRCleanTargets) {
        $bytes = 0L; $detail = ''
        switch -Wildcard ($t.Id) {
            'RecycleBin_*' {
                # Recycle Bin items live in <drive>:\$Recycle.Bin, so the item path tells which drive they are on.
                $shell = New-Object -ComObject Shell.Application
                $n = 0
                foreach ($i in $shell.Namespace(10).Items()) {
                    if ($i.Path -like "$($t.Drive):\*") { $bytes += [long]$i.Size; $n++ }
                }
                $detail = "$n items"
            }
            'ComponentStore' {
                $a = dism.exe /Online /Cleanup-Image /AnalyzeComponentStore /English 2>&1
                $rec = ($a | Where-Object { $_ -match 'Component Store Cleanup Recommended' }) -replace '.*:\s*', ''
                $rc = ($a | Where-Object { $_ -match 'Number of Reclaimable Packages' }) -replace '.*:\s*', ''
                $sz = ($a | Where-Object { $_ -match 'Actual Size of Component Store' }) -replace '.*:\s*', ''
                $detail = "Store size: $sz; reclaimable packages: $rc; cleanup recommended: $rec"
            }
            'ShaderCacheOld' {
                $cut = (Get-Date).AddDays(-$t.MinAgeDays)
                foreach ($p in $t.Paths) {
                    Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue |
                        Where-Object { $_.LastWriteTime -lt $cut } | ForEach-Object { $bytes += $_.Length }
                }
            }
            default {
                foreach ($p in $t.Paths) {
                    if ($t.MinAgeDays) {
                        $cut = (Get-Date).AddDays(-$t.MinAgeDays)
                        Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue |
                            Where-Object { $_.LastWriteTime -lt $cut } | ForEach-Object { $bytes += $_.Length }
                    }
                    elseif (Test-Path -LiteralPath $p -PathType Leaf -ErrorAction SilentlyContinue) { $bytes += (Get-Item -LiteralPath $p -Force).Length }
                    else { $bytes += Get-GRDirectorySizeFast $p }
                }
            }
        }
        [pscustomobject]@{ Id = $t.Id; Name = $t.Name; Default = $t.Default; Bytes = $bytes
            Size = $(if ($t.Id -eq 'ComponentStore') { 'see details' } else { Format-GRSize $bytes }); Detail = $detail; Note = $t.Note }
    }
    $results
}

function Remove-GRFolderContents {
    param([string[]]$Path, [int]$MinAgeDays = 0)
    $freed = 0L; $skipped = 0
    $cut = if ($MinAgeDays -gt 0) { (Get-Date).AddDays(-$MinAgeDays) } else { [datetime]::MaxValue }
    foreach ($p in $Path) {
        if (-not (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue)) { continue }
        $item = Get-Item -LiteralPath $p -Force
        if (-not $item.PSIsContainer) {
            try { $len = $item.Length; Remove-Item -LiteralPath $p -Force -ErrorAction Stop; $freed += $len } catch { $skipped++ }
            continue
        }
        foreach ($f in Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut }) {
            try { $len = $f.Length; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $freed += $len } catch { $skipped++ }
        }
        # remove now-empty subfolders, deepest first
        Get-ChildItem -LiteralPath $p -Recurse -Force -Directory -ErrorAction SilentlyContinue |
            Sort-Object { $_.FullName.Length } -Descending |
            ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue)) {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } }
    }
    [pscustomobject]@{ Freed = $freed; Skipped = $skipped }
}

function Invoke-GRClean {
    param([string[]]$Ids)
    $targets = @(Get-GRCleanTargets | Where-Object { $Ids -contains $_.Id })
    $i = 0
    foreach ($t in $targets) {
        Set-GRProgress $i $targets.Count "Cleaning: $($t.Name)"; $i++
        Write-GRLog "CLEAN start: $($t.Name)"
        try {
            switch -Wildcard ($t.Id) {
                'WUDownload' {
                    $svcs = 'wuauserv', 'bits'
                    foreach ($s in $svcs) { Stop-Service -Name $s -Force -ErrorAction SilentlyContinue }
                    $r = Remove-GRFolderContents -Path $t.Paths
                    foreach ($s in $svcs) { Start-Service -Name $s -ErrorAction SilentlyContinue }
                    Write-GRLog ("CLEAN done: {0}: freed {1}, skipped {2} files" -f $t.Name, (Format-GRSize $r.Freed), $r.Skipped)
                }
                'DeliveryOpt' {
                    $before = 0L; foreach ($p in $t.Paths) { $before += Get-GRDirectorySizeFast $p }
                    Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
                    $after = 0L; foreach ($p in $t.Paths) { $after += Get-GRDirectorySizeFast $p }
                    Write-GRLog ("CLEAN done: {0}: freed {1}" -f $t.Name, (Format-GRSize ($before - $after)))
                }
                'ShaderCacheOld' {
                    $cut = (Get-Date).AddDays(-$t.MinAgeDays); $freed = 0L; $skipped = 0
                    foreach ($p in $t.Paths) {
                        foreach ($f in Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut }) {
                            try { $len = $f.Length; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $freed += $len } catch { $skipped++ }
                        }
                    }
                    Write-GRLog ("CLEAN done: {0}: freed {1}, skipped {2} files" -f $t.Name, (Format-GRSize $freed), $skipped)
                }
                'RecycleBin_*' {
                    Clear-RecycleBin -DriveLetter $t.Drive -Force -ErrorAction Stop
                    Write-GRLog "CLEAN done: $($t.Name)"
                }
                'ComponentStore' {
                    $out = dism.exe /Online /Cleanup-Image /StartComponentCleanup /English 2>&1
                    Write-GRLog ("CLEAN done: {0}: DISM exit code {1}; {2}" -f $t.Name, $LASTEXITCODE, (($out | Select-Object -Last 2) -join ' '))
                }
                default {
                    $r = Remove-GRFolderContents -Path $t.Paths -MinAgeDays ([int]$t.MinAgeDays)
                    Write-GRLog ("CLEAN done: {0}: freed {1}, skipped {2} files (in use)" -f $t.Name, (Format-GRSize $r.Freed), $r.Skipped)
                }
            }
        } catch {
            Write-GRLog "CLEAN error: $($t.Name): $($_.Exception.Message)"
        }
    }
}

function Get-GRBigFolders {
    # Biggest folders one and two levels deep on a drive. Read-only.
    param([string]$Root = 'C:\', [int]$Top = 25)
    $dirs = Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }
    $rows = foreach ($d in $dirs) {
        [pscustomobject]@{ Path = $d.FullName; Bytes = (Get-GRDirectorySizeFast $d.FullName) }
    }
    $rows | Sort-Object Bytes -Descending | Select-Object -First $Top |
        ForEach-Object { $_ | Add-Member -NotePropertyName Size -NotePropertyValue (Format-GRSize $_.Bytes) -PassThru }
}

Export-ModuleMember -Function *-GR*
