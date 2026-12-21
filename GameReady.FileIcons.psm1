# Per-user extension icons and a narrow repair for documents with no editor.
# Leave default values, UserChoice, open commands and documents untouched.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Icons.psm1') -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'GameReady.Core.psm1') -DisableNameChecking

$script:Classes = 'Software\Classes'
$script:Files = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PC Tuner\FileIcons'
$script:Palettes = 'Default','Vesper','Aurora','Outrun','Abyss','Solstice','Terminal','Obsidian','Midnight','Stealth'
# Only these fixed extension names may form registry paths, including on restore.
$script:Types = [ordered]@{
    Documents = 'pdf','txt','rtf','md','doc','docx','odt','xls','xlsx','ods','csv','ppt','pptx','odp'
    Photos = 'jpg','jpeg','png','gif','bmp','tif','tiff','webp','avif','heic','raw','psd'
    Videos = 'mp4','mkv','avi','mov','webm','m4v','wmv','mpeg'
    Music = 'mp3','wav','flac','m4a','aac','ogg','opus','wma'
    Archives = 'zip','7z','rar','tar','gz','bz2','xz'
}

function Get-FileIconState([string]$Extension) {
    $ext = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$script:Classes\.$Extension")
    $icon = $null
    try {
        if ($ext) { $icon = $ext.OpenSubKey('DefaultIcon') }
        $kind = 'Missing'; $value = $null
        if ($icon -and $icon.GetValueNames() -contains '') {
            $kind = $icon.GetValueKind('').ToString()
            if ($kind -notin 'String','ExpandString') { throw 'Unsupported custom icon format' }
            $value = $icon.GetValue('', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        }
        [pscustomobject]@{ ExtensionKey = [bool]$ext; IconKey = [bool]$icon; Kind = $kind; Value = $value }
    } finally {
        if ($icon) { $icon.Dispose() }
        if ($ext) { $ext.Dispose() }
    }
}

function Remove-EmptyIconKey([string]$KeyPath) {
    $root = [Microsoft.Win32.Registry]::CurrentUser
    $key = $root.OpenSubKey($KeyPath)
    if (-not $key) { return }
    try { $empty = $key.SubKeyCount -eq 0 -and $key.ValueCount -eq 0 } finally { $key.Dispose() }
    if ($empty) { $root.DeleteSubKey($KeyPath, $false) }
}

function Set-FileIconState([string]$Extension, $State) {
    $path = "$script:Classes\.$Extension"
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$path\DefaultIcon")
    try {
        if ($State.Kind -eq 'Missing') { $key.DeleteValue('', $false) }
        else { $key.SetValue('', $State.Value, [Microsoft.Win32.RegistryValueKind]$State.Kind) }
    } finally { $key.Dispose() }
    if ($State.Kind -eq 'Missing') {
        if (-not $State.IconKey) { Remove-EmptyIconKey "$path\DefaultIcon" }
        if (-not $State.ExtensionKey) { Remove-EmptyIconKey $path }
    }
}

function Save-IconBackup($Originals, [string]$Path) {
    # Commit the whole snapshot before making any shell changes.
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, ($Originals | ConvertTo-Json -Depth 4))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Path) }
    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
}

function Send-IconChange {
    if (-not ('GRShell' -as [type])) {
        Add-Type -Namespace '' -Name GRShell -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, uint f, IntPtr a, IntPtr b);'
    }
    [GRShell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
}

