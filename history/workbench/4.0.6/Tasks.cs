using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Collections.Generic;
using System.Threading.Tasks;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    readonly HashSet<string> favorites=new HashSet<string>();
    readonly string pins=Path.Combine(Launcher.state,"pinned-v3.txt");
    readonly List<Recent> archived=new List<Recent>();
    string scope="全部";
    int scopeRequest;
    void InitTasks(){
        try{if(File.Exists(pins))foreach(string id in File.ReadAllLines(pins))favorites.Add(id);}catch(IOException){}
        Btn("FilterTasks").Click+=delegate{
            var menu=Menu();
            foreach(var item in new[]{"全部","运行中","已置顶","已归档"}){
                string value=item;
                Option(menu,value,async delegate{await SetScope(value);},true,item==scope);
            }
            OpenMenu(menu,Btn("FilterTasks"));
        };
        Btn("TaskActions").Click+=delegate{
            var r=recentItems.FirstOrDefault(x=>x.Id==thread);
            if(r!=null)TaskMenu(r,Btn("TaskActions"),false);
        };
        History.PreviewMouseRightButtonDown+=delegate(object sender,MouseButtonEventArgs e){
            var source=ItemsControl.ContainerFromElement(History,e.OriginalSource as DependencyObject) as ListBoxItem;
            if(source==null)return;
            var r=source.DataContext as Recent;
            if(r!=null){e.Handled=true;TaskMenu(r,source,true);}
        };
        Btn("PlanToggle").Click+=delegate{
            visible.Expanded=!visible.Expanded;if(visible.Expanded)visible.ShowStages=false;RenderPlan();RefreshProgress();
        };
    }
    ContextMenu Menu(){
        return new ContextMenu{Style=(Style)Window.FindResource("QuietMenu"),HasDropShadow=false,VerticalOffset=4,
            FontFamily=Window.FontFamily,FontSize=13,MinWidth=170};
    }
    void Option(ContextMenu m,string title,Func<Task> action,bool enabled=true,bool check=false){
        var choice=new MenuItem{Style=(Style)Window.FindResource("QuietOption"),Header=title,IsEnabled=enabled,IsChecked=check,Padding=new Thickness(9,7,12,7),Cursor=Cursors.Hand};
        choice.Click+=async delegate{
            try{await action();}catch(Exception err){Status("操作失败 · "+Cut(Json.Clean(err.Message),200));}
        };
        m.Items.Add(choice);
    }
    void OpenMenu(ContextMenu m,FrameworkElement from,bool mouse=false){
        m.PlacementTarget=from;m.Placement=mouse?PlacementMode.MousePoint:PlacementMode.Bottom;m.IsOpen=true;
    }
    void TaskMenu(Recent item,FrameworkElement from,bool mouse){
        var m=Menu();Job j;
        bool active=jobs.TryGetValue(item.Id,out j)&&j.Turn!="";
        if(sending){
            if(active){Option(m,"停止此任务",async delegate{await StopJob(j);},!j.Stopping);OpenMenu(m,from,mouse);}
            return;
        }
        if(archived.Contains(item)){
            Option(m,"恢复到最近对话",()=>Archive(item,false));
        }else{
            Option(m,favorites.Contains(item.Id)?"取消置顶":"置顶",()=>{Favorite(item);return Task.FromResult(true);});
            Option(m,"重命名",async delegate{
                var name=Microsoft.VisualBasic.Interaction.InputBox("输入对话名称","重命名",item.Title,-1,-1);
                if(!string.IsNullOrWhiteSpace(name)&&name!=item.Title)await Rename(item,name);
            });
            if(j!=null&&j==visible&&j.Spoken.Count!=0){
                Option(m,"在对话中查找  Ctrl+F",()=>{FindInChat();return Task.FromResult(true);});
                Option(m,"保存对话文字  Ctrl+S",()=>{ExportTranscript();return Task.FromResult(true);});
            }
            if(j==null&&savedDrafts.ContainsKey(item.Id)){
                Option(m,"复制未发草稿",()=>{
                    DraftText data;
                    if(savedDrafts.TryGetValue(item.Id,out data)){
                        Markdown.Put(data.Body);Status("已复制本机草稿文字，未发送。");
                    }
                    return Task.FromResult(true);
                });
            }
            if(j!=null&&j==visible){
                if(Btn("OpenCli").IsVisible)Option(m,active?"新开 Codex CLI":"用 Codex CLI 继续分支",()=>{
                    if(visible==j&&Btn("OpenCli").IsEnabled)Btn("OpenCli").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    return Task.FromResult(true);
                },Btn("OpenCli").IsEnabled);
                Option(m,"查看改动与回退",()=>{ReviewChanges();return Task.FromResult(true);});
                if(!Launcher.route.Chat)Option(m,"整理对话上下文",CompactNow,!active&&!sending);
            }
            Option(m,"创建分支",()=>Fork(item),!active);
            if(active)Option(m,"停止此任务",async delegate{if(j.Turn!=""&&!j.Stopping)await StopJob(j);});
            Option(m,"归档",()=>Archive(item,true),!active);
        }
        OpenMenu(m,from,mouse);
    }
    void Favorite(Recent item){
        if(!favorites.Remove(item.Id))favorites.Add(item.Id);
        File.WriteAllLines(pins,favorites);Filter();
    }
    async Task Rename(Recent item,string value){
        string name=Cut(Json.Clean(value.Trim().Replace("\r"," ").Replace("\n"," ")),80);
        if(string.IsNullOrWhiteSpace(name))return;
        var current=rpc;
        await current.Call("thread/name/set",new {threadId=item.Id,name=name});
        if(rpc!=current||closing)return;
        item.Title=name;
        foreach(var it in recentItems.Where(x=>x.Id==item.Id))it.Title=name;
        Job j;if(jobs.TryGetValue(item.Id,out j))j.Title=name;
        if(thread==item.Id){Label("PageTitle").Text=name;Label("PageTitle").ToolTip=name;}
        Filter();
    }
    async Task SetScope(string value){
        var source=rpc;int token=++scopeRequest;
        if(value=="已归档"){
            var r=await rpc.Call("thread/list",new {cwd=folder,archived=true,limit=100,sourceKinds=new[]{"appServer","cli","vscode","unknown"}});
            if(source!=rpc||token!=scopeRequest||closing)return;
            archiveCursor=Json.Str(r,"nextCursor");
            archived.Clear();
            foreach(var a in Json.Items(r,"data")){
                string title=Json.Str(a,"name");if(title=="")title=UserText(Json.Str(a,"preview"));
                archived.Add(new Recent{Id=Json.Str(a,"id"),Title=Cut(Json.Clean(title.Trim().Replace("\n"," ")),85),Time=Age(Json.Str(a,"updatedAt"))});
            }
        }
        scope=value;Search.Clear();Filter();
    }
    async Task Archive(Recent item,bool hide){
        var current=rpc;
        if(current==null||offline||closing||sending||item==null||String.IsNullOrWhiteSpace(item.Id))return;
        if(!(hide?recentItems:archived).Contains(item))return;
        Job j;if(jobs.TryGetValue(item.Id,out j)&&j.Turn!="")return;
        bool unsent=j==null?savedDrafts.ContainsKey(item.Id):(j==visible?Input.Text:j.Draft).Length>0||j.Files.Count>0;
        if(hide&&unsent&&
            MessageBox.Show(Window,"归档将放弃此对话尚未发送的草稿和附件。继续归档吗？","保留草稿",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes)return;
        if(current!=rpc||offline||closing)return;
        int view=scopeRequest;
        sending=true;State();
        try{
            try{await current.Call(hide?"thread/archive":"thread/unarchive",new{threadId=item.Id});}
            catch{
                if(current==rpc&&!closing&&!offline&&view==scopeRequest)throw;
                return;
            }
            if(current!=rpc||offline||closing)return;
            // 归档改变两份列表的成员。作废操作前的读请求，保留用户后来选择的视图。
            ++historyRequest;sidebarPage=null;
            bool same=view==scopeRequest;
            if(same)++scopeRequest;
            recentItems.RemoveAll(x=>x.Id==item.Id);
            archived.RemoveAll(x=>x.Id==item.Id);
            if(hide){
                ForgetDraft(item.Id);
                if(thread==item.Id)Activate(freshDraft??new Job());
                if(j!=null)DiscardImages(j);
                jobs.Remove(item.Id);
            }else{
                if(same){scope="全部";Search.Clear();}
                recentItems.Insert(0,item);
            }
            Filter();await RefreshHistory();
        }finally{
            if(current==rpc&&!closing){sending=false;State();}
        }
    }
    async Task Fork(Recent item){
        Job parent;
        if(sending||jobs.TryGetValue(item.Id,out parent)&&parent.Turn!="")return;
        sending=true;State();
        try{
            var reply=await rpc.Call("thread/fork",new{threadId=item.Id,cwd=folder,modelProvider="magpie",model=parent==null?ModelCatalog.Model:parent.Model,ephemeral=false,sandbox=Launcher.Sandbox(permission),approvalPolicy=permission==2?"never":"on-request"});
            string id=Json.Str(Json.Get(reply,"thread"),"id");if(id==""||id==item.Id)throw new Exception("未创建分支");
            ++scopeRequest;scope="全部";Search.Clear();
            string name=Cut("分支 · "+item.Title,80);
            var child=new Recent{Id=id,Title=name,Time="刚刚"};recentItems.Insert(0,child);Filter();
            await Resume(id,name);
            if(parent!=null&&visible.Id==id){visible.Model=parent.Model;visible.Effort=parent.Effort;ShowChoices(visible);KeepChoice(visible);}
            if(visible.Id==id&&!closing&&!offline)await Rename(child,name);
        }finally{sending=false;State();}
    }
    void UpdatePlan(Job job,Obj data){
        var steps=Json.Items(data,"plan");job.Plan=steps;
        job.PlanDone=steps.Count(x=>Json.Str(x,"status")=="completed");
        if(job==visible)RenderPlan();
    }
    void RenderPlan(){
        var steps=visible.Plan;
        var button=Btn("PlanToggle");
        var panel=F<StackPanel>("Steps");
        button.Visibility=steps.Length>0?Visibility.Visible:Visibility.Collapsed;
        button.Content="计划  "+visible.PlanDone+" / "+steps.Length+(visible.Expanded?"   ⌃":"   ⌄");
        F<ScrollViewer>("StepRegion").Visibility=visible.Expanded&&steps.Length>0?Visibility.Visible:Visibility.Collapsed;
        panel.Children.Clear();
        if(!visible.Expanded)return;
        foreach(var step in steps){
            var state=Json.Str(step,"status");bool done=state=="completed",active=state=="inProgress";
            panel.Children.Add(new TextBlock{Text=(done?"✓   ":active?"●   ":"○   ")+Json.Clean(Json.Str(step,"step")),
                FontSize=13,Margin=new Thickness(7,3,5,3),Foreground=ColorOf(done?"#44806A":active?"#23262B":"#676D73"),TextWrapping=TextWrapping.Wrap});
        }
    }
}

