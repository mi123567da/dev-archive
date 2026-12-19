using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shell;

public sealed partial class Shell {
    // Keep the real resizable system window. Caption dragging, double click,
    // Alt+Space, the system menu and keyboard snap still belong to Windows.
    void SetupFrame() {
        // WindowChromeWorker requires an unrestricted .NET security context.
        // Restricted hosts and high-contrast mode keep the OS frame, without
        // duplicating controls or changing any application permissions.
        bool native=SystemParameters.HighContrast;
        if(!native){
            try{new System.Security.PermissionSet(System.Security.Permissions.PermissionState.Unrestricted).Demand();}
            catch(System.Security.SecurityException){native=true;}
        }
        if(native){
            F<StackPanel>("WindowActions").Visibility=Visibility.Collapsed;
            F<Border>("SetupStrip").Visibility=Visibility.Collapsed;
            F<Grid>("SetupArea").Margin=new Thickness(0);
            F<Border>("TitleDivider").Visibility=Visibility.Collapsed;
            F<DockPanel>("TitleContent").Margin=new Thickness(18,10,18,9);
            return;
        }
        var chrome=new WindowChrome {
            CaptionHeight=45, ResizeBorderThickness=new Thickness(5),
            GlassFrameThickness=new Thickness(0), CornerRadius=new CornerRadius(0),
            UseAeroCaptionButtons=false
        };
        foreach(string name in new[]{"Fold","Unfold","QuickNew","TaskActions","OpenCli","WindowActions"})
            WindowChrome.SetIsHitTestVisibleInChrome(F<UIElement>(name),true);
        Btn("CloseWindow").Click+=delegate{SystemCommands.CloseWindow(Window);};
        Btn("MinimizeWindow").Click+=delegate{SystemCommands.MinimizeWindow(Window);};
        Btn("MaximizeWindow").Click+=delegate{ToggleMaximum();};
        var enlarge=Geometry.Parse("M1,1 H10 V10 H1 Z");
        var shrink=Geometry.Parse("M0,3 H8 V11 H0 Z M2,3 V1 H10 V9 H8");
        Window.StateChanged+=delegate{
            bool max=Window.WindowState==WindowState.Maximized;
            var label=max?"还原":"最大化";
            var button=Btn("MaximizeWindow");
            AutomationProperties.SetName(button,label);button.ToolTip=label;
            F<System.Windows.Shapes.Path>("MaximizeGlyph").Data=max?shrink:enlarge;
        };
        // Measure the usable space, including when the sidebar is manually
        // expanded in a narrow split view. Keep the title ahead of breadcrumbs.
        var title=F<Border>("TitleStrip");
        title.SizeChanged+=delegate{
            double space=title.ActualWidth;
            var path=space<638?Visibility.Collapsed:Visibility.Visible;
            Label("Workspace").Visibility=path;
            F<Viewbox>("WorkspaceIcon").Visibility=path;
            Label("WorkspaceSlash").Visibility=path;
            Label("Workspace").MaxWidth=space<772?84:145;
        };
        WindowChrome.SetWindowChrome(Window,chrome);
        Window.Loaded+=delegate{
            var handle=new WindowInteropHelper(Window).Handle;
            DesktopFrame.Decorate(handle,true);
            if(DesktopFrame.SnapSupported()){
                // Hook before WindowChrome handles WM_NCHITTEST. HTMAXBUTTON
                // lets the Windows 11 snap flyout work with custom chrome.
                var source=HwndSource.FromHwnd(handle);
                if(source!=null)source.AddHook(SnapHit);
            }
            FitMaximized();
        };
        Window.StateChanged+=delegate{FitMaximized();};
        Window.LocationChanged+=delegate{if(Window.WindowState==WindowState.Maximized)FitMaximized();};
        Window.SizeChanged+=delegate{if(Window.WindowState==WindowState.Maximized)FitMaximized();};
        // Secondary WPF windows keep their own native buttons and system menu.
        EventManager.RegisterClassHandler(typeof(Window),FrameworkElement.LoadedEvent,
            new RoutedEventHandler(DesktopFrame.Secondary));
    }
    void FitMaximized(){
        if(!Window.IsLoaded)return;
        var content=F<Grid>("FrameRoot");
        var padding=new Thickness(0);
        if(Window.WindowState==WindowState.Maximized){
            var handle=new WindowInteropHelper(Window).Handle;
            var source=HwndSource.FromHwnd(handle);
            if(source!=null&&source.CompositionTarget!=null)
                padding=DesktopFrame.Overhang(handle,source.CompositionTarget.TransformFromDevice);
        }
        if(content.Margin!=padding)content.Margin=padding;
    }
    void ToggleMaximum(){
        Window.WindowState=Window.WindowState==WindowState.Maximized?WindowState.Normal:WindowState.Maximized;
    }
    static Point MessagePoint(IntPtr value){
        long packed=value.ToInt64();
        return new Point(unchecked((short)packed),unchecked((short)(packed>>16)));
    }
    bool maxPressed;
    IntPtr SnapHit(IntPtr hwnd,int msg,IntPtr w,IntPtr l,ref bool handled){
        const int HitTest=0x84, MaxButton=9, NcMove=0xA0, NcLeave=0x2A2;
        if(msg==HitTest&&Window.IsEnabled){
            var button=Btn("MaximizeWindow");
            if(button.IsVisible){
                var screen=MessagePoint(l);
                var pos=Window.PointFromScreen(screen);
                if(Window.WindowState==WindowState.Normal&&pos.X>Window.ActualWidth-144&&pos.Y>=0&&pos.Y<50){
                    bool right=pos.X>=Window.ActualWidth-5,top=pos.Y<5;
                    if(top||right){handled=true;return new IntPtr(top?(right?14:12):11);}
                }
                var p=button.PointFromScreen(screen);
                if(p.X>=0&&p.X<button.ActualWidth&&p.Y>=0&&p.Y<button.ActualHeight){
                    handled=true;return new IntPtr(MaxButton);
                }
            }
        }
        // HTMAXBUTTON is a non-client hit: WPF no longer receives an ordinary
        // Button.Click. Capture the release so a drag away cancels the click.
        if((msg==0xA1||msg==0xA3)&&w.ToInt64()==MaxButton&&Window.IsEnabled){
            DesktopFrame.SetCapture(hwnd);
            maxPressed=DesktopFrame.GetCapture()==hwnd;
            if(maxPressed){
                handled=true;Btn("MaximizeWindow").Background=ColorOf("#E6E3DF");
                return IntPtr.Zero;
            }
        }
        if(maxPressed&&(msg==0x202||msg==0xA2||msg==0x215||msg==0x1F)){
            maxPressed=false;
            var button=Btn("MaximizeWindow");
            bool accept=msg==0x202||msg==0xA2;
            if(DesktopFrame.GetCapture()==hwnd)DesktopFrame.ReleaseCapture();
            snapHover=false;button.ClearValue(Control.BackgroundProperty);
            if(accept){
                handled=true;
                var at=MessagePoint(l);
                var pos=msg==0x202?button.PointFromScreen(DesktopFrame.ToScreen(hwnd,at)):button.PointFromScreen(at);
                if(Window.IsEnabled&&pos.X>=0&&pos.X<button.ActualWidth&&pos.Y>=0&&pos.Y<button.ActualHeight)ToggleMaximum();
                return IntPtr.Zero;
            }
        }
        if(msg==NcMove&&w.ToInt64()==MaxButton&&Window.IsEnabled){
            if(!snapHover){
                snapHover=true;
                Btn("MaximizeWindow").Background=ColorOf("#EFEDEA");
                DesktopFrame.TrackLeave(hwnd);
            }
        }else if(snapHover&&(msg==NcMove||msg==NcLeave||msg==0x200||msg==0x86||msg==0x05)){
            snapHover=false;
            Btn("MaximizeWindow").ClearValue(Control.BackgroundProperty);
        }
        return IntPtr.Zero;
    }
    bool snapHover;
    static class DesktopFrame {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd,int attribute,ref int value,int length);
        [DllImport("user32.dll")] static extern bool TrackMouseEvent(ref Tracking info);
        [DllImport("user32.dll")] public static extern IntPtr SetCapture(IntPtr hwnd);
        [DllImport("user32.dll")] public static extern IntPtr GetCapture();
        [DllImport("user32.dll")] public static extern bool ReleaseCapture();
        [StructLayout(LayoutKind.Sequential)] struct PointI { public int x,y; }
        [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd,ref PointI p);
        public static Point ToScreen(IntPtr hwnd,Point pt){
            var p=new PointI{x=(int)pt.X,y=(int)pt.Y};
            return ClientToScreen(hwnd,ref p)?new Point(p.x,p.y):new Point(-100000,-100000);
        }
        [StructLayout(LayoutKind.Sequential)] struct Tracking {
            public int size,flags;public IntPtr hwnd;public int milliseconds;
        }
        [StructLayout(LayoutKind.Sequential)] struct RectI {public int l,t,r,b;}
        [StructLayout(LayoutKind.Sequential)] struct Screen { public int size;public RectI monitor,work;public int flags; }
        [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window,int flags);
        [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr monitor,ref Screen screen);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window,out RectI rect);
        // WPF extends the maximized window into the screen's invisible resize
        // border. Compensate for its actual size on each monitor and DPI.
        public static Thickness Overhang(IntPtr handle,Matrix scale){
            var info=new Screen{size=Marshal.SizeOf(typeof(Screen))};
            RectI frame;
            if(!GetMonitorInfo(MonitorFromWindow(handle,2),ref info)||!GetWindowRect(handle,out frame))return new Thickness(0);
            Func<int,double,double> dip=(px,k)=>px>0&&px*k<=48?px*k:0;
            return new Thickness(dip(info.work.l-frame.l,scale.M11),dip(info.work.t-frame.t,scale.M22),
                dip(frame.r-info.work.r,scale.M11),dip(frame.b-info.work.b,scale.M22));
        }
        public static void TrackLeave(IntPtr hwnd){
            var info=new Tracking{size=Marshal.SizeOf(typeof(Tracking)),flags=0x12,hwnd=hwnd};
            TrackMouseEvent(ref info);
        }
        public static bool SnapSupported(){
            try{
                var raw=Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion","CurrentBuildNumber","") as string;
                int build;return int.TryParse(raw,out build)&&build>=22000;
            }catch{return false;}
        }
        public static void Secondary(object s,RoutedEventArgs e){
            var w=s as Window;
            if(w==null||w.WindowStyle==WindowStyle.None||w.AllowsTransparency||WindowChrome.GetWindowChrome(w)!=null)return;
            Decorate(new WindowInteropHelper(w).Handle,false);
        }
        public static void Decorate(IntPtr handle,bool primary){
            if(handle==IntPtr.Zero||SystemParameters.HighContrast)return;
            // Optional DWM preferences, ignored by older Windows versions.
            try{
                int edge=0xDFE3E7,background=0xFFFFFF,ink=0x2A2D30,rounded=2;
                DwmSetWindowAttribute(handle,34,ref edge,4);
                if(primary)DwmSetWindowAttribute(handle,33,ref rounded,4);
                if(!primary){
                    DwmSetWindowAttribute(handle,35,ref background,4);
                    DwmSetWindowAttribute(handle,36,ref ink,4);
                }
            }catch(DllNotFoundException){}catch(EntryPointNotFoundException){}
        }
    }
}
