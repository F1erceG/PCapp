# Each category keeps its own recognizable color and glyph across the five illustrated themes.
Add-Type -AssemblyName System.Drawing
$script:IconDir = Join-Path $PSScriptRoot 'Icons'
$script:Categories = [ordered]@{
    'Games' = '#34D399'; 'Launchers' = '#29D2F5'; 'PC Tools' = '#FA6265'; 'Apps' = '#589AFF'
    'Dev' = '#AD7AFF'; 'Mods' = '#FF9341'; 'Documents' = '#818CF8'; 'Military' = '#84CC16'
    'Certificates' = '#FB7185'; 'Photos' = '#F472B6'; 'Installers' = '#93B6D7'; 'Archives' = '#C79F89'
    'Saves' = '#2DD4BF'; 'Mobile' = '#B0ACFF'; 'Videos' = '#E879F9'; 'Music' = '#FB549F'
    'Desktop' = '#7BBEBB'; 'Other' = '#8395AE'; 'AI' = '#5ADFF0'; 'Downloads' = '#38BDF8'
    'Default' = '#556FA0'
}
$script:Illustrated = @{ Vesper='#B179FF'; Aurora='#37E5B1'; Outrun='#FF5298'; Abyss='#32C7FA'; Solstice='#FFAA49' }
$script:Classic = @{
    Terminal = '#E5484D', '#71717A', '#B91C1C', '#52525B', '#F87171', '#A1A1AA'
    Obsidian = '#C8794A', '#8C6A55', '#B4532A', '#6E5F55', '#D9A07A', '#57534E'
    Midnight = '#5B7CFA', '#7C6FE0', '#4C6A9E', '#62B6D9', '#8B93B8', '#3B4A8C'
    Stealth = '#6B7280', '#64748B', '#71717A', '#78716C', '#94A3B8', '#525252'
}

function Get-GRIconCategories { $script:Categories.Keys }

