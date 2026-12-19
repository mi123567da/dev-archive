using System;
using System.Collections.Generic;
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
            } else if(kind=="reasoning"){
                SummaryItem(j,id,item,true,Json.Str(t,"status")=="inProgress");
            } else if(kind=="agentMessage") {
                string msg=Json.Str(item,"text");
                if(!ShowDrawing(j,msg,true)){
                    var answer=Bubble(j,"炸酱面",msg);string name=Json.Str(item,"id");
                    if(name!=""&&Json.Str(t,"status")=="inProgress")j.Texts[name]=answer;
                }
            }
            else if(kind=="dynamicToolCall")ImageResult(j,item);
            else if(kind=="mcpToolCall")Activity(j,"工具",Json.Str(item,"server")+" · "+Json.Str(item,"tool"),"",Json.Str(item,"status"));
            else if(kind=="collabAgentToolCall"||kind=="subAgentActivity")AgentEvent(j,item,false);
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
            if(j.RecentPicture=="")j.RecentPicture=page.RecentPicture;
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
    // 同一个游标可能在重新进入作用域后复用，完成和收尾都要核对请求归属。
    sealed class SidebarPage {
        public Rpc Source;
        public int Generation;
        public string Scope,Cursor;
    }
    SidebarPage sidebarPage;
    Job pageErrorOwner;
    int pageErrorScope;
    string pageErrorText,previousProgress;
    bool CurrentPage(SidebarPage page){
        return sidebarPage==page&&page.Source==rpc&&!closing&&!offline&&
            page.Generation==scopeRequest&&page.Scope==scope&&page.Cursor==ThreadCursor();
    }
    void ClearPageError(){
        var owner=pageErrorOwner;
        pageErrorOwner=null;
        if(owner!=null&&owner.Progress==pageErrorText)StatusFor(owner,previousProgress);
        pageErrorText=previousProgress=null;
    }
    void UpdateThreadButton(){
        if(sidebarPage!=null&&!CurrentPage(sidebarPage))sidebarPage=null;
        if(pageErrorOwner!=null&&(pageErrorOwner!=visible||pageErrorScope!=scopeRequest||offline||closing))
            ClearPageError();
        var btn=Btn("EarlierThreads");
        btn.Visibility=ThreadCursor()!=""?Visibility.Visible:Visibility.Collapsed;
        btn.IsEnabled=rpc!=null&&!closing&&!offline&&sidebarPage==null;
        btn.Content=sidebarPage==null?"加载更多对话":"正在加载…";
    }
    // 先验证整页，再提交列表和游标。缺失 data 不能当作已到末页。
    List<Recent> ThreadRows(object reply,List<Recent> existing,out string next){
        var rows=Json.Get(reply,"data") as object[];
        var cursor=Json.Get(reply,"nextCursor");
        if(rows==null||cursor!=null&&!(cursor is string))
            throw new IOException("对话列表不完整，请重试。");
        next=(string)cursor??"";
        if(next!=""&&String.IsNullOrWhiteSpace(next))throw new IOException("对话位置无效，请重试。");
        var ids=new HashSet<string>(existing.Select(x=>x.Id),StringComparer.Ordinal);
        var result=new List<Recent>();
        foreach(var row in rows){
            string id=Json.Str(row,"id"),title=Json.Str(row,"name");
            if(title=="")title=UserText(Json.Str(row,"preview"));
            if(String.IsNullOrWhiteSpace(id)||String.IsNullOrWhiteSpace(title)||!ids.Add(id))continue;
            result.Add(new Recent{Id=id,Title=Cut(Json.Clean(title.Trim().Replace("\r"," ").Replace("\n"," ")),85),Time=Age(Json.Str(row,"updatedAt"))});
        }
        return result;
    }
    async Task EarlierThreads(){
        string cursor=ThreadCursor();
        if(rpc==null||closing||offline||cursor==""||sidebarPage!=null||!Btn("EarlierThreads").IsEnabled)return;
        var page=new SidebarPage{Source=rpc,Generation=scopeRequest,Scope=scope,Cursor=cursor};
        bool old=scope=="已归档";
        var owner=visible;string progress=owner.Progress;
        sidebarPage=page;UpdateThreadButton();
        try{
            var reply=await page.Source.Call("thread/list",new {cwd=folder,cursor=cursor,limit=100,archived=old,sourceKinds=new[]{"appServer","cli","vscode","unknown"}});
            if(!CurrentPage(page))return;
            string next;
            var list=old?archived:recentItems;
            var rows=ThreadRows(reply,list,out next);
            if(cursor==next)throw new IOException("历史位置未更新，请重新连接。");
            list.AddRange(rows);
            if(old)archiveCursor=next;
            else{
                // 此前发出的刷新仍以旧展开量取数，不得再替换已经追加的页面。
                ++historyRequest;sidebarCursor=next;
            }
            ClearPageError();
            Filter();
        }catch(Exception ex){
            if(CurrentPage(page)&&owner==visible&&owner.Progress==progress){
                ClearPageError();
                pageErrorOwner=owner;pageErrorScope=scopeRequest;previousProgress=owner.Progress;
                Status("加载更多对话失败  ·  "+Json.Clean(ex.Message));
                pageErrorText=owner.Progress;
            }
        }finally{
            if(sidebarPage==page){sidebarPage=null;UpdateThreadButton();}
        }
    }
}
