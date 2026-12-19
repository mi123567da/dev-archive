using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

internal static class MoviePreview {
    internal static bool Supported(string path) {
        using(var movie=LocalMovie.TryOpen(path))return movie!=null;
    }

    internal static void Open(Window owner,string path) {
        using(var movie=LocalMovie.TryOpen(path)) {
            if(movie==null)throw new InvalidDataException("无法预览，请选择本机上有效的 MP4、M4V、MOV 或 WebM 视频。");
            var player=new Player(owner,movie);
            try { player.ShowDialog(); }
            finally { player.Release(); }
        }
    }

    // Only accept an existing drive path. Never interpret link text as a URI, expand
    // environment variables, or probe a UNC path before deciding whether it is local.
    sealed class LocalMovie : IDisposable {
        internal readonly string FileName;
        internal readonly Uri Source;
        internal readonly double Seconds;
        readonly FileStream stream;

        LocalMovie(string file,Uri source,FileStream input,double seconds) {
            FileName=file;Source=source;stream=input;Seconds=seconds;
        }
        public void Dispose() { stream.Dispose(); }

        static readonly Regex Device=new Regex(
            @"^(?:con|prn|aux|nul|conin\$|conout\$|(?:com|lpt)[0-9¹²³]) *(?:\.|$)",
            RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);

        internal static LocalMovie TryOpen(string value) {
            if(String.IsNullOrEmpty(value) || value.Length<7 ||
               !Regex.IsMatch(value,@"^[A-Za-z]:[\\/]") || value.IndexOf(':',2)>=0 ||
               !Regex.IsMatch(value,@"\.(mp4|m4v|mov|webm)\z",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant))
                return null;
            FileStream input=null;
            try {
                string path=value.Replace('/','\\'),part=path.Substring(0,3);
                if(new DriveInfo(part).DriveType!=DriveType.Fixed)return null;
                string[] names=path.Substring(3).Split('\\');
                foreach(string name in names) {
                    if(name.Length==0 || name.EndsWith(".",StringComparison.Ordinal) ||
                       name.EndsWith(" ",StringComparison.Ordinal) || Device.IsMatch(name) ||
                       name.IndexOfAny(Path.GetInvalidFileNameChars())>=0)return null;
                    foreach(char ch in name)if(Char.IsControl(ch))return null;
                    part=Path.Combine(part,name);
                    var attributes=File.GetAttributes(part);
                    if((attributes&(FileAttributes.ReparsePoint|FileAttributes.Offline|FileAttributes.Device))!=0 ||
                       ((attributes&FileAttributes.Directory)!=0)==(part.Length==path.Length))return null;
                }
                var uri=new Uri(path,UriKind.Absolute);
                if(!uri.IsFile || uri.IsUnc || uri.Host.Length!=0 || uri.Query.Length!=0 || uri.Fragment.Length!=0 ||
                   !String.Equals(uri.LocalPath,path,StringComparison.OrdinalIgnoreCase))return null;

                // Keep a read share while WPF asynchronously opens the checked file.
                input=File.Open(path,FileMode.Open,FileAccess.Read,FileShare.Read);
                var header=new Header(input);
                if(!header.IsVideo(path.EndsWith(".webm",StringComparison.OrdinalIgnoreCase)))return null;
                var result=new LocalMovie(path,uri,input,header.Seconds);
                input=null;
                return result;
            }catch(Exception) { return null; }
            finally { if(input!=null)input.Dispose(); }
        }
    }

    // Skip media payloads and read only a bounded number of container headers.
    // A renamed document, playlist or audio-only file must not reach WPF or the shell.
    sealed class Header {
        readonly Stream file;
        int remaining=4096;
        bool video,data,webm;
        internal double Seconds;
        internal Header(Stream input) { file=input; }

