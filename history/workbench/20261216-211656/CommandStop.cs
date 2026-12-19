using System;
using System.Collections.Generic;
using System.Linq;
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
    async Task StopJob(Job j){
        if(j.Stopping||j.Turn==""||rpc==null)return;
        string active=j.Turn;var current=rpc;
        j.Stopping=true;j.CancelImage();j.CheckingStop=true;j.StopWarning=false;j.DeferredEnd=null;
        State();Filter();StatusFor(j,"正在停止…");
        Exception failure=null;
        try{await current.Call("turn/interrupt",new {threadId=j.Id,turnId=active});}
        catch(Exception e){failure=e;}
        if(closing||rpc!=current||offline||j.Turn!=active||!j.Stopping)return;
        bool interrupted=j.DeferredEnd!=null&&Json.Str(Json.Get(j.DeferredEnd,"turn"),"status")=="interrupted";
        if((failure==null||interrupted)&&j.ActiveCommands.Count>0){
            StatusFor(j,"正在停止本轮命令…");
            try{j.StopWarning=!await StopCommands(current,j,active);}
            catch{j.StopWarning=true;}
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

