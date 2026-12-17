# The optional watcher runs as a standard user. Only a small windowless .NET
# process stays resident. It sleeps on OS notifications when the queue is empty.
Import-Module (Join-Path $PSScriptRoot 'GameReady.Organize.psm1') -DisableNameChecking
$script:UserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$script:Channel = 'Local\PC-Tuner-Downloads-' + $script:UserSid
$script:TaskName = 'PC Tuner Downloads ' + $script:UserSid
$script:HelperDir = Join-Path $env:LOCALAPPDATA 'PC Tuner\Helpers'
$script:History = Join-Path $PSScriptRoot 'OrganizeJournal\Downloads'

function Get-GRWatcherSource {
    $map = Get-GRDownloadTypes
    $pairs = foreach ($key in $map.Keys | Sort-Object) {
        if ($map[$key] -ne 'Dev') { '        {"' + $key + '","' + $map[$key] + '"},' }
    }
    $source = @'
using System;
using System.IO;
using System.Text;
using System.Threading;
using System.Diagnostics;
using System.Collections.Generic;
using System.Text.RegularExpressions;

internal static class DownloadWatcher {
    static readonly Dictionary<string,string> Types = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
        // FILE TYPES
    };
    sealed class Pending {
        public long Length = -1, Modified, Created;
        public int Attempts;
    }
    static readonly Dictionary<string,Pending> Queue = new Dictionary<string,Pending>(StringComparer.OrdinalIgnoreCase);
    static readonly AutoResetEvent Wake = new AutoResetEvent(false);
    static readonly string[] Partial = { ".crdownload", ".part", ".partial", ".tmp", ".download", ".opdownload", ".aria2" };
    static string Root, App, History;
    static EventWaitHandle Stop, Restoring;
    static bool IsPartial(string name) {
        foreach (string ext in Partial) if (name.EndsWith(ext, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }
    static void Add(string name) {
        if (Restoring.WaitOne(0)) return;
        if (String.IsNullOrEmpty(name) || name[0] == '.' || name[0] == '~' || name != Path.GetFileName(name)
            || !Types.ContainsKey(Path.GetExtension(name))) return;
        lock (Queue) {
            if (Queue.Count >= 8192) { Warn("Too many arrivals. Use the Downloads preview to review remaining files."); return; }
            Queue[name] = new Pending();
            if (Queue.Count == 1) Wake.Set();
        }
    }
    static void Rename(object sender, RenamedEventArgs e) {
        lock (Queue) {
            bool pending = e.OldName != null && Queue.Remove(e.OldName);
            // A rename of an existing document is not a new download.
            if (pending || e.OldName == null || IsPartial(e.OldName)) Add(e.Name);
        }
    }
    static bool SafeFolder(string path) {
        for (DirectoryInfo d = new DirectoryInfo(path); d != null; d = d.Parent)
            if (!d.Exists || ((int)d.Attributes & 0x441400) != 0) return false;
        return true;
    }
    static void Warn(string message) {
        try {
            Directory.CreateDirectory(History);
            File.WriteAllText(Path.Combine(History,"notice.txt"),message);
        } catch { }
    }
    static string Palette() {
        try {
            string json = File.ReadAllText(Path.Combine(App,@"Themes\current.json"));
            Match match = Regex.Match(json, @"""Palette""\s*:\s*""([a-zA-Z0-9]+)""");
            if (!match.Success) match = Regex.Match(json, @"""Name""\s*:\s*""([a-zA-Z0-9]+)""");
            if (match.Success) return match.Groups[1].Value;
        } catch { }
        return "Default";
    }
    static void StyleNewFolder(string folder, string category) {
        try {
            string icon = (category == "Pictures" ? "Photos" : category == "Mobile Devices" ? "Mobile" : category) + ".ico";
            string path = Path.Combine(App, @"Icons\Palettes", Palette(), icon);
            if (!File.Exists(path)) path = Path.Combine(App, "Icons", icon);
            if (!File.Exists(path)) return;
            string ini = Path.Combine(folder,"desktop.ini");
            using (var stream = new FileStream(ini,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            using (var text = new StreamWriter(stream,Encoding.Unicode))
                text.WriteLine("[.ShellClassInfo]\r\nIconResource=" + path + ",0");
            File.SetAttributes(ini,FileAttributes.Hidden | FileAttributes.System);
            File.SetAttributes(folder,File.GetAttributes(folder) | FileAttributes.ReadOnly);
        } catch { } // An icon is optional. Existing customizations always win.
    }
    static bool TryMove(string name, Pending item, ref StreamWriter journal) {
        string path = Path.Combine(Root,name);
        FileInfo f = new FileInfo(path);
        if (!f.Exists || ((int)f.Attributes & 0x441506) != 0) return true;
        if (++item.Attempts > 1440) return true;
        if (f.Length == 0) return false;
        // Two separate snapshots, then an exclusive-open check. No file contents are read.
        if (f.Length != item.Length || f.LastWriteTimeUtc.Ticks != item.Modified || f.CreationTimeUtc.Ticks != item.Created) {
            item.Length = f.Length; item.Modified = f.LastWriteTimeUtc.Ticks; item.Created = f.CreationTimeUtc.Ticks;
            return false;
        }
        foreach (string suffix in Partial) if (File.Exists(path + suffix)) return false;
        string category = Types[f.Extension];
        if (Regex.IsMatch(name, @"Archmage|Nexus_|UEHelpers|^Character\.zip$",RegexOptions.IgnoreCase)) category = "Mods";
        string folder = Path.Combine(Root,category);
        string dest = Path.Combine(folder,name);
        if (File.Exists(dest) || Directory.Exists(dest) || !SafeFolder(Root)) return true;
        using (var hold = new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.None)) {
            f.Refresh();
            if (!f.Exists || hold.Length != item.Length || f.LastWriteTimeUtc.Ticks != item.Modified ||
                f.CreationTimeUtc.Ticks != item.Created || ((int)f.Attributes & 0x441506) != 0) return false;
        }
        bool newFolder = !Directory.Exists(folder);
        if (newFolder) Directory.CreateDirectory(folder);
        if (!SafeFolder(folder)) return true;
        if (newFolder) StyleNewFolder(folder,category);
        if (journal == null) {
            Directory.CreateDirectory(History);
            string file = DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff",System.Globalization.CultureInfo.InvariantCulture) + ".tsv";
            journal = new StreamWriter(new FileStream(Path.Combine(History,file),FileMode.CreateNew,FileAccess.Write,FileShare.Read),Encoding.UTF8);
            journal.WriteLine(Root);
        }
        // A same-volume rename preserves the original file and its download marker.
        // Refuse to overwrite anything, even when two files arrive with the same name.
        File.Move(path,dest);
        journal.WriteLine(name + "\t" + category + "\t" + item.Length + "\t" + item.Modified + "\t" + item.Created);
        journal.Flush();
        return true;
    }
    static void Batch() {
        List<KeyValuePair<string,Pending>> snapshot;
        lock (Queue) snapshot = new List<KeyValuePair<string,Pending>>(Queue);
        StreamWriter journal = null;
        try {
            int n = 0;
            foreach (var pair in snapshot) {
                if (Stop.WaitOne(++n % 20 == 0 ? 20 : 0)) return;
                bool done = true;
                try { done = TryMove(pair.Key,pair.Value,ref journal); }
                catch (IOException) { done = pair.Value.Attempts >= 1440; }
                catch (UnauthorizedAccessException) { done = true; }
                catch (Exception) { Warn("A file could not be organized. Use the Downloads preview."); }
                if (done) lock (Queue) {
                    Pending current;
                    if (Queue.TryGetValue(pair.Key,out current) && current == pair.Value) Queue.Remove(pair.Key);
                }
            }
        } finally { if (journal != null) journal.Dispose(); }
    }
    static int Main(string[] args) {
        if (args.Length != 3) return 1;
        try {
            Root = args[0]; App = args[1]; History = Path.Combine(App,@"OrganizeJournal\Downloads");
            Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.BelowNormal;
            if (!SafeFolder(Root)) return 2;
            bool first;
            using (var ready = new EventWaitHandle(false,EventResetMode.ManualReset,args[2]+"-ready",out first)) {
                if (!first) return 0;
                using (Stop = new EventWaitHandle(false,EventResetMode.ManualReset,args[2]+"-stop"))
                using (Restoring = new EventWaitHandle(false,EventResetMode.ManualReset,args[2]+"-undo"))
                using (var gate = new Mutex(false,args[2]+"-batch"))
                using (var watch = new FileSystemWatcher(Root)) {
                    watch.NotifyFilter = NotifyFilters.FileName;
                    watch.InternalBufferSize = 65536;
                    watch.Created += delegate(object s,FileSystemEventArgs e) { Add(e.Name); };
                    watch.Renamed += Rename;
                    watch.Deleted += delegate(object s,FileSystemEventArgs e) { if (e.Name != null) lock (Queue) Queue.Remove(e.Name); };
                    watch.Error += delegate { Warn("Downloads notifications interrupted. Review Downloads manually."); };
                    watch.EnableRaisingEvents = true;
                    ready.Set();
                    var signals = new WaitHandle[] { Stop, Wake };
                    while (WaitHandle.WaitAny(signals) != 0) {
                        while (!Stop.WaitOne(5000)) {
                            // Keep unfinished transfers queued throughout an undo.
                            try { if (!gate.WaitOne(0)) continue; }
                            catch (AbandonedMutexException) { Restoring.Reset(); }
                            try { Batch(); } finally { gate.ReleaseMutex(); }
                            lock (Queue) { if (Queue.Count == 0) break; }
                        }
                    }
                    ready.Reset();
                }
            }
            return 0;
        } catch (Exception) { Warn("Auto-sort stopped. Check Downloads and enable it again."); return 3; }
    }
}
'@
    $source.Replace('// FILE TYPES',($pairs -join [Environment]::NewLine))
}

function Get-GRDownloadRoot {
    $dir = [IO.Path]::GetFullPath((Get-GRUserFolder Downloads Downloads)).TrimEnd('\')
    if ($dir.Length -le 3 -or $dir -notmatch '^[A-Za-z]:\\' -or -not [IO.Directory]::Exists($dir) -or
        $dir -in $env:USERPROFILE,$PSScriptRoot,$env:SystemRoot,(Get-GRUserFolder DesktopDirectory Desktop)) {
        throw 'A separate local Downloads folder is required.'
    }
    if ([IO.DriveInfo]::new($dir.Substring(0,1)).DriveType -ne 'Fixed') { throw 'Downloads must be on a local fixed drive.' }
    $parent = [IO.DirectoryInfo]::new($dir)
    while ($parent) {
        if ([int]$parent.Attributes -band 0x441400) { throw 'Linked and online-only Downloads folders are excluded.' }
        $parent = $parent.Parent
    }
    $dir
}

function Get-GRWatchProgram([switch]$Build) {
    $source = Get-GRWatcherSource
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source))).Replace('-','').Substring(0,16) }
    finally { $sha.Dispose() }
    $exe = Join-Path $script:HelperDir "PC-Tuner-Downloads-$hash.exe"
    if ($Build -and -not [IO.File]::Exists($exe)) {
        [void][IO.Directory]::CreateDirectory($script:HelperDir)
        $tmp = Join-Path $script:HelperDir ([Guid]::NewGuid().ToString('N') + '.exe')
        try {
            Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $tmp -OutputType WindowsApplication -ErrorAction Stop
            [IO.File]::Move($tmp,$exe)
        } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    }
    $exe
}