        long Number(int count) {
            long result=0;
            for(int i=0;i<count;i++) {
                int b=file.ReadByte();
                if(b<0)throw new EndOfStreamException();
                result=(result<<8)|((long)(byte)b);
            }
            return result;
        }
        string Four() {
            return new string(new[]{(char)Number(1),(char)Number(1),(char)Number(1),(char)Number(1)});
        }
        internal bool IsVideo(bool web) {
            if(web) {
                Elements(file.Length,0);
                return webm && video && data;
            }
            Boxes(file.Length,"");
            return video && data;
        }
        void Boxes(long limit,string parent) {
            while(file.Position<limit) {
                long start=file.Position;
                if(--remaining<0 || limit-start<8)throw new InvalidDataException();
                long size=Number(4);
                string type=Four();
                if(size==1)size=Number(8);
                else if(size==0)size=limit-start;
                if(size<file.Position-start || size>limit-start)throw new InvalidDataException();
                long end=start+size,length=end-file.Position;
                if(start==0 && type!="ftyp" && type!="wide" && type!="free" && type!="mdat" && type!="moov")
                    throw new InvalidDataException();
                if(type=="rmra" || type=="rdrf" || type=="cmov")throw new InvalidDataException();
                if(parent=="dref") {
                    // Data references must be self-contained, with no target path or URL.
                    if(length!=4 || Number(4)!=1)throw new InvalidDataException();
                }else if(parent=="" && type=="mdat")data|=length>0;
                else if(parent=="" && type=="moov" || parent=="moov" && type=="trak" ||
                        parent=="trak" && type=="mdia" || parent=="mdia" && type=="minf" ||
                        parent=="minf" && type=="dinf")Boxes(end,type);
                else if(parent=="dinf" && type=="dref") {
                    if(length<8)throw new InvalidDataException();
                    file.Position+=8;Boxes(end,type);
                }else if(parent=="mdia" && type=="hdlr" && length>=12) {
                    file.Position+=8;video|=Four()=="vide";
                }else if(parent=="moov" && type=="mvhd" && length>=20) {
                    // WPF may round short films to whole seconds or return Automatic.
                    long version=Number(1);
                    if(version==0 || (version==1 && length>=32)) {
                        file.Position+=version==0?11:19;
                        long scale=Number(4),ticks=Number(version==0?4:8);
                        if(scale>0 && ticks>0 && ticks!=UInt32.MaxValue && ticks/(double)scale<TimeSpan.MaxValue.TotalSeconds)
                            Seconds=ticks/(double)scale;
                    }
                }
                file.Position=end;
                if(parent=="" && data && video)return;
            }
        }

        // EBML element IDs keep their length bit. Sizes omit it and may be unknown.
        long Vint(bool id) {
            int first=(int)Number(1),mask=128,count=1;
            while((first&mask)==0) {
                if(++count>(id?4:8))throw new InvalidDataException();
                mask>>=1;
            }
            long result=id?first:first-mask;
            for(int i=1;i<count;i++)result=(result<<8)|Number(1);
            return !id && result==(1L<<(7*count))-1 ? -1 : result;
        }
        void Elements(long limit,long parent) {
            const long ebml=0x1A45DFA3,segment=0x18538067,tracks=0x1654AE6B,entry=0xAE,cluster=0x1F43B675;
            while(file.Position<limit) {
                if(--remaining<0)throw new InvalidDataException();
                long start=file.Position,id=Vint(true),length=Vint(false);
                if(start==0 && id!=ebml)throw new InvalidDataException();
                if(length<0 && (id==segment || id==cluster))length=limit-file.Position;
                if(length<0 || length>limit-file.Position)throw new InvalidDataException();
                long end=file.Position+length;
                if(parent==0 && (id==ebml || id==segment) || parent==segment && id==tracks ||
                   parent==tracks && id==entry)Elements(end,id);
                else if(parent==ebml && id==0x4282 && length==4)webm=Four()=="webm";
                else if(parent==entry && id==0x83 && length>0 && length<=8)video|=Number((int)length)==1;
                else if(parent==segment && id==cluster && length>0)data=true;
                file.Position=end;
                if(video && data)return;
            }
        }
    }

    static Brush Ink(string color) {
        var brush=(Brush)new BrushConverter().ConvertFromString(color);
        brush.Freeze();return brush;
    }

    enum Phase { Idle, Opening, Paused, Playing, Ended, Failed, Closed }

