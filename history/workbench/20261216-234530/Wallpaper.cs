using System;
using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

public static class Wallpaper {
    static int exporting; public static bool Saving {get{return exporting>0;}}
    const int MaxSide=2560;
    const long MaxPixels=40000000,MaxBytes=32L*1024*1024;
    static readonly string[] Effects={"柔和光点","细雨","飘雪"};

    public static void Open(System.Windows.Window owner,string path) {
        if(String.IsNullOrWhiteSpace(path))path=Pick(owner);
        if(!String.IsNullOrWhiteSpace(path))new Editor(owner,path).Show();
    }

    static string Pick(Window owner) {
        var picker=new OpenFileDialog{Title="选择壁纸图片",Multiselect=false,CheckFileExists=true,
            DereferenceLinks=false,Filter="图片文件|*.jpg;*.jpeg;*.jfif;*.png;*.bmp;*.gif;*.webp"};
        return (owner!=null && owner.IsVisible?picker.ShowDialog(owner):picker.ShowDialog())==true?picker.FileName:null;
    }

    static string LocalPath(string path) {
        if(String.IsNullOrWhiteSpace(path) || path.StartsWith(@"\\") || path.StartsWith("//"))
            throw new InvalidDataException("请选择保存在本机的文件。");
        if(path.IndexOf("://",StringComparison.Ordinal)>=0)
            throw new InvalidDataException("请选择本机图片或保存位置，不能使用网络地址。");
        string file=Path.GetFullPath(path);
        string root=Path.GetPathRoot(file);
        if(root.Length!=3 || file.IndexOf(':',2)>=0 || new DriveInfo(root).DriveType==DriveType.Network)
            throw new InvalidDataException("请选择本机磁盘上的文件。");
        return file;
    }

    static int Orientation(BitmapFrame frame) {
        try {
            var data=frame.Metadata as BitmapMetadata;
            if(data!=null)return Convert.ToInt32(data.GetQuery("/app1/ifd/{ushort=274}"));
        }catch(NotSupportedException){}catch(ArgumentException){}catch(InvalidOperationException){}
        catch(System.Runtime.InteropServices.COMException){}catch(FormatException){}catch(InvalidCastException){}
        return 1;
    }

    // Decode only a bounded first frame. Copy pixels into a fresh bitmap so no
    // EXIF, source URL, file handle or untrusted container data reaches the page.
    internal static BitmapSource ReadImage(string path) {
        string file=LocalPath(path);
        string ext=Path.GetExtension(file).ToLowerInvariant();
        if(Array.IndexOf(new[]{".png",".jpg",".jpeg",".jfif",".bmp",".gif",".webp"},ext)<0)
            throw new InvalidDataException("请选择 PNG、JPEG、BMP、GIF 或系统可解码的 WebP 图片。");
        var info=new FileInfo(file);
        if(!info.Exists || (info.Attributes&FileAttributes.ReparsePoint)!=0)
            throw new InvalidDataException("图片不存在或为链接，请选择本机图片文件。");
        using(var stream=File.OpenRead(file)) {
            if(stream.Length<8 || stream.Length>MaxBytes)
                throw new InvalidDataException("请选择大小不超过 32 MB 的有效图片。");
            var decoder=BitmapDecoder.Create(stream,BitmapCreateOptions.IgnoreColorProfile|BitmapCreateOptions.DelayCreation,BitmapCacheOption.None);
            var frame=decoder.Frames[0];
            int w=frame.PixelWidth,h=frame.PixelHeight;
            if(w<=0 || h<=0 || Math.Max(w,h)>16384 || (long)w*h>MaxPixels)
                throw new InvalidDataException("原图过大，请将长边缩至 16384 像素以内，且不超过 4000 万像素。");
            int orientation=decoder is JpegBitmapDecoder?Orientation(frame):1;
            double scale=Math.Min(1,Math.Min((double)MaxSide/Math.Max(w,h),Math.Sqrt(4194304d/((long)w*h))));
            if(scale*Math.Min(w,h)<1)throw new InvalidDataException("图片过窄，请先裁剪后再试。");
            stream.Position=0;
            var decoded=new BitmapImage();
            decoded.BeginInit();
            decoded.CacheOption=BitmapCacheOption.OnLoad;
            decoded.CreateOptions=BitmapCreateOptions.IgnoreColorProfile;
            decoded.StreamSource=stream;
            if(scale<1) {
                if(w>=h)decoded.DecodePixelWidth=(int)(w*scale);
                else decoded.DecodePixelHeight=(int)(h*scale);
            }
            decoded.EndInit();
            BitmapSource source=decoded;
            if(orientation>=2 && orientation<=8) {
                var transforms=new[]{Matrix.Identity,Matrix.Identity,new Matrix(-1,0,0,1,0,0),
                    new Matrix(-1,0,0,-1,0,0),new Matrix(1,0,0,-1,0,0),new Matrix(0,1,1,0,0,0),
                    new Matrix(0,1,-1,0,0,0),new Matrix(0,-1,-1,0,0,0),new Matrix(0,-1,1,0,0,0)};
                source=new TransformedBitmap(source,new MatrixTransform(transforms[orientation]));
            }
            w=source.PixelWidth;h=source.PixelHeight;
            if(w>MaxSide || h>MaxSide || w<=0 || h<=0 || (long)w*h>4194304)
                throw new InvalidDataException("这张图片无法安全缩放，请换一张较小的图片。");
            var pixels=new byte[w*h*4];
            new FormatConvertedBitmap(source,PixelFormats.Bgra32,null,0).CopyPixels(pixels,w*4,0);
            var result=BitmapSource.Create(w,h,96,96,PixelFormats.Bgra32,null,pixels,w*4);
            result.Freeze();
            return result;
        }
    }