# Only System.Drawing is required. Vector marks are drawn directly so other PCs
# need neither icon fonts nor a matching build of Segoe Fluent Icons.
function Initialize-GRIconRenderer {
    if ('PCTunerIcon' -as [type]) { return }
    # Modules can be imported from several job runspaces at the same time.
    $lock = [string]::Intern("PCTuner.IconRenderer.$PID")
    [Threading.Monitor]::Enter($lock)
    try {
        if ('PCTunerIcon' -as [type]) { return }
        $assemblies = @([Drawing.Graphics].Assembly.Location, [Drawing.Color].Assembly.Location) | Select-Object -Unique
        if ($PSVersionTable.PSEdition -eq 'Core') {
            # Newer System.Drawing builds split graphics interfaces into Windows assemblies.
            $assemblies += [Drawing.Graphics].GetInterfaces() | ForEach-Object { $_.Assembly.Location } |
                Where-Object { $_ -like '*System.Private.Windows.*' } | Select-Object -Unique
        }
        Add-Type -ReferencedAssemblies $assemblies -ErrorAction Stop -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;

public static class PCTunerIcon {
    static Color Mix(Color a,Color b,float t) {
        return Color.FromArgb((int)(a.R+(b.R-a.R)*t),(int)(a.G+(b.G-a.G)*t),(int)(a.B+(b.B-a.B)*t));
    }
    static PointF[] Points(params float[] p) {
        var result=new PointF[p.Length/2];
        for(int i=0;i<result.Length;i++) result[i]=new PointF(p[2*i],p[2*i+1]);
        return result;
    }
    static void Polygon(Graphics g,Color c,params float[] points) {
        using(var b=new SolidBrush(c)) g.FillPolygon(b,Points(points));
    }
    static void Disc(Graphics g,Color c,float x,float y,float d) {
        using(var b=new SolidBrush(c)) g.FillEllipse(b,x-d/2,y-d/2,d,d);
    }
    static void Line(Graphics g,Color c,float w,params float[] points) {
        using(var p=new Pen(c,w)) {
            p.StartCap=LineCap.Round; p.EndCap=LineCap.Round; p.LineJoin=LineJoin.Round;
            g.DrawLines(p,Points(points));
        }
    }
    static GraphicsPath Box(float x,float y,float w,float h,float r) {
        var p=new GraphicsPath();
        p.AddArc(x,y,2*r,2*r,180,90); p.AddArc(x+w-2*r,y,2*r,2*r,270,90);
        p.AddArc(x+w-2*r,y+h-2*r,2*r,2*r,0,90); p.AddArc(x,y+h-2*r,2*r,2*r,90,90);
        p.CloseFigure(); return p;
    }
    static void Tile(Graphics g,Color c,float x,float y,float w,float h,float r) {
        using(var p=Box(x,y,w,h,r))
        using(var b=new SolidBrush(c)) g.FillPath(b,p);
    }

    // Category badges share a 36-unit square centred on the origin.
    static void Badge(Graphics g,string item,Color ink) {
        var w=Color.White;
        switch(item) {
            case "Games":
                Tile(g,w,-19,-12,38,19,8);
                Disc(g,w,-13,6,15); Disc(g,w,13,6,15);
                Line(g,ink,3.8f,-13,-2,-5,-2); Line(g,ink,3.8f,-9,-6,-9,2);
                Disc(g,ink,7,0,4.6f); Disc(g,ink,12,-5,4.6f); break;
            case "Launchers":
                Polygon(g,w,-13,-17,17,0,-13,17); break;
            case "PC Tools":
                Disc(g,w,6,-6,21); Line(g,w,10,-12,12,6,-6);
                Polygon(g,ink,10,-17,3,-10,10,-3,17,-10,17,-16,11,-17);
                Disc(g,ink,-12,12,4); break;
            case "Apps":
                for(int i=0;i<4;i++) Tile(g,w,-16+18*(i%2),-16+18*(i/2),14,14,3); break;
            case "Dev":
                Line(g,w,5,-10,-9,-18,0,-10,9); Line(g,w,5,10,-9,18,0,10,9); Line(g,w,5,4,-15,-4,15); break;
            case "Mods":
                for(int i=-1;i<2;i++) { Line(g,w,4,-16,i*11,16,i*11); Disc(g,w,i==0?7:-7,i*11,10); } break;
            case "Documents":
                Polygon(g,w,-13,-17,4,-17,13,-8,13,17,-13,17);
                Polygon(g,ink,2,-16,2,-6,12,-6);
                Line(g,ink,3.5f,-7,1,7,1); Line(g,ink,3.5f,-7,9,3,9); break;
            case "Military":
                Polygon(g,w,0,-17,16,-11,13,6,0,18,-13,6,-16,-11);
                Polygon(g,ink,0,-11,10,-7,8,3,0,11); break;
            case "Certificates":
                Polygon(g,w,0,-18,6,-6,19,-5,9,4,12,17,0,10,-12,17,-9,4,-19,-5,-6,-6); break;
            case "Photos":
                Tile(g,w,-19,-11,38,25,5); Tile(g,w,-9,-16,18,9,3);
                Disc(g,ink,0,1,17); Disc(g,w,0,1,8); break;
            case "Installers":
                Polygon(g,w,0,-18,15,-10,0,-2,-15,-10);
                Polygon(g,w,-17,-6,-2,2,-2,18,-17,9); Polygon(g,w,17,-6,2,2,2,18,17,9); break;
            case "Archives":
                Tile(g,w,-15,-17,30,34,4);
                for(int i=0;i<5;i++) Tile(g,ink,i%2==0?-6:0,-17+4*i,6,4,.5f);
                Tile(g,ink,-5,4,10,9,2); break;
            case "Saves":
                Polygon(g,w,-16,-16,9,-16,16,-9,16,16,-16,16);
                Tile(g,ink,-10,-16,16,11,1); Tile(g,ink,-10,2,20,14,2); Line(g,w,2,-5,8,5,8); break;
            case "Mobile":
                Tile(g,w,-12,-18,24,36,5); Tile(g,ink,-8,-13,16,21,1); Disc(g,ink,0,13,4); break;
            case "Videos":
                Tile(g,w,-18,-12,24,24,4); Polygon(g,w,10,-5,19,-11,19,11,10,5); break;
            case "Music":
                Line(g,w,5,-8,9,-8,-10,12,-14,12,5); Line(g,w,4,-8,-6,12,-10);
                Disc(g,w,-12,10,13); Disc(g,w,8,6,13); break;
            case "Desktop":
                Tile(g,w,-19,-15,38,25,4); Tile(g,ink,-15,-11,30,16,1);
                Line(g,w,5,0,7,0,14); Line(g,w,4,-10,15,10,15); break;
            case "Other":
                for(int i=-1;i<=1;i++) Disc(g,w,12*i,0,8); break;
            case "AI":
                Line(g,w,4,0,-8,0,-15); Disc(g,w,0,-15,6); Tile(g,w,-18,-9,36,24,7);
                Tile(g,ink,-10,-2,6,10,3); Tile(g,ink,4,-2,6,10,3); break;
            case "Downloads":
                Line(g,w,6,0,-16,0,4); Line(g,w,6,-11,-4,0,7,11,-4); Line(g,w,5,-15,15,15,15); break;
            case "GameReady":
                Polygon(g,w,-2,-18,13,-18,3,-4,15,-4,-10,20,-4,4,-15,4); break;
        }
    }

    static GraphicsPath Face(string theme,bool app) {
        if(app) return Box(4,4,92,92,20);
        var p=new GraphicsPath();
        switch(theme) {
            case "Outrun":
                p.AddPolygon(Points(4,27,42,27,49,21,96,21,96,80,87,89,4,89)); break;
            case "Aurora":
                p.AddPolygon(Points(4,21,40,21,50,29,60,21,96,21,96,85,92,89,8,89,4,85)); break;
            case "Vesper":
                p.AddBezier(4,36,4,14,22,25,50,25); p.AddBezier(50,25,78,25,96,14,96,36);
                p.AddLine(96,36,96,79); p.AddArc(76,69,20,20,0,90); p.AddLine(86,89,14,89);
                p.AddArc(4,69,20,20,90,90); p.CloseFigure(); break;
            case "Abyss":
                p.AddBezier(4,27,38,9,66,40,96,21); p.AddLine(96,21,96,75);
                p.AddArc(68,61,28,28,0,90); p.AddLine(82,89,18,89);
                p.AddArc(4,61,28,28,90,90); p.CloseFigure(); break;
            case "Solstice":
                p.AddBezier(4,29,34,29,49,15,96,24); p.AddLine(96,24,96,80);
                p.AddArc(78,71,18,18,0,90); p.AddLine(87,89,13,89);
                p.AddArc(4,71,18,18,90,90); p.CloseFigure(); break;
            default: p.Dispose(); return Box(4,24,92,65,8);
        }
        return p;
    }

    // Tiny landscapes echo the wallpapers. The unlabelled folder has the full scene.
    static void Scene(Graphics g,string theme,Color accent,Color ink,bool plain,bool small) {
        Color ice=Mix(accent,Color.White,.57f), shade=Mix(ink,Color.Black,.4f);
        int x=plain?50:23, y=plain?53:58;
        switch(theme) {
            case "Vesper":
                for(int i=0;i<8;i++) Disc(g,Color.FromArgb(43,accent),x,y,(plain?62:42)-3*i);
                Disc(g,ice,x,y,plain?44:25); Disc(g,shade,x,y,plain?39:21);
                if(!small) {
                    Disc(g,Color.White,16,38,2); Disc(g,ice,29,32,1.8f); Disc(g,ice,81,37,2);
                    Disc(g,Color.White,74,45,2); Disc(g,Color.White,9,50,1.4f);
                }
                Polygon(g,accent,0,60,12,65,20,63,38,72,48,74,76,68,85,61,100,57,100,100,0,100);
                Polygon(g,shade,0,65,28,73,43,78,58,79,79,75,100,63,100,100,0,100);
                if(!small) Line(g,ice,1.4f,33,78,47,81,58,80);
                break;
            case "Aurora":
                for(int i=0;i<100;i+=small?3:1) {
                    float top=(float)(43+8*Math.Cos(i*.102)+6*Math.Sin(i*.155));
                    Line(g,Color.FromArgb((int)(85+60*Math.Sin(i*2.7)),accent),small?3:1,i,top-12,i,top);
                }
                using(var p=new Pen(ice,2)) g.DrawBezier(p,0,49,35,6,54,78,100,31);
                Polygon(g,accent,0,65,14,44,31,67,42,59,61,76,84,54,100,69,100,94,0,94);
                Polygon(g,ice,4,59,14,44,26,60,16,54,14,58,11,53);
                Polygon(g,shade,0,59,20,77,32,69,51,82,66,74,77,77,99,61,99,100,0,100);
                break;
            case "Outrun":
                var sun=Color.FromArgb(255,131,72);
                Disc(g,sun,x,y-4,plain?46:32);
                for(int i=0;i<4;i++) Line(g,ink,2+i*.45f,x-23,y-5+i*5,x+23,y-5+i*5);
                Polygon(g,shade,0,55,14,63,25,59,37,67,59,68,89,56,100,61,100,92,0,92);
                for(int i=-4;i<=4;i++) Line(g,accent,1,50+i*3,70,50+i*21,92);
                Line(g,ice,2,0,69,100,69); Line(g,accent,1,0,75,100,75); Line(g,accent,1,0,83,100,83); break;
            case "Abyss":
                for(int i=0;i<9;i++) {
                    using(var p=new Pen(i==1?ice:Color.FromArgb(135,accent),i==1?2.8f:1.55f))
                        g.DrawBezier(p,0,44+i*4,32,-11+i*14,59,131-i*9,99,44+i*3);
                }
                break;
            case "Solstice":
                Disc(g,Color.FromArgb(255,230,146),x,y-6,plain?32:22);
                for(int i=0;i<4;i++) {
                    using(var p=new GraphicsPath())
                    using(var b=new SolidBrush(Mix(accent,shade,.12f+.25f*i))) {
                        p.AddBezier(0,59+i*7,42,30+i*18,64,78-i*4,100,51+i*11);
                        p.AddLine(100,51+i*11,100,100); p.AddLine(100,100,0,100); p.CloseFigure(); g.FillPath(b,p);
                    }
                }
                break;
        }
    }

    // File cards retain their format colour and extension as the landscape changes.
    public static Bitmap FileCard(int size,string category,string theme,string color,string themeColor,string extension) {
        var b=new Bitmap(size,size,PixelFormat.Format32bppArgb);
        Color code=ColorTranslator.FromHtml(color), accent=ColorTranslator.FromHtml(themeColor);
        Color ink=Mix(Color.FromArgb(4,5,16),accent,.14f);
        bool small=size<32;
        using(var g=Graphics.FromImage(b))
        using(var page=new GraphicsPath()) {
            g.SmoothingMode=SmoothingMode.AntiAlias; g.ScaleTransform(size/100f,size/100f);
            page.AddLine(23,4,62,4); page.AddLine(62,4,86,28); page.AddLine(86,28,86,88);
            page.AddArc(70,80,16,16,0,90); page.AddLine(78,96,22,96); page.AddArc(14,80,16,16,90,90);
            page.AddLine(14,88,14,12); page.AddArc(14,4,16,16,180,90); page.CloseFigure();
            using(var gradient=new LinearGradientBrush(new Rectangle(0,0,100,96),code,ink,96f))
                g.FillPath(gradient,page);
            var state=g.Save();
            g.SetClip(page); g.TranslateTransform(11,-12); g.ScaleTransform(.8f,.8f);
            Scene(g,theme,accent,ink,true,small); g.Restore(state);
            using(var p=new Pen(Mix(code,Color.White,.46f),small?4:2))
                g.DrawPath(p,page);
            Polygon(g,Mix(code,Color.White,.75f),62,4,86,28,66,28,62,24);
            if(!small) {
                state=g.Save();
                g.TranslateTransform(42,30); g.ScaleTransform(.74f,.74f);
                Disc(g,Color.FromArgb(190,ink),0,0,50);
                Badge(g,category,ink); g.Restore(state);
            }
            Color label=Mix(code,Color.White,.20f);
            Tile(g,label,4,small?47:54,92,small?45:37,6);
            using(var family=new FontFamily("Segoe UI"))
            using(var path=new GraphicsPath())
            using(var brush=new SolidBrush(Color.FromArgb(9,8,18))) {
                path.AddString(extension.ToUpperInvariant(),family,(int)FontStyle.Bold,40,new PointF(0,0),StringFormat.GenericTypographic);
                var rect=path.GetBounds();
                float sy=Math.Min((small?31:21)/rect.Height,85/rect.Width);
                float sx=Math.Min(sy,81/rect.Width);
                g.TranslateTransform(50,small?69:72);
                g.ScaleTransform(sx,sy);
                g.TranslateTransform(-rect.X-rect.Width/2,-rect.Y-rect.Height/2);
                g.FillPath(brush,path);
            }
        }
        return b;
    }

    public static Bitmap Draw(int size,string category,string theme,string color,string themeColor) {
        var b=new Bitmap(size,size,PixelFormat.Format32bppArgb);
        bool app=category=="GameReady",plain=category=="Default",small=size<=24;
        bool art=theme=="Aurora" || theme=="Vesper" || theme=="Outrun" || theme=="Abyss" || theme=="Solstice";
        Color accent=ColorTranslator.FromHtml(themeColor);
        Color code=ColorTranslator.FromHtml(color);
        Color ink=Mix(Color.FromArgb(5,6,18),accent,.16f);
        Color hi=Mix(accent,Color.White,.48f);
        using(var g=Graphics.FromImage(b))
        using(var face=Face(theme,app)) {
            g.SmoothingMode=SmoothingMode.AntiAlias; g.ScaleTransform(size/100f,size/100f);
            if(!app) {
                Tile(g,code,5,8,39,26,7);
                Tile(g,Mix(code,ink,.2f),5,16,90,39,7);
                if(!small) Line(g,Mix(code,Color.White,.75f),2,13,14,31,14);
            }
            using(var gradient=new LinearGradientBrush(new Rectangle(0,2,100,96),Mix(code,ink,.1f),ink,72f))
                g.FillPath(gradient,face);
            g.SetClip(face);
            if(art) Scene(g,theme,accent,ink,plain||app,small);
            if(!plain) {
                float x=(app||!art||small)?50:64,y=app?50:55;
                float scale=app?1.52f:small?1.32f:1;
                if(art) Disc(g,Color.FromArgb(215,ink),x,y,app?67:small?60:47);
                var state=g.Save();
                g.TranslateTransform(x,y); g.ScaleTransform(scale,scale);
                Badge(g,category,ink); g.Restore(state);
            }
            g.ResetClip();
            using(var p=new Pen(app?hi:Mix(code,Color.White,.31f),small?4:2.1f)) {
                p.LineJoin=LineJoin.Round; g.DrawPath(p,face);
            }
        }
        return b;
    }
}
'@
    } finally { [Threading.Monitor]::Exit($lock) }
}