function Test-GRWatchReady {
    try {
        $ready = [Threading.EventWaitHandle]::OpenExisting($script:Channel+'-ready')
        try { $ready.WaitOne(0) } finally { $ready.Dispose() }
    } catch { $false }
}
function Stop-GRWatchProgram {
    if (-not (Test-GRWatchReady)) { return }
    $stop = [Threading.EventWaitHandle]::OpenExisting($script:Channel+'-stop')
    try { [void]$stop.Set() } finally { $stop.Dispose() }
    for ($i=0; $i -lt 100; $i++) {
        if (-not (Test-GRWatchReady)) { return }
        Start-Sleep -Milliseconds 50
    }
    throw 'The Downloads watcher is still busy. Try again.'
}
function Start-GRWatchProgram {
    if (Test-GRWatchReady) { return }
    for ($i=0; $i -lt 20; $i++) {
        if ((Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Stop).State -ne 'Running') { break }
        Start-Sleep -Milliseconds 100
    }
    Start-ScheduledTask -TaskName $script:TaskName -ErrorAction Stop
    for ($i=0; $i -lt 100; $i++) {
        if (Test-GRWatchReady) { return }
        Start-Sleep -Milliseconds 80
    }
    throw 'Downloads monitoring did not start. Check Task Scheduler and folder access.'
}
function Get-GRDownloadState {
    $scheduled = if ([IO.Directory]::Exists($script:HelperDir)) { Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Ignore }
    $running = Test-GRWatchReady
    $enabled = [bool]($running -or ($scheduled -and $scheduled.State -ne 'Disabled'))
    $status = if ($running) { 'Watching new files in Downloads' } elseif ($enabled) { 'Paused. Toggle off and on to retry.' }
        else { 'New files only. Works after you close PC Tuner.' }
    $notice = Join-Path $script:History 'notice.txt'
    if ($running -and [IO.File]::Exists($notice)) { $status = [IO.File]::ReadAllText($notice) }
    [pscustomobject]@{ Enabled=$enabled; Running=$running; Message=$status }
}
function Get-GRWatchArguments {
    '"{0}" "{1}" "{2}"' -f (Get-GRDownloadRoot),$PSScriptRoot,$script:Channel
}
function Set-GRDownloadWatcher([bool]$On) {
    $ErrorActionPreference = 'Stop'
    $task = Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Ignore
    if (-not $On) {
        Stop-GRWatchProgram
        if ($task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false }
    } else {
        $arguments = Get-GRWatchArguments
        $program = Get-GRWatchProgram -Build
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        $action = New-ScheduledTaskAction -Execute $program -Argument $arguments
        $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
        Stop-GRWatchProgram
        Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Sort new downloads by file type. Turn off in PC Tuner > Organize.' -Force | Out-Null
        $notice = Join-Path $script:History 'notice.txt'
        if ([IO.File]::Exists($notice)) { [IO.File]::Delete($notice) }
        try { Start-GRWatchProgram }
        catch {
            if (-not $task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false -ErrorAction Ignore }
            throw
        }
    }
    Get-GRDownloadState
}
function Sync-GRDownloadWatcher {
    # Upgrade only an existing opt-in. Never create a task on first run.
    if (-not [IO.Directory]::Exists($script:HelperDir)) { return }
    $task = Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Ignore
    if (-not $task -or $task.State -eq 'Disabled') { return }
    if ($task.Actions[0].Execute -ne (Get-GRWatchProgram) -or $task.Actions[0].Arguments -ne (Get-GRWatchArguments) -or -not (Test-GRWatchReady)) {
        Set-GRDownloadWatcher $true | Out-Null
    }
}

