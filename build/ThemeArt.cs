// Build from the project root using Windows PowerShell:
// & "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /optimize /out:"$env:TEMP\ThemeArt.exe" build\ThemeArt.cs
// & "$env:TEMP\ThemeArt.exe"
// All landscapes are generated here. The wallpaper, gallery, and icon files need no runtime dependencies.
using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Threading.Tasks;

class ThemeArt {
    static readonly string[] Names = { "Vesper","Aurora","Outrun","Abyss","Solstice" };
    static readonly int[] Accents = { 0xB179FF,0x37E5B1,0xFF5298,0x32C7FA,0xFFAA49 };
    struct RGB {
        public double r,g,b;
        public RGB(double red,double green,double blue) { r=red; g=green; b=blue; }
        public static implicit operator RGB(int a) { return new RGB(a>>16,(a>>8)&255,a&255); }
        public static RGB operator *(RGB c,double k) { return new RGB(c.r*k,c.g*k,c.b*k); }
        public static RGB operator +(RGB a,RGB b) { return new RGB(a.r+b.r,a.g+b.g,a.b+b.b); }
        public Color Draw { get { return Color.FromArgb(Channel(r),Channel(g),Channel(b)); } }
        public int Pixel(double noise) { return Channel(r+noise)*65536+Channel(g+noise)*256+Channel(b+noise); }
        static int Channel(double x) { return x>=255?255:x<=0?0:(int)x; }
    }
    static double Sin(double x) { return Math.Sin(x); }
    static double Abs(double x) { return Math.Abs(x); }
    static double Exp(double x) { return Math.Exp(-Abs(x)); }
    static double Sq(double x) { return x*x; }
    static double Length(double x,double y) { return Math.Sqrt(x*x+y*y); }
    static double Sat(double t) { return t<0?0:t>1?1:t; }
    static double Smooth(double t) { t=Sat(t); return t*t*(3-2*t); }
    static double Lerp(double a,double b,double t) { return a+(b-a)*t; }
    static RGB Mix(RGB a,RGB b,double t) { return a*(1-Sat(t))+b*Sat(t); }
    static double Frac(double x) { return x-Math.Floor(x); }
    static double Hash(int x,int y) {
        uint h=(uint)(x*1597334677+y*3812015801);
        h=(h^(h>>16))*0x7feb352d; h=(h^(h>>15))*0x846ca68b;
        return (h^(h>>16))/4294967296.0;
    }
    static double N(double x,double y=0) {
        int i=(int)Math.Floor(x),j=(int)Math.Floor(y);
        double u=Smooth(x-i),v=Smooth(y-j);
        return Lerp(Lerp(Hash(i,j),Hash(i+1,j),u),Lerp(Hash(i,j+1),Hash(i+1,j+1),u),v);
    }
    static double Fractal(double x,double y=0,int iterations=6) {
        double n=0,a=.5;
        for(int i=0;i<iterations;i++) { n+=a*N(x,y); x=x*2.08+23; y=y*2.02+17; a*=.53; }
        return n;
    }
    static RGB Stars(double x,double y) {
        double value=0;
        for(int i=0;i<3;i++) {
            double f=18*(1<<i),u=x*f,v=y*f;
            int a=(int)Math.Floor(u),b=(int)Math.Floor(v);
            double t=Hash(a,b);
            if(t<.76) continue;
            double dx=(Frac(u)-.1-.8*Hash(a+19,b))/f,dy=(Frac(v)-.1-.8*Hash(a,b+93))/f;
            double d=Length(dx,dy)*1200;
            value+=Math.Pow(t,10)*(Exp(Sq(d*(.8+i*.27)))+.15*Exp(d*.35));
            if(i==0 && t>.964) value+=.5*Exp(Math.Min(Abs(dx),Abs(dy))*4500+d*.18);
        }
        return (RGB)0xD5E4FF*value;
    }

