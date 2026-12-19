using System;
using System.Linq;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

public sealed partial class Shell {
    // Limits only the rendered history. Native model context remains untouched.
    const int PageSize=16;
    string sidebarCursor="",archiveCursor="";
    void ReplayTurn(Job j,object t){
        string id=Json.Str(t,"id");
        if(id!=""&&!j.HistoryIds.Add(id))return;
        foreach(var item in Json.Items(t,"items")){
            string kind=Json.Str(item,"type");
            if(kind=="userMessage") {
                var parts=Json.Items(item,"content").Select(x=>Json.Str(x,"type")=="text"?UserText(Json.Str(x,"text")):"[图片]");
                Bubble(j,"你",string.Join("\n",parts));
                SentImages(j,Json.Items(item,"content").Where(x=>Json.Str(x,"type")=="localImage").Select(x=>Json.Str(x,"path")));
            } else if(kind=="agentMessage") {
                string msg=Json.Str(item,"text");
                if(!ShowDrawing(j,msg)){
                    var answer=Bubble(j,"炸酱面",msg);string name=Json.Str(item,"id");
                    if(name!=""&&Json.Str(t,"status")=="inProgress")j.Texts[name]=answer;
                }
            }
            else if(kind=="mcpToolCall")Activity(j,"工具",Json.Str(item,"server")+" · "+Json.Str(item,"tool"),"",Json.Str(item,"status"));
            else if(kind=="collabAgentToolCall")Activity(j,"子代理",Json.Str(item,"tool"),Json.Str(item,"prompt"),Json.Str(item,"status"));
            else if(kind=="fileChange")Activity(j,"文件",string.Join("、",Json.Items(item,"changes").Select(a=>Json.Str(a,"path"))),"",Json.Str(item,"status"));
            else if(kind=="commandExecution")Activity(j,"命令",Json.Str(item,"command"),Json.Str(item,"aggregatedOutput"),Json.Str(item,"status"));
        }
        string state=Json.Str(t,"status");
        if(state=="failed"){
            var reason=Json.Clean(Json.Str(Json.Get(t,"error"),"message"));
            Bubble(j,"提示",ExplainFailure(reason));
        }else if(state=="interrupted"){
            j.Messages.Children.Add(new TextBlock{Text="已停止",Foreground=ColorOf("#756E67"),FontSize=12,Margin=new Thickness(0,4,0,12)});
        }
    }
    void UpdateEarlier(Job j){
        if(j.Earlier!=null)j.Messages.Children.Remove(j.Earlier);
        if(j.OlderCursor==""){j.Earlier=null;return;}
        var b=new Button{Content="↑  加载更早消息",ToolTip="查看前面的对话，搜索和导出时将读取全部内容",
            HorizontalAlignment=HorizontalAlignment.Center,Foreground=ColorOf("#65594F"),FontSize=12.5,
            Padding=new Thickness(12,6,12,6),Margin=new Thickness(0,3,0,13)};
        b.Click+=async delegate{if(j==visible)await LoadEarlier(j);};
        j.Earlier=b;j.Messages.Children.Insert(0,b);
    }
    async Task<bool> LoadEarlier(Job j){
        if(j.PageLoading!=null)return await j.PageLoading;
        if(j.OlderCursor=="")return true;
        try{j.PageLoading=ReadPrevious(j);return await j.PageLoading;}
        finally{j.PageLoading=null;}
    }
    async Task<bool> ReadPrevious(Job j){
        var current=rpc;
        if(current==null||j!=visible||offline||closing)return false;
        string cursor=j.OlderCursor;
        var b=j.Earlier;
        if(b!=null){b.Content="正在加载…";b.IsEnabled=false;}
        try{
            var reply=await current.Call("thread/turns/list",new {threadId=j.Id,cursor=cursor,itemsView="full",limit=PageSize,sortDirection="desc"});
            if(current!=rpc||closing||j!=visible||j.OlderCursor!=cursor)return false;
            if(Json.Get(reply,"data")==null||Json.Str(reply,"threadId")!=""&&Json.Str(reply,"threadId")!=j.Id)
                throw new IOException("历史记录与会话不匹配。");
            string next=Json.Str(reply,"nextCursor");
            if(next==cursor)throw new IOException("历史位置未更新，请重开此对话。");
            var page=new Job{HistoryOwner=j,Id=j.Id,Title=j.Title};
            foreach(var t in Json.Items(reply,"data").Reverse()){
                if(j.HistoryIds.Contains(Json.Str(t,"id")))continue;
                ReplayTurn(page,t);
            }
            if(next!=""&&page.HistoryIds.Count==0)throw new IOException("没有读到更早的记录，请重开此对话。");
            var view=F<ScrollViewer>("Feed");
            double height=view.ExtentHeight, offset=view.VerticalOffset;
            var panels=page.Messages.Children.Cast<UIElement>().ToArray();
            page.Messages.Children.Clear();
            j.HistoryIds.UnionWith(page.HistoryIds);
            j.Spoken.InsertRange(0,page.Spoken);
            int i=0;foreach(var panel in panels)j.Messages.Children.Insert(i++,panel);
            j.OlderCursor=next;UpdateEarlier(j);
            view.UpdateLayout();
            if(j==visible)view.ScrollToVerticalOffset(Math.Max(0,view.ExtentHeight-height+offset));
            return true;
        }catch(Exception ex){
            if(current==rpc&&j==visible&&!closing)StatusFor(j,"加载早期消息失败，已保留当前内容  ·  "+Json.Clean(ex.Message));
            return false;
        }finally{
            if(j.Earlier==b&&b!=null){b.Content="↑  加载更早消息";b.IsEnabled=true;}
        }
    }
    async Task<bool> ReadAllPages(Job j){
        while(j.OlderCursor!=""){
            if(!await LoadEarlier(j))return false;
            await Dispatcher.Yield(DispatcherPriority.Background);
            if(j!=visible||closing||offline)return false;
        }
        return true;
    }
    string ThreadCursor(){
        return scope=="已归档"?archiveCursor:(scope=="全部"||scope=="已置顶")?sidebarCursor:"";
    }
    async Task EarlierThreads(){
        string cursor=ThreadCursor(),oldScope=scope;
        var current=rpc;
        bool old=scope=="已归档";
        var btn=Btn("EarlierThreads");
        if(current==null||closing||cursor==""||!btn.IsEnabled)return;
        btn.Content="正在加载…";btn.IsEnabled=false;
        try{
            var reply=await current.Call("thread/list",new {cwd=folder,cursor=cursor,limit=100,archived=old,sourceKinds=new[]{"appServer","cli","vscode","unknown"}});
            if(current!=rpc||closing||oldScope!=scope||cursor!=ThreadCursor())return;
            string next=Json.Str(reply,"nextCursor");
            if(cursor==next)throw new IOException("历史位置未更新，请重新连接。");
            var list=old?archived:recentItems;
            foreach(var a in Json.Items(reply,"data")){
                string id=Json.Str(a,"id"),name=Json.Str(a,"name");
                if(name=="")name=UserText(Json.Str(a,"preview"));
                if(id==""||String.IsNullOrWhiteSpace(name)||list.Any(x=>x.Id==id))continue;
                list.Add(new Recent{Id=id,Title=Cut(Json.Clean(name.Trim().Replace("\r"," ").Replace("\n"," ")),85),Time=Age(Json.Str(a,"updatedAt"))});
            }
            if(old)archiveCursor=next;else sidebarCursor=next;
            Filter();
        }catch(Exception ex){
            if(current==rpc&&!closing)Status("加载更多对话失败  ·  "+Json.Clean(ex.Message));
        }finally{btn.Content="加载更多对话";btn.IsEnabled=true;}
    }
}
