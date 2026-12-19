# Windows PowerShell. Use the actual window selection and restoration code
# with simulated monitors. Never move a real taskbar or register a real task.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$module=Import-Module (Join-Path $root 'GameReady.Fullscreen.psm1') -DisableNameChecking -PassThru -Force
$source=& $module { Get-GRFullscreenSource }
function Slice([string]$From,[string]$To) {
    $a=$source.IndexOf($From)
    $b=$source.IndexOf($To,$a)
    if ($a -lt 0 -or $b -le $a) { throw 'Fullscreen test source markers changed.' }
    $source.Substring($a,$b-$a)
}
$test=(Slice 'using System;' '[DllImport').Replace('internal static class FullscreenTaskbar','public static class FullscreenFixture')
$test+=Slice 'static readonly HashSet<string> ShellApps' 'static string Image('
$test+=Slice 'static bool IsBar(' 'static readonly WinEvent Callback'
$test+=@'
    sealed class Window {
        internal int Screen,Pid,Style,Cloak;
        internal string ClassName,App;
        internal bool Shown=true,Minimized,Maximized;
        internal Rect Frame;
    }
    static Rect left=new Rect(-1920,0,0,1080), right=new Rect(0,0,2560,1600);
    static Rect leftWork=new Rect(-1920,0,0,1032), rightWork=new Rect(0,0,2560,1528);
    static Dictionary<int,Window> wins=new Dictionary<int,Window>();
    static int[] order;
    static List<string> ops=new List<string>();
    static int active;
    static bool autoHide;
    static Window W(IntPtr w){return wins[(int)w];}
    static void Add(int id,int screen,string app,string c,Rect r,int style) {
        wins[id]=new Window{ Screen=screen,Pid=id,App=app,ClassName=c,Frame=r,Style=style };
    }
    static bool EnumWindows(EnumProc fn,IntPtr data){foreach(int id in order)fn((IntPtr)id,data);return true;}
    static bool IsWindowVisible(IntPtr w){return W(w).Shown;}
    static bool IsIconic(IntPtr w){return W(w).Minimized;}
    static bool IsZoomed(IntPtr w){return W(w).Maximized;}
    static int GetWindowLong(IntPtr w,int index){return index==-20?W(w).Style:0;}
    static int GetCloaked(IntPtr w,int i,out int value,int size){value=W(w).Cloak;return 0;}
    static int DwmGetWindowAttribute(IntPtr w,int i,out Rect r,int size){r=W(w).Frame;return 0;}
    static bool GetWindowRect(IntPtr w,out Rect r){r=W(w).Frame;return true;}
    static string Class(IntPtr w){return W(w).ClassName;}
    static string Image(uint id){return wins[(int)id].App;}
    static uint Pid(IntPtr w){return (uint)W(w).Pid;}
    static IntPtr GetForegroundWindow(){return (IntPtr)active;}
    static IntPtr MonitorFromWindow(IntPtr w,int flags){return (IntPtr)W(w).Screen;}
    static bool GetMonitorInfo(IntPtr m,ref MonitorInfo mi) {
        mi.Bounds=(int)m==1?left:right; mi.Work=(int)m==1?leftWork:rightWork;return true;
    }
    static UIntPtr SHAppBarMessage(uint msg,ref AppBarData data){return (UIntPtr)(autoHide?1u:0u);}
    static void WatchWindows(HashSet<uint> watch,HashSet<IntPtr> windows){}
    static bool SetWindowPos(IntPtr w,IntPtr after,int x,int y,int width,int height,uint flags) {
        if(flags==FrameFlags && after==IntPtr.Zero && Discord.Contains(W(w).App) && IsZoomed(w)) {
            W(w).Frame=new Rect(x,y,x+width,y+height);
            ops.Add("resize:"+w.ToString());
            return true;
        }
        if((flags & 0x13)!=0x13 || (flags & 0xC0)!=0 || !IsBar(Class(w)))throw new Exception("Invalid stacking operation");
        ops.Add(w.ToString()+":"+after.ToString());
        if(after==(IntPtr)(-1))W(w).Style|=8;else W(w).Style&=~8;
        return true;
    }
    static void Expect(string name,string changes) {
        string actual=String.Join(",",ops.ToArray());
        if(actual!=changes)throw new Exception(name+" expected "+changes+", got "+actual);
        ops.Clear();
    }
    public static void Run() {
        Add(1,1,"explorer","Shell_SecondaryTrayWnd",new Rect(-1920,1032,0,1080),0x88);
        Add(2,2,"explorer","Shell_TrayWnd",new Rect(0,1528,2560,1600),0x88);
        Add(3,1,"firefox","MozillaDialogClass",left,0);
        Add(4,2,"msedge","Chrome_WidgetWin_1",right,0);
        Add(5,2,"work","Window",new Rect(80,90,1000,700),0);
        Add(6,1,"explorer","WorkerW",left,0);
        Add(7,2,"StartMenuExperienceHost","Windows.UI.Core.CoreWindow",right,0);
        active=3;
        order=new int[]{1,2,5,6,3,4};
        Refresh();Expect("two displays, focus elsewhere","1:3,2:4");
        order=new int[]{5,6,3,4,1,2};
        Refresh();Expect("already underneath","");
        wins[3].Frame=leftWork;wins[3].Maximized=true;
        Refresh();Expect("exit to maximized on secondary","1:-1");
        wins[4].Minimized=true;
        Refresh();Expect("minimize on primary","2:-1");
        wins[4].Minimized=false;wins[4].Cloak=1;
        order=new int[]{1,2,5,3,4};
        Refresh();Expect("cloaked player","");
        wins[4].Cloak=0;wins[4].App="unrelated";
        Refresh();Expect("other fullscreen app","2:4");
        active=5;Refresh();Expect("foreground window restores its bar","2:-1");
        active=3;
        wins[4].App="vlc";wins[5].Frame=rightWork;
        Refresh();Expect("maximized app in front","");
        wins[5].Shown=false;
        autoHide=true;Refresh();Expect("native auto-hide","");
        autoHide=false;Refresh();Expect("VLC","2:4");
        active=7;Refresh();Expect("open Start","2:-1");
        active=4;Refresh();Expect("back to video","2:4");
        RestoreExcept(null);Expect("disable during playback","2:-1");
        wins[4].App="DiScOrD";wins[4].Frame=rightWork;
        active=4;Refresh();Expect("unmaximized Discord","");
        wins[4].Maximized=true;
        Refresh();Expect("maximized Discord","resize:4,2:4");
        if(!Covers(wins[4].Frame,right))throw new Exception("Discord did not cover taskbar");
        order=new int[]{1,3,4,2};
        Refresh();Expect("stable Discord","");
        active=3;Refresh();Expect("Discord loses focus","resize:4,2:-1");
        if(!Covers(wins[4].Frame,rightWork))throw new Exception("Discord size not restored");
        order=new int[]{1,2,3,4};active=4;
        wins[4].App="DiscordPTB";Refresh();Expect("Discord PTB","resize:4,2:4");
        wins[4].Maximized=false;wins[4].Frame=new Rect(20,20,900,700);
        Refresh();Expect("leave user restore bounds untouched","2:-1");
        wins[4].Frame=right;wins[4].Style=0x20;
        Refresh();Expect("click through overlay","");
        wins[4].Style=0;wins[4].App="ShellExperienceHost";
        Refresh();Expect("shell overlay","");
        wins[4].App="Game";active=3;
        wins[4].Shown=false;
        Refresh();Expect("player closed","");
        wins[4].Shown=true;order=new int[]{1,3,4,2};
        Refresh();Expect("native stacking left alone","");
        order=new int[]{1,2,3,4};Refresh();Expect("shell raised bar","2:4");
        wins[2].ClassName="replacement";wins[4].Shown=false;
        Refresh();Expect("do not restore reused handle","");
    }
}
'@
if ($test.Contains('DllImport') -or $test.Contains('OpenProcess(')) { throw 'Real window API in simulation' }
Add-Type -TypeDefinition $test
[FullscreenFixture]::Run()
'PASS fullscreen apps, maximized Discord, independent displays, restoration, shell controls and exclusions'

