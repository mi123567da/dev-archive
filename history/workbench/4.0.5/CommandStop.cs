using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    // The engine's processId is a connection-local terminal handle, NOT a Windows PID.
    // Only the current turn's still-active item IDs can be selected for termination.
    static void CommandStarted(Job job,object item,string turnId){
        string id=Json.Str(item,"id");
        if(turnId!="" && job.Turn==turnId && id!="")
            job.ActiveCommands[id]=Json.Str(item,"processId");
    }
    async Task<bool> StopCommands(Rpc engine,Job job,string turnId){
        var waiting=new Dictionary<string,string>(job.ActiveCommands);
        if(waiting.Count==0)return true;
        var targets=new Dictionary<string,string>();
        var seen=new HashSet<string>();
        string cursor=null;
        do{
            if(rpc!=engine||closing||offline||job.Turn!=turnId||!job.Stopping)return false;
            var page=await engine.Call("thread/backgroundTerminals/list",new {threadId=job.Id,cursor=cursor,limit=100});
            if(!(Json.Get(page,"data") is object[]))return false;
            foreach(var terminal in Json.Items(page,"data")){
                string item=Json.Str(terminal,"itemId"),pid=Json.Str(terminal,"processId"),expected;
                if(item==""||pid==""||!waiting.TryGetValue(item,out expected))continue;
                if(expected!=""&&expected!=pid)continue;
                if(targets.ContainsKey(item)||targets.ContainsValue(pid))return false;
                targets.Add(item,pid);
            }
            cursor=Json.Str(page,"nextCursor");
            if(cursor!=""&&(!seen.Add(cursor)||seen.Count>16))return false;
        }while(cursor!="");
        bool ok=targets.Count==waiting.Count;
        foreach(var entry in targets){
            if(rpc!=engine||closing||offline||job.Turn!=turnId||!job.Stopping)return false;
            if(!job.ActiveCommands.ContainsKey(entry.Key))continue;
            try{
                var r=await engine.Call("thread/backgroundTerminals/terminate",new {threadId=job.Id,processId=entry.Value});
                if(!Object.Equals(Json.Get(r,"terminated"),true))ok=false;
            }catch{ok=false;}
        }
        return ok;
    }
    async Task<bool> PinCommands(Rpc engine,Job j,string turnId,Dictionary<string,CommandTree> trees){
        var pending=new Dictionary<string,string>(j.ActiveCommands);
        var page=await engine.Call("thread/backgroundTerminals/list",new {threadId=j.Id,limit=100});
        if(rpc!=engine||closing||offline||j.Turn!=turnId||!j.Stopping||Json.Str(page,"nextCursor")!="")return false;
        var records=Json.Items(page,"data");
        var native=engine.EngineProcess;
        using(var timeout=new CancellationTokenSource()){
            var deadline=Task.Delay(700);
            foreach(var item in pending){
                var hits=records.Where(row=>Json.Str(row,"itemId")==item.Key&&item.Value!=""&&Json.Str(row,"processId")==item.Value).ToArray();
                if(hits.Length!=1)continue;
                var script=Json.Str(hits[0],"command");
                if(records.Count(row=>Json.Str(row,"command")==script)!=1)continue;
                var token=timeout.Token;
                var capturing=Task.Run(()=>CommandTree.Capture(native,script,token));
                if(await Task.WhenAny(capturing,deadline)!=capturing){
                    timeout.Cancel();
                    DisposeLateTree(capturing);return false;
                }
                var tree=await capturing;
                if(tree==null)continue;
                string active;
                if(!j.ActiveCommands.TryGetValue(item.Key,out active)||active!=item.Value)tree.Dispose();
                else trees.Add(item.Key,tree);
            }
        }
        return j.ActiveCommands.Keys.All(k=>trees.ContainsKey(k));
    }
    static async void DisposeLateTree(Task<CommandTree> capturing){
        try{using(await capturing.ConfigureAwait(false)){} }catch{}
    }
    async Task StopJob(Job j){
        if(j.Stopping||j.Turn==""||rpc==null)return;
        string active=j.Turn;var current=rpc;
        j.Stopping=true;j.CancelImage();j.CheckingStop=true;j.StopWarning=false;j.DeferredEnd=null;
        State();Filter();StatusFor(j,"正在停止…");
        var trees=new Dictionary<string,CommandTree>();
        try{await InterruptAndCheck(j,current,active,trees);}
        finally{foreach(var tree in trees.Values)tree.Dispose();}
    }
    async Task InterruptAndCheck(Job j,Rpc current,string active,Dictionary<string,CommandTree> trees){
        if(permission==2&&j.ActiveCommands.Count>0){
            try{j.StopWarning=!await PinCommands(current,j,active,trees);}
            catch{j.StopWarning=true;}
            if(closing||rpc!=current||offline||j.Turn!=active||!j.Stopping)return;
        }
        // An item that finished naturally during identification is not a stop target.
        var confirmed=trees.Where(kv=>j.ActiveCommands.ContainsKey(kv.Key)).Select(kv=>kv.Value).ToArray();
        Exception failure=null;
        try{await current.Call("turn/interrupt",new {threadId=j.Id,turnId=active});}
        catch(Exception e){failure=e;}
        if(closing||rpc!=current||offline||j.Turn!=active||!j.Stopping)return;
        bool interrupted=j.DeferredEnd!=null&&Json.Str(Json.Get(j.DeferredEnd,"turn"),"status")=="interrupted";
        if((failure==null||interrupted)&&j.ActiveCommands.Count>0){
            StatusFor(j,"正在停止本轮命令…");
            try{if(!await StopCommands(current,j,active))j.StopWarning=true;}
            catch{j.StopWarning=true;}
        }
        if((failure==null||interrupted)&&confirmed.Length!=0&&!closing&&!offline&&rpc==current&&j.Turn==active&&j.Stopping){
            if(j.DeferredEnd==null||Json.Str(Json.Get(j.DeferredEnd,"turn"),"status")=="interrupted"){
                foreach(var tree in confirmed){
                    try{if(!await Task.Run(()=>tree.StopAndVerify()))j.StopWarning=true;}
                    catch{j.StopWarning=true;}
                }
            }
        }
        if(closing||rpc!=current||offline||j.Turn!=active||!j.Stopping)return;
        j.CheckingStop=false;
        if(j.DeferredEnd!=null){
            var end=j.DeferredEnd;j.DeferredEnd=null;
            OnEvent("turn/completed",end,null);
        }else if(failure!=null){
            j.Stopping=false;State();Filter();StatusFor(j,"停止未确认  ·  "+Json.Clean(failure.Message));
        }else AwaitStopEvent(current,j,active);
    }
}

