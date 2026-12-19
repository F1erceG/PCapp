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

    static readonly HashSet<string> ShellApps = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "StartMenuExperienceHost","SearchHost","SearchApp","ShellExperienceHost","ShellHost",
        "Widgets","WidgetBoard","LockApp","TextInputHost","ScreenClippingHost","LogonUI"
    };
    static readonly HashSet<string> Discord = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "Discord","DiscordCanary","DiscordPTB","DiscordDevelopment"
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
    // Maximized Discord normally ends at the work area. Extend its outer frame
    // by the missing strip while focused, leaving the normal restore bounds alone.
    sealed class Expansion {
        public IntPtr Window,Monitor;
        public uint Owner;
        public Rect Before,After,Work;
    }
    static Expansion expanded;
    const uint FrameFlags=0x4000|0x0200|0x0010|0x0004; // async, no owner, focus or z-order changes
    static bool Resize(IntPtr w,Rect r) {
        return SetWindowPos(w,IntPtr.Zero,r.L,r.T,r.R-r.L,r.B-r.T,FrameFlags);
    }
    static bool ExtendDiscord(IntPtr w,IntPtr m,Rect frame,MonitorInfo mi) {
        if(expanded!=null) return expanded.Window==w;
        Rect raw;
        if(!GetWindowRect(w,out raw)) return false;
        var target=new Rect(raw.L+mi.Bounds.L-frame.L,raw.T+mi.Bounds.T-frame.T,
                            raw.R+mi.Bounds.R-frame.R,raw.B+mi.Bounds.B-frame.B);
        uint owner=Pid(w);
        if(owner==0 || !Resize(w,target)) return false;
        expanded=new Expansion{ Window=w,Monitor=m,Owner=owner,Before=raw,After=target,Work=mi.Work };
        return true;
    }
    static void RestoreDiscord(IntPtr focus) {
        var e=expanded;
        if(e==null) return;
        var mi=new MonitorInfo(); mi.Size=Marshal.SizeOf(typeof(MonitorInfo));
        IntPtr w=e.Window;
        expanded=null;
        if(Pid(w)!=e.Owner || MonitorFromWindow(w,0)!=e.Monitor || !IsZoomed(w) || IsIconic(w) ||
           !GetMonitorInfo(e.Monitor,ref mi) || !Covers(mi.Work,e.Work)) return;
        if(w==focus && IsWindowVisible(w)) { expanded=e; return; }
        Rect current;
        if(GetWindowRect(w,out current) && Covers(current,e.After)) Resize(w,e.Before);
    }
    sealed class ScreenState {
        public IntPtr Bar,App;
        public bool Covered,BarAbove;
    }
    static Dictionary<IntPtr,ScreenState> Scan(IntPtr focus) {
        var screens=new Dictionary<IntPtr,ScreenState>();
        EnumWindows(delegate(IntPtr w,IntPtr ignored) {
            if(!IsWindowVisible(w) || IsIconic(w)) return true;
            string c=Class(w);
            bool bar=IsBar(c);
            int exStyle=GetWindowLong(w,-20);
            if(!bar && (c=="WorkerW" || c=="Progman" || c=="MultitaskingViewFrame" ||
               (exStyle&0x08000020)!=0 || (w!=focus && (exStyle&0x80)!=0))) return true;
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
            bool full=Covers(r,mi.Bounds);
            bool work=Covers(r,mi.Work);
            if(!full && !work && !IsZoomed(w) && w!=focus) return true;
            s.Covered=true;
            if(!full && (!work || w!=focus || !IsZoomed(w))) return true;
            string app=Image(Pid(w));
            if(ShellApps.Contains(app) || (app.Equals("explorer",StringComparison.OrdinalIgnoreCase)
               && c!="CabinetWClass" && c!="ExploreWClass")) return true;
            if(!full && (!Discord.Contains(app) || !ExtendDiscord(w,m,r,mi))) return true;
            s.App=w;
            s.BarAbove=s.Bar!=IntPtr.Zero;
            return true;
        },IntPtr.Zero);
        return screens;
    }
    // Only change taskbar stacking order, never visibility, size, focus, transparency,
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
        return ShellApps.Contains(Image(Pid(w)));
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
        bool allowed=manual && focus!=IntPtr.Zero && !ShellInUse(focus);
        RestoreDiscord(allowed ? focus : IntPtr.Zero);
        if(allowed) foreach(var pair in Scan(focus)) {
            var s=pair.Value;
            if(s.App==IntPtr.Zero) continue;
            active=true;
            watch.Add(Pid(s.App)); windows.Add(s.App);
            if(s.Bar==IntPtr.Zero) continue;
            keep.Add(s.Bar);
            if(!s.BarAbove) continue;
            bool wasTop=Top(s.Bar);
            uint owner=Pid(s.Bar);
            if(owner!=0 && IsBar(Class(s.Bar)) && IsWindowVisible(s.App) &&
               MonitorFromWindow(s.App,0)==pair.Key && MonitorFromWindow(s.Bar,0)==pair.Key &&
               SetWindowPos(s.Bar,s.App,0,0,0,0,PositionFlags) && wasTop)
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
    static long due,nextMove;
    static void OnEvent(IntPtr hook,uint evt,IntPtr w,int obj,int child,uint tid,uint time) {
        if(evt==0x800B && (obj!=0 || child!=0 || !Windows.Contains(w))) return;
        long now=Clock.ElapsedMilliseconds;
        due=Math.Min(due,evt==0x800B ? Math.Max(nextMove,now) : now);
    }
    static void WatchWindows(HashSet<uint> watch,HashSet<IntPtr> windows) {
        Windows=windows;
        foreach(uint p in new List<uint>(LocationHooks.Keys)) if(!watch.Contains(p)) {
            UnhookWinEvent(LocationHooks[p]); LocationHooks.Remove(p);
        }
        foreach(uint p in watch) if(p!=0 && !LocationHooks.ContainsKey(p)) {
            // Only watch position changes for focused and fullscreen windows.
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
                            nextMove=Clock.ElapsedMilliseconds+32;
                            long delay=settle ? 150 : active ? 2000 : -1;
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
                    RestoreDiscord(IntPtr.Zero);
                    RestoreExcept(null);
                    ready.Reset();
                }
            }
        }
    }
}
'@
}

$script:HelperName='Fullscreen'
$script:DefaultOn=$true
$script:HelperRefs=$null
$script:HelperDescription='Keep the taskbar behind fullscreen apps and maximized Discord. Turn off in PC Tuner > Themes.'
. (Join-Path $PSScriptRoot 'GameReady.Helper.ps1')
function Get-GRHelperSource { Get-GRFullscreenSource }
function Get-GRFullscreenState { Get-GRHelperState }
function Set-GRFullscreen([bool]$On) { Set-GRHelper $On }
function Sync-GRFullscreen { Sync-GRHelper }
Export-ModuleMember -Function Get-GRFullscreenState,Set-GRFullscreen,Sync-GRFullscreen