function Save-GRIco([string]$Path, [scriptblock]$Draw) {
    # ICO with PNG-compressed entries (supported since Windows Vista).
    $sizes = 256, 128, 96, 64, 48, 32, 24, 16
    $pngs = foreach ($s in $sizes) { $b = & $Draw $s; $ms = New-Object IO.MemoryStream; $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose(); , $ms.ToArray(); $ms.Dispose() }
    $ms = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $ms
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $s = $sizes[$i]; $len = $pngs[$i].Length
        $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$len); $w.Write([uint32]$offset)
        $offset += $len
    }
    foreach ($p in $pngs) { $w.Write($p) }
    $w.Flush(); $new = $ms.ToArray(); $w.Close()
    # only rewrite when the icon changed (keeps Explorer's cache steady); an icon in use by an open window is just left as it is
    if ((Test-Path -LiteralPath $Path) -and [Linq.Enumerable]::SequenceEqual([byte[]][IO.File]::ReadAllBytes($Path), [byte[]]$new)) { return }
    try { [IO.File]::WriteAllBytes($Path, $new) } catch {
        if (-not (Test-Path -LiteralPath $Path)) { throw }
        Write-Warning "Could not refresh $Path. $($_.Exception.Message)"
    }
}


# Format accents complement the category badges. Unlisted formats inherit their category color.
$script:FileColors = @{
    pdf='#FF5E65'; doc='#75ACFF'; docx='#67A2FF'; xls='#55D98C'; xlsx='#44D788'; csv='#72E7A8'
    ppt='#FF8F68'; pptx='#FF855A'; txt='#A9CBEC'; rtf='#A9B4FB'; md='#8CBFFC'
    jpg='#FF93CB'; jpeg='#FF93CB'; png='#74E7CE'; gif='#D786FA'; bmp='#FFB07D'; webp='#61E8EC'
    mp3='#FF7BBD'; flac='#A88DFF'; wav='#67DCFF'; m4a='#FE8F89'
    mp4='#D98CFF'; mkv='#82A3FA'; mov='#87DFF6'; avi='#CD93FF'; webm='#78D7F7'
    zip='#FFB477'; rar='#D78AFA'; '7z'='#B2C7E4'; tar='#E6AF8F'; gz='#C6A7FF'
}
function New-GRFileIcon {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9]{1,12}$')][string]$Extension,
        [Parameter(Mandatory)][string]$Category,
        [Parameter(Mandatory)][string]$Path
    )
    Initialize-GRIconRenderer
    $accent = $script:Illustrated[$Name]
    if ($script:Classic[$Name]) { $accent = $script:Classic[$Name][0] }
    if (-not $accent) { $accent = '#8B5CF6' }
    $code = $script:FileColors[$Extension]
    if (-not $code) { $code = $script:Categories[$Category] }
    if (-not $code) { $code = $script:Categories['Other'] }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Path)))
    Save-GRIco $Path { param($size) [PCTunerIcon]::FileCard($size, $Category, $Name, $code, $accent, $Extension) }
}

