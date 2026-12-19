using System;
using System.IO;
using System.Text;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Threading;
using System.Text.RegularExpressions;
using Obj=System.Collections.Generic.Dictionary<string,object>;

static class Json {
    internal static Obj Map(object x) {return x as Obj??new Obj();}
    internal static object Get(object x,string key) {object v;return Map(x).TryGetValue(key,out v)?v:null;}
    internal static string Str(object x,string key) {return Convert.ToString(Get(x,key))??"";}
    internal static object[] Items(object o,string k) {return Get(o,k) as object[]??new object[0];}
    internal static string Clean(string text) {
        return Regex.Replace(text??"",@"(?i)(?:sk-magpie-key-|(?:sk-|Bearer\s+))[\w.\-]+","[已隐藏]");
    }
}

sealed class RpcFailure:IOException{
    public readonly string Code;
    public RpcFailure(object error):base(Json.Clean(Json.Str(error,"message"))){Code=Json.Str(error,"code");}
}
sealed class Rpc:IDisposable {
    readonly Process proc;
    internal Process EngineProcess {get{return proc;}}
    readonly StreamWriter writer;
    readonly Dispatcher ui;
    readonly JavaScriptSerializer encode=new JavaScriptSerializer {MaxJsonLength=67108864,RecursionLimit=160};
    readonly Dictionary<int,TaskCompletionSource<Obj>> waiting=new Dictionary<int,TaskCompletionSource<Obj>>();
    int next=0;
    bool disposed,ended;
    public event Action<string,Obj,object> Event;
    public event Action Ended;
    public Rpc(ProcessStartInfo info,Dispatcher dispatcher) {
        ui=dispatcher;
        proc=Process.Start(info);
        writer=new StreamWriter(proc.StandardInput.BaseStream,new UTF8Encoding(false)){AutoFlush=true};
        proc.ErrorDataReceived+=delegate{};
        proc.BeginErrorReadLine();
        Task.Run((Action)Read);
    }
    void Read() {
        var parse=new JavaScriptSerializer{MaxJsonLength=67108864,RecursionLimit=160};
        try {
            string line;
            while ((line=proc.StandardOutput.ReadLine())!=null) {
                if(ui.HasShutdownStarted)break;
                if(String.IsNullOrWhiteSpace(line))continue;
                Obj msg;
                try{msg=parse.DeserializeObject(line) as Obj;}
                catch(ArgumentException){continue;}
                catch(InvalidOperationException){continue;}
                if(msg!=null&&!ui.HasShutdownStarted)ui.BeginInvoke(new Action(()=>Receive(msg)));
            }
        } catch (Exception) {}
        finally {if(!ui.HasShutdownStarted)ui.BeginInvoke(new Action(()=>End()));}
    }
    void End() {
        if(disposed||ended)return;
        ended=true;
        try{if(Ended!=null)Ended();}finally{Reject();}
    }
    void Reject() {
        var pending=new List<TaskCompletionSource<Obj>>(waiting.Values);waiting.Clear();
        foreach(var promise in pending)promise.TrySetException(new IOException("炸酱面任务进程已退出，请重新连接。"));
    }
    void Receive(Obj msg) {
        if(disposed)return;
        object id=Json.Get(msg,"id");string name=Json.Str(msg,"method");
        if(name.Length!=0) {if(Event!=null)Event(name,Json.Map(Json.Get(msg,"params")),id);return;}
        TaskCompletionSource<Obj> promise;int no;
        if(!int.TryParse(Convert.ToString(id),out no)||!waiting.TryGetValue(no,out promise))return;
        waiting.Remove(no);
        if(Json.Get(msg,"error")!=null)promise.TrySetException(new RpcFailure(msg["error"]));
        else if(!msg.ContainsKey("result"))promise.TrySetException(new IOException("未收到有效确认，请核对任务状态。"));
        else promise.TrySetResult(Json.Map(Json.Get(msg,"result")));
    }
    public void Write(object msg) {
        if(disposed||ended)throw new IOException("连接已关闭。");
        writer.WriteLine(encode.Serialize(msg));
    }
    public Task<Obj> Call(string method,object data) {
        var promise=new TaskCompletionSource<Obj>();
        int i=++next;waiting[i]=promise;
        try {Write(new {id=i,method=method,@params=data});}
        catch(Exception ex){waiting.Remove(i);promise.TrySetException(ex);}
        if(promise.Task.IsCompleted)return promise.Task;
        // 只限制本地控制消息确认耗时。已开始的推理、工具和图片流不受影响。
        int seconds=method.StartsWith("thread/backgroundTerminals/",StringComparison.Ordinal)?4:method=="turn/steer"||method=="turn/interrupt"?12:
            method=="thread/resume"||method=="thread/fork"?45:30;
        return WaitForConfirmation(i,promise,seconds,method);
    }
    async Task<Obj> WaitForConfirmation(int id,TaskCompletionSource<Obj> promise,int seconds,string method) {
        var timer=new DispatcherTimer(DispatcherPriority.Normal,ui){Interval=TimeSpan.FromSeconds(seconds)};
        timer.Tick+=delegate {
            timer.Stop();
            if(waiting.Remove(id))
                promise.TrySetException(new TimeoutException(method=="initialize"?"启动超时，请检查运行环境是否完整。":
                    method=="thread/list"||method=="thread/resume"?"在 "+seconds+" 秒内未能读取对话，可以重新打开。":
                    seconds+" 秒内未收到确认，请求可能已生效，未自动重发。"));
        };
        timer.Start();
        try {return await promise.Task;}
        finally {timer.Stop();}
    }
    public async Task Initialize() {
        var init=Call("initialize",new {clientInfo=new {name="bench_desktop",title="炸酱面",version=Product.Version},capabilities=new {experimentalApi=true}});
        await init;
        Write(new {method="initialized",@params=new {}});
    }
    public void Dispose() {
        if(disposed)return;
        disposed=true;
        try {writer.Close();}catch{}
        try {if(!proc.WaitForExit(1600))proc.Kill();}catch{}
        proc.Dispose();
        Reject();
    }
}
