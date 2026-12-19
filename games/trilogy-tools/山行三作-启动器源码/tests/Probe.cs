using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using System.Runtime.InteropServices;
using System.Text;

class Probe
{
    [DllImport("user32.dll")]static extern IntPtr GetThreadDesktop(uint id);
    [DllImport("kernel32.dll")]static extern uint GetCurrentThreadId();
    [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern bool GetUserObjectInformation(IntPtr obj,int field,StringBuilder name,int length,out int needed);
    static string root,outDir,desk;
    static readonly List<ProcessStartInfo> calls=new List<ProcessStartInfo>();
    static Window window;
    static MethodInfo dispatch;
    static void Next(string expected)
    {
        var current=Keyboard.FocusedElement as UIElement;
        Check(current!=null&&current.MoveFocus(new TraversalRequest(FocusNavigationDirection.Next)),"forward keyboard navigation");
        Pump();
        var next=Keyboard.FocusedElement as FrameworkElement;
        Check(next!=null&&next.Name==expected,"Tab to "+expected+" (focused "+(next==null?"none":next.Name)+")");
    }
    static T Find<T>(string name) where T:class {return (T)window.FindName(name);}
    static void Log(string text) {File.AppendAllText(Path.Combine(outDir,"ui.log"),text+"\r\n",new UTF8Encoding(false));}
    static void Check(bool ok,string detail) { if(!ok)throw new Exception(detail); Log("PASS "+detail); }
    static void Pump()
    {
        var loop=new DispatcherFrame();
        Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle,new Action(delegate {loop.Continue=false;}));
        Dispatcher.PushFrame(loop);
    }
    static void Press(string id)
    {
        var b=Find<Button>(id);
        Check(b.IsEnabled&&b.IsVisible,"enabled "+id);
        b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent,b));Pump();
    }
    static void KeyPress(Key key)
    {
        var src=PresentationSource.FromVisual(window);
        window.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,src,Environment.TickCount,key){RoutedEvent=Keyboard.PreviewKeyDownEvent});
        Pump();
    }
    static void Launch(ProcessStartInfo info)
    {
        calls.Add(info);
        string name=Path.GetFileName(info.FileName);
        Check(info.WorkingDirectory.StartsWith(root+"\\",StringComparison.OrdinalIgnoreCase)||info.WorkingDirectory==root,"private working directory");
        if(name.EndsWith(".html",StringComparison.OrdinalIgnoreCase))
        {
            // Validate the shell handoff, never open a browser or change file associations.
            Check(info.UseShellExecute&&info.Arguments.Length==0&&info.WorkingDirectory==Path.GetDirectoryName(info.FileName),"default handler and working directory for "+name);return;
        }
        string marker;
        if(name=="cmd.exe")
        {
            Check(info.FileName==Path.Combine(Environment.SystemDirectory,"cmd.exe")&&!info.CreateNoWindow&&info.WindowStyle==ProcessWindowStyle.Normal,"visible system console requested");
            marker=info.Arguments.Contains("存档版")?"save":"demo";
        }
        else
        {
            Check(info.FileName==Path.Combine(root,@"劈山\劈山.exe"),"correct peak stub");marker="peak";
        }
        string cwd=Path.Combine(root,marker=="peak"?"劈山":"四季同行");
        Check(!info.UseShellExecute&&info.WorkingDirectory==cwd,marker+" expected working directory");
        if(marker!="peak")
        {
            string cmd=marker=="demo"?"四季同行.cmd":"四季同行-存档版.cmd";
            Check(info.Arguments=="/d /v:off /s /c \"\".\\"+cmd+"\"\"",marker+" exact fixed command");
        }
        string output=Path.Combine(cwd,marker+".txt");
        // Invoke the same Process.Start + Dispose used by the shipping binary.
        dispatch.Invoke(null,new object[]{info});
        var deadline=Stopwatch.StartNew();
        while(!File.Exists(output)&&deadline.ElapsedMilliseconds<6000)System.Threading.Thread.Sleep(40);
        Check(File.Exists(output),marker+" stub ran after launch handle was released");
        string[] rows=File.ReadAllLines(output);
        Check(rows[0]==info.WorkingDirectory&&rows[2]==desk,"witness confirms folder and private desktop for "+marker);
        if(marker!="peak")Check(rows[1]=="True",marker+" console attached");
    }
    static void Capture(string name,int width,int height,double scale)
    {
        window.Width=width;window.Height=height;window.UpdateLayout();Pump();
        double w=window.ActualWidth,h=window.ActualHeight;
        var target=new RenderTargetBitmap((int)Math.Round(w*scale),(int)Math.Round(h*scale),96*scale,96*scale,PixelFormats.Pbgra32);
        target.Render(window);
        var encoder=new PngBitmapEncoder();encoder.Frames.Add(BitmapFrame.Create(target));
        using(var file=File.Create(Path.Combine(outDir,name+".png")))encoder.Save(file);
        Log("CAPTURE "+name+" "+w+"x"+h+" DIP, "+scale+"x raster");
        foreach(string id in new[]{"Game0","Game1","Game2","Play","Save","Gallery","Close","Story","Guide","Still"})
        {
            var e=Find<FrameworkElement>(id);if(!e.IsVisible)continue;
            var box=e.TransformToAncestor(window).TransformBounds(new Rect(e.RenderSize));
            if(box.Left < -1||box.Top < -1||box.Right>w+1||box.Bottom>h+1||box.Width<8||box.Height<8)
                throw new Exception(name+" outside viewport "+id+" "+box);
            if(e is Button || e is RadioButton)
            {
                var hit=window.InputHitTest(new Point(box.Left+box.Width/2,box.Top+box.Height/2)) as DependencyObject;
                if(hit==null||(!e.IsAncestorOf(hit)&&e!=hit))throw new Exception(name+" unreachable "+id);
            }
        }
        foreach(var tag in new[]{"Sub0","Sub1","Sub2","Story","Guide"})
        {
            var label=Find<TextBlock>(tag);
            var size=new FormattedText(label.Text,System.Globalization.CultureInfo.CurrentCulture,FlowDirection.LeftToRight,new Typeface(label.FontFamily,label.FontStyle,label.FontWeight,label.FontStretch),label.FontSize,label.Foreground);
            if(tag=="Guide"&&Find<RadioButton>("Game0").IsChecked==true)
            {
                Check(label.Text=="A / D 移动　按住 C 慢行　空格跳跃　K 挥剑　E 互动","all five default controls "+name);
                var rect=label.TransformToAncestor(window).TransformBounds(new Rect(label.RenderSize));
                var play=Find<Button>("Play");
                var button=play.TransformToAncestor(window).TransformBounds(new Rect(play.RenderSize));
                Log(String.Format("GUIDE {0} font {1} width {2:F1} / {3:F1} free {4:F1} DIP, line {5:F1} / {6:F1}, button gap {7:F1} DIP",
                    name,label.FontSize,size.Width,label.ActualWidth,label.ActualWidth-size.Width,size.Height,label.ActualHeight,button.Left-rect.Right));
                Check(label.ActualHeight<size.Height*1.25&&size.Width+16<label.ActualWidth&&rect.Right<button.Left,"guide is one line and clear of Play "+name);
            }
            if(size.Width>label.ActualWidth+2 || size.Height>label.ActualHeight+2)throw new Exception("clipped text "+tag+" "+size.Width+" / "+label.ActualWidth);
        }
        var rule=Find<Grid>("Rule");var tools=Find<StackPanel>("Tools");
        if(rule.IsVisible&&rule.TransformToAncestor(window).TransformBounds(new Rect(rule.RenderSize)).IntersectsWith(tools.TransformToAncestor(window).TransformBounds(new Rect(tools.RenderSize))))throw new Exception("ornament intersects toolbar");
        Log("PASS layout, text, and button centers "+name);
    }
    static void CaptureNotice()
    {
        window.Width=495;window.Height=289;window.UpdateLayout();Pump();
        var e=Find<FrameworkElement>("Dismiss");
        var bounds=e.TransformToAncestor(window).TransformBounds(new Rect(e.RenderSize));
        Check(e.IsEnabled&&e.IsVisible&&bounds.Top>=0&&bounds.Bottom<=window.ActualHeight,"dismiss visible at low height");
        var bitmap=new RenderTargetBitmap(990,578,192,192,PixelFormats.Pbgra32);bitmap.Render(window);
        var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bitmap));
        using(var output=File.Create(Path.Combine(outDir,"08-缺少入口.png")))png.Save(output);
    }
    static void Test()
    {
        var asm=Assembly.LoadFrom(Path.Combine(root,"开始游戏.exe"));
        var type=asm.GetType("ShanXing.Launcher",true);
        dispatch=type.GetMethod("Launch",BindingFlags.NonPublic|BindingFlags.Static);

        object shell=Activator.CreateInstance(type,BindingFlags.NonPublic|BindingFlags.Instance,null,new object[]{root,new Action<ProcessStartInfo>(Launch)},null);
        window=(Window)type.GetField("window",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(shell);
        window.Show();Pump();
        Log("System DPI scale "+PresentationSource.FromVisual(window).CompositionTarget.TransformToDevice.M11);
        Check(window.Title=="山行三作"&&calls.Count==0,"no launch on opening");
        Check(Find<Image>("Still").Source!=null&&!Find<Button>("Save").IsVisible,"first game preview");
        Capture("01-劈山",1162,678,1);
        Capture("09-劈山小屏",680,402,2);
        Capture("10-劈山窄窗",715,550,1);
        double minWidth=window.MinWidth,minHeight=window.MinHeight;
        window.MinWidth=400;window.MinHeight=220;
        Capture("11-劈山低可用高度",495,289,2);
        Capture("12-劈山横向窄高",944,341,1.5);
        window.MinWidth=minWidth;window.MinHeight=minHeight;
        KeyPress(Key.Down);
        Check(Find<RadioButton>("Game1").IsChecked==true&&Find<Button>("Save").IsVisible,"down selects seasons");
        Capture("02-四季同行",1162,678,1);
        Capture("04-小屏双倍",680,402,2);
        Capture("05-窄窗",715,550,1);
        window.MinWidth=400;window.MinHeight=220;
        Capture("06-低可用高度",495,289,2);
        Capture("07-横向窄高",944,341,1.5);
        Next("Play");Next("Save");Next("Gallery");
        KeyPress(Key.D3);
        Check(Find<RadioButton>("Game2").IsChecked==true&&!Find<Button>("Save").IsVisible,"number selects temple");
        Capture("03-云钟山境",1162,678,1);
        KeyPress(Key.Right);Check(Find<RadioButton>("Game0").IsChecked==true,"wrap selection");
        Check(calls.Count==0,"navigation and resize do not start any program");
        KeyPress(Key.Return);
        Check(calls.Count==1&&Path.GetFileName(calls[0].FileName)=="劈山.exe","Enter triggers the selected entry");
        Press("Play");Check(calls.Count==1,"double activation suppressed");
        KeyPress(Key.D2);Press("Play");Press("Save");
        Check(calls.Count==3&&!calls[1].Arguments.Contains("存档版")&&calls[2].Arguments.Contains("存档版"),"two CMD actions are distinct");
        KeyPress(Key.D3);Press("Play");Press("Gallery");
        Check(calls.Count==5&&calls[3].FileName==Path.Combine(root,@"云钟山境\双击游玩.html")&&calls[4].FileName==Path.Combine(root,"看游戏.html"),"both HTML paths");
        File.Move(Path.Combine(root,"看游戏.html"),Path.Combine(root,"hidden.html"));
        System.Threading.Thread.Sleep(875);Press("Gallery");
        Check(calls.Count==5&&Find<Border>("Notice").IsVisible&&!Find<Button>("Play").IsEnabled,"missing path does not launch");
        CaptureNotice();
        KeyPress(Key.Escape);
        Check(!Find<Border>("Notice").IsVisible&&window.IsVisible,"Escape dismisses notice");
        window.Close();Pump();
        File.Move(Path.Combine(root,@"实机画面\劈山.png"),Path.Combine(root,"hidden.png"));
        File.WriteAllText(Path.Combine(root,@"实机画面\四季同行.png"),"not a valid PNG");
        shell=Activator.CreateInstance(type,BindingFlags.NonPublic|BindingFlags.Instance,null,new object[]{root,new Action<ProcessStartInfo>(Launch)},null);
        window=(Window)type.GetField("window",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(shell);
        window.Show();Pump();
        Check(Find<TextBlock>("NoImage").IsVisible&&Find<Button>("Play").IsEnabled,"missing image preserves launcher");
        KeyPress(Key.Down);
        Check(Find<TextBlock>("NoImage").IsVisible&&Find<Button>("Save").IsVisible,"corrupt image falls back safely");
        KeyPress(Key.Escape);Check(!window.IsVisible,"Escape closes window");
    }
    [STAThread]
    static int Main(string[] args)
    {
        root=args[0];outDir=args[1];desk=args[2];
        try
        {
            if(!desk.StartsWith("ShanTest_")||!File.Exists(Path.Combine(root,"fixture-only")))return 98;
            var actual=new StringBuilder(150);int n;
            if(!GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),2,actual,300,out n)||actual.ToString()!=desk)return 99;
            Check(true,"private desktop verified before creating WPF");
            var app=new Application();app.ShutdownMode=ShutdownMode.OnExplicitShutdown;
            Test();app.Shutdown();
            Log("COMPLETE");return 0;
        }
        catch(Exception e){Log("FAIL "+e.ToString());return 1;}
    }
}