function Invoke-GRWithoutWatcher([scriptblock]$Work) {
    if (-not (Test-GRWatchReady)) { & $Work; return }
    $gate = [Threading.Mutex]::OpenExisting($script:Channel+'-batch')
    $locked = $false
    try {
        try { $locked = $gate.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { throw 'Another batch is in progress. Try again shortly.' }
        $undo = [Threading.EventWaitHandle]::OpenExisting($script:Channel+'-undo')
        try {
            [void]$undo.Set()
            & $Work
        } finally {
            # Let Windows deliver the file-created notifications for restored files.
            Start-Sleep -Milliseconds 250
            [void]$undo.Reset()
            $undo.Dispose()
        }
    } finally {
        if ($locked) { $gate.ReleaseMutex() }
        $gate.Dispose()
    }
}
function Undo-GRDownloadBatch {
    $ErrorActionPreference = 'Stop'
    Invoke-GRWithoutWatcher {
        $dir = Get-GRDownloadRoot
        $file = Get-ChildItem -LiteralPath $script:History -Filter '*.tsv' -File -ErrorAction Ignore |
            Where-Object { $_.Name -match '^\d{21}\.tsv$' -and -not ([int]$_.Attributes -band 0x441400) } |
            Sort-Object Name -Descending | Select-Object -First 1
        if (-not $file) { return 'No automatic batch to undo.' }
        $entries = [IO.File]::ReadAllLines($file.FullName)
        if ($entries[0] -ne $dir) { throw 'Downloads has moved since this batch. The files were left in place.' }
        $pending = [Collections.Generic.List[string]]::new()
        $pending.Add($dir)
        $count = 0
        foreach ($line in $entries | Select-Object -Skip 1) {
            $name,$category,$length,$modified,$created = $line.Split([char]9)
            if (-not $name -or $name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0 -or $name -in '.','..' -or
                $category -notin 'Documents','Pictures','Music','Videos','Archives','Installers','Mobile Devices','Mods') { continue }
            $folder = Join-Path $dir $category
            $path = Join-Path $folder $name
            $dest = Join-Path $dir $name
            if (-not [IO.File]::Exists($path)) { continue }
            try {
                $f = [IO.FileInfo]::new($path)
                if (([int]$f.Directory.Attributes -band 0x441400) -or ([int]$f.Attributes -band 0x441506) -or
                    $f.Length -ne [long]$length -or $f.LastWriteTimeUtc.Ticks -ne [long]$modified -or $f.CreationTimeUtc.Ticks -ne [long]$created) { throw 'Changed file' }
                [IO.File]::Move($path,$dest)
                $count++
            } catch { $pending.Add($line) }
        }
        if ($pending.Count -eq 1) { [IO.File]::Delete($file.FullName) }
        else {
            $tmp = Join-Path $script:History ([guid]::NewGuid().ToString('N') + '.tmp')
            [IO.File]::WriteAllLines($tmp,$pending.ToArray(),[Text.Encoding]::UTF8)
            [IO.File]::Replace($tmp,$file.FullName,[NullString]::Value)
        }
        "Restored $count files. $($pending.Count-1) changed or busy files left in place."
    }
}
Export-ModuleMember -Function Get-GRDownloadState,Set-GRDownloadWatcher,Sync-GRDownloadWatcher,Invoke-GRWithoutWatcher,Undo-GRDownloadBatch
