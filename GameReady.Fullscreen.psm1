# Windows normally lowers Explorer's taskbar for fullscreen windows. It can put
# it back over video when focus changes, especially on a second monitor.
$script:Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$script:TaskName = 'PC Tuner Fullscreen ' + $script:Sid
$script:HelperDir = Join-Path $env:LOCALAPPDATA 'PC Tuner\Helpers'
$script:Preference = Join-Path $script:HelperDir 'fullscreen.off'
$script:Channel = 'Local\PC-Tuner-Fullscreen-' + $script:Sid

function Get-GRFullscreenSource {
@'
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

internal static class FullscreenTaskbar {
    [StructLayout(LayoutKind.Sequential)] internal struct Rect {
        internal int L,T,R,B;
        internal Rect(int l,int t,int r,int b) { L=l; T=t; R=r; B=b; }
    }
    [StructLayout(LayoutKind.Sequential)] struct MonitorInfo {
        public int Size;
        public Rect Bounds,Work;
        public int Flags;
    }
    [StructLayout(LayoutKind.Sequential)] struct Msg {
        public IntPtr Handle;
        public uint Message;
        public UIntPtr WParam;
        public IntPtr LParam;
        public uint Time;
        public int X,Y;
        public uint Private;
    }
    [StructLayout(LayoutKind.Sequential)] struct AppBarData {
        public int Size;
        public IntPtr Handle;
        public uint Callback,Edge;
        public Rect Bounds;
        public IntPtr Param;
    }
    delegate bool EnumProc(IntPtr w,IntPtr data);
    delegate void WinEvent(IntPtr hook,uint evt,IntPtr w,int obj,int child,uint tid,uint time);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc fn,IntPtr data);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr w);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr w);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,StringBuilder text,int length);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr w,int index);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w,out Rect r);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr w,uint flags);
    [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m,ref MonitorInfo mi);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr w,IntPtr after,int x,int y,int cx,int cy,uint flags);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint first,uint last,IntPtr h,WinEvent callback,uint process,uint thread,uint flags);
    [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("user32.dll")] static extern uint MsgWaitForMultipleObjectsEx(uint count,IntPtr[] handles,uint ms,uint mask,uint flags);
    [DllImport("user32.dll")] static extern bool PeekMessage(out Msg msg,IntPtr hwnd,uint first,uint last,uint remove);
    [DllImport("user32.dll")] static extern bool TranslateMessage(ref Msg msg);
    [DllImport("user32.dll")] static extern IntPtr DispatchMessage(ref Msg msg);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr w,int index,out Rect bounds,int size);
    [DllImport("dwmapi.dll",EntryPoint="DwmGetWindowAttribute")] static extern int GetCloaked(IntPtr w,int index,out int value,int size);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint rights,bool inherit,uint pid);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h,int flags,StringBuilder b,ref int length);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("shell32.dll")] static extern UIntPtr SHAppBarMessage(uint msg,ref AppBarData data);

    static readonly HashSet<string> Media = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "firefox","waterfox","librewolf","floorp","zen","chrome","chromium","msedge","brave","opera","opera_gx",
        "vivaldi","arc","browser","thorium","duckduckgo","iexplore","discord","discordcanary","discordptb",
        "vlc","mpv","mpvnet","mpc-hc","mpc-hc64","mpc-be","mpc-be64","potplayermini","potplayermini64",
        "wmplayer","Microsoft.Media.Player","MediaPlayer","Video.UI","Music.UI","ApplicationFrameHost",
        "Netflix","PrimeVideo","Plex","Plex HTPC","JellyfinMediaPlayer","Kodi","SMPlayer","stremio","stremio-shell"
    };
    static string Image(uint pid) {
        // Query the executable name only. No page titles, playback or browsing data.
        IntPtr h=OpenProcess(0x1000,false,pid);
        if(h==IntPtr.Zero) return "";
        try {
            int length=1024;
            var text=new StringBuilder(length);
            return QueryFullProcessImageName(h,0,text,ref length) ? Path.GetFileNameWithoutExtension(text.ToString()) : "";
        } finally { CloseHandle(h); }
    }
    static string Class(IntPtr w) {
        var b=new StringBuilder(128); GetClassName(w,b,b.Capacity); return b.ToString();
    }
    static uint Pid(IntPtr w) { uint id; GetWindowThreadProcessId(w,out id); return id; }
    static bool IsBar(string c) { return c=="Shell_TrayWnd" || c=="Shell_SecondaryTrayWnd"; }
    internal static bool Covers(Rect window,Rect display) {
        return display.R>display.L && display.B>display.T &&
            Math.Abs(window.L-display.L)<=1 && Math.Abs(window.T-display.T)<=1 &&
            Math.Abs(window.R-display.R)<=1 && Math.Abs(window.B-display.B)<=1;
    }
    internal static bool IsPlayer(string app,Rect window,Rect display,bool maximizedWithFrame) {
        return !maximizedWithFrame && Covers(window,display) && Media.Contains(app);
    }
    sealed class ScreenState {
        public IntPtr Bar,Video;
        public bool Covered,BarAbove;
    }
    static Dictionary<IntPtr,ScreenState> Scan() {
        var screens=new Dictionary<IntPtr,ScreenState>();
        EnumWindows(delegate(IntPtr w,IntPtr ignored) {
            if(!IsWindowVisible(w) || IsIconic(w)) return true;
            string c=Class(w);
            bool bar=IsBar(c);
            if(!bar && (c=="WorkerW" || c=="Progman" || (GetWindowLong(w,-20)&0x08000020)!=0)) return true;
            IntPtr m=MonitorFromWindow(w,0);
            if(m==IntPtr.Zero) return true;
            ScreenState s;
            if(!screens.TryGetValue(m,out s)) screens[m]=s=new ScreenState();
            // EnumWindows visits top-level windows in front-to-back order.
            if(bar) {
                if(Image(Pid(w)).Equals("explorer",StringComparison.OrdinalIgnoreCase)) s.Bar=w;
                return true;
            }
            if(s.Covered) return true;
            int hidden;
            if(GetCloaked(w,14,out hidden,4)==0 && hidden!=0) return true;
            var mi=new MonitorInfo(); mi.Size=Marshal.SizeOf(typeof(MonitorInfo));
            if(!GetMonitorInfo(m,ref mi)) return true;
            Rect r;
            if(DwmGetWindowAttribute(w,9,out r,16)!=0 && !GetWindowRect(w,out r)) return true;
            // A maximized window on top of a background video must keep its taskbar.
            if(!Covers(r,mi.Bounds)) {
                if(Covers(r,mi.Work) || IsZoomed(w)) s.Covered=true;
                return true;
            }
            s.Covered=true;
            bool framed=IsZoomed(w) && (GetWindowLong(w,-16)&0x00C00000)==0x00C00000;
            if(IsPlayer(Image(Pid(w)),r,mi.Bounds,framed)) {
                s.Video=w;
                s.BarAbove=s.Bar!=IntPtr.Zero;
            }
            return true;
        },IntPtr.Zero);
        return screens;
    }
    // Only change stacking order, never visibility, size, focus, transparency,
    // the work area, or the user's global taskbar auto-hide preference.
    const uint PositionFlags=0x4000|0x0200|0x0010|0x0002|0x0001;
    static readonly Dictionary<IntPtr,uint> Lowered=new Dictionary<IntPtr,uint>();
    static bool Top(IntPtr w) { return (GetWindowLong(w,-20)&8)!=0; }
    static void RestoreExcept(HashSet<IntPtr> keep) {
        foreach(var w in new List<IntPtr>(Lowered.Keys)) {
            if(keep!=null && keep.Contains(w)) continue;
            uint id=Lowered[w]; Lowered.Remove(w);
            if(Pid(w)==id && IsBar(Class(w)) && !Top(w)) SetWindowPos(w,(IntPtr)(-1),0,0,0,0,PositionFlags);
        }
    }
    static bool ShellInUse(IntPtr w) {
        string c=Class(w);
        if(IsBar(c) || c=="NotifyIconOverflowWindow" || c=="Shell_NotifyIconOverflowWindow" || c=="TaskListThumbnailWnd") return true;
        string app=Image(Pid(w));
        return app=="StartMenuExperienceHost" || app=="SearchHost" || app=="ShellExperienceHost" || app=="ShellHost";
    }
    static bool Refresh() {
        IntPtr focus=GetForegroundWindow();
        var data=new AppBarData(); data.Size=Marshal.SizeOf(typeof(AppBarData));
        bool manual=(SHAppBarMessage(4,ref data).ToUInt64()&1)==0;
        var keep=new HashSet<IntPtr>();
        var watch=new HashSet<uint>();
        var windows=new HashSet<IntPtr>();
        if(focus!=IntPtr.Zero) { watch.Add(Pid(focus)); windows.Add(focus); }
        bool active=false;
        if(manual && !ShellInUse(focus)) foreach(var pair in Scan()) {
            var s=pair.Value;
            if(s.Video==IntPtr.Zero) continue;
            active=true;
            watch.Add(Pid(s.Video)); windows.Add(s.Video);
            if(s.Bar==IntPtr.Zero) continue;
            keep.Add(s.Bar);
            if(!s.BarAbove) continue;
            bool wasTop=Top(s.Bar);
            uint owner=Pid(s.Bar);
            if(owner!=0 && IsBar(Class(s.Bar)) && IsWindowVisible(s.Video) &&
               MonitorFromWindow(s.Video,0)==pair.Key && MonitorFromWindow(s.Bar,0)==pair.Key &&
               SetWindowPos(s.Bar,s.Video,0,0,0,0,PositionFlags) && wasTop)
                Lowered[s.Bar]=owner;
        }
        RestoreExcept(keep);
        WatchWindows(watch,windows);
        return active;
    }
    static readonly WinEvent Callback=OnEvent;
    static readonly Dictionary<uint,IntPtr> LocationHooks=new Dictionary<uint,IntPtr>();
    static HashSet<IntPtr> Windows=new HashSet<IntPtr>();
    static readonly System.Diagnostics.Stopwatch Clock=System.Diagnostics.Stopwatch.StartNew();
    static long due;
    static void OnEvent(IntPtr hook,uint evt,IntPtr w,int obj,int child,uint tid,uint time) {
        if(evt==0x800B && (obj!=0 || child!=0 || !Windows.Contains(w))) return;
        due=Math.Min(due,Clock.ElapsedMilliseconds+80);
    }
    static void WatchWindows(HashSet<uint> watch,HashSet<IntPtr> windows) {
        Windows=windows;
        foreach(uint p in new List<uint>(LocationHooks.Keys)) if(!watch.Contains(p)) {
            UnhookWinEvent(LocationHooks[p]); LocationHooks.Remove(p);
        }
        foreach(uint p in watch) if(p!=0 && !LocationHooks.ContainsKey(p)) {
            // Out-of-context position notifications for the focused window and active players only.
            IntPtr hook=SetWinEventHook(0x800B,0x800B,IntPtr.Zero,Callback,p,0,2);
            if(hook!=IntPtr.Zero) LocationHooks.Add(p,hook);
        }
    }
    [STAThread] static int Main(string[] args) {
        if(args.Length!=1) return 1;
        SetThreadDpiAwarenessContext((IntPtr)(-4));
        bool first;
        using(var ready=new EventWaitHandle(false,EventResetMode.ManualReset,args[0]+"-ready",out first)) {
            if(!first) return 0;
            using(var stop=new EventWaitHandle(false,EventResetMode.ManualReset,args[0]+"-stop")) {
                var handles=new IntPtr[]{stop.SafeWaitHandle.DangerousGetHandle()};
                var hooks=new IntPtr[]{
                    SetWinEventHook(3,3,IntPtr.Zero,Callback,0,0,2), // foreground
                    SetWinEventHook(0x16,0x17,IntPtr.Zero,Callback,0,0,2), // minimize
                    SetWinEventHook(0x20,0x20,IntPtr.Zero,Callback,0,0,2) // desktop switch
                };
                try {
                    if(hooks[0]==IntPtr.Zero) return 2;
                    bool settle=true;
                    while(true) {
                        long now=Clock.ElapsedMilliseconds;
                        if(now>=due) {
                            due=long.MaxValue;
                            bool active=Refresh();
                            // Recheck shell stacking while fullscreen. Sleep indefinitely otherwise.
                            long delay=settle ? 450 : active ? 2000 : -1;
                            if(delay>=0) due=Math.Min(due,Clock.ElapsedMilliseconds+delay);
                            settle=false;
                            ready.Set();
                        }
                        uint wait=due==long.MaxValue ? uint.MaxValue : (uint)Math.Max(0,due-Clock.ElapsedMilliseconds);
                        long previous=due;
                        uint result=MsgWaitForMultipleObjectsEx(1,handles,wait,0x04FF,4);
                        if(result==0) break;
                        if(result==uint.MaxValue) return 3;
                        Msg message;
                        while(PeekMessage(out message,IntPtr.Zero,0,0,1)) {
                            if(message.Message==0x12) return 0;
                            TranslateMessage(ref message); DispatchMessage(ref message);
                        }
                        if(due<previous) settle=true;
                    }
                    return 0;
                } finally {
                    foreach(var hook in hooks) if(hook!=IntPtr.Zero) UnhookWinEvent(hook);
                    foreach(var hook in LocationHooks.Values) UnhookWinEvent(hook);
                    RestoreExcept(null);
                    ready.Reset();
                }
            }
        }
    }
}
'@
}