    sealed class Player : Window {
        readonly LocalMovie movie;
        readonly Grid stage=new Grid { Background=Ink("#151515"),ClipToBounds=true };
        readonly Button play,fit,external;
        readonly Slider seek=new Slider { Minimum=0,Maximum=1,IsEnabled=false,IsMoveToPointEnabled=true,
            Margin=new Thickness(0,0,0,6),VerticalAlignment=VerticalAlignment.Center,ToolTip="拖动或单击跳转" };
        readonly TextBlock time=new TextBlock { Text="00:00 / --:--",FontFamily=new FontFamily("Consolas"),
            FontSize=14,Margin=new Thickness(12,0,0,0),VerticalAlignment=VerticalAlignment.Center };
        readonly TextBlock details=new TextBlock { Foreground=Ink("#746E67"),FontSize=12,
            HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center };
        readonly TextBlock message=new TextBlock { Text="正在读取视频…",TextAlignment=TextAlignment.Center,
            TextWrapping=TextWrapping.Wrap,Foreground=Brushes.White,FontSize=15,LineHeight=23 };
        readonly StackPanel notice=new StackPanel { VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(12) };
        readonly TextBlock feedback=new TextBlock { Foreground=Brushes.White,FontSize=13,TextWrapping=TextWrapping.Wrap };
        readonly Border toast;
        readonly DispatcherTimer hide=new DispatcherTimer { Interval=TimeSpan.FromSeconds(2) };
        readonly DispatcherTimer timer=new DispatcherTimer(DispatcherPriority.Background) { Interval=TimeSpan.FromMilliseconds(120) };
        readonly Stopwatch opening=new Stopwatch();
        readonly System.Windows.Shapes.Path symbol=new System.Windows.Shapes.Path { Width=13,Height=14,
            Fill=Brushes.White,Stretch=Stretch.Uniform,Margin=new Thickness(0,0,7,0) };
        readonly TextBlock action=new TextBlock { VerticalAlignment=VerticalAlignment.Center };
        MediaElement media;
        Phase phase;
        double duration;
        bool updating,dragging;

        internal Player(Window owner,LocalMovie source) {
            movie=source;
            var area=SystemParameters.WorkArea;
            bool owned=owner!=null && owner.IsVisible;
            Title="视频预览";
            Width=Math.Min(1050,area.Width*.86);Height=Math.Min(750,area.Height*.88);
            MinWidth=Math.Min(360,Width);MinHeight=Math.Min(320,Height);
            UseLayoutRounding=true;ShowInTaskbar=!owned;
            WindowStartupLocation=owned?WindowStartupLocation.CenterOwner:WindowStartupLocation.CenterScreen;
            if(owned)Owner=owner;
            FontFamily=owner!=null?owner.FontFamily:new FontFamily("Segoe UI, Microsoft YaHei UI");
            Background=Ink("#FFFEFC");Foreground=Ink("#302D2B");
            if(owner!=null) {
                var style=owner.TryFindResource(typeof(Button)) as Style;
                if(style!=null)Resources[typeof(Button)]=style;
                Icon=owner.Icon;
            }

            var root=new DockPanel { Background=Background };
            var top=new DockPanel { Margin=new Thickness(16,6,8,6) };
            var copy=Tool("复制路径","复制完整文件路径","M5,5 H15 V15 H5 Z M2,11 H1 V1 H11 V2");
            var locate=Tool("定位文件","在文件资源管理器中选中此视频","M1,3 H6 L8,5 H15 V14 H1 Z M1,7 H15");
            DockPanel.SetDock(locate,Dock.Right);top.Children.Add(locate);
            DockPanel.SetDock(copy,Dock.Right);top.Children.Add(copy);
            top.Children.Add(new TextBlock { Text=Path.GetFileName(movie.FileName),ToolTip=movie.FileName,
                TextTrimming=TextTrimming.CharacterEllipsis,VerticalAlignment=VerticalAlignment.Center,
                FontSize=14,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,0,8,0) });
            DockPanel.SetDock(top,Dock.Top);root.Children.Add(top);

