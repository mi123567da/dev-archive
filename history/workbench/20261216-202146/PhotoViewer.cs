using System;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

public static class PhotoViewer {
    public static void Open(Window owner, string path, BitmapSource source, Action<string> animate) {
        if(source==null)return;
        Create(owner,path,source,animate).Show();
    }

    static Brush Ink(string color) {
        var brush=(Brush)new BrushConverter().ConvertFromString(color);
        brush.Freeze();
        return brush;
    }

    static Button Tool(Grid bar,StackPanel group,string label,string shortLabel,string icon,string tip) {
        var row=new StackPanel{Orientation=Orientation.Horizontal};
        var button=new Button{Content=row,ToolTip=tip,FontSize=13,Height=34,Cursor=Cursors.Hand,
            Margin=new Thickness(2,0,2,0),Padding=new Thickness(10,5,10,5)};
        AutomationProperties.SetName(button,label);
        var text=new TextBlock{Text=label,VerticalAlignment=VerticalAlignment.Center};
        var glyph=new System.Windows.Shapes.Path{Width=16,Height=16,VerticalAlignment=VerticalAlignment.Center,
            StrokeThickness=1.45,StrokeLineJoin=PenLineJoin.Round,StrokeStartLineCap=PenLineCap.Round,
            StrokeEndLineCap=PenLineCap.Round,Margin=new Thickness(0,0,6,0)};
        if(icon!=null) {
            glyph.Data=Geometry.Parse(icon);
            glyph.SetBinding(System.Windows.Shapes.Shape.StrokeProperty,new System.Windows.Data.Binding("Foreground"){Source=button});
            row.Children.Add(glyph);
        }
        row.Children.Add(text);
        bar.SizeChanged+=delegate{
            bool compact=bar.ActualWidth<492;
            bool icons=bar.ActualWidth<276 && icon!=null;
            glyph.Visibility=compact && !icons?Visibility.Collapsed:Visibility.Visible;
            glyph.Margin=new Thickness(0,0,icons?0:6,0);
            text.Visibility=icons?Visibility.Collapsed:Visibility.Visible;
            text.Text=compact?shortLabel:label;
            button.Padding=compact?new Thickness(6,4,6,4):new Thickness(10,5,10,5);
        };
        group.Children.Add(button);
        return button;
    }