function Get-GRIconPath([string]$Category, [string]$Palette = 'Default') {
    if (-not $script:Categories.Contains($Category) -and $Category -ne 'GameReady') { $Category = 'Other' }
    if ($script:Illustrated[$Palette] -or $script:Classic[$Palette]) { return Join-Path $script:IconDir "Palettes\$Palette\$Category.ico" }
    Join-Path $script:IconDir "$Category.ico"
}

function Update-GRIcons { Update-GRIconPalette 'Default' }

function Update-GRIconPalette([string]$Name) {
    Initialize-GRIconRenderer
    $classic = $script:Classic[$Name]
    $accent = $script:Illustrated[$Name]
    if ($classic) { $accent = $classic[0] }
    if (-not $accent) { $Name = 'Default'; $accent = '#8B5CF6' }
    $dir = Split-Path -Parent (Get-GRIconPath 'Default' $Name)
    [void][IO.Directory]::CreateDirectory($dir)
    $i = 0
    foreach ($k in @($script:Categories.Keys) + 'GameReady') {
        $code = $script:Categories[$k]
        if ($classic) { $code = $classic[$i % $classic.Count] }
        if ($k -eq 'GameReady' -or ($k -eq 'Default' -and $Name -ne 'Default')) { $code = $accent }
        Save-GRIco (Join-Path $dir "$k.ico") { param($size) [PCTunerIcon]::Draw($size, $k, $Name, $code, $accent) }
        $i++
    }
    $dir
}

function Save-GRIconPreview([string]$Path, [string]$Palette = 'Default') {
    $dir = Update-GRIconPalette $Palette
    $keys = @($script:Categories.Keys) + 'GameReady'
    $bmp = New-Object Drawing.Bitmap 720, 560
    $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.ColorTranslator]::FromHtml('#202020'))
    $font = New-Object Drawing.Font('Segoe UI', 10)
    try {
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $k = $keys[$i]; $x = ($i % 6) * 120; $y = [math]::Floor($i / 6) * 140
            $icon = [Drawing.Icon]::new((Join-Path $dir "$k.ico"), 96, 96)
            $image = [Drawing.Bitmap]::FromHicon($icon.Handle)
            try { $g.DrawImage($image, ($x+12), ($y+8), 96, 96) } finally { $image.Dispose(); $icon.Dispose() }
            $g.DrawString($k, $font, [Drawing.Brushes]::White, $x + 10, $y + 112)
        }
        $bmp.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $font.Dispose(); $g.Dispose(); $bmp.Dispose() }
}

Export-ModuleMember -Function *-GR*
