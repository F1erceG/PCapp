# Apply ascending Name order to normal file folders. Preserve column widths, virtual
# folders, the desktop layout and other Explorer state, including the BagMRU map.
$script:ViewBackup = Join-Path $PSScriptRoot 'Themes\backup_sort.json'
$script:Types = 'Software\Microsoft\Windows\CurrentVersion\Explorer\FolderTypes'
$script:Bags = 'Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags'
$script:CU = [Microsoft.Win32.Registry]::CurrentUser
$script:LM = [Microsoft.Win32.Registry]::LocalMachine

function Get-ViewOrder {
    $root = $script:LM.OpenSubKey($script:Types)
    if (-not $root) { return }
    $accepted = @{}
    foreach ($id in $root.GetSubKeyNames()) {
        $type = $root.OpenSubKey($id)
        if (-not $type) { continue }
        if ($type.GetValue('CanonicalName') -notmatch '^(StorageProvider)?(Downloads|Generic|Documents|Music|Pictures|Videos)(\.Library(Folder)?)?$') { $type.Dispose(); continue }
        $accepted[$id] = $true
        $list = $type.OpenSubKey('TopViews')
        $type.Dispose()
        if (-not $list) { continue }
        foreach ($view in $list.GetSubKeyNames()) {
            [pscustomobject]@{ Key="$script:Types\$id\TopViews\$view"; Values=@{ SortByList='prop:System.ItemNameDisplay'; GroupBy='System.Null' } }
        }
        $list.Dispose()
    }
    $root.Dispose()
    # Explorer stores the sort order in each saved Shell view as a single ascending PROPERTYKEY.
    # PKEY_ItemNameDisplay = {B725F130-47EF-101A-A5F1-02608C9EEBAC}, 10.
    $sort = [byte[]]([byte[]]::new(16) + [BitConverter]::GetBytes(1) +
        ([guid]'B725F130-47EF-101A-A5F1-02608C9EEBAC').ToByteArray() + [BitConverter]::GetBytes(10) + [BitConverter]::GetBytes(1))
    $bags = $script:CU.OpenSubKey($script:Bags)
    if (-not $bags) { return }
    foreach ($number in $bags.GetSubKeyNames()) {
        if ($number -notmatch '^\d+$') { continue }
        $shell = $bags.OpenSubKey("$number\Shell")
        if (-not $shell) { continue }
        foreach ($id in $shell.GetSubKeyNames()) {
            if ($accepted.ContainsKey($id)) {
                [pscustomobject]@{ Key="$script:Bags\$number\Shell\$id"; Values=@{ Sort=$sort; GroupView=0; 'GroupByKey:FMTID'=[guid]::Empty.ToString('B'); 'GroupByKey:PID'=0 } }
            }
        }
        $shell.Dispose()
    }
    $bags.Dispose()
}

function Set-GRExplorerOrder([switch]$Restore, [switch]$SkipWindows) {
    $ErrorActionPreference = 'Stop'
    $saved = @{}
    if ([IO.File]::Exists($script:ViewBackup)) {
        foreach ($old in ([IO.File]::ReadAllText($script:ViewBackup) | ConvertFrom-Json)) {
            if ($old) { $saved[$old.Path] = $old }
        }
    } elseif ($Restore) { return 0 }
    $plan = @(Get-ViewOrder)
    # Back up changed values before the first write. Restore walks live, allowlisted keys only.
    if (-not $Restore) {
        $previousCount = $saved.Count
        foreach ($entry in $plan) {
            if ($saved.ContainsKey($entry.Key)) { continue }
            $key = $script:CU.OpenSubKey($entry.Key)
            $values = @{}
            foreach ($name in $entry.Values.Keys) {
                if ($key -and $key.GetValueNames() -contains $name) {
                    $value = $key.GetValue($name)
                    if ($value -is [byte[]]) { $value = [Convert]::ToBase64String($value) }
                    $values[$name] = @{ Value=$value; Kind=$key.GetValueKind($name).ToString() }
                }
            }
            $saved[$entry.Key] = [pscustomobject]@{ Path=$entry.Key; Values=[pscustomobject]$values; Created=(-not $key) }
            if ($key) { $key.Dispose() }
        }
        if ($saved.Count -ne $previousCount) {
            $pending = $script:ViewBackup + '.tmp'
            [IO.File]::WriteAllText($pending,(ConvertTo-Json -InputObject @($saved.Values) -Depth 6))
            Move-Item -LiteralPath $pending -Destination $script:ViewBackup -Force
        }
    }
    $count = 0
    foreach ($entry in $plan) {
        $old = $saved[$entry.Key]
        if (-not $old) { continue }
        $key = if ($Restore) { $script:CU.OpenSubKey($entry.Key,$true) } else { $script:CU.CreateSubKey($entry.Key) }
        if (-not $key) { continue }
        try {
            $changed = $false
            foreach ($name in $entry.Values.Keys) {
                $actual = $key.GetValue($name)
                $matchesPlan = ($actual -join ',') -ceq ($entry.Values[$name] -join ',')
                if (-not $Restore) {
                    if ($matchesPlan) { continue }
                    $key.SetValue($name, $entry.Values[$name])
                } else {
                    if (-not $matchesPlan) { continue }
                    $prior = $old.Values.$name
                    if (-not $prior) { $key.DeleteValue($name,$false); $changed = $true; continue }
                    $value = $prior.Value
                    if ($prior.Kind -eq 'Binary') { $value = [Convert]::FromBase64String($value) }
                    if (($value -join ',') -ceq ($actual -join ',')) { continue }
                    $key.SetValue($name,$value,$prior.Kind)
                }
                $changed = $true
            }
            if ($changed) { $count++ }
        } finally { $key.Dispose() }
        if ($Restore -and $old.Created) {
            $test = $script:CU.OpenSubKey($entry.Key)
            if ($test) {
                $empty = $test.ValueCount -eq 0 -and $test.SubKeyCount -eq 0
                $test.Dispose()
                if ($empty) { $script:CU.DeleteSubKey($entry.Key,$false) }
            }
        }
    }
    if ($Restore) { [IO.File]::Delete($script:ViewBackup) }
    elseif (-not $SkipWindows) {
        try {
            foreach ($w in (New-Object -ComObject Shell.Application).Windows()) {
                try {
                    if ($w.FullName -like '*\explorer.exe' -and $w.Document.Folder.Self.IsFileSystem) {
                        $w.Document.GroupBy = 'System.Null'
                        $w.Document.SortColumns = 'prop:System.ItemNameDisplay;'
                    }
                } catch { }
            }
        } catch { }
    }
    $count
}
Export-ModuleMember -Function Set-GRExplorerOrder