            var controls=new DockPanel { Margin=new Thickness(14,6,14,11) };
            AutomationProperties.SetName(seek,"播放进度（秒）");
            DockPanel.SetDock(seek,Dock.Top);controls.Children.Add(seek);
            play=Tool("播放","播放或暂停 · 空格");
            var caption=new StackPanel { Orientation=Orientation.Horizontal };
            caption.Children.Add(symbol);caption.Children.Add(action);play.Content=caption;
            play.MinWidth=82;
            fit=Tool("铺满窗口","按比例放大并裁切边缘");
            fit.Background=Ink("#F2EEE9");
            play.IsEnabled=fit.IsEnabled=false;
            external=Tool("用默认播放器打开","使用系统关联的播放器打开此本地文件");
            external.Visibility=Visibility.Collapsed;
            external.HorizontalAlignment=HorizontalAlignment.Center;
            external.Margin=new Thickness(0,12,0,0);
            var primary=owner!=null?owner.TryFindResource("primary") as Style:null;
            foreach(var button in new[]{play,external}) {
                if(primary!=null)button.Style=primary;
                else { button.Background=Ink("#C53624");button.Foreground=Brushes.White; }
            }
            SetAction("播放");
            DockPanel.SetDock(fit,Dock.Right);controls.Children.Add(fit);
            controls.Children.Add(play);controls.Children.Add(time);controls.Children.Add(details);
            controls.SizeChanged+=delegate {
                details.Visibility=controls.ActualWidth>=510?Visibility.Visible:Visibility.Collapsed;
                time.FontSize=controls.ActualWidth<335?12:14;
            };
            DockPanel.SetDock(controls,Dock.Bottom);root.Children.Add(controls);

            notice.Children.Add(message);notice.Children.Add(external);stage.Children.Add(notice);
            toast=new Border { Child=feedback,Background=Ink("#EA353330"),CornerRadius=new CornerRadius(8),
                HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Top,
                Margin=new Thickness(10),Padding=new Thickness(12,6,12,6),IsHitTestVisible=false,Visibility=Visibility.Collapsed };
            stage.Children.Add(toast);root.Children.Add(stage);Content=root;
            hide.Tick+=delegate { hide.Stop();toast.Visibility=Visibility.Collapsed; };
            play.Click+=delegate { Toggle(); };
            stage.MouseLeftButtonDown+=delegate(object sender,MouseButtonEventArgs e) {
                if(play.IsEnabled && e.ClickCount==1) { e.Handled=true;Toggle(); }
            };
            fit.Click+=delegate {
                if(!fit.IsEnabled)return;
                bool fill=media.Stretch==Stretch.Uniform;
                media.Stretch=fill?Stretch.UniformToFill:Stretch.Uniform;
                fit.Content=fill?"适应窗口":"铺满窗口";
                fit.ToolTip=fill?"显示完整画面":"按比例放大并裁切边缘";
                AutomationProperties.SetName(fit,(string)fit.Content);
            };
            copy.Click+=delegate {
                try { Clipboard.SetText(movie.FileName);Notify("路径已复制"); }
                catch(Exception) { Notify("暂时无法复制，请稍后重试。"); }
            };
            locate.Click+=delegate { Launch(false); };
            external.Click+=delegate { if(phase==Phase.Failed)Launch(true); };
            seek.AddHandler(Thumb.DragStartedEvent,new DragStartedEventHandler(delegate { dragging=true; }));
            seek.AddHandler(Thumb.DragCompletedEvent,new DragCompletedEventHandler(delegate(object sender,DragCompletedEventArgs e) {
                dragging=false;
                if(!e.Canceled)SeekTo(seek.Value);
                else if(seek.IsEnabled)RefreshPosition();
            }));
            seek.ValueChanged+=delegate {
                if(updating || !seek.IsEnabled)return;
                if(dragging)ShowTime(seek.Value);
                else SeekTo(seek.Value);
            };
            PreviewKeyDown+=Keys;
            timer.Tick+=delegate {
                if(phase==Phase.Opening && opening.Elapsed.TotalSeconds>=15)Fail("读取视频超时。");
                else if(phase==Phase.Playing && !dragging)RefreshPosition();
            };
            Loaded+=delegate { LoadMovie(); };
            Closed+=delegate { Release(); };
        }

