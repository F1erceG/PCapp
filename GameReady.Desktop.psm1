# Desktop layout: places desktop icons in tidy groups (or one A-Z vertical list) using the shell's own desktop view (IFolderView).
# Nothing is moved on disk - only where the icons sit on the screen.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class GRDesk {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

    [ComImport, Guid("85CB6900-4D95-11CF-960C-0080C7F4EE85"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface IShellWindows {
        int Count { get; }
        [return: MarshalAs(UnmanagedType.IDispatch)] object Item(object index);
        [return: MarshalAs(UnmanagedType.IUnknown)] object _NewEnum();
        void Register([MarshalAs(UnmanagedType.IDispatch)] object pid, int hwnd, int swClass, out int plCookie);
        void RegisterPending(int lThreadId, ref object pvarloc, ref object pvarlocRoot, int swClass, out int plCookie);
        void Revoke(int lCookie);
        void OnNavigate(int lCookie, ref object pvarLoc);
        void OnActivated(int lCookie, [MarshalAs(UnmanagedType.VariantBool)] bool fActive);
        [return: MarshalAs(UnmanagedType.IDispatch)] object FindWindowSW(ref object pvarLoc, ref object pvarLocRoot, int swClass, out int pHWND, int swfwOptions);
    }
    [ComImport, Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39")] class ShellWindows { }

    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IServiceProvider { void QueryService(ref Guid sid, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object ppv); }

    [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellBrowser {
        void GetWindow(out IntPtr phwnd);
        void ContextSensitiveHelp(bool fEnterMode);
        void InsertMenusSB(IntPtr hmenuShared, IntPtr lpMenuWidths);
        void SetMenuSB(IntPtr hmenuShared, IntPtr holemenuRes, IntPtr hwndActiveObject);
        void RemoveMenusSB(IntPtr hmenuShared);
        void SetStatusTextSB(IntPtr pszStatusText);
        void EnableModelessSB(bool fEnable);
        void TranslateAcceleratorSB(IntPtr pmsg, ushort wID);
        void BrowseObject(IntPtr pidl, uint wFlags);
        void GetViewStateStream(uint grfMode, out IntPtr ppStrm);
        void GetControlWindow(uint id, out IntPtr phwnd);
        void SendControlMsg(uint id, uint uMsg, IntPtr wParam, IntPtr lParam, out IntPtr pret);
        void QueryActiveShellView([MarshalAs(UnmanagedType.IUnknown)] out object ppshv);
    }

    [ComImport, Guid("1af3a467-214f-4298-908e-06b03e0b39f9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFolderView2 {
        // IFolderView
        void GetCurrentViewMode(out uint pViewMode);
        void SetCurrentViewMode(uint ViewMode);
        void GetFolder(ref Guid riid, [MarshalAs(UnmanagedType.IUnknown)] out object ppv);
        void Item(int iItemIndex, out IntPtr ppidl);
        void ItemCount(uint uFlags, out int pcItems);
        void Items(uint uFlags, ref Guid riid, [MarshalAs(UnmanagedType.IUnknown)] out object ppv);
        void GetSelectionMarkedItem(out int piItem);
        void GetFocusedItem(out int piItem);
        void GetItemPosition(IntPtr pidl, out POINT ppt);
        void GetSpacing(out POINT ppt);
        void GetDefaultSpacing(out POINT ppt);
        [PreserveSig] int GetAutoArrange();
        void SelectItem(int iItem, uint dwFlags);
        void SelectAndPositionItems(uint cidl, [MarshalAs(UnmanagedType.LPArray)] IntPtr[] apidl, [MarshalAs(UnmanagedType.LPArray)] POINT[] apt, uint dwFlags);
        // IFolderView2
        void SetGroupBy(IntPtr key, bool fAscending);
        void GetGroupBy(IntPtr pkey, out bool pfAscending);
        void SetViewProperty(IntPtr pidl, IntPtr propkey, IntPtr propvar);
        void GetViewProperty(IntPtr pidl, IntPtr propkey, IntPtr ppropvar);
        void SetTileViewProperties(IntPtr pidl, [MarshalAs(UnmanagedType.LPWStr)] string pszPropList);
        void SetExtendedTileViewProperties(IntPtr pidl, [MarshalAs(UnmanagedType.LPWStr)] string pszPropList);
        void SetText(int iType, [MarshalAs(UnmanagedType.LPWStr)] string pwszText);
        void SetCurrentFolderFlags(uint dwMask, uint dwFlags);
        void GetCurrentFolderFlags(out uint pdwFlags);
        void GetSortColumnCount(out int pcColumns);
        void SetSortColumns(IntPtr rgSortColumns, int cColumns);
        void GetSortColumns(IntPtr rgSortColumns, int cColumns);
        void GetItem(int iItem, ref Guid riid, out IntPtr ppv);
        void GetVisibleItem(int iStart, bool fPrevious, out int piItem);
        void GetSelectedItem(int iStart, out int piItem);
        void GetSelection(bool fNoneImpliesFolder, out IntPtr ppsia);
        void GetSelectionState(IntPtr pidl, out uint pdwFlags);
        void InvokeVerbOnSelection([MarshalAs(UnmanagedType.LPStr)] string pszVerb);
        void SetViewModeAndIconSize(int uViewMode, int iImageSize);
        void GetViewModeAndIconSize(out int puViewMode, out int piImageSize);
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHGetNameFromIDList(IntPtr pidl, uint sigdn, out IntPtr ppszName);
    [DllImport("ole32.dll")] static extern void CoTaskMemFree(IntPtr pv);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

    static IFolderView2 View() {
        SetProcessDPIAware();
        IShellWindows sw = (IShellWindows)new ShellWindows();
        object loc = 0;            // CSIDL_DESKTOP
        object root = null; int hwnd;
        object disp = sw.FindWindowSW(ref loc, ref root, 8 /*SWC_DESKTOP*/, out hwnd, 1 /*SWFO_NEEDDISPATCH*/);
        Guid sid = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837"), iid = typeof(IShellBrowser).GUID; object b;
        ((IServiceProvider)disp).QueryService(ref sid, ref iid, out b);
        object v; ((IShellBrowser)b).QueryActiveShellView(out v);
        return (IFolderView2)v;
    }

    static string Name(IntPtr pidl) {
        IntPtr p;
        foreach (uint sigdn in new uint[] { 0x80058000 /*FILESYSPATH*/, 0 /*NORMALDISPLAY*/ }) {
            if (SHGetNameFromIDList(pidl, sigdn, out p) == 0) { string s = Marshal.PtrToStringUni(p); CoTaskMemFree(p); return s; }
        }
        return "";
    }

    // Every desktop icon: "name|x|y" (name = full path for files, display name for Recycle Bin / This PC)
    public static string[] List() {
        IFolderView2 fv = View(); int n; fv.ItemCount(2 /*SVGIO_ALLVIEW*/, out n);
        List<string> r = new List<string>();
        for (int i = 0; i < n; i++) {
            IntPtr pidl; fv.Item(i, out pidl); POINT pt; fv.GetItemPosition(pidl, out pt);
            r.Add(Name(pidl) + "|" + pt.X + "|" + pt.Y); CoTaskMemFree(pidl);
        }
        return r.ToArray();
    }

    // Desktop icon size in px (Small 32 / Medium 48 / Large 96), applied live - no Explorer restart.
    public static int GetIconSize() { IFolderView2 fv = View(); int m, sz; fv.GetViewModeAndIconSize(out m, out sz); return sz; }
    public static void SetIconSize(int px) { IFolderView2 fv = View(); fv.SetViewModeAndIconSize(1 /*FVM_ICON*/, px); }

    // spacing X, spacing Y, auto-arrange on (1/0)
    public static int[] Info() { IFolderView2 fv = View(); POINT s; fv.GetSpacing(out s); return new int[] { s.X, s.Y, fv.GetAutoArrange() == 0 ? 1 : 0 }; }

    // Turns Auto arrange off (keeps Align to grid) so positions stick, then places each named icon.
    public static int Place(string[] names, int[] xs, int[] ys) {
        IFolderView2 fv = View();
        fv.SetCurrentFolderFlags(0x1 /*FWF_AUTOARRANGE*/ | 0x80000 /*FWF_SNAPTOGRID*/, 0x80000);
        int n; fv.ItemCount(2, out n); int placed = 0;
        Dictionary<string, int> want = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        for (int k = 0; k < names.Length; k++) want[names[k]] = k;
        for (int i = 0; i < n; i++) {
            IntPtr pidl; fv.Item(i, out pidl); int k;
            if (want.TryGetValue(Name(pidl), out k)) {
                POINT pt; pt.X = xs[k]; pt.Y = ys[k];
                fv.SelectAndPositionItems(1, new IntPtr[] { pidl }, new POINT[] { pt }, 0x80 /*SVSI_POSITIONITEM*/);
                placed++;
            }
            CoTaskMemFree(pidl);
        }
        return placed;
    }
}
'@

function Get-GRDesktopIcons {
    foreach ($l in [GRDesk]::List()) { $p = $l -split '\|'; [pscustomobject]@{ Name = $p[0]; X = [int]$p[1]; Y = [int]$p[2] } }
}

# Desktop label width: the shell cuts an icon's name ("Some Long Ga...") when it is wider than two lines of the
# horizontal icon spacing. Widening the spacing (the same setting as "Icon spacing" in classic Window Metrics) shows full names.
if (-not ('GRIconSpace' -as [type])) {
    Add-Type -Namespace '' -Name GRIconSpace -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, ref int v, uint f);
[DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint u, IntPtr v, uint f);
public static int Get() { int v = 0; SystemParametersInfo(0x000D, 0, ref v, 0); return v; }
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, string l, uint f, uint t, out UIntPtr r);
public static bool Set(int px) {
    // save only, then tell windows with a 1 s timeout per window so a hung app can't stall the theme apply
    bool ok = SystemParametersInfo(0x000D, (uint)px, IntPtr.Zero, 0x1 /*UPDATEINIFILE*/);
    UIntPtr r; SendMessageTimeout(new IntPtr(0xffff), 0x1A, new UIntPtr(0x000D), "WindowMetrics", 0x2 /*ABORTIFHUNG*/, 1000, out r);
    return ok;
}
'@
}
$script:SpacingBackup = Join-Path $PSScriptRoot 'Themes\backup_iconspacing.txt'

function Get-GRDesktopLabel([string]$Name) {
    # The text the desktop shows under an icon: no folder, no known extension (.lnk/.url/.exe...).
    if ($Name -notmatch '\\') { return $Name }
    if (Test-Path -LiteralPath $Name -PathType Container) { return (Split-Path $Name -Leaf) }
    [IO.Path]::GetFileNameWithoutExtension($Name)
}

function Set-GRDesktopLabelWidth {
    # Widens the desktop icon spacing just enough that the longest name fits on two lines (Windows' limit is 182 px at 100 %).
    param([string[]]$Labels)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [void][GRDesk]::Info()   # DPI-aware, so sizes are real pixels
    $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $scale = $g.DpiX / 96; $g.Dispose()
    $font = [System.Drawing.SystemFonts]::IconTitleFont
    $widest = ($Labels | ForEach-Object { [System.Windows.Forms.TextRenderer]::MeasureText($_, $font).Width } | Measure-Object -Maximum).Maximum
    $now = [GRIconSpace]::Get()
    $max = [int][math]::Floor(182 * $scale)
    $need = [int][math]::Min($max, [math]::Ceiling($widest * 0.6) + [math]::Ceiling(14 * $scale))   # two lines + word-wrap slack + margin
    if ($need -le $now) { return $now }
    if (-not (Test-Path $script:SpacingBackup)) { Set-Content $script:SpacingBackup $now }   # your original spacing, in pixels
    [void][GRIconSpace]::Set($need)
    Start-Sleep -Milliseconds 600   # let the desktop pick up the new spacing before icons are placed
    $need
}

function Restore-GRDesktopLabelWidth {
    # Puts back the icon spacing you had before the A-Z list widened it.
    if (-not (Test-Path $script:SpacingBackup)) { return }
    $v = 0; [void][int]::TryParse((Get-Content $script:SpacingBackup -Raw).Trim(), [ref]$v)
    if ($v -gt 0) { [void][GRDesk]::Info(); [void][GRIconSpace]::Set($v); Start-Sleep -Milliseconds 600 }
    Remove-Item $script:SpacingBackup -Force
}

function Set-GRDesktopLayout {
    # Default (Groups): even column blocks per group (launchers | games | PC tools | apps | AI | dev | system | other), normal icon spacing.
    # List: every desktop icon in one vertical A-Z list, with the icon spacing widened so no name is cut off.
    param([scriptblock]$GroupOf, [ValidateSet('Left', 'Center', 'Right')][string]$Align = 'Left', [ValidateSet('List', 'Groups')][string]$Style = 'Groups')
    Add-Type -AssemblyName System.Windows.Forms
    if ($Style -eq 'Groups') { Restore-GRDesktopLabelWidth }
    # (desktop icon size is yours - never changed here)
    $all = @(Get-GRDesktopIcons | ForEach-Object { $_ | Add-Member -NotePropertyName Label -NotePropertyValue (Get-GRDesktopLabel $_.Name) -PassThru -Force })
    if ($Style -eq 'List' -and $all.Count) { [void](Set-GRDesktopLabelWidth -Labels @($all | ForEach-Object Label)) }
    $info = [GRDesk]::Info(); $sx = $info[0]; $sy = $info[1]          # (also makes this process DPI-aware, so screen sizes are real pixels)
    $scr = [System.Windows.Forms.Screen]::PrimaryScreen; $virt = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $ox = $scr.WorkingArea.X - $virt.X + 21; $oy = $scr.WorkingArea.Y - $virt.Y + 2   # desktop coordinates start at the top-left of all screens
    $maxRows = [math]::Max(1, [math]::Floor(($scr.WorkingArea.Height - 8) / $sy))
    $names = @(); $xs = @(); $ys = @()
    if ($Style -eq 'List') {
        $m = @($all | Sort-Object Label)
        $cols = [math]::Max(1, [math]::Ceiling($m.Count / $maxRows))
        $blockW = $cols * $sx
        if ($Align -eq 'Right') { $ox = $scr.WorkingArea.Right - $virt.X - $blockW - 21 }
        elseif ($Align -eq 'Center') { $ox = $scr.WorkingArea.X - $virt.X + [math]::Floor(($scr.WorkingArea.Width - $blockW) / 2) }
        for ($i = 0; $i -lt $m.Count; $i++) {
            $names += $m[$i].Name; $xs += $ox + [math]::Floor($i / $maxRows) * $sx; $ys += $oy + ($i % $maxRows) * $sy
        }
        return [GRDesk]::Place([string[]]$names, [int[]]$xs, [int[]]$ys)
    }
    $order = 'Launchers', 'Games', 'PC Tools', 'Apps', 'AI', 'Dev', 'System', 'Other'
    $icons = @($all | ForEach-Object { $_ | Add-Member -NotePropertyName Group -NotePropertyValue (& $GroupOf $_.Name) -PassThru -Force })
    $groups = [ordered]@{}
    foreach ($g in $order) {
        $m = @($icons | Where-Object Group -eq $g | Sort-Object Label)
        if ($m.Count) { $groups[$g] = $m }
    }
    # column height: tallest small group, or half the games - whichever is taller (never more than fits on screen)
    $small = @($groups.Keys | Where-Object { $_ -ne 'Games' } | ForEach-Object { $groups[$_].Count }) + 1
    $gamesHalf = if ($groups['Games']) { [math]::Ceiling($groups['Games'].Count / 2) } else { 1 }
    $h = [math]::Min($maxRows, [math]::Max(($small | Measure-Object -Maximum).Maximum, $gamesHalf))
    $totalCols = -1; foreach ($g in $groups.Keys) { $totalCols += [math]::Ceiling($groups[$g].Count / $h) + 1 }
    $blockW = $totalCols * $sx
    if ($Align -eq 'Right') { $ox = $scr.WorkingArea.Right - $virt.X - $blockW - 21 }
    elseif ($Align -eq 'Center') { $ox = $scr.WorkingArea.X - $virt.X + [math]::Floor(($scr.WorkingArea.Width - $blockW) / 2) }
    $col = 0
    foreach ($g in $groups.Keys) {
        $m = $groups[$g]; $cols = [math]::Ceiling($m.Count / $h); $per = [math]::Ceiling($m.Count / $cols)   # split evenly
        for ($i = 0; $i -lt $m.Count; $i++) {
            $names += $m[$i].Name; $xs += $ox + ($col + [math]::Floor($i / $per)) * $sx; $ys += $oy + ($i % $per) * $sy
        }
        $col += $cols + 1   # + one empty column between groups
    }
    [GRDesk]::Place([string[]]$names, [int[]]$xs, [int[]]$ys)
}

Export-ModuleMember -Function *-GR*