function Get-GRFullscreenProgram([switch]$Build) {
    $source=(Get-GRFullscreenSource).Replace("`r`n","`n")
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source))).Replace('-','').Substring(0,16) }
    finally { $sha.Dispose() }
    $exe=Join-Path $script:HelperDir "PC-Tuner-Fullscreen-$hash.exe"
    if ($Build -and -not [IO.File]::Exists($exe)) {
        [void][IO.Directory]::CreateDirectory($script:HelperDir)
        $tmp=Join-Path $script:HelperDir ([guid]::NewGuid().ToString('N')+'.exe')
        try {
            Add-Type -TypeDefinition $source -Language CSharp -OutputAssembly $tmp -OutputType WindowsApplication -ErrorAction Stop
            [IO.File]::Move($tmp,$exe)
        } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    }
    $exe
}
function Test-GRFullscreenReady {
    try {
        $ready=[Threading.EventWaitHandle]::OpenExisting($script:Channel+'-ready')
        try { $ready.WaitOne(0) } finally { $ready.Dispose() }
    } catch { $false }
}
function Stop-GRFullscreenProgram {
    if (-not (Test-GRFullscreenReady)) { return }
    $stop=[Threading.EventWaitHandle]::OpenExisting($script:Channel+'-stop')
    try { [void]$stop.Set() } finally { $stop.Dispose() }
    for ($i=0;$i -lt 100;$i++) {
        if (-not (Test-GRFullscreenReady)) { return }
        Start-Sleep -Milliseconds 50
    }
    throw 'The fullscreen helper did not exit.'
}
function Get-GRFullscreenState {
    $running=Test-GRFullscreenReady
    [pscustomobject]@{ Enabled=($running -or -not [IO.File]::Exists($script:Preference)); Running=$running
        Current=($running -and [IO.File]::Exists((Get-GRFullscreenProgram))) }
}
function Set-GRFullscreen([bool]$On) {
    $ErrorActionPreference='Stop'
    $task=Get-ScheduledTask -TaskName $script:TaskName -ErrorAction Ignore
    if ($task -and ($task.Actions.Count -ne 1 -or
        [IO.Path]::GetDirectoryName($task.Actions[0].Execute) -ne $script:HelperDir -or
        [IO.Path]::GetFileName($task.Actions[0].Execute) -notmatch '^PC-Tuner-Fullscreen-[A-F0-9]{16}\.exe$')) {
        throw 'A different task already uses the fullscreen helper name.'
    }
    if (-not $On) {
        [void][IO.Directory]::CreateDirectory($script:HelperDir)
        Stop-GRFullscreenProgram
        if ($task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false }
        [IO.File]::WriteAllText($script:Preference,'Disabled in PC Tuner')
        return Get-GRFullscreenState
    }
    $program=Get-GRFullscreenProgram -Build
    $changed=$false
    if (-not $task -or $task.Actions[0].Execute -ne $program -or $task.Actions[0].Arguments -ne $script:Channel -or $task.State -eq 'Disabled') {
        $user=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        $trigger=New-ScheduledTaskTrigger -AtLogOn -User $user
        $principal=New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
        $action=New-ScheduledTaskAction -Execute $program -Argument $script:Channel
        $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew
        Stop-GRFullscreenProgram
        Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'Keep the taskbar behind fullscreen video on each monitor. Turn off in PC Tuner > Themes.' -Force | Out-Null
        $changed=$true
    }
    if (-not (Test-GRFullscreenReady)) {
        try {
            if ($changed -or $task.State -ne 'Running') { Start-ScheduledTask -TaskName $script:TaskName }
            for ($i=0;$i -lt 100;$i++) {
                if (Test-GRFullscreenReady) { break }
                Start-Sleep -Milliseconds 80
            }
            if (-not (Test-GRFullscreenReady)) { throw 'Fullscreen helper did not start.' }
        } catch {
            if (-not $task) { Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false -ErrorAction Ignore }
            throw
        }
    }
    if ([IO.File]::Exists($script:Preference)) { [IO.File]::Delete($script:Preference) }
    Get-GRFullscreenState
}
function Sync-GRFullscreen {
    if ([IO.File]::Exists($script:Preference)) { return Get-GRFullscreenState }
    Set-GRFullscreen $true
}
Export-ModuleMember -Function Get-GRFullscreenState,Set-GRFullscreen,Sync-GRFullscreen
