using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media.Imaging;
using System.Windows.Shell;

[assembly: AssemblyTitle("山行三作")]
[assembly: AssemblyProduct("山行三作")]
[assembly: AssemblyDescription("本机游戏选集")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace ShanXing
{
    internal sealed class Launcher
    {
        static readonly string[] Titles={"劈山","四季同行","云钟山境"};
        static readonly string[] Stories={"越过断崖，循灯登上山巅。","空格闪避，Q / E / R 施放技能。","寻三口古钟，听回音开山门。"};
        static readonly string[] Guides={"A / D 移动　按住 C 慢行　空格跳跃　K 挥剑　E 互动","临时试玩不存档，游玩时请保留命令窗口。","WASD 行走　E 敲钟　G 引路　P 留影"};
        static readonly string[] Entries={@"劈山\劈山.exe",@"四季同行\四季同行.cmd",@"云钟山境\双击游玩.html",@"四季同行\四季同行-存档版.cmd","看游戏.html"};
        readonly string root;
        readonly Action<ProcessStartInfo> start;
        readonly Window window;
        readonly RadioButton[] tabs=new RadioButton[3];
        readonly BitmapImage[] stills=new BitmapImage[3];
        readonly Button play,save;
        readonly Border notice;
        readonly Stopwatch lastLaunch=new Stopwatch();
        int lastEntry=-1,active;
        IInputElement previous;
        T Find<T>(string name) where T:class { return (T)window.FindName(name); }

        [STAThread]
        static void Main()
        {
            var app=new Application();
            var shell=new Launcher(AppDomain.CurrentDomain.BaseDirectory,Launch);
            app.Run(shell.window);
        }
        static void Launch(ProcessStartInfo info)
        {
            // Close only our process handle. The application or console lives independently.
            using(Process child=Process.Start(info)) { }
        }
        internal Launcher(string directory,Action<ProcessStartInfo> launch)
        {
            root=Path.GetFullPath(directory);
            start=launch;
            using(Stream markup=typeof(Launcher).Assembly.GetManifestResourceStream("ShanXing.Shell"))
                window=(Window)XamlReader.Load(markup);
            Rect area=SystemParameters.WorkArea;
            double scale=Math.Min(1.0,Math.Min((area.Width-24)/1162.0,(area.Height-24)/678.0));
            window.Width=Math.Max(1,1162*scale);
            window.Height=Math.Max(1,678*scale);
            window.MinWidth=Math.Min(680,window.Width);
            window.MinHeight=Math.Min(402,window.Height);
            var chrome=new WindowChrome {
                CaptionHeight=32,ResizeBorderThickness=new Thickness(6),
                CornerRadius=new CornerRadius(0),GlassFrameThickness=new Thickness(0),UseAeroCaptionButtons=false
            };
            WindowChrome.SetWindowChrome(window,chrome);
            WindowChrome.SetIsHitTestVisibleInChrome(Find<StackPanel>("Tools"),true);
            Find<Grid>("Hills").Children.Add(new Ink(false));
            Find<Grid>("Mark").Children.Add(new Ink(true));
            notice=Find<Border>("Notice");
            play=Find<Button>("Play");save=Find<Button>("Save");
            for(int i=0;i<tabs.Length;i++)
            {
                int index=i;
                tabs[i]=Find<RadioButton>("Game"+i);
                tabs[i].Checked+=delegate { Select(index); };
            }
            play.Click+=delegate { Open(active); };
            save.Click+=delegate { if(active==1)Open(3); };
            Find<Button>("Gallery").Click+=delegate { Open(4); };
            Find<Button>("Minimize").Click+=delegate { window.WindowState=WindowState.Minimized; };
            Find<Button>("Maximize").Click+=delegate { window.WindowState=window.WindowState==WindowState.Maximized?WindowState.Normal:WindowState.Maximized; };
            Find<Button>("Close").Click+=delegate { window.Close(); };
            Find<Button>("Dismiss").Click+=delegate { Dismiss(); };
            window.PreviewKeyDown+=OnKey;
            window.Loaded+=delegate { tabs[active].Focus(); };
            window.SizeChanged+=delegate { Fit(); };
            Select(0);
        }
        void Fit()
        {
            double scale=Math.Min(window.ActualHeight/678.0,window.ActualWidth/1162.0);
            bool small=scale<.82;
            Find<TextBlock>("Guide").FontSize=small?20:17;
            Find<TextBlock>("Story").FontSize=small?27:25;
            for(int i=0;i<3;i++)Find<TextBlock>("Sub"+i).FontSize=small?17.5:16;
            var hints=Find<StackPanel>("HelpKeys");
            foreach(TextBlock item in hints.Children)item.FontSize=small?18:16;
            var tools=Find<StackPanel>("Tools");
            tools.Margin=new Thickness(0,scale<.75?6:10,9,0);
            bool compact=scale<.52;
            foreach(Button item in tools.Children)
            {
                item.Height=compact?28:35;
                item.Width=item.Name=="Gallery"?(compact?92:115):(compact?33:40);
            }
            // Keep the heading ornament clear of the fixed-size caption buttons.
            var rule=Find<Grid>("Rule");
            double reserve=(compact?206:252)/Math.Max(.01,scale)-36;
            rule.Visibility=reserve>704?Visibility.Hidden:Visibility.Visible;
            rule.Margin=new Thickness(0,0,Math.Max(30,Math.Min(704,reserve)),0);
        }
        BitmapImage ImageFor(int index)
        {
            if(stills[index]!=null)return stills[index];
            string file=Path.Combine(root,"实机画面",Titles[index]+".png");
            try
            {
                using(var stream=new FileStream(file,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
                {
                    var source=new BitmapImage();
                    source.BeginInit();source.StreamSource=stream;
                    source.CacheOption=BitmapCacheOption.OnLoad;
                    source.CreateOptions=BitmapCreateOptions.IgnoreColorProfile;
                    source.DecodePixelWidth=1536;
                    source.EndInit();source.Freeze();
                    stills[index]=source;
                    return source;
                }
            }
            catch(IOException) { }
            catch(UnauthorizedAccessException) { }
            catch(NotSupportedException) { }
            catch(ArgumentException) { }
            catch(InvalidOperationException) { }
            catch(System.Runtime.InteropServices.COMException) { }
            catch(FormatException) { }
            return null;
        }
        void Select(int index)
        {
            active=index;
            var picture=Find<Image>("Still");
            picture.Source=ImageFor(index);
            AutomationProperties.SetName(picture,Titles[index]+"实机画面");
            Find<TextBlock>("NoImage").Visibility=picture.Source==null?Visibility.Visible:Visibility.Collapsed;
            Find<TextBlock>("Story").Text=Stories[index];
            Find<TextBlock>("Guide").Text=Guides[index];
            string action=index==1?"临时试玩":"开始游戏";
            Find<TextBlock>("ActionLabel").Text=action;
            AutomationProperties.SetName(play,Titles[index]+" · "+action);
            play.Width=index==1?154:184;
            save.Visibility=index==1?Visibility.Visible:Visibility.Collapsed;
        }
        void OnKey(object sender,KeyEventArgs e)
        {
            if(Keyboard.Modifiers!=ModifierKeys.None)return;
            if(notice.IsVisible)
            {
                if(e.Key==Key.Escape||e.Key==Key.Return)Dismiss();
                e.Handled=e.Key!=Key.Space;
                return;
            }
            if(e.Key==Key.Escape) { e.Handled=true;window.Close();return; }
            if(e.Key==Key.Return)
            {
                if(e.IsRepeat){e.Handled=true;return;}
                if(!(Keyboard.FocusedElement is Button)) { e.Handled=true;Open(active); }
                return;
            }
            int chosen=-1;
            switch(e.Key)
            {
                case Key.Up: case Key.Left: chosen=(active+2)%3;break;
                case Key.Down: case Key.Right: chosen=(active+1)%3;break;
                case Key.D1: case Key.NumPad1: chosen=0;break;
                case Key.D2: case Key.NumPad2: chosen=1;break;
                case Key.D3: case Key.NumPad3: chosen=2;break;
            }
            if(chosen<0)return;
            e.Handled=true;tabs[chosen].IsChecked=true;tabs[chosen].Focus();
        }
        void Open(int index)
        {
            if(notice.IsVisible||lastEntry==index&&lastLaunch.IsRunning&&lastLaunch.ElapsedMilliseconds<850)return;
            string file=Path.Combine(root,Entries[index]);
            if(!File.Exists(file))
            {
                Notify("未找到「"+Entries[index]+"」。请完整解压选集，并保留原来的目录结构。");
                return;
            }
            var info=new ProcessStartInfo {
                WorkingDirectory=Path.GetDirectoryName(file),FileName=file,
                UseShellExecute=Path.GetExtension(file).Equals(".html",StringComparison.OrdinalIgnoreCase),
                CreateNoWindow=false,WindowStyle=ProcessWindowStyle.Normal,
                ErrorDialog=false
            };
            if(index==1||index==3)
            {
                // Keep the package directory out of the cmd expression, including &, % and spaces.
                info.FileName=Path.Combine(Environment.SystemDirectory,"cmd.exe");
                info.Arguments="/d /v:off /s /c \"\".\\"+Path.GetFileName(file)+"\"\"";
            }
            try { start(info);lastEntry=index;lastLaunch.Restart(); }
            catch(System.ComponentModel.Win32Exception ex){ Notify("无法打开「"+Entries[index]+"」。"+ex.Message); }
            catch(InvalidOperationException ex){ Notify("启动失败。"+ex.Message); }
            catch(UnauthorizedAccessException){ Notify("没有权限打开「"+Entries[index]+"」。"); }
        }
        void Notify(string message)
        {
            previous=Keyboard.FocusedElement;
            Find<TextBlock>("NoticeText").Text=message;
            notice.Visibility=Visibility.Visible;
            Find<Viewbox>("Zoom").IsEnabled=false;
            Find<Viewbox>("Zoom").Opacity=.36;
            Find<Button>("Gallery").IsEnabled=false;
            Find<Button>("Dismiss").Focus();
        }
        void Dismiss()
        {
            notice.Visibility=Visibility.Collapsed;
            Find<Viewbox>("Zoom").IsEnabled=true;
            Find<Viewbox>("Zoom").Opacity=1;
            Find<Button>("Gallery").IsEnabled=true;
            if(previous!=null)Keyboard.Focus(previous);
        }
    }
}