    // Violet corona and low-angle lake reflection.
    static RGB Vesper(double x,double y) {
        double u=x-.065,v=y-.405,rad=Length(u,v),d=rad-.219;
        double lake=y-.69;
        if(lake>0) {
            double shift=N(30*u,1000*lake)-.5;
            double ripple=Fractal(22*u+shift,1200*lake,4);
            double l=Exp(Abs(u+shift*.19)*6.5 + lake*10);
            return (RGB)0x080517+(RGB)0x7B26FF*(l*(.6+ripple))+(RGB)0xFF9BFF*(l*Sq(Sat(2.4*ripple-1.08))*2.2);
        }
        double angle=Math.Atan2(v,u);
        double hot=Sq(.5+.5*Sin(angle+2.5));
        double glow=Exp(d*6);
        RGB c=Mix(0x040411,0x381083,glow)+Stars(x,y);
        double cloud=Fractal(4*x,9*y);
        c+=(RGB)0x842CCB*(Sq(cloud)*glow);
        double streak=Fractal(angle*54,rad*6,4);
        c+=(RGB)0x8030FF*(glow*(.17+.8*hot+.5*streak));
        c+=(RGB)0xE56AFF*(Exp(d*54)*(.4+hot)+Exp(d*21)*streak*hot);
        if(d<0) {
            c=Mix(0x060211,0x291151,Exp(22*d)*(.35+hot));
            c+=(RGB)0x913CFF*(Exp(d*79)*(.6+hot));
        }
        c+=(RGB)0xFFCEFF*(Exp(d*760)*(1.3+2*hot));
        c+=(RGB)0x964CFF*Exp(32*(y-.66)+Sq(3*u));
        for(int i=0;i<4;i++) {
            double ridge=.70+.028*i-Abs(u)*.32-.125*Fractal(9*x+12*i,20+i,8);
            if(y>=ridge) {
                double light=Exp(Abs(u)*4+i*.52);
                c=Mix(0x070512,0x7829D8,light)+(RGB)0xB888FF*(Exp((y-ridge)*450)*.45*light);
                c+=(RGB)0xC459FC*(Exp(22*(y-.69))*light*.44);
            }
        }
        return c;
    }

    // Flowing auroral curtains above glacial peaks.
    static RGB Aurora(double x,double y) {
        RGB c=Mix(0x030916,0x165577,Sq(y/.65)) + Stars(x,y)*.86;
        double trace=x+.23*y;
        for(int i=0;i<3;i++) {
            double q=trace-.15*i;
            double floor=.39+.115*Sin(6.6*q+.5*i)+.055*Sin(12*q+.95)+.14*x+.034*Sin(17*q+.4)+.04*i;
            double h=floor-y;
            double ridge=Fractal(q*27,i*13,5);
            double strength=(.25+ridge*.72+.25*N(550*q,24*i)+.13*N(1450*q,43*i));
            strength*=Exp(Sq((x+.08-.14*i)*1.9))*(i==0?.97:i==1?.68:.39);
            double wave=Exp(h*(h>0?5.8:38));
            c+=Mix(0x31FEB3,0x585ACF,Sat(h*4.9))* (wave*strength);
            c+=(RGB)0x5EFAA3*(Exp(h*55)*strength);
        }
        c+=(RGB)0x00CDAA*(.5*Exp(20*(y-.62)));
        for(int i=0;i<4;i++) {
            double u=x+.19*Sin(i+1)-.28;
            double m=Fractal(8*u+i*7,55+i,9);
            double ridge=.71+.065*i-.23*m-.18*Abs(u);
            double s=y-ridge;
            if(s<0) continue;
            c=Mix(0x050B18,0x307185,Exp(i*.6)*.86);
            double peak=Fractal(85*u+25*s,i+21);
            double snow=Sat((peak-.37)*6-s*30)*Sat((m-.35)*4)*Exp(i*.9);
            c+=Mix(0x87B2CA,0x68FFD8,(x+.4))*(snow*Exp(s*10));
            c+=(RGB)0x328391*(Exp((y-.7-i*.042)*24)*.39*Exp(i*.7));
        }
        return c;
    }

