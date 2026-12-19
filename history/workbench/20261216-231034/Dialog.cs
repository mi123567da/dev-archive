using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    int historyRequest;
    async Task RefreshHistory(){
        var current=rpc;
        if(current==null||closing||offline)return;
        int request=++historyRequest,view=scopeRequest;
        var previousPage=sidebarPage;
        var owner=visible;string progress=owner.Progress;
        try {
            var reply=await current.Call("thread/list",new {cwd=folder,limit=Math.Max(100,Math.Min(recentItems.Count,500)),archived=false,sourceKinds=new[]{"appServer","cli","vscode","unknown"}});
            if(rpc!=current||request!=historyRequest||closing||offline)return;
            var all=new List<Recent>();
            all.AddRange(recentItems.Where(it=>jobs.ContainsKey(it.Id)&&(jobs[it.Id].Turn!=""||jobs[it.Id].Unread||jobs[it.Id].Failed||jobs[it.Id].Draft!=""||jobs[it.Id].Files.Count>0||it.Id==thread)));
            string next;
            all.AddRange(ThreadRows(reply,all,out next));
            IncludeDrafts(all);
            // 只作废刷新发起时已有的最近续页。后来点击的请求由当前游标决定是否有效。
            if(previousPage!=null&&previousPage==sidebarPage&&previousPage.Scope!="已归档")sidebarPage=null;
            sidebarCursor=next;
            recentItems.Clear();recentItems.AddRange(all);Filter();
        } catch(Exception ex) {
            if(current==rpc&&request==historyRequest&&!closing&&!offline){
                IncludeDrafts(recentItems);Filter();
                if(view==scopeRequest&&owner==visible&&owner.Progress==progress&&turn=="")
                    Status("读取历史失败  ·  "+ex.Message);
            }
        }
    }
    async Task Resume(string id,string title){
        var current=rpc;
        if(current==null||closing||offline||String.IsNullOrEmpty(id))return;
        bool wasSending=sending;
        sending=true;State();Status("正在打开对话…");
        try {
            var j=RestoreChoice(id,title);
            var reply=await rpc.Call("thread/resume",new {threadId=id,excludeTurns=true,cwd=folder,modelProvider="magpie",model=j.Model==""?ModelCatalog.Model:j.Model,sandbox=Launcher.Sandbox(permission),approvalPolicy=permission==2?"never":"on-request"});
            if(current!=rpc||closing||offline)return;
            var info=Json.Get(reply,"thread");
            if(Json.Str(info,"id")!=id)throw new IOException("未收到对应的对话，已保留当前页面。");
            RecoverDraft(j);
            // Both rollout and native paginated threads can be resumed without an
            // initialTurnsPage. For the latter the first anchor is inclusive.
            var turns=Json.Items(info,"turns");
            string anchor=Json.Str(reply,"turnsBackwardsCursor");
            if(turns.Length==0||anchor!=""){
                object first=null;
                try{
                    first=await current.Call("thread/turns/list",new {threadId=id,cursor=anchor==""?null:anchor,limit=PageSize,sortDirection="desc",itemsView="full"});
                }catch(RpcFailure err){
                    if(err.Code!="-32601"||anchor!="")throw;
                }
                if(current!=rpc||closing||offline)return;
                if(first!=null){
                    if(Json.Get(first,"data")==null||Json.Str(first,"threadId")!=""&&Json.Str(first,"threadId")!=id)
                        throw new IOException("历史页与当前会话不匹配。");
                    turns=Json.Items(first,"data").Reverse().ToArray();
                    j.OlderCursor=Json.Str(first,"nextCursor");
                }else{
                    var legacy=await current.Call("thread/read",new {threadId=id,includeTurns=true});
                    if(current!=rpc||closing||offline)return;
                    if(Json.Str(Json.Get(legacy,"thread"),"id")!=id)throw new IOException("补读记录与当前会话不匹配。");
                    turns=Json.Items(Json.Get(legacy,"thread"),"turns");
                }
            }
            foreach(var t in turns)ReplayTurn(j,t);
            UpdateEarlier(j);
            var latest=turns.LastOrDefault();
            if(Json.Str(latest,"status")=="inProgress"){
                string activeId=Json.Str(latest,"id");
                if(String.IsNullOrWhiteSpace(activeId))throw new IOException("运行中的任务缺少编号，请先核对原窗口。");
                j.StartedModel=Json.Str(reply,"model");j.StartedEffort=Json.Str(reply,"reasoningEffort");
                StartTurn(j,activeId);
                foreach(var item in Json.Items(latest,"items"))
                    if(Json.Str(item,"type")=="commandExecution"&&Json.Str(item,"status")=="inProgress")
                        CommandStarted(j,item,activeId);
                Phase(j,"已接回正在执行的任务，可以继续补充要求。");
            }
            jobs[id]=j;Activate(j);Scroll(j,true);Input.Focus();
        }catch(Exception e){
            if(current==rpc&&!closing){Filter();Status("无法打开  ·  "+e.Message);}
        }
        finally{if(current==rpc&&!closing){sending=wasSending;State();}}
    }
    async Task Send(){
        string text=Input.Text.Trim();
        Job j=visible;
        if(rpc==null||sending||stopping||offline||(text==""&&j.Files.Count==0)||j.Drawing&&turn!="")return;
        string active=turn;
        var files=j.Files.ToArray();
        if(!j.ManualChat&&Film.CloudUnavailable(text)){
            Status("当前未接入云端视频服务。不会自动转到本地制作，也没有消耗额度。");return;
        }
        if(active!=""&&!j.ManualChat&&Film.Storyboard(text)){
            Status("分镜图需要单独请求。请先停止当前任务或等它结束后发送，文字和附件已保留。");return;
        }
        if(TryLocalCreation(text))return;
        bool motion=Motion(text),video=Video(text);
        string original=text;
        if(video&&(permission==0||(Film.Description(text).Trim()==""&&files.Length==0))){
            Status(permission==0?"制作视频需要在工作目录保存文件，请切换到可写权限。":"请描述视频内容或添加参考图。");return;
        }
        text=video?Film.WithGuide(text):motion?StillPrompt(text):DrawingPrompt(text);
        bool draw=!video&&text.StartsWith("/画图",StringComparison.Ordinal);
        if(draw&&Launcher.route.Chat){Status("绘图需要支持 image_generation 的 Responses 接口。对话、看图与工具调用可继续使用。");return;}
        if(draw&&(active!=""||text.Trim()=="/画图"||files.Any(x=>!x.Picture))){
            Status(active!=""?"请在新对话中画图，当前任务仍在运行。":files.Any(x=>!x.Picture)?"绘图模式只支持参考图，请移除其他附件或切换到对话。":"请在 /画图 后输入画面描述。");return;
        }
        var current=rpc;bool confirmed=false;
        sending=true;State();
        try{
            if(active==""){j.StartedModel=j.Model;j.StartedEffort=j.Effort;}
            if(files.Any(x=>!x.Picture))Status("正在保存本机附件…");
            else if(files.Length>0)Status("正在准备参考图…");
            var data=await Task.Run(()=>CreateInput(text,files));
            if(closing||current!=rpc||visible!=j)return;
            if(active!=""&&(j.Turn!=active||j.Stopping))throw new Exception("原任务已结束，请重新发送。");
            if(thread=="") {
                Status("正在准备工作区…");
                var reply=await rpc.Call("thread/start",StartParameters(j));
                if(closing||current!=rpc||visible!=j)return;
                string newId=Json.Str(Json.Get(reply,"thread"),"id");
                if(String.IsNullOrWhiteSpace(newId)||jobs.ContainsKey(newId))throw new IOException("没有收到新的对话标识。");
                thread=newId;
                jobs[thread]=j;
                string heading=draw&&!motion?text.Substring(3).TrimStart():original;
                j.Title=Cut(Json.Clean(heading==""?files.First().Name:heading.Replace("\n"," ").Replace("\r"," ")),85);
                Label("PageTitle").Text=j.Title;Label("PageTitle").ToolTip=j.Title;
                BindNewDraft(thread);Search.Clear();Pin(j);
            }
            j.Failed=false;j.Interrupted=false;
            var attached=files.Where(a=>a.Picture).ToArray();
            if(active!="") {
                var ack=await rpc.Call("turn/steer",new {threadId=thread,expectedTurnId=active,input=data});
                string received=Json.Str(ack,"turnId");
                if(received!=active)throw new IOException(received==""?"没有收到对应的任务编号。":"任务已变化，请先核对当前对话。");
            } else {
                j.Drawing=draw;j.MakingVideo=video;
                j.Board=draw&&Film.Storyboard(original);
                j.VideoImage=video&&Film.WantsImage(original);
                j.SkipImage=j.ManualChat&&!draw;KeepChoice(j);
                var request=new Obj{{"threadId",thread},{"input",data},{"model",j.StartedModel},{"effort",j.StartedEffort==""?null:j.StartedEffort}};
                if(!draw&&!Launcher.route.Chat&&j.StartedModel.StartsWith("codex/gpt-",StringComparison.OrdinalIgnoreCase))
                    request["summary"]="auto";
                var result=await rpc.Call("turn/start",request);
                if(closing||current!=rpc||visible!=j)return;
                string started=Json.Str(Json.Get(result,"turn"),"id");
                if(String.IsNullOrWhiteSpace(started))throw new IOException("未收到任务标识，请先核对是否已执行。");
                StartTurn(j,started);
            }
            if(closing||current!=rpc||visible!=j)return;
            if(attached.Length!=0)j.PictureInputs=attached;
            confirmed=true;
            j.ManualChat=false;j.RestoredDraft=false;j.Draft="";j.Selection=-1;j.SelectedLength=0;
            Input.Clear();Attach("");ForgetDraft(j.Id);
            Pin(j);
            string caption=video?Film.UserText(text):motion?original:draw?text.Substring(3).TrimStart():text;
            Bubble(j,"你",String.Join("\n",new[]{caption}.Concat(files.Select(x=>(x.Picture?"[图片] ":"[附件] ")+x.Name)).Where(x=>x.Length>0)));
            SentImages(j,files.Where(x=>x.Picture).Select(x=>x.Path));
            if(active!=""&&j.Turn==active)Phase(j,"已追加要求，继续处理…");
        }catch(Exception ex){
            if(closing||rpc!=current)return;
            if(confirmed){StatusFor(j,"消息已提交，显示未完成。请先核对对话，避免重复发送。");return;}
            if(active==""&&j.Turn==""){j.Drawing=j.MakingVideo=j.Board=j.VideoImage=false;}
            string action=active==""?"发送":"追加";
            Bubble(j,"提示",action+"未确认，原文已保留。请核对任务状态后再发送。\n"+Cut(Json.Clean(ex.Message),400));
            StatusFor(j,"草稿已保留  ·  未自动重发");
        }finally{if(current==rpc&&!closing){sending=false;State();if(j==visible)Input.Focus();}}
    }
    async Task Stop(){
        if(turn==""||stopping||rpc==null)return;
        await StopJob(visible);
    }
    async void AwaitStopEvent(Rpc current,Job j,string expected){
        await Task.Delay(12000);
        if(closing||rpc!=current||offline||!j.Stopping||j.Turn!=expected)return;
        j.Stopping=false;State();Filter();
        StatusFor(j,"停止请求已送达，尚未收到结束确认。可核对进度后再次停止。");
    }
    void Approval(string method,Obj data,object id) {
        Job j;
        bool same=jobs.TryGetValue(Json.Str(data,"threadId"),out j);
        if(method=="item/tool/call"&&Json.Str(data,"tool")=="bench_image"&&Json.Str(data,"namespace")==""){
            ImageRequest(rpc,same?j:null,data,id);return;
        }
        if(!same)j=visible;

        bool command=method=="item/commandExecution/requestApproval";
        bool change=method=="item/fileChange/requestApproval";
        if(command||change) {
            string desc=Json.Str(data,command?"command":"grantRoot");
            if(!command && desc=="")desc=j.Change;
            string reason=Json.Str(data,"reason");
            bool yes=false;
            if(permission!=0 && same && !j.Stopping && j.Turn!="" && j.Turn==Json.Str(data,"turnId") && desc!="" && desc.Length<1300 && Json.Get(data,"additionalPermissions")==null) {
                yes=MessageBox.Show(Window,(command?"允许运行这条命令？":"允许这次文件修改？")+"\n\n"+desc+"\n\n"+Cut(reason,350),
                    "仅批准本次操作 · "+Cut(j.Title,36),MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)==MessageBoxResult.Yes;
            }
            if(j.Stopping||j.Turn!=Json.Str(data,"turnId"))yes=false;
            if(!yes&&same)Bubble(j,"提示","已拒绝本次额外权限请求。\n"+Cut(desc+" "+reason,500));
            rpc.Write(new {id=id,result=new {decision=yes?"accept":"decline"}});
        } else if(method=="item/permissions/requestApproval") {
            rpc.Write(new {id=id,result=new {permissions=new {},scope="turn"}});
            Bubble(j,"提示","已拒绝额外权限。可在「连接与权限」中重新选择工作区。");
        } else if(method=="item/tool/requestUserInput"){
            AskInThread(same?j:null,data,id);
        } else rpc.Write(new {id=id,error=new {code=-32601,message="Unsupported request"}});
    }

    static string ExplainFailure(string text) {
        var hit=System.Text.RegularExpressions.Regex.Match(text,@"(?i)(?:HTTP\s+|status\s+|gateway_)([45]\d\d)\b");
        if(hit.Success) {
            int code=int.Parse(hit.Groups[1].Value);
            return "HTTP "+code+"  ·  "+LabGuard.Problem(code)+"\n本次任务未完成，未自动重发。";
        }
        // Codex sometimes wraps an application error in "stream disconnected".
        // Prefer fixed local messages. Never echo arbitrary gateway data or attachment metadata.
        if(text.Contains("图片数据不完整")||text.Contains("图片数据损坏"))
            return "绘图失败。返回的图片损坏、不完整或格式不支持，未保存。可换个尺寸再试。";
        if(text.Contains("未通过内容审核"))return "绘图未完成。当前请求未通过内容审核，请调整描述。";
        if(text.Contains("图片目录不可写"))return "保存图片失败。请检查当前账户的图片目录权限。";
        if(text.Contains("图片保存失败"))return "保存图片失败。请检查剩余磁盘空间和目录权限。";
        if(text.Contains("返回的图片数据过大"))return "绘图未完成。图片数据过大，请调低尺寸后再试。";
        if(text.Contains("没有返回完整图片"))return "绘图未完成。中转没有返回完整图片，请检查所选模型的绘图权限或调整描述。";
        if(text.Contains("上游未能完成本次请求"))return "请求失败。上游未能完成本次请求，未自动重发。请稍后手动重试。";
        if(text.Contains("上游返回的对话数据无效或不完整"))return "本轮未完成。中转返回的对话数据不完整，请核对协议和模型，未自动重发。";
        if(text.IndexOf("idle timeout",StringComparison.OrdinalIgnoreCase)>=0 ||
           text.IndexOf("stream disconnected",StringComparison.OrdinalIgnoreCase)>=0)
            return "响应流中断，未自动重发。请核对已完成的操作后，在本对话中继续。";
        return "本次任务未完成，未自动重发。\n"+Cut(text,650);
    }
    void OnEvent(string method,Obj p,object id) {
        try{
            if(id!=null){Approval(method,p,id);return;}
            Job j;
            if(!jobs.TryGetValue(Json.Str(p,"threadId"),out j))return;
            if(method=="serverRequest/resolved"){
                object key=Json.Get(p,"requestId");
                if(key!=null&&object.Equals(j.AutoImageId,key))j.CancelImage();
                Action<string> finish;
                if(key!=null&&j.PendingAnswers.TryGetValue(key,out finish))finish("问题已处理");
                return;
            }
            object item=Json.Get(p,"item"),t=Json.Get(p,"turn");
            string kind=Json.Str(item,"type"),eventId=Json.Str(p,"turnId");
            if(eventId!=""&&(j.EndedTurns.Contains(eventId)||j.Turn!=""&&j.Turn!=eventId))return;
            if(method=="turn/started"){
                StartTurn(j,Json.Str(t,"id"));State();Filter();
            } else if(method=="turn/plan/updated") {
                UpdatePlan(j,p);
                var step=j.Plan.FirstOrDefault(s=>Json.Str(s,"status")=="inProgress");
                if(step!=null&&!j.Drawing)Phase(j,"正在进行  ·  "+Cut(Json.Clean(Json.Str(step,"step")),92));
            } else if(method=="item/agentMessage/delta") {
                Writing(j);Reply(j,Json.Str(p,"itemId")).AppendText(Json.Str(p,"delta"));Scroll(j);
            } else if(method=="item/started"){
                j.Writing=false;
                if(kind=="commandExecution"){CommandStarted(j,item,eventId);Phase(j,"正在执行第 "+(++j.CommandCount)+" 条命令…");}
                else if(kind=="subAgentActivity")AgentEvent(j,item,true);
                else if(kind=="collabAgentToolCall")Phase(j,Json.Str(item,"tool")=="wait"?"正在等待子代理…":"正在调度子代理…");
                else if(kind=="fileChange"){
                    j.Change=string.Join("\n",Json.Items(item,"changes").Select(c=>Json.Str(c,"path")));
                    Phase(j,"正在处理文件…");
                }else if(kind=="reasoning"&&!j.Drawing&&eventId==j.Turn&&eventId!="")Phase(j,"正在思考…");
                else if(kind=="webSearch")Phase(j,"正在搜索资料…");
                else if(kind=="contextCompaction")Phase(j,"正在整理上下文…");
                else if(kind=="imageView")Phase(j,"正在查看图片…");
                else if(kind=="mcpToolCall")Phase(j,"正在调用工具  ·  "+Cut(Json.Clean(Json.Str(item,"tool")),55));
            }else if(method=="item/reasoning/summaryTextDelta"){
                SummaryDelta(j,eventId,p);
            }else if(method=="item/commandExecution/outputDelta"){
                j.LastUpdate=j.Watch.ElapsedMilliseconds;
            } else if(method=="item/completed"){
                if(kind=="reasoning"){
                    SummaryItem(j,eventId,item);
                }else if(kind=="agentMessage") {
                    if(ShowDrawing(j,Json.Str(item,"text")))return;
                    var b=Reply(j,Json.Str(item,"id"));
                    string text=Json.Str(item,"text");if(text!=""&&b.Text!=text)b.Text=text;else b.Finish();
                    Scroll(j);
                } else if(kind=="dynamicToolCall"){
                    ImageResult(j,item);
                } else if(kind=="mcpToolCall"){
                    string title=Json.Str(item,"server")+" · "+Json.Str(item,"tool");
                    string state=Json.Str(item,"status");
                    Phase(j,state=="completed"?"工具已返回，等待下一步…":"工具调用结束，等待下一步…");
                    Activity(j,"工具",title,state=="completed"?"调用完成":Json.Str(Json.Get(item,"error"),"message"),state);
                } else if(kind=="collabAgentToolCall"||kind=="subAgentActivity"){
                    AgentEvent(j,item,true);
                } else if(kind=="commandExecution"||kind=="fileChange"){
                    if(kind=="commandExecution"&&eventId==j.Turn&&Json.Str(item,"status")!="inProgress")
                        j.ActiveCommands.Remove(Json.Str(item,"id"));
                    Phase(j,kind=="commandExecution"?"已收到命令结果，等待下一步…":"文件操作结束，等待下一步…");
                    string summary=kind=="commandExecution"?Json.Str(item,"command"):string.Join("、",Json.Items(item,"changes").Select(a=>Json.Str(a,"path")));
                    Activity(j,kind=="commandExecution"?"命令":"文件",summary,Json.Str(item,"aggregatedOutput"),Json.Str(item,"status"));
                }
            } else if(method=="turn/completed"){
                string done=Json.Str(t,"id");
                if(String.IsNullOrWhiteSpace(done)||(j.Turn!=""&&j.Turn!=done)||j.EndedTurns.Contains(done))return;
                string state=Json.Str(t,"status");
                if(j.CheckingStop&&j.Stopping&&j.Turn==done){if(j.DeferredEnd==null)j.DeferredEnd=p;return;}
                if(j.Turn=="")j.Turn=done;
                if(!j.Stopping)foreach(var entry in Json.Items(t,"items"))
                    if(Json.Str(entry,"type")=="reasoning")SummaryItem(j,done,entry);
                EndTurn(j,state);j.Interrupted=state=="interrupted";
                if(state=="failed"){
                    string err=Json.Clean(Json.Str(Json.Get(t,"error"),"message"));
                    Bubble(j,"提示",ExplainFailure(err));
                    j.Failed=true;StatusFor(j,"任务失败 · 可手动重试");
                }else if(state=="interrupted"&&j.StopWarning){
                    Bubble(j,"提示","模型已中断，未能确认本轮所有命令都已退出。部分进程可能仍在运行，请先核对文件或进程状态。");
                    StatusFor(j,"已中断 · 有命令未确认退出");
                }else StatusFor(j,state=="interrupted"?"已停止，可继续发送。":j.ImageIncomplete?"回复已完成，绘图未成功":"已完成");
                State();Filter();Scroll(j);UpdateHistory();
            }
        }catch(Exception ex){Status("会话提示  ·  "+ex.Message);}
    }
    async void UpdateHistory(){await RefreshHistory();}
}
