using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

internal static class ChatLinks {
    internal static string Workspace="";
    internal static Action<Window,string> ModelOpen=null;
    internal static Action<Window,string> MovieOpen=null;
    internal static Action<string,BitmapSource> FullImage=null;
    // Only open recognised documents with a file association. Do not shell-open
    // programs, shortcuts, installable formats or arbitrary script extensions.
    internal static Action<ProcessStartInfo> Launch = info => { Process.Start(info); };
    static readonly Regex Documents=new Regex(
        @"\.(?:txt|md|markdown|rtf|pdf|docx?|xlsx?|pptx?|ppsx|odt|ods|odp|csv|tsv|html?|png|jpe?g|jfif|bmp|gif|webp|tiff?|svg|avif|heic|mp3|wav|aac|flac|m4a|ogg|mp4|webm|m4v|mov|avi|mkv|zip|7z|rar|dwg|dxf|step|stp|3mf)\z",
        RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    static readonly Regex TextSources=new Regex(
        @"\.(?:log|jsonl?|xml|ya?ml|toml|ini|css|sql|py|cs|c|cc|h|cpp|hpp|java|jsx|tsx?|vue|go|rs|sh|rb|php|tex|srt|vtt|r|m)\z",
        RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    static void OpenAsText(string path){
        Launch(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"notepad.exe"),"\""+path+"\""){UseShellExecute=false});
    }
    static void OpenLocal(string path){
        string windows=Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        if(Directory.Exists(path)){
            Launch(new ProcessStartInfo(Path.Combine(windows,"explorer.exe"),"\""+path+"\""){UseShellExecute=false});
        }else if(Documents.IsMatch(path)){
            try{Launch(new ProcessStartInfo(path){UseShellExecute=true,Verb="open"});}
            catch(System.ComponentModel.Win32Exception ex){
                if((ex.NativeErrorCode!=1155&&ex.NativeErrorCode!=31)||!Regex.IsMatch(path,@"(?i)\.(txt|md|markdown|csv|tsv)\z"))throw;
                OpenAsText(path);
            }
        }else if(TextSources.IsMatch(path)){
            OpenAsText(path);
        }else{
            Launch(new ProcessStartInfo(Path.Combine(windows,"explorer.exe"),"/select,\""+path+"\""){UseShellExecute=false});
        }
    }
    internal static string TrimUrl(string s){
        // Strip mixed prose punctuation from the outside in, keeping balanced URL delimiters.
        int round=0,square=0,brace=0,end=s.Length;
        foreach(char c in s){
            if(c=='(')round--;else if(c==')')round++;
            if(c=='[')square--;else if(c==']')square++;
            if(c=='{')brace--;else if(c=='}')brace++;
        }
        while(end>0){
            char c=s[end-1];
            if(c==')'&&round>0)round--;
            else if(c==']'&&square>0)square--;
            else if(c=='}'&&brace>0)brace--;
            else if(".,;:!?'".IndexOf(c)<0)break;
            end--;
        }
        return s.Substring(0,end);
    }
    // 只识别原地址末尾的行列号。先解码会把文件名中的 %23L12 误当成定位标记。
    static readonly Regex Location=new Regex(@"(?:#L[0-9]+(?:C[0-9]+)?|:[0-9]+(?::[0-9]+)?)\z",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);
    static string Local(string value){
        var suffix=Location.Match(value);
        if(suffix.Success){
            if(suffix.Index==0||suffix.Index==1&&value[1]==':')return null;
            value=value.Substring(0,suffix.Index);
            if(Location.IsMatch(value)||value.EndsWith("\\")||value.EndsWith("/"))return null;
        }
        string s=Uri.UnescapeDataString(value).Replace('/','\\');
        if(String.IsNullOrWhiteSpace(s))return null;
        if(s.StartsWith(@"file:\\\",StringComparison.OrdinalIgnoreCase))s=s.Substring(8);
        if(Regex.IsMatch(s,@"^\\[a-zA-Z]:\\"))s=s.Substring(1);
        bool relative=!Regex.IsMatch(s,@"^[a-zA-Z]:\\");
        if(relative){
            if(s.StartsWith("\\")||s.Contains(":")||!Regex.IsMatch(Workspace??"",@"^[a-zA-Z]:[\\/]"))return null;
            s=Path.Combine(Workspace,s);
        }
        if(s.Substring(2).Contains(":")||s.Any(Char.IsControl)||s.IndexOfAny(new[]{'*','?','"','<','>','|'})>=0)return null;
        string path=Path.GetFullPath(s);
        if(Regex.IsMatch(path,@"(?i)\.(exe|com|msi|msp|scr|pif|bat|cmd|ps1|vbs|vbe|js|jse|wsf|wsh|hta|reg|lnk|url|scf|cpl|dll|application|appref-ms|search-ms|library-ms)$"))return null;
        if(relative&&!path.StartsWith(Path.GetFullPath(Workspace).TrimEnd('\\')+"\\",StringComparison.OrdinalIgnoreCase))return null;
        string root=Path.GetPathRoot(path);
        if(new DriveInfo(root).DriveType!=DriveType.Fixed)return null;
        string part=root;
        foreach(string name in path.Substring(root.Length).Split('\\')){
            if(name.Length==0)continue;
            if(Regex.IsMatch(name,@"(?i)^(con|prn|aux|nul|com\d|lpt\d|conin\$|conout\$) *(?:\.|$)|[. ]$"))return null;
            part=Path.Combine(part,name);
            if((File.GetAttributes(part)&(FileAttributes.ReparsePoint|FileAttributes.Offline))!=0)return null;
        }
        return path;
    }
    static BitmapSource ReadImage(string path,int width){
        if(!Regex.IsMatch(path,@"(?i)\.(png|jpe?g|jfif|gif|bmp|tiff?|webp)$"))throw new InvalidDataException();
        using(var stream=File.OpenRead(path)){
            if(stream.Length>33554432)throw new InvalidDataException();
            var frame=BitmapDecoder.Create(stream,BitmapCreateOptions.IgnoreColorProfile,BitmapCacheOption.None).Frames[0];
            if(frame.PixelWidth>16384||frame.PixelHeight>16384||(long)frame.PixelWidth*frame.PixelHeight>40000000)throw new InvalidDataException();
            stream.Position=0;
            var bitmap=new BitmapImage();
            bitmap.BeginInit();bitmap.CacheOption=BitmapCacheOption.OnLoad;
            bitmap.CreateOptions=BitmapCreateOptions.IgnoreColorProfile;
            bitmap.StreamSource=stream;
            if(frame.PixelWidth>=frame.PixelHeight)bitmap.DecodePixelWidth=Math.Min(width,frame.PixelWidth);
            else bitmap.DecodePixelHeight=Math.Min(width,frame.PixelHeight);
            bitmap.EndInit();bitmap.Freeze();return bitmap;
        }
    }
    static void Notice(string message){
        MessageBox.Show(message,"聊天链接",MessageBoxButton.OK,MessageBoxImage.Information);
    }
    static void Preview(Button button,string target,string title){
        try{
            string path=Local(target);
            if(FullImage!=null){FullImage(path,ReadImage(path,16384));return;}
            var view=new Image{Source=ReadImage(path,4096),Stretch=Stretch.Uniform};
            var area=SystemParameters.WorkArea;
            var win=new Window{Owner=Window.GetWindow(button),Title=title+"  ·  Esc 关闭",Content=view,
                Background=Brushes.Black,Width=area.Width*.82,Height=area.Height*.82,
                WindowStartupLocation=WindowStartupLocation.CenterOwner};
            win.KeyDown+=delegate(object o,KeyEventArgs e){if(e.Key==Key.Escape)win.Close();};
            win.Show();
        }catch{Notice("无法预览图片，请检查文件是否存在、格式和大小。\n"+target);}
    }
    internal static void Add(InlineCollection set,string label,string raw,bool image,Brush accent,Inline formatted=null,bool auto=false){
        string target=raw.Trim();
        if(target.StartsWith("<")&&target.EndsWith(">"))target=target.Substring(1,target.Length-2);
        Uri uri;
        bool web=Regex.IsMatch(target,@"(?i)^https?://")&&!target.Any(Char.IsControl)&&
            target.IndexOfAny(new[]{'\\','"'})<0&&Uri.TryCreate(target,UriKind.Absolute,out uri)&&
            (uri.Scheme=="https"||uri.Scheme=="http")&&uri.Host.Length>0&&uri.UserInfo.Length==0;
        if(auto&&!web){set.Add(new Run(raw));return;}
        string title=label.Length==0?(image?"图片":target):label;
        if(image&&!web){
            try{
                string path=Local(target);
                var thumb=new Image{Source=ReadImage(path,480),MaxWidth=260,MaxHeight=176,Stretch=Stretch.Uniform,StretchDirection=StretchDirection.DownOnly};
                var button=new Button{Content=thumb,Tag=title,Cursor=Cursors.Hand,ToolTip=title+" · 单击放大\n"+path,Padding=new Thickness(2)};
                System.Windows.Automation.AutomationProperties.SetName(button,title+"，单击放大");
                button.Click+=delegate{Preview(button,target,title);};
                var inline=new InlineUIContainer(button){Tag=title+" ("+target+")"};
                set.Add(inline);
                var para=inline.ElementStart.Paragraph;
                if(para!=null)para.LineStackingStrategy=LineStackingStrategy.MaxHeight;
                return;
            }catch{title+="（无法预览，点击查看）";}
        }else if(image)title+="（在浏览器打开远程图片）";
        var link=new Hyperlink(formatted??new Run(title)){ToolTip=target,Foreground=accent,Cursor=Cursors.Hand};
        // The mouse already hit a visible link. WPF may otherwise scroll the
        // document's first line into view when focus moves on button down.
        link.AddHandler(FrameworkElement.RequestBringIntoViewEvent,new RequestBringIntoViewEventHandler(
            delegate(object sender,RequestBringIntoViewEventArgs e){
                if(e.TargetObject==link && link.IsMouseOver && Mouse.LeftButton==MouseButtonState.Pressed)e.Handled=true;
            }));
        link.Click+=delegate(object sender,RoutedEventArgs e){
            e.Handled=true;
            try{
                if(web){
                    Process.Start(new ProcessStartInfo(new Uri(target).AbsoluteUri){UseShellExecute=true});
                    return;
                }
                string path=Local(target);
                if(path==null||(!File.Exists(path)&&!Directory.Exists(path))){Notice("仅支持 HTTP(S) 网页和安全的本地文件。\n"+target);return;}
                if(Directory.Exists(path)){OpenLocal(path);return;}
                if(MovieOpen!=null&&Regex.IsMatch(path,@"(?i)\.(mp4|m4v|webm|mov)\z")){MovieOpen(Window.GetWindow(link),path);return;}
                if(ModelOpen!=null&&Regex.IsMatch(path,@"(?i)\.(stl|obj)\z")){ModelOpen(Window.GetWindow(link),path);return;}
                if(FullImage!=null&&Regex.IsMatch(path,@"(?i)\.(png|jpe?g|jfif|gif|bmp|tiff?|webp)\z")){
                    BitmapSource loaded=null;
                    try{loaded=ReadImage(path,16384);}catch{}
                    if(loaded!=null){FullImage(path,loaded);return;}
                }
                OpenLocal(path);
            }catch{Notice("无法打开链接或定位文件，请检查地址与访问权限。\n"+target);}
        };
        set.Add(link);
    }
}