    // Outrun at dusk. Three simple ridgelines and a single band of sunlight.
    static RGB Outrun(double x,double y) {
        const double horizon=.628;
        double h=y-horizon;
        if(h>0) {
            double q=Smooth(h/.32);
            double streak=N(x*28,650*h)-.5;
            double f=Exp(Sq(x*(9+14*h)+streak*.56)+h*9);
            RGB water=Mix(0x48204D,0x08061A,Smooth(h/.135));
            water+= (RGB)0xF03497*(.38*Exp(5*Abs(x)+h*12));
            water+= (RGB)0xFF5366*(f*(.57+streak*.82));
            for(int j=0;j<20;j++) {
                double d=.0012+j*.005+j*j*.00026;
                double center=(Hash(j,3)-.5)*(.025+d*.68);
                double width=(.012+.115*Hash(4,j))*Exp(6*d);
                double line=Smooth((width-Abs(x-center))*640)*Smooth((.0009+d*.007-Abs(h-d))*1200);
                water=Mix(water,0xFFBE80,line*(1-q)*Exp(6*d));
            }
            return water;
        }
        double r=Length(x,y-.422);
        RGB sky=Mix(0x0B0824,0x642264,Smooth(y/.63));
        sky=Mix(sky,0xFC486C,Smooth((y-.28)/.36)*Exp(1.9*Sq(x)));
        sky+=(RGB)0xFB3554*(.36*Exp(Sq(r*3.4)));
        RGB sun=Mix(0xFFE699,0xFF5672,Smooth((y-.26)/.32));
        double mask=Smooth((.154-r)*970);
        for(int i=0;i<5;i++)
            mask*=Smooth((Abs(y-(.438+.025*i))-.0019-.00078*i)*1150);
        RGB c=Mix(sky,sun,mask);
        for(int i=0;i<3;i++) {
            double t=.572+i*.044-Abs(x)*(.167+.031*i);
            t+=.024*Sin(11*x+2.3*i)+.013*Sin(23*x+i)-.042*(N(x*12,18*i)-.5);
            double light=Exp(3.2*Abs(x));
            RGB band=i==0?Mix(0x3D195C,0xB93675,light):i==1?Mix(0x20113F,0x652363,light):Mix(0x0B0824,0x25113F,light);
            c=Mix(c,band,Smooth((y-t)*880));
        }
        return c;
    }

    // Subsurface bioluminescence with a woven packet of curling filaments.
    static RGB Abyss(double x,double y) {
        RGB c=Mix(0x010714,0x003764,Exp(Sq(2*x)+Sq(4*(y-.41))));
        double v=y-.5;
        for(int i=0;i<5;i++) {
            double a=x*4.9+.9*i+.35*Sin(8*x);
            double crest=.195*Sin(a)+.082*Sin(1.7*a+.45)+.012*i+.04*x;
            double f=1.2+Sin(x*6+i*.3);
            double d=v-crest;
            double w=(.065+f*.08);
            double t=d/w;
            double envelope=Exp(Sq(1.75*x)+.38*i);
            double line=Abs(Frac((t+.33*Sin(2*t+x*5))*13+.5)-.5);
            double glow=Exp(Sq(t*1.35));
            double dots=Exp(Sq(line*23)+Sq((Frac((x+.12*y)*196)-.5)*9));
            c+=Mix(0x204CE7,0x12CFFD,.5+.48*Sin(4*x+i))*(envelope*(.24*glow+.49*Exp(25*d)+1.2*Exp(line*13)*glow));
            c+=(RGB)0xA2FFFD*(envelope*(2*dots*glow+.85*Exp(d*500)));
        }
        return c+Stars(x*1.28,y*1.28)*(.56*Exp(Sq(x*2)+Sq(v*4)));
    }

    // Saffron sun over rolling layers of sand, cut by contour lines.
    static RGB Solstice(double x,double y) {
        double u=x-.23,v=y-.356;
        double r=Length(u,v);
        RGB c=Mix(0x120E20,0xDA5834,Smooth(y/.69)) + Stars(x,y)*.42;
        c+=(RGB)0xF7952B*(Exp(Sq(2.2*u)+Sq(5*v))*.82);
        if(r<.126) c=Mix(0xFFEEBD,0xFF9938,(v+.126)/.23);
        double haze=Fractal(3*x,44*y);
        c+= (RGB)0xFFCE79*(Sq(haze)*Exp(11*(y-.43))*.33);
        for(int i=0;i<8;i++) {
            double a=5*x+2.8*i;
            double ridge=.446+.059*i+(.038+.005*i)*Sin(a)+.04*Sin(x*2.4+i*1.2)+.021*Sin(a*1.54);
            if(i==0) ridge-=Fractal(x*20,13)*.045;
            double s=y-ridge;
            if(s<0) continue;
            double lit=Exp(.25*i+.58*Abs(u));
            double t=Smooth(.48+.58*Sin(a+1.57));
            c=Mix(0x140D19,0xEF622E,lit*(.7+.3*t));
            c+=(RGB)0xFFB63D*(lit*Exp(26*s)*(.42+.64*t));
            c+=(RGB)0xFFCB7A*(.63*Exp(510*s)*(.21+.72*t));
            if(i>1) c+=(RGB)0xFF9449*(.44*Exp(Abs(Frac(Math.Sqrt(s)*31+x*i+.5)-.5)*15)*Exp(19*s)*(.19+.81*t));
        }
        return c;
    }