    static byte[] Encode(BitmapSource source,out string mime) {
        // Keep transparency and flat artwork lossless. Use JPEG for photographs.
        int stride=source.PixelWidth*4,flat=0;
        var line=new byte[stride];
        bool alpha=false;
        for(int y=0;y<source.PixelHeight && !alpha;y++) {
            source.CopyPixels(new Int32Rect(0,y,source.PixelWidth,1),line,stride,0);
            for(int i=0;i<stride;i+=4) {
                if(line[i+3]!=255){alpha=true;break;}
                if(i>0 && line[i]==line[i-4] && line[i+1]==line[i-3] && line[i+2]==line[i-2])flat++;
            }
        }
        bool lossless=alpha || flat>source.PixelWidth*source.PixelHeight/2;
        mime=lossless?"image/png":"image/jpeg";
        BitmapEncoder encoder=lossless?(BitmapEncoder)new PngBitmapEncoder():new JpegBitmapEncoder{QualityLevel=92};
        encoder.Frames.Add(BitmapFrame.Create(source));
        using(var buffer=new MemoryStream()) {
            encoder.Save(buffer);
            return buffer.ToArray();
        }
    }

    internal static void SaveHtml(string path,BitmapSource source,int effect) {
        if(effect<0 || effect>=Effects.Length)throw new ArgumentOutOfRangeException("effect");
        string file=LocalPath(path);
        if(!String.Equals(Path.GetExtension(file),".html",StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("请将壁纸保存为 .html 文件。");
        bool replace=File.Exists(file);
        if(replace && (File.GetAttributes(file)&FileAttributes.ReparsePoint)!=0)
            throw new InvalidDataException("请换一个文件名，避免覆盖链接。");
        string mime,hash;
        byte[] encoded=Encode(source,out mime);
        string js=Script.Replace("\r\n","\n").Replace('\r','\n');
        using(var sha=SHA256.Create())hash=Convert.ToBase64String(sha.ComputeHash(Encoding.UTF8.GetBytes(js)));
        string temp=Path.Combine(Path.GetDirectoryName(file),"."+Guid.NewGuid().ToString("N")+".tmp");
        try {
            using(var stream=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            using(var writer=new StreamWriter(stream,new UTF8Encoding(false))) {
                writer.Write(PageStart.Replace("@HASH@",hash).Replace("@EFFECT@",effect.ToString(System.Globalization.CultureInfo.InvariantCulture)));
                writer.Write("data:"+mime+";base64,");
                writer.Write(Convert.ToBase64String(encoded));
                writer.Write(PageBody);
                writer.Write(js);
                writer.Write("</script></body></html>");
            }
            if(replace)File.Replace(temp,file,null);else File.Move(temp,file);
        }finally{
            if(File.Exists(temp))try{File.Delete(temp);}catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }

    sealed class Editor {
        readonly Window win;
        readonly Preview preview=new Preview();
        readonly Button pick=new Button{Content="换一张",FontSize=13,Padding=new Thickness(12,7,12,7)};
        readonly Button save=new Button{Content="保存 HTML…",IsDefault=true,MinWidth=118,Padding=new Thickness(16,9,16,9)};
        readonly Button cancel=new Button{Content="取消",IsCancel=true,Padding=new Thickness(16,9,16,9),Margin=new Thickness(0,0,6,0)};
        readonly Button[] choices=new Button[Effects.Length];
        readonly TextBlock status=new TextBlock{FontSize=13,VerticalAlignment=VerticalAlignment.Center,TextWrapping=TextWrapping.Wrap};
        readonly Brush muted=Ink("#706A65"),accent=Ink("#B03322"),pale=Ink("#FDF1EE"),line=Ink("#E9E5E0");
        readonly DispatcherTimer timer=new DispatcherTimer(DispatcherPriority.Background);
        readonly Stopwatch time=new Stopwatch();
        bool writing;

        static Brush Ink(string rgb) {
            var brush=(Brush)new BrushConverter().ConvertFromString(rgb);brush.Freeze();return brush;
        }
        public Editor(Window owner,string path) {
            var area=SystemParameters.WorkArea;
            bool hosted=owner!=null && owner.IsVisible;
            win=new Window{Title="制作动态壁纸",Width=Math.Min(508,area.Width*.94),Height=Math.Min(514,area.Height*.91),
                MinWidth=Math.Min(352,area.Width*.9),MinHeight=Math.Min(360,area.Height*.88),
                Background=Brushes.White,Foreground=Ink("#282625"),FontSize=14,UseLayoutRounding=true,
                WindowStartupLocation=hosted?WindowStartupLocation.CenterOwner:WindowStartupLocation.CenterScreen,
                FontFamily=owner!=null?owner.FontFamily:new FontFamily("Segoe UI, Microsoft YaHei UI"),ShowInTaskbar=!hosted};
            if(hosted)win.Owner=owner;
            if(owner!=null) {
                var buttons=owner.TryFindResource(typeof(Button)) as Style;
                if(buttons!=null)win.Resources[typeof(Button)]=buttons;
                save.Style=owner.TryFindResource("primary") as Style;
                win.Icon=owner.Icon;
            }
            var root=new DockPanel{Margin=new Thickness(20,14,20,16)};
            var bottom=new WrapPanel{HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,12,0,0)};
            bottom.Children.Add(cancel);bottom.Children.Add(save);
            DockPanel.SetDock(bottom,Dock.Bottom);root.Children.Add(bottom);
            var stack=new StackPanel();
            var head=new DockPanel{Margin=new Thickness(0,0,0,10)};
            DockPanel.SetDock(pick,Dock.Right);head.Children.Add(pick);
            head.Children.Add(new TextBlock{Text="动态壁纸",FontSize=20,FontWeight=FontWeights.SemiBold,
                VerticalAlignment=VerticalAlignment.Center});
            stack.Children.Add(head);
            stack.Children.Add(preview);
            status.Margin=new Thickness(0,8,0,13);stack.Children.Add(status);
            var row=new Grid();
            for(int n=0;n<choices.Length;n++) {
                int index=n;
                row.ColumnDefinitions.Add(new ColumnDefinition());
                var option=choices[n]=new Button{Content=Effects[n],BorderThickness=new Thickness(1),
                    Height=38,Padding=new Thickness(3,5,3,5),Margin=new Thickness(n==0?0:4,0,n==2?0:4,0)};
                option.Click+=delegate{Select(index);};
                Grid.SetColumn(option,n);row.Children.Add(option);
            }
            stack.Children.Add(row);
            stack.Children.Add(new TextBlock{Text="双击保存的 HTML 即可离线播放。打开后可切换特效、全屏或导出一段 12 秒的循环视频。",
                TextWrapping=TextWrapping.Wrap,FontSize=13,LineHeight=20,Foreground=muted,Margin=new Thickness(0,11,0,0)});
            root.Children.Add(new ScrollViewer{Content=stack,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled});
            win.Content=root;
            Select(0);save.IsEnabled=pick.IsEnabled=false;
            timer.Interval=TimeSpan.FromMilliseconds(85);
            timer.Tick+=delegate{preview.Phase=time.Elapsed.TotalSeconds%12/12;preview.InvalidateVisual();};
            win.Activated+=delegate{Animate();};
            win.Deactivated+=delegate{timer.Stop();time.Stop();};
            win.Closing+=delegate(object sender,System.ComponentModel.CancelEventArgs args){if(writing)args.Cancel=true;};
            win.Closed+=delegate{timer.Stop();time.Stop();};
            win.SizeChanged+=delegate{preview.Height=Math.Max(118,Math.Min(335,win.ActualHeight-304));};
            win.Loaded+=async delegate{await Load(path);};
            pick.Click+=async delegate{var next=Pick(win);if(next!=null)await Load(next);};
            save.Click+=async delegate{await Write();};
        }
        public void Show(){if(win.Owner!=null)win.Show();else win.ShowDialog();}
        void Select(int n) {
            preview.Mode=n;preview.InvalidateVisual();
            for(int i=0;i<choices.Length;i++) {
                var b=choices[i];
                b.Background=i==n?pale:Brushes.White;
                b.Foreground=i==n?accent:muted;
                b.BorderBrush=i==n?Ink("#E6B6AC"):line;
                b.FontWeight=i==n?FontWeights.SemiBold:FontWeights.Normal;
                System.Windows.Automation.AutomationProperties.SetName(b,Effects[i]+(i==n?"，已选中":""));
            }
        }
        void Animate() {
            if(win.IsVisible && win.IsActive && preview.Photo!=null && !writing){time.Start();timer.Start();}
        }
        void Report(string message,bool error) {
            status.Text=message;status.Foreground=error?accent:muted;
        }
        async Task Load(string path) {
            save.IsEnabled=pick.IsEnabled=false;timer.Stop();time.Reset();
            preview.Photo=null;preview.Phase=0;preview.InvalidateVisual();
            Report("正在读取图片…",false);
            try {
                var image=await Task.Run(()=>ReadImage(path));
                if(!win.IsVisible)return;
                preview.Photo=new ImageBrush(image){Stretch=Stretch.Uniform};
                preview.InvalidateVisual();
                Report(image.PixelWidth+" × "+image.PixelHeight+" 像素    ·    12 秒循环    ·    原图不变形",false);
            }catch(InvalidDataException ex){Report(ex.Message,true);}
            catch(Exception){Report("无法读取这张图片，请检查文件或换用 PNG、JPEG 图片。",true);}
            finally{pick.IsEnabled=true;save.IsEnabled=preview.Photo!=null;Animate();}
        }
        async Task Write() {
            if(writing || preview.Photo==null)return;
            int mode=preview.Mode;
            var image=(BitmapSource)preview.Photo.ImageSource;
            var picker=new SaveFileDialog{Title="保存离线动态壁纸",AddExtension=true,DefaultExt=".html",OverwritePrompt=true,
                FileName="动态壁纸-"+Effects[mode]+"-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+".html",
                Filter="离线 HTML 壁纸|*.html"};
            if(picker.ShowDialog(win)!=true)return;
            string path=picker.FileName;
            exporting++;writing=true;timer.Stop();((UIElement)win.Content).IsEnabled=false;
            Report("正在生成离线网页…",false);
            try {
                await Task.Run(()=>SaveHtml(path,image,mode));
                writing=false;win.Close();
            }catch(InvalidDataException ex){Report(ex.Message,true);}
            catch(Exception){Report("无法保存，请选择可写的本机文件夹并检查剩余空间。",true);}
            finally{exporting--;writing=false;if(win.IsVisible){((UIElement)win.Content).IsEnabled=true;Animate();}}
        }
    }

    // Lightweight WPF preview. No embedded browser or external runtime required.
    sealed class Preview : FrameworkElement {
        internal ImageBrush Photo;
        internal double Phase;
        internal int Mode;
        readonly Brush dark=new SolidColorBrush(Color.FromRgb(30,33,39));
        readonly Brush glow=new RadialGradientBrush{
            GradientStops=new GradientStopCollection{new GradientStop(Colors.Ivory,0),
                new GradientStop(Color.FromArgb(190,255,226,151),.22),new GradientStop(Color.FromArgb(0,254,193,104),1)}};
        readonly Pen mist=new Pen(new SolidColorBrush(Color.FromRgb(206,225,240)),.85);
        readonly double[,] seeds=new double[126,4];
        public Preview() {
            var random=new Random(83);
            for(int i=0;i<126;i++)for(int n=0;n<4;n++)seeds[i,n]=random.NextDouble();
            System.Windows.Automation.AutomationProperties.SetName(this,"动态壁纸预览");
        }
        protected override void OnRender(DrawingContext dc) {
            double w=ActualWidth,h=ActualHeight;
            if(w<=1 || h<=1)return;
            var rect=new Rect(0,0,w,h);
            dc.DrawRoundedRectangle(dark,null,rect,11,11);
            if(Photo==null)return;
            dc.PushClip(new RectangleGeometry(rect,11,11));
            dc.DrawRectangle(Photo,null,rect);
            double ratio=Photo.ImageSource.Width/Photo.ImageSource.Height;
            double tw=Math.Min(w,h*ratio),th=Math.Min(h,w/ratio);
            dc.PushTransform(new TranslateTransform((w-tw)/2,(h-th)/2));
            dc.PushClip(new RectangleGeometry(new Rect(0,0,tw,th)));
            const double tau=2*Math.PI;
            for(int i=0;i<(Mode==0?38:Mode==1?126:66);i++) {
                double z=seeds[i,0],a=tau*(Phase+seeds[i,1]),x=seeds[i,2]*tw;
                double p=(seeds[i,3]+Phase*(Mode==1?6+(int)(z*10):1+(int)(z*3)))%1;
                double y=p*(th+40)-20;
                if(Mode==0) {
                    double radius=2+z*z*8;
                    dc.PushOpacity(.26+.49*(.5+.5*Math.Sin(2*a)));
                    dc.DrawEllipse(glow,null,new Point(x+12*Math.Cos(a),seeds[i,3]*th+20*Math.Sin(a)),radius,radius);
                }else if(Mode==1) {
                    double length=4+12*z;
                    x=x*1.2-tw*.2*p;
                    dc.PushOpacity(.19+.42*z);
                    dc.DrawLine(mist,new Point(x,y),new Point(x+.22*length,y-length));
                }else{
                    double radius=.55+z*z*2.1;
                    dc.PushOpacity(.38+.48*z);
                    dc.DrawEllipse(Brushes.White,null,new Point(x+12*Math.Sin(2*a),y),radius,radius);
                }
                dc.Pop();
            }
            dc.Pop();dc.Pop();dc.Pop();
        }
    }

    const string PageStart=@"<!doctype html>
<html lang=""zh-CN""><head><meta charset=""utf-8"">
<meta http-equiv=""Content-Security-Policy"" content=""default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'sha256-@HASH@'; connect-src 'none'; media-src blob:; base-uri 'none'; form-action 'none'; object-src 'none'"">
<meta name=""viewport"" content=""width=device-width,initial-scale=1,viewport-fit=cover"">
<title>动态壁纸</title><link rel=""icon"" href=""data:,"">
<style>
*{box-sizing:border-box}
html,body{margin:0;width:100%;height:100%;overflow:hidden;background:#13151a;color:#fbfbfc;font:14px/1.5 ""Segoe UI"",""Microsoft YaHei UI"",sans-serif;color-scheme:dark}
[hidden]{display:none!important}
#scene{position:absolute;inset:0;margin:auto;overflow:hidden;pointer-events:none}
#photo,canvas{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}
#tools{position:fixed;bottom:max(22px,env(safe-area-inset-bottom));left:50%;transform:translateX(-50%);max-width:calc(100% - 24px);width:max-content;z-index:2}
.glass{background:rgba(21,23,29,.87);backdrop-filter:blur(18px);border:1px solid #ffffff24;box-shadow:0 10px 36px #0003,0 1px 5px #0002}
#bar,.line,.modes,button,a{display:flex;align-items:center;justify-content:center;gap:7px}
#bar{border-radius:23px;padding:8px;gap:6px;flex-wrap:wrap;max-height:65vh;overflow:auto}
button,a,select{border:none;cursor:pointer;font:inherit;text-decoration:none;background:none;color:inherit;border-radius:15px;min-height:38px;padding:0 13px;white-space:nowrap;touch-action:manipulation}
button:hover,a:hover{background:#ffffff20}
button:disabled,select:disabled{opacity:.48;cursor:default}
button:focus-visible,a:focus-visible,select:focus-visible{outline:2px solid #ffdbab;outline-offset:-2px}
svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round;flex:none}
.modes{padding:3px;border-radius:17px;background:#ffffff12;gap:0}
.modes button{min-height:34px;color:#dddfe5;padding:0 12px;border-radius:14px}
.modes button[aria-pressed=true]{background:#ffffff2b;color:#fff}
.modes button[aria-pressed=true] svg{color:#ffdcaa}
.action{color:#282420;background:#ffeed8;font-weight:600}
.action:hover{background:#fff7ee}
.square{width:38px;padding:0;flex:none}
#sheet{position:absolute;bottom:calc(100% + 10px);right:0;padding:17px 20px 20px;border-radius:22px;width:min(394px,calc(100vw - 24px));max-height:calc(100vh - 115px);overflow:auto}
.line{justify-content:space-between;flex-wrap:wrap}
h1{font-size:17px;font-weight:600;margin:0}
p{margin:9px 0 13px;color:#d4d6dc;font-size:13px;line-height:1.65}
#spec{font-size:13px;color:#ffe2ba}
select{min-height:34px;background:#3e4148;border:1px solid #ffffff29;padding:0 10px}
#sheet .action{width:100%;margin-top:13px}
#note{margin:10px 0 0;color:#ffe5c5}
progress{display:block;width:100%;height:8px;accent-color:#ffdcaa;margin-top:14px}
#show{position:fixed;right:18px;bottom:18px;border-radius:50%;transition:opacity .22s;z-index:3}
#show.quiet:not(:focus):not(:hover){opacity:0}
body.still{cursor:none}
#toast{position:fixed;left:50%;top:24px;transform:translateX(-50%);padding:10px 18px;border-radius:18px;width:max-content;max-width:90%}
@media(max-width:730px){
 #bar{gap:4px;padding:6px;border-radius:20px}
 #bar button{padding:0 10px}
 #bar .word{display:none}
 #tools{bottom:max(12px,env(safe-area-inset-bottom))}
}
@media(max-width:515px){
 #tools{width:min(342px,calc(100% - 20px))}
 .modes{order:-1;flex-basis:100%}
 .modes button{flex:1;padding:0 5px!important}
 #sheet{max-height:calc(100vh - 134px);padding:12px 16px 15px;width:100%}
 #bar{justify-content:space-between}
}
@media(max-height:395px){#sheet{position:fixed;inset:auto 0 0 auto;max-height:calc(100vh - 26px);z-index:4;background:#1b1d24}#tools:has(#sheet:not([hidden])) #bar{visibility:hidden}}
</style></head>
<body data-mode=""@EFFECT@"">
<div id=""scene"" aria-hidden=""true""><img id=""photo"" alt="""" draggable=""false"" src=""";
    const string PageBody=@"""><canvas id=""sky""></canvas></div>
<div id=""tools"">
<section id=""sheet"" class=""glass"" aria-labelledby=""exportTitle"" hidden>
 <div class=""line""><h1 id=""exportTitle"">导出循环视频</h1><button id=""close"" class=""square"" aria-label=""关闭导出面板"" title=""关闭""><svg viewBox=""0 0 24 24""><path d=""M6 6l12 12M18 6L6 18""/></svg></button></div>
 <div class=""line""><span id=""spec""></span><select id=""format"" aria-label=""视频格式""></select></div>
 <p id=""help"">按原比例录制，不含控件。请保持页面在前台，结束后点“保存视频”。若播放不流畅，可改用另一种格式重新导出。</p>
 <progress id=""progress"" max=""100"" value=""0"" aria-label=""视频生成进度"" hidden></progress>
 <p role=""status"" id=""note"" hidden></p>
 <button id=""record"" class=""action"">开始导出</button>
 <a id=""download"" class=""action"" hidden>保存视频</a>
</section>
<nav id=""bar"" class=""glass"" aria-label=""壁纸控制"">
 <button id=""play"" title=""暂停或播放（空格）"" aria-label=""暂停""><svg viewBox=""0 0 24 24""><path id=""playIcon"" d=""M8 5v14M16 5v14"" stroke-width=""3""/></svg><span class=""word"" id=""playText"">暂停</span></button>
 <div class=""modes"" role=""group"" aria-label=""切换特效"">
  <button data-fx=""0""><svg viewBox=""0 0 24 24""><path d=""M10 3q0 7 7 8-7 1-7 8-1-7-7-8 6-1 7-8ZM19 3v4m-2-2h4m-3 11v5m-2.5-2.5h5""/></svg>光点</button>
  <button data-fx=""1""><svg viewBox=""0 0 24 24""><path d=""m8 4-3 8m10-9-4 11m10-9-3 8M8 18l-1 3m9-4-1 3""/></svg>细雨</button>
  <button data-fx=""2""><svg viewBox=""0 0 24 24""><path d=""M12 2v20M3.3 7l17.4 10M3.3 17l17.4-10M9 4l3 2 3-2M9 20l3-2 3 2M4 10l3-1.5L6.5 5M20 10l-3-1.5.5-3.5M4 14l3 1.5-.5 3.5M20 14l-3 1.5.5 3.5""/></svg>飘雪</button>
 </div>
 <button id=""fit"" class=""square"" title=""完整显示原图"" aria-label=""完整显示原图""><svg viewBox=""0 0 24 24""><rect x=""3"" y=""5"" width=""18"" height=""14"" rx=""2""/><path d=""m4 16 5-5 4 4 2-2 5 5M15 9h.2""/></svg></button>
 <button id=""full"" class=""square"" title=""全屏（F）"" aria-label=""全屏""><svg viewBox=""0 0 24 24""><path d=""M4 9V4h5m6 0h5v5M4 15v5h5m6 0h5v-5""/></svg></button>
 <button id=""export"" aria-expanded=""false"" aria-controls=""sheet"" class=""action""><svg viewBox=""0 0 24 24""><path d=""M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5""/></svg>导出视频</button>
 <button id=""hide"" class=""square"" title=""收起控件（H）"" aria-label=""收起控件""><svg viewBox=""0 0 24 24""><path d=""m5 9 7 7 7-7""/></svg></button>
</nav>
</div>
<button id=""show"" class=""glass square"" aria-label=""显示控件"" title=""显示控件（H）"" hidden><svg viewBox=""0 0 24 24""><path d=""m5 15 7-7 7 7""/></svg></button>
<div class=""glass"" id=""toast"" role=""status"" hidden></div>
<noscript>请使用允许本地 JavaScript 的浏览器打开此文件。</noscript>
<script>";
    const string Script=@"(() => {
'use strict';
const $ = id => document.getElementById(id);
const photo = $('photo'), sky = $('sky'), screen = sky.getContext('2d');
const buttons = Array.from(document.querySelectorAll('[data-fx]'));
const names = ['柔和光点','细雨','飘雪'];
const TAU = Math.PI*2, PERIOD = 12000, FPS = 24;
let mode = Number(document.body.dataset.mode), fit = false, ready = false;

// Every time-dependent term is periodic. A falling particle resets beyond
// the edges, and travels an integer number of passes per cycle.
let seed = 41731;
function random() {
  seed = (Math.imul(1664525,seed)+1013904223)>>>0;
  return seed / 4294967296;
}
const particles = Array.from({length:350},() => ({
  x:random(), y:random(), z:random(), a:random()*TAU, b:random()*TAU,
  speed:random(), size:random(), tint:random()
}));
function sprite(stops) {
  const c = document.createElement('canvas');
  c.width = c.height = 96;
  const g = c.getContext('2d'), gradient = g.createRadialGradient(48,48,0,48,48,48);
  for(const [at,color] of stops) gradient.addColorStop(at,color);
  g.fillStyle = gradient;
  g.fillRect(0,0,96,96);
  return c;
}
const warm = sprite([[0,'#fffff6'],[.12,'#fffae6'],[.21,'#ffe3a89c'],[.47,'#ffce7738'],[1,'#ffc15b00']]);
const cool = sprite([[0,'#fff'],[.13,'#eeffffec'],[.23,'#bff1ff96'],[.48,'#ace9ff36'],[1,'#9ae0ff00']]);
const bokeh = sprite([[0,'#fff6d885'],[.44,'#ffe2b073'],[.62,'#ffe8bc88'],[.8,'#ffda8d34'],[1,'#ffcb8b00']]);
const snow = sprite([[0,'#fff'],[.44,'#fbfcfffa'],[.72,'#e6f4ffd8'],[1,'#d6efff00']]);
const near = sprite([[0,'#fff'],[.27,'#f3faffdd'],[.57,'#eff7ff5a'],[1,'#dcefff00']]);
// A feathered head and fading trail for the drops closest to the viewer.
const streak = document.createElement('canvas');
streak.width=32;streak.height=128;
{
  const g=streak.getContext('2d');
  const across=g.createLinearGradient(0,0,32,0), down=g.createLinearGradient(0,0,0,128);
  across.addColorStop(0,'#cde5ff00');across.addColorStop(.36,'#cde5ff66');
  across.addColorStop(.5,'#f8fcff');across.addColorStop(.64,'#cde5ff66');across.addColorStop(1,'#cde5ff00');
  down.addColorStop(0,'#fff0');down.addColorStop(.86,'#fff');down.addColorStop(.97,'#fff');down.addColorStop(1,'#fff0');
  g.fillStyle=across;g.fillRect(0,0,32,128);
  g.globalCompositeOperation='destination-in';g.fillStyle=down;g.fillRect(0,0,32,128);
}

function weather(g, w, h, ms, kind) {
  const phase = ((ms%PERIOD)+PERIOD)%PERIOD/PERIOD, a = phase*TAU;
  const unit = Math.min(w,h)/800;
  const count = kind===0?80:kind===1?350:157;
  g.save();
  g.lineCap = 'round';
  for(let i=0;i<count;i++) {
    const p=particles[i], z=p.z, layer=z<.5?0:z<.85?1:2;
    if(kind===0) {
      const pulse = .5+.5*Math.sin(p.a+(1+(i%3))*a);
      const x = w*p.x + unit*((13+z*34)*Math.sin(a+p.a) + 9*Math.cos(2*a+p.b));
      const y = h*p.y + unit*((22+z*30)*Math.sin(a+p.b) + 6*Math.sin(3*a+p.a));
      const soft = z>.89;
      const r = unit*(soft?18+22*p.size:3+z*10+p.size*4)*(1+.18*pulse);
      g.globalAlpha = (soft? .35:.9)*(.37+.63*pulse);
      g.drawImage(soft?bokeh:p.tint<.24?cool:warm,x-r,y-r,2*r,2*r);
    } else if(kind===1) {
      const passes = 5+layer*5+Math.floor(p.speed*4);
      const t = (p.y+phase*passes)%1;
      const slope = .16+.075*z+.024*Math.sin(a+p.b);
      const length = unit*(6+layer*9+12*p.size);
      const y = t*(h+length+4)-2;
      const x = p.x*(w+.33*h)-slope*y-.042*h+unit*10*Math.sin(2*a+p.b);
      g.globalAlpha = (.12+z*.4)*(.75+.25*p.size);
      if(layer===2) {
        const width=Math.max(3,unit*(6+2*p.size));
        g.save();g.transform(1,0,-slope,1,x,y);
        g.globalAlpha*=1.53;
        g.drawImage(streak,-width/2,-length,width,length);g.restore();
      } else {
        g.strokeStyle='#c7def6';g.lineWidth=Math.max(.5,unit*(.56+.48*layer));
        g.beginPath();g.moveTo(x,y);g.lineTo(x+slope*length,y-length);g.stroke();
      }
    } else {
      const t = (p.y+phase*(1+layer))%1;
      const drift = (13+z*33)*Math.sin(a*(1+i%3)+p.a)+10*Math.sin(4*a+p.b);
      const x = p.x*(w+.16*h)-.08*h + unit*drift + h*.07*(t-.5);
      const y = -32*unit + (h+64*unit)*t + unit*5*Math.sin(3*a+p.b);
      const r = unit*(layer===2?5+8*p.size:1.2+1.5*layer+1.8*p.size);
      const sy = r*(.82+.18*Math.sin(4*a+p.a));
      g.globalAlpha = (layer===2? .54:.54+.43*z)*(.87+.13*Math.cos(a+p.b));
      g.drawImage(layer===2?near:snow,x-r,y-sy,r*2,sy*2);
    }
  }
  g.restore();
}

let playing=true, elapsed=0, origin=performance.now(), raf=0, last=-100;
let job=null, videoUrl='', videoW=0, videoH=0;
function position(now) {
  return (elapsed+(playing?Math.max(0,now-origin):0))%PERIOD;
}
function paint() {
  if(!ready)return;
  screen.clearRect(0,0,sky.width,sky.height);
  weather(screen,sky.width,sky.height,position(performance.now()),mode);
}
function animate(now) {
  raf=0;
  if(!playing || document.hidden || !ready)return;
  if(now-last>=32){last=now;paint();}
  raf=requestAnimationFrame(animate);
}
function playback(on) {
  const now=performance.now();
  elapsed=position(now);origin=now;playing=on;
  cancelAnimationFrame(raf);raf=0;
  $('playIcon').setAttribute('d',on?'M8 5v14M16 5v14':'M7 4l12 8-12 8Z');
  $('playText').textContent=on?'暂停':'播放';
  $('play').setAttribute('aria-label',$('playText').textContent);
  if(ready && !document.hidden){paint();if(on)raf=requestAnimationFrame(animate);}
}
function resize() {
  if(!ready)return;
  const ratio=Math.min(innerWidth/photo.naturalWidth,innerHeight/photo.naturalHeight);
  const w=Math.max(1,fit?photo.naturalWidth*ratio:innerWidth);
  const h=Math.max(1,fit?photo.naturalHeight*ratio:innerHeight);
  $('scene').style.width=w+'px';$('scene').style.height=h+'px';
  const scale=Math.min(devicePixelRatio||1,1.5,2560/Math.max(w,h),Math.sqrt(4147200/(w*h)));
  sky.width=Math.max(1,Math.round(w*scale));sky.height=Math.max(1,Math.round(h*scale));
  paint();
}
function choose(index) {
  if(job)return;
  if(mode!==index)discardVideo();
  mode=index;
  buttons.forEach((b,i)=>b.setAttribute('aria-pressed',String(index===i)));
  paint();
}
let toastTimer, quietTimer;
function say(text) {
  clearTimeout(toastTimer);
  $('toast').textContent=text;$('toast').hidden=false;
  toastTimer=setTimeout(()=>$('toast').hidden=true,3200);
}
function wake() {
  clearTimeout(quietTimer);document.body.classList.remove('still');
  if($('show').hidden)return;
  $('show').classList.remove('quiet');
  quietTimer=setTimeout(()=>{
    $('show').classList.add('quiet');document.body.classList.add('still');
  },1800);
}
function controls(visible) {
  if(job)return;
  if(!visible)sheet(false);
  $('tools').hidden=!visible;$('show').hidden=visible;
  wake();
}
async function fullscreen() {
  try{
    if(document.fullscreenElement)await document.exitFullscreen();
    else await document.documentElement.requestFullscreen();
  }catch(e){say('此浏览器未允许全屏，请使用浏览器的全屏功能。');}
}
window.addEventListener('resize',resize);
window.addEventListener('pointermove',wake,{passive:true});
document.body.addEventListener('click',event=>{
  if(event.target===document.body && $('tools').hidden)controls(true);
});
document.addEventListener('fullscreenchange',()=>{
  const label=document.fullscreenElement?'退出全屏':'全屏';
  $('full').title=label+'（F）';$('full').setAttribute('aria-label',label);resize();
});
buttons.forEach((b,i)=>b.onclick=()=>choose(i));
$('play').onclick=()=>playback(!playing);
$('hide').onclick=()=>controls(false);
$('show').onclick=()=>controls(true);
$('fit').onclick=()=>{
  fit=!fit;
  const label=fit?'铺满屏幕':'完整显示原图';
  $('fit').title=label;$('fit').setAttribute('aria-label',label);
  $('fit').setAttribute('aria-pressed',String(fit));resize();
};
$('full').onclick=fullscreen;
$('full').disabled=!document.fullscreenEnabled;
document.addEventListener('keydown',e=>{
  if(e.altKey || e.ctrlKey || e.metaKey || e.isComposing || e.repeat || e.target.tagName==='SELECT')return;
  if(e.key==='Escape' && !job) {
    if(!$('sheet').hidden)sheet(false);else controls(true);
  } else if(e.code==='Space' && !job && !e.target.closest('button,a')) {
    e.preventDefault();playback(!playing);
  } else if(e.code==='KeyH' && !job)controls($('tools').hidden);
  else if(e.code==='KeyF' && !job)fullscreen();
});

// An independent, even-sized canvas records the whole photo. The toolbar,
// viewport crop, zoom, and window size never enter the video stream.
const format=$('format'), record=$('record'), download=$('download'), progress=$('progress');
function note(text) {
  $('note').hidden=!text;$('note').textContent=text;
}
function formats() {
  const w=photo.naturalWidth,h=photo.naturalHeight;
  const scale=Math.min(1,1920/Math.max(w,h),Math.sqrt(2073600/(w*h)));
  videoW=Math.max(2,Math.round(w*scale/2)*2);videoH=Math.max(2,Math.round(h*scale/2)*2);
  $('spec').textContent=videoW+' × '+videoH+'  ·  12 秒  ·  无声';
  if(window.MediaRecorder && MediaRecorder.isTypeSupported && sky.captureStream) {
    for(const [name,types] of [
      ['MP4',['video/mp4;codecs=avc1.42E028','video/mp4;codecs=avc1.4D4028','video/mp4']],
      ['WebM',['video/webm;codecs=vp8','video/webm;codecs=vp9','video/webm']]
    ]) {
      const type=types.find(t=>MediaRecorder.isTypeSupported(t));
      if(type)format.add(new Option(name,type));
    }
  }
  if(!format.length) {
    format.hidden=record.hidden=true;
    $('help').textContent='当前浏览器不支持 Canvas 视频录制。壁纸仍可播放。请在支持 MediaRecorder 的新版 Chrome 或 Edge 中打开本文件后重试。';
  }
}
function sheet(open) {
  if(job)return;
  $('sheet').hidden=!open;
  $('export').setAttribute('aria-expanded',String(open));
  if(open)$('close').focus({preventScroll:true});
}
function release() {
  if(videoUrl){URL.revokeObjectURL(videoUrl);videoUrl='';}
  download.removeAttribute('href');download.hidden=true;
}
function discardVideo() {
  release();note('');record.hidden=!format.length;progress.hidden=true;
}
function lock(on) {
  for(const b of [...buttons,$('play'),$('fit'),$('full'),$('hide'),$('export'),$('close'),format])b.disabled=on;
  $('full').disabled=on || !document.fullscreenEnabled;
  record.textContent=on?'取消导出':'开始导出';
}
function finish(run,error) {
  if(job!==run)return;
  job=null;
  cancelAnimationFrame(run.raf);clearTimeout(run.watch);
  if(run.recorder && run.recorder.state!=='inactive') {
    try{run.recorder.stop();}catch(e){}
  }
  if(run.stream)run.stream.getTracks().forEach(track=>track.stop());
  lock(false);playback(run.resume);
  progress.hidden=!!error;
  if(error){note(error);return;}
  const type=run.recorder.mimeType || run.mime;
  const ext=type.startsWith('video/mp4')?'mp4':'webm';
  const blob=new Blob(run.parts,{type});
  if(!blob.size){progress.hidden=true;note('浏览器没有生成视频，请更换格式或浏览器重试。');return;}
  videoUrl=URL.createObjectURL(blob);
  download.href=videoUrl;download.download='动态壁纸-'+names[run.mode]+'.'+ext;
  download.textContent='保存视频  ·  '+ext.toUpperCase()+'  '+(blob.size/1048576).toFixed(2)+' MB';
  download.hidden=false;record.hidden=true;progress.value=100;
  note('已生成完整一轮。视频仅保留在本页，请在关闭或切换特效前保存。');
}
function start() {
  if(job || !format.value || !ready || document.hidden)return;
  discardVideo();
  const run=job={mode,resume:playing,mime:format.value,parts:[],raf:0,done:false};
  const failed='无法完成视频录制。请更换可用格式，或在新版 Chrome、Edge 中重试。';
  lock(true);playback(false);
  progress.hidden=false;progress.value=0;
  note('正在准备视频，请保持本页在前台…');
  try{
    const c=document.createElement('canvas');
    c.width=videoW;c.height=videoH;
    const g=c.getContext('2d',{alpha:false});
    const s=Math.min(videoW/photo.naturalWidth,videoH/photo.naturalHeight);
    const w=photo.naturalWidth*s,h=photo.naturalHeight*s;
    const x=(videoW-w)/2,y=(videoH-h)/2;
    function frame(ms) {
      g.fillStyle='#13151a';g.fillRect(0,0,videoW,videoH);
      g.drawImage(photo,x,y,w,h);
      g.save();g.translate(x,y);weather(g,w,h,ms,run.mode);g.restore();
    }
    frame(0);
    run.stream=c.captureStream();
    const recorder=run.recorder=new MediaRecorder(run.stream,{
      mimeType:run.mime,videoBitsPerSecond:Math.max(1500000,Math.min(9500000,videoW*videoH*5))
    });
    recorder.ondataavailable=e=>{if(job===run && e.data.size)run.parts.push(e.data);};
    recorder.onerror=()=>finish(run,failed);
    recorder.onstop=()=>finish(run,run.done?'':failed);
    recorder.start();
    const began=performance.now();
    // captureStream receives the initial frame above. Do not duplicate it.
    let lastFrame=0,second=-1;
    function tick(now) {
      if(job!==run)return;
      const ms=Math.max(0,now-began);
      if(ms>=PERIOD) {
        run.done=true;progress.value=100;note('正在封装视频…');
        try{recorder.stop();}catch(e){finish(run,failed);}
        return;
      }
      const index=Math.floor(ms*FPS/1000);
      if(index!==lastFrame) {
        frame(index*1000/FPS);lastFrame=index;
        progress.value=ms*100/PERIOD;
      }
      if(Math.floor(ms/1000)!==second) {
        second=Math.floor(ms/1000);
        note('正在导出，预览已暂停。还需约 '+(12-second)+' 秒，请保持本页在前台。');
      }
      run.raf=requestAnimationFrame(tick);
    }
    run.watch=setTimeout(()=>finish(run,'录制超时，请在本页保持可见时重试。'),PERIOD+8000);
    run.raf=requestAnimationFrame(tick);
  }catch(e){finish(run,failed);}
}
$('export').onclick=()=>sheet($('sheet').hidden);
$('close').onclick=()=>{sheet(false);$('export').focus();};
format.onchange=discardVideo;
record.onclick=()=>job?finish(job,'已取消导出，未保存视频。'):start();
document.addEventListener('visibilitychange',()=>{
  if(document.hidden) {
    if(job)finish(job,'已中止录制。请让本页保持在前台，再重新开始导出。');
    if(playing){elapsed=position(performance.now());cancelAnimationFrame(raf);raf=0;}
  }else{
    origin=performance.now();playback(playing);
  }
});
window.addEventListener('pagehide',()=>{
  if(job)finish(job,'已取消导出。');
  discardVideo();
});
function init() {
  if(ready)return;
  if(!photo.naturalWidth){say('图片加载失败，请重新保存壁纸文件。');return;}
  ready=true;formats();choose(mode);resize();origin=performance.now();playback(true);
}
$('export').disabled=!photo.complete;
photo.addEventListener('load',()=>{$('export').disabled=false;init();},{once:true});
photo.addEventListener('error',()=>say('无法显示图片，请重新生成壁纸。'));
if(photo.complete)init();
})();";
}

