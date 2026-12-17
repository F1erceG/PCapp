# Firefox exposes the player and ad controls through Windows UI Automation.
# This helper is opt-in. It never simulates input or changes media settings.
$script:Sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$script:TaskName = 'PC Tuner YouTube ' + $script:Sid
$script:HelperDir = Join-Path $env:LOCALAPPDATA 'PC Tuner\Helpers'
$script:Preference = Join-Path $script:HelperDir 'youtube.on'
$script:Channel = 'Local\PC-Tuner-YouTube-' + $script:Sid
$script:HelperName='YouTube'
$script:DefaultOn=$false
$script:HelperDescription='Press Skip when available during a YouTube ad in Firefox. Turn off in PC Tuner > Themes.'
$wpf=Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'WPF'
$script:HelperRefs=@('System.dll','Accessibility.dll') + @('UIAutomationClient.dll','UIAutomationTypes.dll','WindowsBase.dll' | ForEach-Object { Join-Path $wpf $_ })
. (Join-Path $PSScriptRoot 'GameReady.Helper.ps1')

function Get-GRHelperSource {
@'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Automation;

internal static class YouTubeSkip {
    delegate bool EnumProc(IntPtr w,IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc fn,IntPtr data);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr w);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,StringBuilder text,int length);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr w,StringBuilder text,int length);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr w,int index,out int value,int size);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint rights,bool inherit,uint pid);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h,int flags,StringBuilder b,ref int length);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromEvent(IntPtr w,uint obj,int child,
        [MarshalAs(UnmanagedType.Interface)]out Accessibility.IAccessible acc,[MarshalAs(UnmanagedType.Struct)]out object id);

    static bool IsCandidate(IntPtr w) {
        if(!IsWindowVisible(w) || IsIconic(w)) return false;
        var text=new StringBuilder(128);
        GetClassName(w,text,text.Capacity);
        if(text.ToString()!="MozillaWindowClass" && text.ToString()!="MozillaDialogClass") return false;
        int hidden;
        if(DwmGetWindowAttribute(w,14,out hidden,4)==0 && hidden!=0) return false;
        uint pid;
        GetWindowThreadProcessId(w,out pid);
        IntPtr h=OpenProcess(0x1000,false,pid);
        if(h==IntPtr.Zero) return false;
        try {
            text.EnsureCapacity(1024);
            int length=text.Capacity;
            if(!QueryFullProcessImageName(h,0,text,ref length) ||
               !text.ToString().EndsWith(@"\firefox.exe",StringComparison.OrdinalIgnoreCase)) return false;
        } finally { CloseHandle(h); }
        return GetWindowText(w,text,text.Capacity)>0 && text.ToString().Contains("YouTube");
    }

    static readonly Condition Tabs=new PropertyCondition(AutomationElement.AutomationIdProperty,"tabbrowser-tabpanels");
    static readonly Condition Document=new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Document);
    static readonly Condition Movie=new PropertyCondition(AutomationElement.AutomationIdProperty,"movie_player");
    static readonly Condition Button=new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Button);
    static bool WatchPage(string value) {
        Uri url;
        return Uri.TryCreate(value,UriKind.Absolute,out url) && url.Scheme=="https" && url.IsDefaultPort &&
            url.UserInfo.Length==0 && (url.Host=="www.youtube.com" || url.Host=="youtube.com" || url.Host=="m.youtube.com") &&
            (url.AbsolutePath=="/watch" || url.AbsolutePath.StartsWith("/live/",StringComparison.Ordinal));
    }
    static bool ValidPage(AutomationElement page) {
        return page!=null && page.Current.FrameworkId=="Gecko" && !page.Current.IsOffscreen &&
            WatchPage(page.GetCurrentPropertyValue(ValuePattern.ValueProperty) as string);
    }
    static bool Token(string classes,string token) {
        return classes!=null && (" "+classes+" ").Contains(" "+token+" ");
    }
    static bool Ad(string classes) {
        return Token(classes,"html5-video-player") && (Token(classes,"ad-showing") || Token(classes,"ad-interrupting"));
    }
    static bool Skip(string classes) {
        return Token(classes,"ytp-skip-ad-button") || Token(classes,"ytp-ad-skip-button-modern") ||
            Token(classes,"ytp-ad-skip-button") || Token(classes,"videoAdUiSkipButton");
    }
    static bool Available(AutomationElement button,AutomationElement player) {
        if(!Skip(button.Current.ClassName)) return false;
        // Request both bounds even during the countdown. Firefox populates
        // accessibility geometry lazily when the control becomes visible.
        bool enabled=button.Current.IsEnabled;
        bool off=button.Current.IsOffscreen;
        var rect=button.Current.BoundingRectangle;
        var frame=player.Current.BoundingRectangle;
        return enabled && !off && rect.Width>0 && rect.Height>0 && rect.IntersectsWith(frame);
    }

    // Gecko exposes its accessibility child ID in the runtime ID on Windows.
    // Verify the exact button before using its low-latency default action.
    // If the mapping is unavailable, use the original UI Automation provider.
    static bool Press(IntPtr w,AutomationElement button,InvokePattern fallback,bool allowFallback) {
        var rid=button.GetRuntimeId();
        if(rid.Length==4 && rid[1]==w.ToInt32() && rid[2]==4 && rid[3]<0) {
            string label=button.Current.Name;
            Accessibility.IAccessible acc;
            object id;
            if(AccessibleObjectFromEvent(w,0xfffffffc,rid[3],out acc,out id)==0 && acc!=null) {
                int x,y,width,height;
                acc.accLocation(out x,out y,out width,out height,id);
                var rect=button.Current.BoundingRectangle;
                if((int)acc.get_accRole(id)==43 && !String.IsNullOrEmpty(label) && acc.get_accName(id)==label &&
                   x==rect.X && y==rect.Y && width==rect.Width && height==rect.Height) {
                    acc.accDoDefaultAction(id);
                    return true;
                }
            }
            // A just-created control may still be missing its accessible name.
            if(!allowFallback) return false;
        }
        fallback.Invoke();
        return true;
    }

    // Some Firefox builds expose a button just before it can accept an action.
    // Retry once, then leave that control alone until it disappears.
    sealed class Attempts {
        int count;
        long retryAt;
        internal void Clear() { count=0; }
        internal bool Take(long now) {
            if(count>=2 || (count==1 && now<retryAt)) return false;
            count++;
            retryAt=now+800;
            return true;
        }
    }
    static readonly Stopwatch Clock=Stopwatch.StartNew();
    sealed class Viewer {
        readonly Attempts attempts=new Attempts();
        AutomationElement page,player;
        long refresh,next;
        bool pending;
        internal int Check(IntPtr w,WaitHandle stop) {
            long now=Clock.ElapsedMilliseconds;
            if(next>now) return (int)(next-now);
            int delay;
            try { delay=Scan(w,stop); }
            catch(Exception) { player=null; page=null; delay=1000; } // tab closed or provider unavailable
            next=Clock.ElapsedMilliseconds+delay;
            return delay;
        }
        int Scan(IntPtr w,WaitHandle stop) {
            // Cache the small player subtree. Never scan all page buttons or comments.
            if(player==null || Clock.ElapsedMilliseconds>=refresh || player.Current.IsOffscreen) {
                var root=AutomationElement.FromHandle(w);
                var tabs=root.FindFirst(TreeScope.Descendants,Tabs);
                page=tabs==null ? null : tabs.FindFirst(TreeScope.Descendants,Document);
                player=ValidPage(page) ? page.FindFirst(TreeScope.Descendants,Movie) : null;
                refresh=Clock.ElapsedMilliseconds+5000;
            }
            if(player==null || player.Current.IsOffscreen) return 1000;
            if(!Ad(player.Current.ClassName)) { pending=false; attempts.Clear(); return 250; }

            // Revalidate the page on an ad transition and just before invoking.
            if(!ValidPage(page)) { player=null; return 1500; }
            var cache=new CacheRequest();
            cache.Add(AutomationElement.ClassNameProperty);
            AutomationElementCollection controls;
            using(cache.Activate()) controls=player.FindAll(TreeScope.Descendants,Button);
            foreach(AutomationElement button in controls) {
                if(!Skip(button.Cached.ClassName) || !Available(button,player)) continue;
                object action;
                if(button.TryGetCurrentPattern(InvokePattern.Pattern,out action) &&
                   IsCandidate(w) && ValidPage(page) && Ad(player.Current.ClassName) &&
                   Available(button,player) && !stop.WaitOne(0) && (pending || attempts.Take(Clock.ElapsedMilliseconds))) {
                    bool retry=pending;
                    pending=false;
                    pending=!Press(w,button,(InvokePattern)action,retry);
                    if(pending) return 60;
                }
                return 120;
            }
            pending=false;
            attempts.Clear();
            return 60;
        }
    }

    [MTAThread] static int Main(string[] args) {
        if(args.Length!=1) return 1;
        bool first;
        using(var ready=new EventWaitHandle(false,EventResetMode.ManualReset,args[0]+"-ready",out first)) {
            if(!first) return 0;
            using(var stop=new EventWaitHandle(false,EventResetMode.ManualReset,args[0]+"-stop")) {
                var viewers=new Dictionary<IntPtr,Viewer>();
                ready.Set();
                try {
                    do {
                        var windows=new List<IntPtr>();
                        EnumWindows(delegate(IntPtr w,IntPtr data) {
                            if(IsCandidate(w)) windows.Add(w);
                            return true;
                        },IntPtr.Zero);
                        foreach(var w in new List<IntPtr>(viewers.Keys)) if(!windows.Contains(w)) viewers.Remove(w);
                        int delay=1200;
                        foreach(var w in windows) {
                            if(stop.WaitOne(0)) break;
                            Viewer viewer;
                            if(!viewers.TryGetValue(w,out viewer)) viewers[w]=viewer=new Viewer();
                            delay=Math.Min(delay,viewer.Check(w,stop));
                        }
                        if(stop.WaitOne(delay)) break;
                    } while(true);
                } finally { ready.Reset(); }
            }
        }
        return 0;
    }
}
'@
}
function Get-GRYouTubeState { Get-GRHelperState }
function Set-GRYouTube([bool]$On) { Set-GRHelper $On }
function Sync-GRYouTube { Sync-GRHelper }
Export-ModuleMember -Function Get-GRYouTubeState,Set-GRYouTube,Sync-GRYouTube