    static Bitmap Wallpaper(int id,int width,int height) {
        var b=new Bitmap(width,height,PixelFormat.Format32bppRgb);
        var pixels=new int[width*height];
        Parallel.For(0,height,j=>{
            double y=(j+.5)/height;
            for(int i=0;i<width;i++) {
                double x=(i+.5-.5*width)/height;
                RGB c;
                switch(id) {
                    case 0: c=Vesper(x,y);break;
                    case 1: c=Aurora(x,y);break;
                    case 2: c=Outrun(x,y);break;
                    case 3: c=Abyss(x,y);break;
                    default: c=Solstice(x,y);break;
                }
                // Leave room for icons and the bottom-right live readout.
                double shade=.84*Smooth((y-.61)*5)*Smooth((x+.03)*3.1);
                double vignette=.53*Smooth((Abs(x)-.36)*2.12)+.43*Smooth((y-.76)*4);
                c=Mix(c,0x050511,shade);
                c=Mix(c,0x030410,vignette);
                pixels[j*width+i]=c.Pixel((Hash(i,j)-.5)*(id==4?5:1.55));
            }
        });
        var data=b.LockBits(new Rectangle(0,0,width,height),ImageLockMode.WriteOnly,b.PixelFormat);
        Marshal.Copy(pixels,0,data.Scan0,pixels.Length);
        b.UnlockBits(data);
        if(id==4) {
            using(var g=Graphics.FromImage(b)) {
                g.SmoothingMode=SmoothingMode.AntiAlias;
                g.TranslateTransform(width*.5f,0); g.ScaleTransform(height/1000f,height/1000f);
                {
                    for(int i=0;i<7;i++) {
                        var state=g.Save();
                        g.TranslateTransform(28+i*26,357-7*i+(float)Hash(i,4)*38);
                        g.RotateTransform((float)Hash(i,7)*39-33);
                        float scale=.42f+(float)Hash(i,3)*.65f;
                        g.ScaleTransform(scale,scale);
                        using(var ink=new Pen(Color.FromArgb(207,49,22,25),2.2f)) {
                            g.DrawBezier(ink,-13,-5,-5,-4,-1,1,0,3);
                            g.DrawBezier(ink,0,3,2,-1,11,-4,15,-3);
                        }
                        g.Restore(state);
                    }
                }
            }
        }
        return b;
    }
    static Bitmap Bin(int id,int size,bool full) {
        var b=new Bitmap(size,size,PixelFormat.Format32bppArgb);
        RGB tint=Accents[id], dark=0x070817;
        using(var g=Graphics.FromImage(b)) {
            g.SmoothingMode=SmoothingMode.AntiAlias;
            g.ScaleTransform(size/256f,size/256f);
            var shape=new GraphicsPath();
            shape.AddLine(43,70,62,207);
            shape.AddBezier(62,207,66,235,190,235,194,207);
            shape.AddLine(194,207,213,70);
            shape.CloseFigure();
            using(var gradient=new LinearGradientBrush(new Rectangle(42,70,171,166),Mix(dark,tint,.59).Draw,Mix(dark,tint,.20).Draw,68f))
            using(var edge=new Pen(Mix(tint,0xFFFFFF,.32).Draw,6)) {
                g.FillPath(gradient,shape); g.DrawPath(edge,shape);
                using(var fill=new SolidBrush(Mix(dark,tint,.14).Draw))
                    g.FillEllipse(fill,43,38,170,59);
                g.DrawEllipse(edge,43,38,170,59);
                foreach(int i in new int[]{-1,0,1}) {
                    if(full) {
                        var state=g.Save();
                        g.TranslateTransform(128+36*i,75);
                        g.RotateTransform(20*i-5);
                        using(var paper=new SolidBrush(Mix(tint,0xFFFFFF,.49+.16*i).Draw)) {
                            g.FillRectangle(paper,-21,-65+Math.Abs(i)*15,43,72);
                        }
                        using(var stroke=new Pen(Mix(dark,tint,.59).Draw,4))
                            for(int row=0;row<3;row++) g.DrawLine(stroke,-12,-36+row*9,13,-36+row*9);
                        g.Restore(state);
                    }
                }
                if(full) {
                    var front=new GraphicsPath();
                    front.AddArc(43,38,170,59,0,180);
                    front.AddLine(43,67,48,107);
                    front.AddLine(48,107,208,107);
                    front.AddLine(208,107,213,67);
                    g.FillPath(gradient,front);
                    g.DrawArc(edge,43,38,170,59,0,180);
                    front.Dispose();
                }
                using(var pen=new Pen(Mix(tint,0xFFFFFF,.83).Draw,12)) {
                    pen.StartCap=LineCap.Round; pen.EndCap=LineCap.Round;
                    for(int i=-1;i<=1;i++) g.DrawLine(pen,128+32*i,130,128+27*i,189);
                }
            }
            shape.Dispose();
        }
        return b;
    }
    static void WriteBin(int id,string dir,bool full) {
        string path=dir+(full?"/recycle_full":"/recycle_empty");
        int[] sizes={256,128,64,48,32,24,16};
        byte[][] images=new byte[sizes.Length][];
        using(var w=new BinaryWriter(File.Create(path+".ico"))) {
            w.Write((short)0);w.Write((short)1);w.Write((short)sizes.Length);
            int offset=6+16*sizes.Length;
            for(int i=0;i<sizes.Length;i++) {
                int s=sizes[i];
                using(var b=Bin(id,s,full))
                using(var stream=new MemoryStream()) {
                    b.Save(stream,ImageFormat.Png);
                    images[i]=stream.ToArray();
                }
                if(i==0) File.WriteAllBytes(path+".png",images[i]);
                w.Write((byte)s);w.Write((byte)s);w.Write((short)0);
                w.Write((short)1);w.Write((short)32);w.Write(images[i].Length);w.Write(offset);
                offset+=images[i].Length;
            }
            foreach(var img in images) w.Write(img);
        }
    }