        static Button Tool(string text,string tip,string icon=null) {
            var button=new Button { Content=text,ToolTip=tip,Cursor=Cursors.Hand,FontSize=13,Height=34,
                Padding=new Thickness(10,4,10,4),HorizontalContentAlignment=HorizontalAlignment.Center };
            AutomationProperties.SetName(button,text);
            if(icon!=null) {
                var row=new StackPanel { Orientation=Orientation.Horizontal };
                row.Children.Add(new System.Windows.Shapes.Path { Data=Geometry.Parse(icon),Width=16,Height=16,
                    VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,6,0),Stroke=Ink("#524D48"),
                    StrokeThickness=1.4,StrokeLineJoin=PenLineJoin.Round,StrokeEndLineCap=PenLineCap.Round });
                row.Children.Add(new TextBlock { Text=text,VerticalAlignment=VerticalAlignment.Center });
                button.Content=row;
            }
            return button;
        }
        void SetAction(string label) {
            action.Text=label;AutomationProperties.SetName(play,label);
            symbol.Data=Geometry.Parse(label=="暂停"?"M1,0 H5 V14 H1 Z M9,0 H13 V14 H9 Z":"M1,0 L13,7 1,14 Z");
        }
        void Notify(string text) {
            hide.Stop();feedback.Text=text;toast.Visibility=Visibility.Visible;hide.Start();
        }
        void Launch(bool player) {
            // Do not trust a stale path after a failed decode or a long-lived dialog.
            using(var check=LocalMovie.TryOpen(movie.FileName)) {
                if(check==null) { Notify("视频已移动或无法访问。");return; }
                try {
                    var start=player
                        ? new ProcessStartInfo(check.FileName) { Verb="open",UseShellExecute=true,ErrorDialog=false }
                        : new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),
                            "/select,\""+check.FileName+"\"") { UseShellExecute=false };
                    using(Process.Start(start)) { }
                }catch(Exception) { Notify(player?"无法打开，请检查默认播放器设置。":"无法定位文件。"); }
            }
        }

        void LoadMovie() {
            if(phase!=Phase.Idle)return;
            phase=Phase.Opening;
            try {
                media=new MediaElement { LoadedBehavior=MediaState.Manual,UnloadedBehavior=MediaState.Manual,
                    ScrubbingEnabled=true,Stretch=Stretch.Uniform };
                AutomationProperties.SetName(media,"视频画面，单击播放或暂停");
                media.MediaOpened+=Opened;media.MediaEnded+=Ended;media.MediaFailed+=Failed;
                stage.Children.Insert(0,media);
                opening.Start();timer.Start();
                media.Source=movie.Source;
                media.Pause(); // Load the first frame without playing, even briefly.
            }catch(Exception) { Fail("无法在这里预览此视频。"); }
        }
        void Opened(object sender,RoutedEventArgs args) {
            if(phase!=Phase.Opening)return;
            try {
                if(!media.HasVideo || media.NaturalVideoWidth<=0 || media.NaturalVideoHeight<=0) {
                    Fail("未能解码视频画面。");return;
                }
                opening.Stop();timer.Stop();phase=Phase.Paused;
                duration=movie.Seconds;
                if(duration<=0 && media.NaturalDuration.HasTimeSpan)duration=media.NaturalDuration.TimeSpan.TotalSeconds;
                if(duration>0) {
                    seek.Maximum=duration;seek.SmallChange=Math.Min(1,duration/20);
                    seek.LargeChange=Math.Min(5,duration/5);seek.IsEnabled=true;
                }
                details.Text=media.NaturalVideoWidth+" × "+media.NaturalVideoHeight+"   ·   "+
                    Path.GetExtension(movie.FileName).Substring(1).ToUpperInvariant();
                play.IsEnabled=fit.IsEnabled=true;
                stage.Cursor=Cursors.Hand;notice.Visibility=Visibility.Collapsed;
                ShowTime(0);
            }catch(Exception) { Fail("无法在这里预览此视频。"); }
        }
        void Failed(object sender,ExceptionRoutedEventArgs args) {
            Fail("无法在这里播放此视频。");
        }
        void Fail(string text) {
            if(phase==Phase.Closed || phase==Phase.Failed)return;
            phase=Phase.Failed;
            play.IsEnabled=fit.IsEnabled=seek.IsEnabled=false;stage.Cursor=Cursors.Arrow;
            ReleaseMedia();
            details.Text="";SetAction("播放");time.Text="--:-- / --:--";
            notice.Visibility=Visibility.Visible;
            using(var check=LocalMovie.TryOpen(movie.FileName)) {
                if(check==null)message.Text="视频已移动或无法访问。";
                else {
                    message.Text=text+"\n系统可能缺少解码器，或视频文件已损坏。";
                    external.Visibility=Visibility.Visible;
                }
            }
        }
        void Ended(object sender,RoutedEventArgs args) {
            if(phase!=Phase.Playing)return;
            timer.Stop();phase=Phase.Ended;SetAction("重播");
            if(!dragging)ShowTime(duration);
        }
        void Toggle() {
            if(!play.IsEnabled || dragging)return;
            try {
                if(phase==Phase.Playing) {
                    media.Pause();timer.Stop();phase=Phase.Paused;SetAction("播放");RefreshPosition();
                }else if(phase==Phase.Paused || phase==Phase.Ended) {
                    if(phase==Phase.Ended) { media.Position=TimeSpan.Zero;ShowTime(0); }
                    phase=Phase.Playing;SetAction("暂停");timer.Start();media.Play();
                }
            }catch(Exception) { Fail("暂时无法播放此视频。"); }
        }
        void SeekTo(double seconds) {
            if(!seek.IsEnabled)return;
            try {
                double target=Math.Max(0,Math.Min(seconds,duration));
                if(target>=duration) {
                    media.Pause();timer.Stop();phase=Phase.Ended;SetAction("重播");
                }else if(phase==Phase.Ended) {
                    media.Pause();phase=Phase.Paused;SetAction("播放");
                }
                media.Position=TimeSpan.FromSeconds(target);
                ShowTime(target);
            }catch(Exception) { Fail("暂时无法跳转到此位置。"); }
        }
        void RefreshPosition() {
            try { ShowTime(phase==Phase.Ended?duration:media.Position.TotalSeconds); }
            catch(Exception) { Fail("无法读取视频进度。"); }
        }
        void ShowTime(double seconds) {
            updating=true;
            try {
                if(duration>0 && !dragging)seek.Value=seconds;
                time.Text=Stamp(seconds)+" / "+(duration>0?Stamp(duration):"--:--");
            }finally { updating=false; }
        }
        string Stamp(double seconds) {
            var value=TimeSpan.FromSeconds(Math.Max(0,seconds));
            if(value.TotalHours>=1 || duration>=3600)
                return ((int)value.TotalHours).ToString(CultureInfo.InvariantCulture)+value.ToString(@"\:mm\:ss");
            return value.ToString(duration>0 && duration<60?@"mm\:ss\.f":@"mm\:ss");
        }
        void Keys(object sender,KeyEventArgs e) {
            if(e.Key==Key.Escape) { e.Handled=true;Close();return; }
            if(Keyboard.Modifiers!=ModifierKeys.None)return;
            if(e.Key==Key.Space && (play.IsKeyboardFocused || !(Keyboard.FocusedElement is Button))) {
                e.Handled=true;
                if(!e.IsRepeat)Toggle();
            }else if((e.Key==Key.Left || e.Key==Key.Right) && seek.IsEnabled && !dragging && !seek.IsKeyboardFocusWithin) {
                e.Handled=true;SeekTo(seek.Value+(e.Key==Key.Right?1:-1)*seek.LargeChange);
            }
        }
        void ReleaseMedia() {
            opening.Stop();timer.Stop();
            if(media!=null) {
                media.MediaOpened-=Opened;media.MediaEnded-=Ended;media.MediaFailed-=Failed;
                try { media.Close(); } catch(Exception) { }
                try { media.Source=null; } catch(Exception) { }
                stage.Children.Remove(media);media=null;
            }
            movie.Dispose();
        }
        internal void Release() {
            if(phase==Phase.Closed)return;
            phase=Phase.Closed;hide.Stop();ReleaseMedia();
        }
    }
}
