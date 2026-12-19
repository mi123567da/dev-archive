using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Markup;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using System.Collections.Generic;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed class Recent {
    public string Star{get;set;}
    public string Age{get;set;}
    public string Tone{get;set;}
    public string Time{get;set;}
    public string Title{get;set;}
    public string Id{get;set;}
}
public sealed partial class Shell {
    public readonly Window Window;
    T F<T>(string n) where T:class {return (T)Window.FindName(n);}
    Button Btn(string n){return F<Button>(n);}
    TextBlock Label(string n){return F<TextBlock>(n);}
    TextBox Input {get{return F<TextBox>("Input");}}
    ListBox History {get{return F<ListBox>("History");}}
    string folder="",fault="";
    bool busy,closing,sending,listing,offline;
    int permission;
    LabGuard guard;
    ProcessStartInfo agentStart;
    Rpc rpc;
    readonly string recent=Path.Combine(Launcher.state,"last-folder.txt");
    readonly string[] modes={"只读","工作区可写","完全访问"};
    bool ready;
    public Shell() {
        using(var src=new MemoryStream(Launcher.Resource("Shell.xaml")))Window=(Window)XamlReader.Load(src);
        using(var src=new MemoryStream(Launcher.Resource("BENCH.png"))){
            var bowl=System.Windows.Media.Imaging.BitmapFrame.Create(src,
                System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat,
                System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
            bowl.Freeze();
            Window.Resources["BenchBowl"]=bowl;
            Window.Icon=bowl;
        }
        Window.Width=Math.Min(Window.Width,SystemParameters.WorkArea.Width*.95);
        Window.Height=Math.Min(Window.Height,SystemParameters.WorkArea.Height*.94);
        Window.MinWidth=Math.Min(760,SystemParameters.WorkArea.Width*.95);
        Window.MinHeight=Math.Min(540,SystemParameters.WorkArea.Height*.94);
        SetupFrame();
        InitWorkspace();SetupChoices();InitTasks();InitArchiveSearch();SetupTurnDisplay();SetupQuickActions();SetupNavigation();
        ConnectForm();
        var path=F<TextBox>("Folder");
        path.Text=Path.Combine(Launcher.state,"工作区");
        try{
            if(File.Exists(recent)){
                string previous=File.ReadAllText(recent);
                if(Directory.Exists(previous))path.Text=previous;
            }
        }catch(IOException){}catch(UnauthorizedAccessException){}
        Directory.CreateDirectory(path.Text);path.CaretIndex=path.Text.Length;
        Btn("Browse").Click+=delegate{
            using(var picker=new System.Windows.Forms.FolderBrowserDialog{SelectedPath=path.Text,Description="选择 炸酱面工作目录"}) {
                if(picker.ShowDialog()==System.Windows.Forms.DialogResult.OK)path.Text=picker.SelectedPath;
            }
        };
        F<ComboBox>("Permission").SelectionChanged+=delegate{
            int n=F<ComboBox>("Permission").SelectedIndex;
            Label("Hint").Text=n==2?"完全访问允许直接运行命令、修改或删除文件。请仅在可信目录中使用。":n==1?"可修改此工作区内的文件。额外操作按需询问。":"可以查看文件。如需修改项目，请选择工作区可写。";
        };
        F<RadioButton>("ChatMode").Checked+=delegate{Btn("Launch").Content="打开聊天窗口   →";};
        F<RadioButton>("ConsoleMode").Checked+=delegate{Btn("Launch").Content="打开命令行   →";};
        Btn("Launch").Click+=async delegate{await Launch(false);};
        Btn("SearchAll").Click+=delegate{OpenArchiveSearch();};
        Btn("Settings").Click+=delegate{
            if(!CanLeave("返回设置"))return;
            Disconnect();
        };
        Btn("NewChat").Click+=delegate{NewThread();};
        Btn("Send").Click+=async delegate{await Send();};
        Btn("Stop").Click+=async delegate{await Stop();};
        Input.PreviewKeyDown+=async delegate(object sender,KeyEventArgs e) {
            if(e.Key==Key.Return && Keyboard.Modifiers==ModifierKeys.None) {
                e.Handled=true;if(!e.IsRepeat && Btn("Send").IsEnabled)await Send();
            }
        };
        Input.TextChanged+=delegate{if(Input.Text=="")visible.ManualChat=false;State();};
        History.SelectionChanged+=async delegate {
            if(!listing)await OpenRecent(History.SelectedItem as Recent);
        };
        InitFiles();
        SetupStudio();SetupFindChat();SetupTranscript();
        Btn("Inspect").Click+=delegate{Suggest("请先只读查看当前目录，介绍主要文件和用途。");};
        Btn("Plan").Click+=delegate{Suggest("请把下面的任务整理成可执行的步骤，标出需要确认的地方。\n");};
        Btn("Check").Click+=delegate{Suggest("请帮我找出以下报错的原因，先检查再修改。\n");};
        bool setup=(Keyboard.Modifiers&ModifierKeys.Shift)!=0;
        if(LoadProfile()&&!setup)Window.Loaded+=async delegate{
            if(ready)return;
            ready=true;
            await Launch(true);
        };
        Window.Closing+=delegate(object sender,System.ComponentModel.CancelEventArgs e){
            if(Wallpaper.Saving){e.Cancel=true;Status("正在保存动态壁纸，完成后即可退出。");return;}
            if(busy&&!F<Grid>("Conversation").IsVisible){
                if(!F<RadioButton>("ChatMode").IsChecked.GetValueOrDefault()&&guard!=null){
                    e.Cancel=true;Label("Notice").Text="请先退出命令行，再关闭此窗口。";return;
                }
                closing=true;turnClock.Stop();Release();return;
            }
            if((Running||sending)&&MessageBox.Show(Window,"仍有任务在运行。确定停止全部任务并退出？","炸酱面",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes){e.Cancel=true;return;}
            if(!CanLeave("退出")){e.Cancel=true;return;}
            closing=true;turnClock.Stop();
            if(!sending)DiscardUnsent();
            foreach(var j in jobs.Values)if(j.Turn!="" && rpc!=null)try{rpc.Write(new {id=-1,method="turn/interrupt",@params=new {threadId=j.Id,turnId=j.Turn}});}catch{}
            Release();
        };
    }
    void Draft(string text) {Input.Text=text;Input.CaretIndex=text.Length;Input.Focus();}
    void State() {
        bool active=turn!="";
        bool can=rpc!=null&&!sending&&!offline&&!stopping;
        Btn("ContinueTask").Visibility=visible.CanContinue&&!active&&!offline&&thread!=""?Visibility.Visible:Visibility.Collapsed;
        Btn("ContinueTask").IsEnabled=can&&!active&&visible.CanContinue;
        Models.IsEnabled=Efforts.IsEnabled=rpc!=null&&!offline&&(!sending||active);
        RefreshChoiceNotice();
        ToolTipService.SetShowOnDisabled(Models,true);ToolTipService.SetShowOnDisabled(Efforts,true);
        Btn("Send").IsEnabled=can&&(Input.Text.Trim().Length>0||visible.Files.Count>0);
        Label("SendText").Visibility=active?Visibility.Visible:Visibility.Collapsed;
        Btn("Send").ToolTip=active?"追加到当前任务  Enter":"发送  Enter";
        System.Windows.Automation.AutomationProperties.SetName(Btn("Send"),active?"追加":"发送");
        Btn("Stop").Visibility=active?Visibility.Visible:Visibility.Collapsed;
        Btn("Stop").IsEnabled=rpc!=null&&!offline&&!stopping;
        Btn("TaskActions").Visibility=thread==""?Visibility.Collapsed:Visibility.Visible;
        Btn("TaskActions").IsEnabled=Btn("FilterTasks").IsEnabled=rpc!=null&&!sending&&!offline;
        Btn("QuickNew").IsEnabled=Btn("NewChat").IsEnabled=rpc!=null&&!sending&&!offline;
        History.IsEnabled=rpc!=null&&!offline;
        Btn("SearchAll").IsEnabled=rpc!=null&&!sending;
        int count=jobs.Values.Count(j=>j.Turn!="");
        Label("Quota").Text=offline?"已断开":count==0?connected:count+" 个任务运行中";
        Label("Quota").ToolTip=count>0?"Ctrl+Tab 切换运行中的任务，Ctrl+Shift+Tab 反向切换":null;
        F<System.Windows.Shapes.Ellipse>("Signal").Fill=ColorOf(offline?"#BE522A":"#229565");
        var terminal=Btn("OpenCli");
        bool opened=terminal.Tag!=null;
        terminal.Visibility=IsDevelopment?Visibility.Collapsed:Visibility.Visible;
        terminal.IsEnabled=can&&!opened;
        terminal.ToolTip=opened?"Codex CLI 正在运行，退出终端后可再次打开":
            (thread!=""&&!active?"在 Codex CLI 中接着聊 · 创建独立分支":"在当前目录新开 Codex CLI")+
            "   Ctrl+Shift+T\n沿用当前连接、模型和权限，草稿不会发送。请保持炸酱面打开。";
        Btn("Settings").IsEnabled=rpc!=null&&!sending&&!Running&&!opened;
        Label("Placeholder").Visibility=Input.Text.Length==0?Visibility.Visible:Visibility.Hidden;
        Label("Placeholder").Text=active?"补充要求，可粘贴截图或拖入文件…":"输入任务，拖入文件或粘贴截图…";
        Input.IsReadOnly=sending;
        Btn("Inspect").IsEnabled=Btn("Plan").IsEnabled=Btn("Check").IsEnabled=!sending;
        Btn("Draw").Visibility=active?Visibility.Collapsed:Visibility.Visible;
        Btn("Draw").IsEnabled=!sending;
        string modeText=active?"":DrawingPrompt(Input.Text.Trim());
        bool drawing=modeText.StartsWith("/画图",StringComparison.Ordinal);
        if(drawing&&modeText.Trim()=="/画图")Btn("Send").IsEnabled=false;
        Btn("Picture").IsEnabled=F<WrapPanel>("FileCards").IsEnabled=!sending;
        if(drawing)Label("SendText").Text="生成";else Label("SendText").Text="追加";
        Label("SendText").Visibility=drawing||active?Visibility.Visible:Visibility.Collapsed;
        RenderCreationMode(drawing,active);
        if(active&&visible.Drawing){
            Btn("Send").IsEnabled=false;
            Label("Placeholder").Text="正在绘图，可以先写下一条或拖入参考图…";
            Label("SendText").Text="发送";Btn("Send").ToolTip="等待图片返回后再发送";
        }
        ResizeControls();
    }
    static string Cut(string s,int n){return s.Length>n?s.Substring(0,n)+"…":s;}
    async Task Launch(bool automatic) {
        if(busy)return;
        var notice=Label("Notice");
        string pwd=F<PasswordBox>("Code").Password;
        bool chat=F<RadioButton>("ChatMode").IsChecked==true;
        int mode=F<ComboBox>("Permission").SelectedIndex;
        var path=F<TextBox>("Folder").Text.Trim().Trim('"');
        if(!Directory.Exists(path)){notice.Text="请选择存在的工作目录。";return;}
        var target=SelectedRoute();target.Gui=chat;
        if(IsDevelopment){mode=1;chat=target.Gui=true;target.UseLocal=false;target.Selection=new string[0];}
        pwd=pwd.Trim();
        try{target.Init(pwd);}catch(Exception ex){notice.Text=ex.Message;return;}
        if(mode<0||mode>2){notice.Text="请先选择权限。";return;}
        if(!automatic && mode==2&&MessageBox.Show(Window,"完全访问会跳过操作确认，允许执行命令、修改或删除文件。勾选记住后，下次将沿用本次权限。确定进入此工作目录吗？\n\n"+path,"确认权限",MessageBoxButton.YesNo,MessageBoxImage.Warning,MessageBoxResult.No)!=MessageBoxResult.Yes)return;
        F<ScrollViewer>("Connect").IsEnabled=false;busy=true;
        try {
            notice.Text="正在检测连接与权限…";
            string key=await Task.Run(()=>target.Resolve(pwd));
            if(closing)return;
            Launcher.route=target;Launcher.endpoint=target.Base;
            var message=await Task.Run(()=>Launcher.Check(key));
            if(closing)return;
            Label("Account").Text=target.Title;
            Label("Account").ToolTip=target.Kind>=2?(target.Chat?"Chat Completions":"Responses")+"  ·  "+target.Base:target.Base;
            string full=Path.GetFullPath(path);
            bool remember=F<CheckBox>("Remember").IsChecked==true;
            if(!IsDevelopment&&!remember&&File.Exists(profile))File.Delete(profile);
            await Start(target.Base,key,full,mode,chat,message);
            if(!closing&&remember&&!IsDevelopment){
                try{
                    if(!automatic||!File.Exists(profile))RememberSession(full,mode,chat);
                    WritePrivateFile(recent,Encoding.UTF8.GetBytes(full));
                }catch(Exception){if(chat)Status("已连接，但无法保存设置。下次打开时请重新连接。");else notice.Text="未能保存设置。";}
            }
            if(!remember)F<PasswordBox>("Code").Clear();
        } catch(Exception ex) {if(!closing){Disconnect();notice.Text=Json.Clean(ex.GetBaseException().Message);}}
        finally {busy=false;F<ScrollViewer>("Connect").IsEnabled=true;}
    }
    async Task Start(string endpoint,string key,string directory,int mode,bool chat,string message) {
        folder=directory;ChatLinks.Workspace=directory;permission=mode;offline=false;fault="";
        guard=new LabGuard(endpoint,key,Launcher.route.Chat,Launcher.route.Kind==0){UseParts=Launcher.LabParts};
        var local=guard;
        if(chat)ConnectProgress(local);
        guard.Record+=Launcher.TraceConnection;
        guard.Error+=reason=>Window.Dispatcher.BeginInvoke(new Action(()=>{
            if(guard!=local)return;
            fault=reason;
            if(!chat)Label("Notice").Text="本次请求失败  ·  "+reason;
        }));
        var info=Launcher.Configure(guard.Url,guard.Token,folder,chat,mode);
        if(!chat) {
            Label("Notice").Text=message+"。命令行运行中，请保留此窗口。";
            using(var proc=Process.Start(info)) {
                await Task.Run(()=>proc.WaitForExit());
                Label("Notice").Text=fault==""?"命令行已退出。":"命令行已退出，上次请求错误  ·  "+fault;
            }
            Release();return;
        }
        agentStart=info;
        rpc=new Rpc(info,Window.Dispatcher);
        rpc.Event+=OnEvent;
        rpc.Ended+=EndAll;
        await rpc.Initialize();
        if(!closing&&Launcher.route.SkillRoots.Length>0)
            await rpc.Call("skills/extraRoots/set",new {extraRoots=Launcher.route.SkillRoots});
        if(closing)return;
        Label("Mode").Text=modes[mode];History.Visibility=Visibility.Visible;Label("RecentLabel").Text="最近对话";
        Label("Workspace").Text=new DirectoryInfo(folder).Name;Label("Workspace").ToolTip=folder;
        connected=message.Replace("已连接    剩余","连接时剩余");
        F<ScrollViewer>("Connect").Visibility=Visibility.Collapsed;
        Btn("Launch").IsDefault=false;
        F<Grid>("Conversation").Visibility=Visibility.Visible;
        SetDraftScope(Launcher.route.Scope);ReadDrafts();
        NewThread();
        await RefreshHistory();
        if(!closing&&!offline&&draftUnusable)Status("本机草稿无法读取，原文件已保留。");
    }
    void Release() {
        agentStart=null;
        Rpc old=rpc;rpc=null;if(old!=null)old.Dispose();
        if(guard!=null){guard.Dispose();guard=null;}
    }
    void Disconnect(){
        EndDevelopment();
        CloseFindChat();DiscardUnsent();freshDraft=null;imports.Clear();threadChoices.Clear();ClearDraftScope();++historyRequest;++scopeRequest;
        Release();listing=true;History.Items.Clear();listing=false;History.Visibility=Visibility.Hidden;Label("RecentLabel").Text="连接后显示最近对话";
        jobs.Clear();recentItems.Clear();archived.Clear();sidebarCursor=archiveCursor="";scope="全部";visible=new Job();offline=false;sending=false;
        F<StackPanel>("Messages").Children.Clear();Input.Clear();Search.Clear();Attach("");
        F<Grid>("Conversation").Visibility=Visibility.Collapsed;
        F<ScrollViewer>("Connect").Visibility=Visibility.Visible;Btn("Launch").IsDefault=true;
        Label("Notice").Text="";Label("Quota").Text="炸酱面   /   "+Product.Version;
        State();Layout();
    }
}