    internal static Window Create(Window owner,string path,BitmapSource source,Action<string> wallpaper) {
        var area=SystemParameters.WorkArea;
        bool owned=owner!=null && owner.IsVisible;
        var dpi=owner!=null?VisualTreeHelper.GetDpi(owner):new DpiScale(1,1);
        double limitW=Math.Min(1100,area.Width*.92),limitH=Math.Min(840,area.Height*.90);
        double w=source.PixelWidth/dpi.DpiScaleX,h=source.PixelHeight/dpi.DpiScaleY;
        double scale=Math.Min(1,Math.Min((limitW-48)/w,(limitH-120)/h));
        var win=new Window{Title="查看图片",ShowInTaskbar=!owned,UseLayoutRounding=true,
            WindowStartupLocation=owned?WindowStartupLocation.CenterOwner:WindowStartupLocation.CenterScreen,
            Width=Math.Min(limitW,Math.Max(550,w*scale+48)),Height=Math.Min(limitH,Math.Max(355,h*scale+120)),
            MinWidth=Math.Min(316,limitW),MinHeight=Math.Min(224,limitH),
            FontFamily=owner!=null?owner.FontFamily:new FontFamily("Segoe UI, Microsoft YaHei UI"),
            Background=Ink("#F3F2EF"),Foreground=Ink("#302D2B")};
        if(owned)win.Owner=owner;
        if(owner!=null) {
            var style=owner.TryFindResource(typeof(Button)) as Style;
            if(style!=null)win.Resources[typeof(Button)]=style;
            win.Icon=owner.Icon;
        }

        var root=new DockPanel();
        var bar=new Grid{Margin=new Thickness(8,8,8,8)};
        var footer=new Border{Child=bar,Background=Ink("#FFFEFC"),BorderBrush=Ink("#E6E2DD"),BorderThickness=new Thickness(0,1,0,0)};
        DockPanel.SetDock(footer,Dock.Bottom);root.Children.Add(footer);
        bar.ColumnDefinitions.Add(new ColumnDefinition{Width=GridLength.Auto});
        bar.ColumnDefinitions.Add(new ColumnDefinition());
        bar.ColumnDefinitions.Add(new ColumnDefinition{Width=GridLength.Auto});
        var left=new StackPanel{Orientation=Orientation.Horizontal};
        var right=new StackPanel{Orientation=Orientation.Horizontal};
        bar.Children.Add(left);Grid.SetColumn(right,2);bar.Children.Add(right);
        var guide=new TextBlock{Text="滚轮缩放   ·   拖动平移   ·   双击还原",FontSize=12,Foreground=Ink("#746E67"),
            VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
        Grid.SetColumn(guide,1);bar.Children.Add(guide);
        bar.SizeChanged+=delegate{guide.Visibility=bar.ActualWidth>=(wallpaper==null?620:736)?Visibility.Visible:Visibility.Collapsed;};

        var stage=new Grid{ClipToBounds=true};
        var photo=new Surface(source);
        AutomationProperties.SetName(photo,"图片，滚轮缩放，拖动平移，双击还原");
        stage.Children.Add(photo);root.Children.Add(stage);win.Content=root;
        var text=new TextBlock{FontSize=13,TextWrapping=TextWrapping.Wrap};
        var toast=new Border{Background=Ink("#FAFFFFFF"),BorderBrush=Ink("#E4DFD8"),BorderThickness=new Thickness(1),
            HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Top,
            CornerRadius=new CornerRadius(9),Margin=new Thickness(12),Padding=new Thickness(14,7,14,7),
            Child=text,Visibility=Visibility.Collapsed,IsHitTestVisible=false};
        stage.Children.Add(toast);
        var timer=new DispatcherTimer{Interval=TimeSpan.FromSeconds(2)};
        timer.Tick+=delegate{timer.Stop();toast.Visibility=Visibility.Collapsed;};
        win.Closed+=delegate{timer.Stop();};
        Action<string> notify=message=>{
            if(!win.IsVisible)return;
            timer.Stop();text.Text=message;toast.Visibility=Visibility.Visible;timer.Start();
        };

        var fit=Tool(bar,left,"适应窗口","适应","M5,1 H1 V5 M11,1 H15 V5 M1,11 V15 H5 M11,15 H15 V11 M4,8 H12","适应窗口 · 双击图片还原");
        var native=Tool(bar,left,"100%","100%",null,"原始大小 · 一个图片像素对应一个屏幕像素");
        var copy=Tool(bar,right,"复制图片","复制","M5,5 H15 V15 H5 Z M2,11 H1 V1 H11 V2","复制完整图片");
        var save=Tool(bar,right,"另存 PNG","另存 PNG","M8,1 V10 M4,6 L8,10 12,6 M1,10 V14 H15 V10","将完整图片另存为 PNG");
        if(wallpaper!=null) {
            var animate=Tool(bar,right,"动态壁纸","动态壁纸","M6,2 Q6,8 12,9 Q6,10 6,15 Q5,10 1,9 Q5,8 6,2 Z M13,1 V5 M11,3 H15","用这张图片制作动态壁纸");
            animate.Foreground=Ink("#B03322");animate.Background=Ink("#FDF1EE");
            animate.Click+=delegate{
                // Only the caller knows how to use the original path.
                try{wallpaper(path);}catch(Exception){notify("无法打开动态壁纸，请检查原图是否仍可用。");}
            };
        }
        var active=Ink("#EFEAE4");
        photo.Changed=delegate{
            fit.Background=photo.Fitting?active:Brushes.Transparent;
            native.Background=!photo.Fitting && photo.Zoom==1?active:Brushes.Transparent;
            win.Title="查看图片    ·    "+source.PixelWidth+" × "+source.PixelHeight+"    ·    "+
                (photo.Zoom*100).ToString("0.#")+"%";
        };
        fit.Click+=delegate{photo.Reset(true);};
        native.Click+=delegate{photo.Reset(false);};
        copy.Click+=delegate{
            try{Clipboard.SetImage(source);notify("图片已复制");}
            catch(Exception){notify("暂时无法复制，请稍后重试。");}
        };
        save.Click+=async delegate{
            if(!save.IsEnabled)return;
            save.IsEnabled=false;
            try {
                var dialog=new SaveFileDialog{Title="另存为 PNG",DefaultExt=".png",AddExtension=true,OverwritePrompt=true,
                    Filter="PNG 图片|*.png",FileName="图片-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+".png"};
                if(dialog.ShowDialog(win)!=true)return;
                string destination=dialog.FileName;
                var pixels=source;
                if(!pixels.IsFrozen){pixels=new WriteableBitmap(source);pixels.Freeze();}
                await Task.Run(()=>SavePng(destination,pixels));
                notify("PNG 图片已保存");
            }catch(Exception){notify("无法保存，请选择可写的本机文件夹和 .png 文件名。");}
            finally{save.IsEnabled=true;}
        };
        win.PreviewKeyDown+=delegate(object sender,KeyEventArgs e){
            if(e.Key==Key.Escape){e.Handled=true;win.Close();}
        };
        return win;
    }

    internal static void SavePng(string destination,BitmapSource pixels) {
        string file=Path.GetFullPath(destination),root=Path.GetPathRoot(file);
        if(root.Length!=3 || new DriveInfo(root).DriveType==DriveType.Network ||
           !String.Equals(Path.GetExtension(file),".png",StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException();
        bool exists=File.Exists(file);
        if(exists && (File.GetAttributes(file)&FileAttributes.ReparsePoint)!=0)throw new IOException();
        string tmp=Path.Combine(Path.GetDirectoryName(file),"."+Guid.NewGuid().ToString("N")+".tmp");
        bool staged=false;
        try {
            var encoder=new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(pixels,null,null,null));
            using(var output=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                staged=true;encoder.Save(output);
            }
            if(exists)File.Replace(tmp,file,null);else File.Move(tmp,file);
            staged=false;
        }finally{
            if(staged)try{File.Delete(tmp);}catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }

    // Geometry is in WPF units. Zoom is always screen pixels per image pixel,
    // independent of any print DPI stored in the supplied bitmap.
    internal sealed class Surface : FrameworkElement {
        readonly BitmapSource source;
        double width,height,dx=1,dy=1;
        Point last;
        internal Action Changed;
        internal Rect Bounds {get;private set;}
        internal double Zoom {get;private set;}
        internal bool Fitting {get;private set;}

        internal Surface(BitmapSource image) {
            source=image;Fitting=true;Zoom=1;ClipToBounds=true;
            SizeChanged+=delegate{Resize(RenderSize,VisualTreeHelper.GetDpi(this));};
            Loaded+=delegate{Resize(RenderSize,VisualTreeHelper.GetDpi(this));};
        }
        protected override void OnDpiChanged(DpiScale previous,DpiScale current) {
            base.OnDpiChanged(previous,current);
            Resize(RenderSize,current);
        }
        internal void Resize(Size size,DpiScale dpi) {
            if(size.Width<=0 || size.Height<=0)return;
            Point center=PixelAt(new Point(width/2,height/2));
            width=size.Width;height=size.Height;dx=dpi.DpiScaleX;dy=dpi.DpiScaleY;
            if(Fitting)Reset(true);
            else Place(width/2-center.X*Zoom/dx,height/2-center.Y*Zoom/dy);
        }
        internal Point PixelAt(Point p) {
            return new Point((p.X-Bounds.X)*dx/Zoom,(p.Y-Bounds.Y)*dy/Zoom);
        }
        double FitScale() {
            double pad=Math.Min(14,Math.Min(width,height)*.05);
            return Math.Min(32,Math.Min((width-2*pad)*dx/source.PixelWidth,(height-2*pad)*dy/source.PixelHeight));
        }
        static double Limit(double offset,double extent,double viewport) {
            // Leave a grabbable strip even after dragging beyond an edge.
            double keep=Math.Min(32,Math.Min(viewport*.25,extent*.5));
            return Math.Max(keep-extent,Math.Min(viewport-keep,offset));
        }
        void Place(double x,double y) {
            double w=source.PixelWidth*Zoom/dx,h=source.PixelHeight*Zoom/dy;
            Bounds=new Rect(Limit(x,w,width),Limit(y,h,height),w,h);
            InvalidateVisual();
        }
        void UpdateScale() {
            Cursor=Fitting?Cursors.Arrow:Cursors.Hand;
            RenderOptions.SetBitmapScalingMode(this,Zoom<1?BitmapScalingMode.HighQuality:BitmapScalingMode.Linear);
            if(Changed!=null)Changed();
        }
        internal void Reset(bool fit) {
            if(width<=0 || height<=0)return;
            if(IsMouseCaptured)ReleaseMouseCapture();
            Fitting=fit;Zoom=fit?FitScale():1;
            Place((width-source.PixelWidth*Zoom/dx)/2,(height-source.PixelHeight*Zoom/dy)/2);
            UpdateScale();
        }
        internal void ZoomAt(Point anchor,int delta) {
            if(delta==0 || width<=0 || height<=0)return;
            double min=Math.Min(.05,FitScale());
            double next=Math.Max(min,Math.Min(32,Zoom*Math.Pow(1.2,delta/120d)));
            if(next==Zoom)return;
            if(IsMouseCaptured)ReleaseMouseCapture();
            // Over the neutral margin, anchor at the nearest edge of the photo.
            anchor.X=Math.Max(Bounds.Left,Math.Min(Bounds.Right,anchor.X));
            anchor.Y=Math.Max(Bounds.Top,Math.Min(Bounds.Bottom,anchor.Y));
            var pixel=PixelAt(anchor);
            Zoom=next;Fitting=false;
            Place(anchor.X-pixel.X*Zoom/dx,anchor.Y-pixel.Y*Zoom/dy);
            UpdateScale();
        }
        internal void Pan(Vector delta) {
            if(!Fitting)Place(Bounds.X+delta.X,Bounds.Y+delta.Y);
        }
        protected override void OnRender(DrawingContext dc) {
            dc.DrawRectangle(Brushes.Transparent,null,new Rect(RenderSize));
            var box=Bounds;
            if(box.Width==0 || box.Height==0)return;
            if(Zoom==1) {
                box.X=Math.Round(box.X*dx)/dx;
                box.Y=Math.Round(box.Y*dy)/dy;
            }
            dc.DrawImage(source,box);
        }
        protected override void OnMouseWheel(MouseWheelEventArgs e) {
            ZoomAt(e.GetPosition(this),e.Delta);e.Handled=true;
        }
        protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e) {
            if(e.ClickCount==2){Reset(true);e.Handled=true;return;}
            last=e.GetPosition(this);
            if(!Fitting && CaptureMouse()) {
                Cursor=Cursors.SizeAll;e.Handled=true;
            }
        }
        protected override void OnMouseMove(MouseEventArgs e) {
            if(!IsMouseCaptured)return;
            if(e.LeftButton!=MouseButtonState.Pressed){ReleaseMouseCapture();return;}
            Point now=e.GetPosition(this);
            Pan(now-last);last=now;e.Handled=true;
        }
        protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e) {
            if(IsMouseCaptured){ReleaseMouseCapture();e.Handled=true;}
        }
        protected override void OnLostMouseCapture(MouseEventArgs e) {
            base.OnLostMouseCapture(e);
            Cursor=Fitting?Cursors.Arrow:Cursors.Hand;
        }
    }
}