# Verify the shipped worker builds, activation is idempotent and opting out
# persists. All scheduled task calls and process signals use private fixtures.
$temp=Join-Path ([IO.Path]::GetTempPath()) ('PC-Tuner-Fullscreen-Test-'+[guid]::NewGuid().ToString('N'))
try {
    & $module {
        param($box)
        $script:HelperDir=$box
        $script:Preference=Join-Path $box 'off'
        $script:TaskName='Fixture'
        $script:Channel='Fixture'
        $script:Count=0
        $script:Ready=$false
        function Test-GRHelperReady { $script:Ready }
        function Stop-GRHelperProgram { $script:Ready=$false }
        function Get-ScheduledTask { $script:Task }
        function New-ScheduledTaskTrigger([switch]$AtLogOn,$User) { if (-not $AtLogOn) { throw 'Missing trigger' } }
        function New-ScheduledTaskPrincipal($UserId,$LogonType,$RunLevel) { if ($RunLevel -ne 'Limited') {throw 'Expected limited user'} }
        function New-ScheduledTaskAction($Execute,$Argument) { @{Execute=$Execute;Arguments=$Argument} }
        function New-ScheduledTaskSettingsSet {}
        function Register-ScheduledTask($Action) {
            if (-not [IO.File]::Exists($Action.Execute)) { throw 'Helper missing' }
            $script:Task=@{Actions=@($Action);State='Ready'}
            $script:Count++
        }
        function Unregister-ScheduledTask { $script:Task=$null }
        $script:Starts=0
        function Start-ScheduledTask {
            $script:Starts++
            if ($script:Starts -eq 1) { return } # simulate the scheduler ignoring a start during handoff
            $script:Ready=$true; $script:Task.State='Running'
        }
        if (-not (Sync-GRFullscreen).Running -or -not (Sync-GRFullscreen).Current -or $script:Count -ne 1) {throw 'Automatic setup failed'}
        if ($script:Starts -ne 2) {throw 'Expected one retry after a missed start'}
        if ((Set-GRFullscreen $false).Running -or $script:Task -or (Sync-GRFullscreen).Enabled) {throw 'Opt-out ignored'}
        if (-not (Set-GRFullscreen $true).Running -or $script:Count -ne 2) {throw 'Re-enable failed'}
    } $temp
    'PASS first launch, repeat launch, sign-in task, opt-out and re-enable'
} finally {
    if ([IO.Directory]::Exists($temp) -and [IO.Path]::GetDirectoryName($temp) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($temp) -like 'PC-Tuner-Fullscreen-Test-*') {
        [IO.Directory]::Delete($temp,$true)
    }
}