function Invoke-FileIconUpdate([string]$Name, [switch]$Restore) {
    $ErrorActionPreference = 'Stop'
    $backup = Join-Path $script:Files 'originals.json'
    if ($Restore -and -not [IO.File]::Exists($backup)) { return 0 }
    $lock = [Threading.Mutex]::new($false, 'Local\PCTunerFileIcons')
    try {
        try { $held = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
        if (-not $held) { throw 'A file icon update is already running.' }
        # The app can run elevated. Reject links that would redirect its writes.
        foreach ($path in (Split-Path -LiteralPath $script:Files), $script:Files, $backup) {
            if ((Test-Path -LiteralPath $path) -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'The file icon store must be a regular local directory.'
            }
        }
        $saved = @{}
        if ([IO.File]::Exists($backup)) {
            $data = [IO.File]::ReadAllText($backup) | ConvertFrom-Json
            if ($null -eq $data -or $data -isnot [pscustomobject]) { throw 'Invalid file icon backup.' }
            foreach ($entry in $data.PSObject.Properties) {
                $s = $entry.Value
                if ($s.Kind -notin 'Missing','String','ExpandString' -or
                    $s.ExtensionKey -isnot [bool] -or $s.IconKey -isnot [bool] -or
                    ($s.Kind -ne 'Missing' -and $s.Value -isnot [string])) { throw 'Invalid file icon backup entry.' }
                $saved[$entry.Name] = $s
            }
        }
        if (-not $Restore) {
            $dir = Join-Path $script:Files $Name
            [void][IO.Directory]::CreateDirectory($dir)
            if ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid palette directory.' }
        }
        $changes = @{}
        foreach ($group in $script:Types.GetEnumerator()) {
            foreach ($ext in $group.Value) {
                if ($Restore -and -not $saved.ContainsKey($ext)) { continue }
                try {
                    $current = Get-FileIconState $ext
                    # Preserve icons changed independently since the last theme switch.
                    $owned = $false
                    foreach ($palette in $script:Palettes) {
                        if ($current.Value -eq ('"{0}\{1}\{2}.ico",0' -f $script:Files, $palette, $ext)) {
                            $owned = $true; break
                        }
                    }
                    if ($Restore) {
                        if ($owned) { $changes[$ext] = $saved[$ext] } else { $saved.Remove($ext) }
                        continue
                    }
                    if (-not $owned -and $saved.ContainsKey($ext) -and
                        ($saved[$ext].Kind -ne $current.Kind -or $saved[$ext].Value -cne $current.Value)) {
                        # The user or another app deliberately changed this extension after our first apply.
                        continue
                    }
                    $file = Join-Path $dir "$ext.ico"
                    # Publish a complete .ico in one move. Never write through an existing link.
                    $temp = "$file.$([guid]::NewGuid().ToString('N')).tmp"
                    try {
                        New-GRFileIcon -Name $Name -Extension $ext -Category $group.Key -Path $temp
                        if ([IO.File]::Exists($file)) {
                            if ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid icon path.' }
                            if ($current.Value -eq ('"{0}",0' -f $file) -and
                                [Linq.Enumerable]::SequenceEqual([IO.File]::ReadAllBytes($temp), [IO.File]::ReadAllBytes($file))) {
                                continue
                            }
                            [IO.File]::Replace($temp, $file, [NullString]::Value)
                        } else { [IO.File]::Move($temp, $file) }
                    } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
                    if (-not $owned) { $saved[$ext] = $current }
                    if (-not $saved.ContainsKey($ext)) { throw 'Original icon is unavailable' }
                    $changes[$ext] = @{ Kind = 'String'; Value = ('"{0}",0' -f $file) }
                } catch { Write-GRLog "FILE ICON skipped .$ext - $($_.Exception.Message)" | Out-Null }
            }
        }
        if (-not $Restore -and $changes.Count) { Save-IconBackup $saved $backup }
        $count = 0
        foreach ($ext in $changes.Keys) {
            try {
                Set-FileIconState $ext $changes[$ext]
                if ($Restore) { $saved.Remove($ext) }
                $count++
            } catch { Write-GRLog "FILE ICON failed .$ext - $($_.Exception.Message)" | Out-Null }
        }
        if ($Restore) {
            if ($saved.Count) { Save-IconBackup $saved $backup }
            else { [IO.File]::Delete($backup) }
        }
        if ($count) { Send-IconChange }
        Write-GRLog "FILE ICONS set=$Name restore=$([bool]$Restore) registrations=$count" | Out-Null
        $count
    } finally {
        if ($held) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}

function Set-GRFileIcons {
    param([string]$Name = 'Default')
    if ($Name -eq 'Windows default') { $Name = 'Default' }
    if ($Name -notin $script:Palettes) { throw 'Unknown file icon palette.' }
    Invoke-FileIconUpdate -Name $Name
}

function Restore-GRFileIcons { Invoke-FileIconUpdate -Restore }

function Get-DocumentRegistration([string]$Extension) {
    # Windows can silently pick the only registered handler. Leave explicit
    # choices, existing editors and all unrelated registrations alone.
    $ext = ".$Extension"
    $classes = [Microsoft.Win32.Registry]::ClassesRoot
    $list = $classes.OpenSubKey("$ext\OpenWithProgids")
    if (-not $list) { return }
    try { $ids = @($list.GetValueNames()) } finally { $list.Dispose() }
    if ($ids.Count -ne 1 -or $ids[0] -notmatch '^AppX[a-z0-9]+$') { return }
    $id = $ids[0]
    $app = [Microsoft.Win32.Registry]::GetValue("HKEY_CLASSES_ROOT\$id\Application",'AppUserModelId','')
    $default = [Microsoft.Win32.Registry]::GetValue("HKEY_CLASSES_ROOT\$ext",'','')
    $chosen = $false
    $choices = "Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$ext"
    foreach ($sub in 'UserChoice','UserChoiceLatest') {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("$choices\$sub")
        if ($key) { $key.Dispose(); $chosen = $true; break }
    }
    [pscustomobject]@{ Id=$id; App=$app; Default=$default; Chosen=$chosen }
}

function Get-EffectiveDocumentHandler([string]$Extension) {
    if (-not ('GRDocumentHandler' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
using System.Text;
public static class GRDocumentHandler {
    [DllImport("shlwapi.dll", CharSet=CharSet.Unicode)]
    static extern uint AssocQueryString(uint flags,uint type,string ext,string verb,StringBuilder result,ref uint length);
    public static string Current(string ext) {
        uint length=512;
        var result=new StringBuilder((int)length);
        return AssocQueryString(0,20,ext,null,result,ref length)==0 ? result.ToString() : "";
    }
}
'@
    }
    [GRDocumentHandler]::Current(".$Extension")
}

function Get-DocumentFallback([string]$Extension) {
    $reg = Get-DocumentRegistration $Extension
    if (-not $reg -or $reg.Chosen -or $reg.Default) { return }
    if ($reg.App -notmatch '^OpenAI\.(Codex|ChatGPT)_2p2nqsd0c76g0!') { return }
    if ((Get-EffectiveDocumentHandler $Extension) -ne $reg.Id) { return }
    if ($Extension -in 'txt','text','log','md','csv','tsv') { return 'Applications\notepad.exe' }
    'Unknown'
}

function Add-DocumentAlternative([string]$Extension,[string]$Alternative) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("$script:Classes\.$Extension\OpenWithProgids")
    try {
        if ($key.GetValueNames() -contains $Alternative) { return $false }
        $key.SetValue($Alternative,[byte[]]@(),[Microsoft.Win32.RegistryValueKind]::None)
        $true
    } finally { $key.Dispose() }
}

function Repair-GRDocumentHandlers {
    $ErrorActionPreference = 'Stop'
    $changed = @()
    foreach ($ext in 'doc','docx','ppt','pptx','xls','xlsm','xlsx','txt','text','log','md','csv','tsv') {
        try {
            $alternative = Get-DocumentFallback $ext
            if ($alternative -and (Add-DocumentAlternative $ext $alternative)) { $changed += ".$ext" }
        } catch { Write-GRLog "DOCUMENTS skipped .$ext - $($_.Exception.Message)" | Out-Null }
    }
    if ($changed.Count) {
        Send-IconChange
        foreach ($ext in $changed) {
            $handler = Get-EffectiveDocumentHandler $ext.TrimStart('.')
            $result = if ($handler -eq 'Unknown') { 'Windows app picker' } else { 'check Windows default apps' }
            Write-GRLog "DOCUMENTS $ext - $result" | Out-Null
        }
    }
    $changed.Count
}

Export-ModuleMember -Function Set-GRFileIcons, Restore-GRFileIcons, Repair-GRDocumentHandlers
