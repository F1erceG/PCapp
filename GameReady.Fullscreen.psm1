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
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr w,out Rect r);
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
    // Measure the actual Explorer bar. A relocated bar can disagree with rcWork.
    // Never change Windows' global work area or auto-hide setting.
    static bool ReadFrame(IntPtr w,out Rect r) {
        return DwmGetWindowAttribute(w,9,out r,16)==0 || GetWindowRect(w,out r);
    }
    static bool UsableArea(MonitorInfo mi,Rect bar,out Rect area) {
        Rect d=mi.Bounds;
        area=mi.Work;
        int h=bar.B-bar.T, width=bar.R-bar.L;
        if(h<=1 || width<=1) return false;
        if(width>=(d.R-d.L)/2 && h<(d.B-d.T)/3) {
            if(Math.Abs(bar.T-d.T)<=2) {
                if(area.T==d.T && Math.Abs(d.B-area.B-h)<=2) area.B=d.B;
                area.T=Math.Max(area.T,bar.B);
            } else if(Math.Abs(bar.B-d.B)<=2) {
                if(area.B==d.B && Math.Abs(area.T-d.T-h)<=2) area.T=d.T;
                area.B=Math.Min(area.B,bar.T);
            } else return false;
        } else if(h>=(d.B-d.T)/2 && width<(d.R-d.L)/3) {
            if(Math.Abs(bar.L-d.L)<=2) area.L=Math.Max(area.L,bar.R);
            else if(Math.Abs(bar.R-d.R)<=2) area.R=Math.Min(area.R,bar.L);
            else return false;
        } else return false;
        return area.R>area.L && area.B>area.T;
    }
    static IntPtr moving,lastAdjusted;
    static Rect lastTarget;
    static int lastTick;
    const uint FrameFlags=0x4000|0x0200|0x0010|0x0004; // async, no owner, focus or z-order changes
    static void FitWindow(ScreenState s) {
        IntPtr w=s.App;
        Rect bar,area,raw;
        Rect f=s.Frame,d=s.Info.Bounds;
        if(w==moving || w!=GetForegroundWindow() || !ReadFrame(s.Bar,out bar) ||
           !UsableArea(s.Info,bar,out area) || !GetWindowRect(w,out raw)) return;
        if(f.T>=area.T-1 && f.B<=area.B+1 && f.L>=area.L-1 && f.R<=area.R+1) return;
        if(f.R<=bar.L || f.L>=bar.R || f.B<=bar.T || f.T>=bar.B) return;
        if(!IsZoomed(w)) {
            // Move a normal framed window just enough to expose its controls.
            // Preserve size where possible and leave multi-monitor windows alone.
            int width=f.R-f.L,height=f.B-f.T;
            if(f.L<d.L-1 || f.T<d.T-1 || f.R>d.R+1 || f.B>d.B+1 ||
               width<=0 || height<=0) return;
            if(width>area.R-area.L || height>area.B-area.T) {
                if((GetWindowLong(w,-16)&0x00040000)==0) return; // fixed-size dialog
                width=Math.Min(width,area.R-area.L);
                height=Math.Min(height,area.B-area.T);
            }
            int x=Math.Max(area.L,Math.Min(f.L,area.R-width));
            int y=Math.Max(area.T,Math.Min(f.T,area.B-height));
            area=new Rect(x,y,x+width,y+height);
        }
        // Keep the invisible resize border outside the visible frame.
        var target=new Rect(raw.L+area.L-f.L,raw.T+area.T-f.T,raw.R+area.R-f.R,raw.B+area.B-f.B);
        int now=Environment.TickCount;
        if(lastAdjusted==w && Covers(lastTarget,target) && unchecked((uint)(now-lastTick))<750) return;
        lastAdjusted=w; lastTarget=target; lastTick=now;
        SetWindowPos(w,IntPtr.Zero,target.L,target.T,target.R-target.L,target.B-target.T,FrameFlags);
    }
    sealed class ScreenState {
        public IntPtr Bar,App;
        public MonitorInfo Info;
        public Rect Frame;
        public bool Covered,BarAbove,Fullscreen;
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
            if(!ReadFrame(w,out r)) return true;
            bool full=Covers(r,mi.Bounds);
            bool zoom=IsZoomed(w);
            if(!full && !Covers(r,mi.Work) && !zoom && w!=focus) return true;
            s.Covered=true;
            if(!full && w!=focus) return true;
            string app=Image(Pid(w));
            if(ShellApps.Contains(app) || (app.Equals("explorer",StringComparison.OrdinalIgnoreCase)
               && c!="CabinetWClass" && c!="ExploreWClass")) return true;
            bool titled=(GetWindowLong(w,-16)&0x00C00000)==0x00C00000;
            Rect client;
            // A maximized, titled window overlapping a relocated taskbar is still a desktop app.
            s.Fullscreen=full && (!titled || (!zoom && GetClientRect(w,out client) &&
                client.R>=r.R-r.L-1 && client.B>=r.B-r.T-1));
            if(!s.Fullscreen && (w!=focus || (!zoom && !titled) || (exStyle&0x80)!=0)) return true;
            s.App=w;
            s.Frame=r;
            s.Info=mi;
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
        if(allowed) foreach(var pair in Scan(focus)) {
            var s=pair.Value;
            if(s.App==IntPtr.Zero) continue;
            if(!s.Fullscreen) {
                if(s.Bar!=IntPtr.Zero) {
                    watch.Add(Pid(s.Bar)); windows.Add(s.Bar);
                    FitWindow(s);
                }
                continue;
            }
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
        if(evt==0xA) { moving=w; return; }
        if(evt==0xB || evt==3) moving=IntPtr.Zero;
        if(evt==0x800B && (obj!=0 || child!=0 || !Windows.Contains(w))) return;
        if(evt==0x800B && moving==w) return;
        long now=Clock.ElapsedMilliseconds;
        due=Math.Min(due,evt==0x800B ? Math.Max(nextMove,now) : now);
    }
    static void WatchWindows(HashSet<uint> watch,HashSet<IntPtr> windows) {
        Windows=windows;
        foreach(uint p in new List<uint>(LocationHooks.Keys)) if(!watch.Contains(p)) {
            UnhookWinEvent(LocationHooks[p]); LocationHooks.Remove(p);
        }
        foreach(uint p in watch) if(p!=0 && !LocationHooks.ContainsKey(p)) {
            // Only watch the focus window, fullscreen apps and the corresponding taskbar.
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
                    SetWinEventHook(0xA,0xB,IntPtr.Zero,Callback,0,0,2), // user move/resize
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
$script:HelperDescription='Keep regular apps clear of the taskbar and let fullscreen apps cover it. Turn off in PC Tuner > Themes.'
. (Join-Path $PSScriptRoot 'GameReady.Helper.ps1')
function Get-GRHelperSource { Get-GRFullscreenSource }
function Get-GRFullscreenState { Get-GRHelperState }
function Set-GRFullscreen([bool]$On) { Set-GRHelper $On }
function Sync-GRFullscreen { Sync-GRHelper }
Export-ModuleMember -Function Get-GRFullscreenState,Set-GRFullscreen,Sync-GRFullscreen