    static void Main(string[] args) {
        bool outrunOnly=Array.IndexOf(args,"--outrun")>=0;
        Directory.CreateDirectory("docs");
        using(var gallery=new Bitmap(1344,456))
        using(var g=Graphics.FromImage(gallery)) {
            g.Clear(Color.FromArgb(11,11,18));
            g.InterpolationMode=InterpolationMode.HighQualityBicubic;
            g.TextRenderingHint=System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            for(int id=0;id<Names.Length;id++) {
                string dir="Themes/"+Names[id];
                Directory.CreateDirectory(dir);
                using(var art=Wallpaper(id,960,540)) {
                    if(!outrunOnly || id==2) art.Save(dir+"/preview.png",ImageFormat.Png);
                    int x=id==0?16:672+328*((id-1)%2);
                    int y=id<=2?16:234;
                    int width=id==0?640:320,height=id==0?360:180;
                    g.DrawImage(art,x,y,width,height);
                    using(var dot=new SolidBrush(((RGB)Accents[id]).Draw))
                    using(var label=new Font("Segoe UI Semibold",id==0?28:17,GraphicsUnit.Pixel)) {
                        g.FillEllipse(dot,x+3,y+height+(id==0?23:10),id==0?17:10,id==0?17:10);
                        g.DrawString(Names[id],label,Brushes.White,x+(id==0?27:18),y+height+(id==0?12:3));
                    }
                }
                if(!outrunOnly) { WriteBin(id,dir,false); WriteBin(id,dir,true); }
                Console.WriteLine(Names[id]+" preview ready");
            }
            gallery.Save("docs/themes.jpg",ImageFormat.Jpeg);
        }
        if(Array.IndexOf(args,"--preview")>=0) return;
        for(int id=0;id<Names.Length;id++) {
            if(outrunOnly && id!=2) continue;
            using(var b=Wallpaper(id,2880,1620)) b.Save("Themes/"+Names[id]+"/wall_2880x1620.png",ImageFormat.Png);
            using(var b=Wallpaper(id,2560,1600)) b.Save("Themes/"+Names[id]+"/wall_2560x1600.png",ImageFormat.Png);
            Console.WriteLine(Names[id]+" ready");
        }
    }
}
