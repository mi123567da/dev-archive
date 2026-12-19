using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Net.Http;
using System.Threading;
using RelayResult = ChatBridge.RelayResult;

public sealed partial class LabGuard : IDisposable {
    readonly TcpListener listener = new TcpListener(IPAddress.Loopback,0);
    readonly HttpClient client;
    readonly string endpoint;
    volatile bool closed;
    public readonly string Token = Guid.NewGuid().ToString("N");
    public readonly string Url;
    readonly bool chatApi,pack;
    public LabGuard(string destination,string key):this(destination,key,false,true){}
    public LabGuard(string destination,string key,bool bridge,bool compress) {
        chatApi=bridge;pack=compress;
        endpoint = destination;
        client = new HttpClient(new HttpClientHandler {AllowAutoRedirect=false,UseCookies=false,
            AutomaticDecompression=compress&&!bridge?DecompressionMethods.GZip:DecompressionMethods.None,
            UseProxy=!new Uri(destination).IsLoopback});
        client.Timeout = TimeSpan.FromMinutes(10);
        if(!string.IsNullOrEmpty(key))client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer",key);
        var sp=ServicePointManager.FindServicePoint(new Uri(destination));
        sp.ConnectionLimit=int.MaxValue;
        listener.Start();
        Url="http://127.0.0.1:"+((IPEndPoint)listener.LocalEndpoint).Port+"/v1";
        new Thread(Serve){IsBackground=true}.Start();
    }
    public void Dispose() {
        closed=true;
        listener.Stop();
        client.Dispose();
    }
    void Serve() {
        while (!closed) {
            try {
                var socket=listener.AcceptTcpClient();
                ThreadPool.QueueUserWorkItem(ServeOne,socket);
            } catch (Exception) { if (closed) return; }
        }
    }
    void ServeOne(object state) {
        using(var socket=(TcpClient)state)try{
            socket.ReceiveTimeout=15000;socket.SendTimeout=30000;
            using(var stream=socket.GetStream())Handle(stream,socket.Client);
        }catch(Exception){if(!closed)Log("local_io_error");}
    }
    static void Write(Stream stream,string text) {
        byte[] bytes=Encoding.UTF8.GetBytes(text);
        stream.Write(bytes,0,bytes.Length);
    }
    public event Action<string> Error;
    public event Action<string> Record;
    internal event Action<string,string> Stage;
    void Signal(string thread,string phase){
        var publish=Stage;
        if(publish!=null&&thread!=""&&phase!="")publish(thread,phase);
    }
    void Log(string line) { var handler=Record;if(handler!=null)handler(line); }
    public static string Problem(int code) {
        switch(code) {
            case 401:return "密钥无效或已停用。请在「连接与权限」核对密钥。";
            case 403:return "当前密钥没有该模型或请求的访问权限。";
            case 413:return "请求过大，请缩小附件或新建对话。";
            case 429:return "请求受限。请检查累计额度和模型服务的限流状态。";
            case 520:return "中转连接意外中断。请先核对已执行的步骤，再继续任务。";
            case 502:return "上游服务连接中断。请先核对已执行的步骤，再继续任务。";
            case 503:return "中转或模型服务暂时不可用，请稍后再试。";
            case 504:return "等待上游响应超时。请先核对已执行的步骤，再继续任务。";
            case 524:return "中转在上传或等待回复时超时。请检查已完成的步骤，长对话可新开会话继续。";
            default:return "中转返回 HTTP "+code+"，请核对连接状态。";
        }
    }
    void Fail(Stream stream,string reason,int status=400) {
        if (Error!=null) Error(reason);
        if (status<400 || status>599) status=502;
        var json=new JavaScriptSerializer().Serialize(new {error=new {
            type=status==429?"rate_limit_error":status>=500?"server_error":"invalid_request_error",
            message=reason,code="gateway_"+status}});
        Write(stream,"HTTP/1.1 "+status+" Gateway Error\r\nConnection: close\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: "+Encoding.UTF8.GetByteCount(json)+"\r\n\r\n"+json);
    }
    static ByteArrayContent Content(byte[] raw,bool compress) {
        if(!compress||raw.Length<32768)return new ByteArrayContent(raw);
        using(var buffer=new MemoryStream()){
            using(var gzip=new GZipStream(buffer,CompressionLevel.Fastest,true))
                gzip.Write(raw,0,raw.Length);
            if(buffer.Length>=raw.Length*0.9)return new ByteArrayContent(raw);
            var result=new ByteArrayContent(buffer.GetBuffer(),0,(int)buffer.Length);
            result.Headers.ContentEncoding.Add("gzip");
            return result;
        }
    }
    // 普通输入（尤其是带图片的对话）无需为了探测绘图指令再解码一份完整正文。
    static readonly byte[] drawMark=Encoding.UTF8.GetBytes("/画图");
    static readonly byte[] drawEscape=Encoding.ASCII.GetBytes(@"\u753b\u56fe");
    static bool MayDraw(byte[] raw) {
        for(int i=0;i<=raw.Length-drawMark.Length;i++){
            if(raw[i]!='/'&&raw[i]!='\\')continue;
            byte[] key=raw[i]=='/'?drawMark:drawEscape;
            if(raw.Length-i<key.Length)continue;
            int k=1;
            for(;k<key.Length;k++){
                int ch=raw[i+k];
                if(key==drawEscape&&ch>='A'&&ch<='Z')ch+=32;
                if(ch!=key[k])break;
            }
            if(k==key.Length)return true;
        }
        return false;
    }
    // After the entire POST is read, this connection carries one response only.
    // Codex closes its local HTTP stream when steering. Abort the matching upstream
    // request, never replay it. Each task owns its stream and its failure status.
    static bool Disconnected(Socket socket) {
        try { return socket.Poll(0,SelectMode.SelectRead) && socket.Available==0; }
        catch (SocketException) { return true; }
        catch (ObjectDisposedException) { return true; }
    }
    sealed class DownstreamClosed : Exception {}
    static void Relay(Stream stream,string text) {
        try { Write(stream,text); }
        catch (IOException) { throw new DownstreamClosed(); }
    }
    void Handle(NetworkStream stream,Socket socket) {
        var buffer=new StringBuilder();
        bool complete=false;
        while (buffer.Length<32768) {
            int value=stream.ReadByte();
            if (value<0) return;
            buffer.Append((char)value);
            int n=buffer.Length;
            if(value==10&&n>=4&&buffer[n-2]=='\r'&&buffer[n-3]=='\n'&&buffer[n-4]=='\r'){complete=true;break;}
        }
        if(!complete){Fail(stream,"本地请求头不完整或过长。");return;}
        string[] headers=buffer.ToString().Split(new[]{"\r\n"},StringSplitOptions.None);
        string[] request=headers[0].Split(' ');
        if (request.Length!=3 || request[0]!="POST" || (request[1]!="/v1/responses" && request[1]!="/v1/responses/compact")) {
            Fail(stream,"本地请求路径不可用。",403);return;
        }
        int length=-1;
        string session="";
        bool authenticated=false;
        foreach (string line in headers) {
            int index=line.IndexOf(':');
            if (index<0) continue;
            string name=line.Substring(0,index).Trim().ToLowerInvariant();
            string value=line.Substring(index+1).Trim();
            if (name=="authorization") authenticated=value=="Bearer "+Token;
            if(name=="transfer-encoding"||name=="content-length"&&(length!=-1||
                !Int32.TryParse(value,System.Globalization.NumberStyles.None,System.Globalization.CultureInfo.InvariantCulture,out length))){
                Fail(stream,"本地请求的长度信息无效。");return;
            }
            if (name=="session_id"||name=="session-id"||name=="thread-id"||name=="thread_id"||name=="x-codex-thread-id"){
                Guid guid;
                if(Guid.TryParse(value,out guid))session=guid.ToString("D");
            }
        }
        if (length<1 || length>67108864) {Fail(stream,"本地请求长度超出范围。");return;}
        if (!authenticated) {Fail(stream,"本地会话不匹配。",401);return;}
        byte[] body=new byte[length];
        for (int offset=0;offset<length;) {
            int count=stream.Read(body,offset,length-offset);
            if (count==0) return;
            offset+=count;
        }
        if(!closed&&!Disconnected(socket)&&socket.Available==0)Forward(stream,socket,body,request[1],session);
    }
    static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
    static RelayResult JsonReply(Stream input,Stream stream,Action<bool> activity,bool compact) {
        using(var bytes=new MemoryStream()){
            var buffer=new byte[16384];
            int count;
            while((count=input.Read(buffer,0,buffer.Length))>0){
                if(bytes.Length+count>67108864)throw new InvalidDataException();
                activity(false);
                bytes.Write(buffer,0,count);
            }
            var info=ChatBridge.Inspect(Utf8.GetString(bytes.GetBuffer(),0,(int)bytes.Length));
            try{bytes.WriteTo(stream);}catch(IOException){throw new DownstreamClosed();}
            if(info.HasError||Failed(info.Type)||info.Status=="failed"||info.Status=="cancelled")return RelayResult.Failed;
            if(info.Status=="incomplete"||info.Type=="response.incomplete")return RelayResult.Incomplete;
            if(info.Status=="completed"||info.Status==null&&(compact||
                info.Type=="response.completed"&&info.HasResponse&&info.HasId))return RelayResult.Complete;
            return RelayResult.Lost;
        }
    }
    static bool Failed(string type) {
        return type=="response.failed"||type=="response.cancelled"||type=="error";
    }
    static bool ToolDone(ChatBridge.Envelope info) {
        return info.Type=="response.output_item.done"&&
            (info.ItemType=="function_call"||info.ItemType=="custom_tool_call"||
             info.ItemType=="local_shell_call"||info.ItemType=="shell_call"||info.ItemType=="apply_patch_call");
    }
    // 不拼接整份图片事件。多行 JSON 仅在字符串外有换行，合并为空格仍是等价 JSON。
    static void Frame(StreamWriter writer,string type,string data) {
        try{
            if(!String.IsNullOrEmpty(type)&&type.IndexOf('\r')<0&&type.IndexOf('\n')<0){
                writer.Write("event: ");writer.Write(type);writer.Write('\n');
            }
            writer.Write("data: ");
            writer.Write(data.IndexOf('\n')<0?data:data.Replace('\n',' '));
            writer.Write("\n\n");
            writer.Flush();
        }catch(IOException){throw new DownstreamClosed();}
    }
    static void FailureFrame(Stream stream,bool largeImage=false) {
        string message=largeImage?"返回的图片数据过大，请降低图片尺寸。":"上游未能完成本次请求。";
        Relay(stream,"event: response.failed\ndata: {\"type\":\"response.failed\",\"response\":{\"status\":\"failed\",\"error\":{\"code\":\"invalid_response\",\"message\":\""+message+"\"}}}\n\n");
    }
    static void InterruptedFrame(Stream stream){
        Relay(stream,"event: response.failed\ndata: {\"type\":\"response.failed\",\"response\":{\"status\":\"failed\",\"error\":{\"code\":\"invalid_response\",\"message\":\"回复缺少结束事件，连接已中断。\"}}}\n\n");
    }
    RelayResult? DrawFrame(LabDrawing drawing,string session,Stream stream,ChatBridge.Envelope info,string data) {
        string type=info.Type;
        bool failed=Failed(type)||type=="response.incomplete"||info.HasError||
            type=="response.completed"&&info.Status!=null&&info.Status!="completed";
        // 与 LabDrawing.Capture 的 Base64 上限一致。避免让旧解析器再复制超限结果，
        // 同时不等上游在 completed 中重复发送同一份大图。
        if(!failed&&!drawing.Ready&&info.LongestValue>33554432&&
            (type=="response.completed"||type=="response.output_item.done"&&info.ItemType=="image_generation_call")){
            FailureFrame(stream,true);
            return RelayResult.Failed;
        }
        if(failed){
            // 工具项已返回原图也必须服从最终的失败事件。
            data="{\"type\":\"response.failed\",\"error\":"+(info.Error??"null")+"}";
        }else if(type=="response.completed"){
            // 图片通常同时出现在 done 和 completed，后者只需保留用量。
            if(drawing.Ready)data="{\"type\":\"response.completed\",\"response\":{\"usage\":"+(info.Usage??"null")+"}}";
        }else if(type=="response.output_item.done"){
            if(drawing.Ready||info.ItemType!="image_generation_call")return null;
        }else if(type=="response.created"||type=="response.image_generation_call.in_progress"||
            type=="response.image_generation_call.generating"||type=="response.image_generation_call.partial_image"||
            type=="response.image_generation_call.completed"){
            data="{\"type\":\""+type+"\"}";
        }else return null;
        bool ended;
        string output=drawing.Consume(data,out ended);
        if(drawing.Stage!="")Signal(session,drawing.Stage);
        if(output.Length>0)Relay(stream,output);
        if(!ended)return null;
        return drawing.Saved&&!failed?RelayResult.Complete:RelayResult.Failed;
    }
    // On .NET Framework a synchronous GZipStream.Read waits for the entire
    // requested buffer. Its asynchronous read returns the first inflated bytes.
    // The response scope still owns the socket and cancellation closes it.
    sealed class Incremental : Stream {
        readonly Stream source;
        internal Incremental(Stream input){source=input;}
        public override int Read(byte[] bytes,int at,int count){
            return source.ReadAsync(bytes,at,count).GetAwaiter().GetResult();
        }
        public override bool CanRead{get{return true;}}
        public override bool CanWrite{get{return false;}}
        public override bool CanSeek{get{return false;}}
        public override long Position{get{throw new NotSupportedException();}set{throw new NotSupportedException();}}
        public override long Length{get{throw new NotSupportedException();}}
        public override void Flush(){}
        public override long Seek(long offset,SeekOrigin origin){throw new NotSupportedException();}
        public override void SetLength(long length){throw new NotSupportedException();}
        public override void Write(byte[] b,int off,int n){throw new NotSupportedException();}
    }
    RelayResult Responses(Stream input,Stream stream,LabDrawing drawing,string session,Action<bool> activity) {
        using(var reader=new StreamReader(input,Utf8,false,8192,true)){
            var frames=new ChatBridge.Events(reader,reader.Read(),false,activity);
            var writer=new StreamWriter(stream,Utf8,8192,true);
            var pending=new List<KeyValuePair<string,string>>();
            var calls=new HashSet<string>(StringComparer.Ordinal);
            int held=0;
            string data;
            while(frames.Read(out data)){
                bool namedFailure=Failed(frames.Name)||frames.Name=="response.incomplete";
                if(namedFailure&&(drawing!=null||ChatBridge.IsDone(data)||!data.TrimStart().StartsWith("{",StringComparison.Ordinal))){
                    FailureFrame(stream);return RelayResult.Failed;
                }
                if(ChatBridge.IsDone(data)){
                    if(drawing==null)return RelayResult.Lost;
                    return DrawFrame(drawing,session,stream,new ChatBridge.Envelope{Type="response.completed"},data)??RelayResult.Lost;
                }
                var info=ChatBridge.Inspect(data);
                string type=info.Type;
                // A named failure cannot be undone by a trailing completion marker.
                if(namedFailure&&!Failed(type)&&type!="response.incomplete"&&(type!=null||!info.HasResponse)){
                    FailureFrame(stream);return RelayResult.Failed;
                }
                // 完成事件只有在真正含 response 的无类型信封中才兼容 event 名。
                if(type==null&&info.HasResponse&&(frames.Name=="response.completed"||
                    frames.Name=="response.incomplete"||Failed(frames.Name))){
                    type=info.Type=frames.Name;
                    data=data.Insert(data.IndexOf('{')+1,"\"type\":\""+type+"\",");
                }
                if(drawing!=null){
                    var result=DrawFrame(drawing,session,stream,info,data);
                    if(result.HasValue)return result.Value;
                    continue;
                }
                if(Failed(type)||type=="response.incomplete"){
                    Frame(writer,type,data);
                    return type=="response.incomplete"?RelayResult.Incomplete:RelayResult.Failed;
                }
                if(info.HasError||type=="response.completed"&&info.Status!=null&&info.Status!="completed"){
                    FailureFrame(stream);
                    return RelayResult.Failed;
                }
                if(type=="response.completed"){
                    if(!info.HasResponse||!info.HasId)return RelayResult.Lost;
                    foreach(var frame in pending)Frame(writer,frame.Key,frame.Value);
                    Frame(writer,type,data);
                    return RelayResult.Complete;
                }
                // Codex 可在收到工具完成项后立即执行。暂存这一帧和后续帧以保持序号顺序，
                // 直到真正收到完成事件。出错、取消或 EOF 时丢弃整组。
                bool tool=ToolDone(info);
                if(tool&&info.CallId!=null&&!calls.Add(info.CallId)){
                    FailureFrame(stream);
                    return RelayResult.Failed;
                }
                if(pending.Count!=0||tool){
                    if(pending.Count>=4096||data.Length>16777216-held)throw new InvalidDataException();
                    held+=data.Length;
                    pending.Add(new KeyValuePair<string,string>(type,data));
                }else Frame(writer,type,data);
            }
        }
        return RelayResult.Lost;
    }
    void Forward(NetworkStream stream,Socket socket,byte[] body,string route,string session){
        bool started=false,logged=false,settled=false;
        long first=-1,last=-1,received=-1,headersAt=-1;
        int status=0,beats=0;
        string id=Guid.NewGuid().ToString("N").Substring(0,12);
        var timer=System.Diagnostics.Stopwatch.StartNew();
        bool normal=route=="/v1/responses";
        RelayResult result=RelayResult.Lost;
        bool cancelled=false;
        using(var abort=new CancellationTokenSource())
        using(var watch=new Timer(delegate(object state){
            if(!closed&&!Disconnected(socket))return;
            try{abort.Cancel();}catch(ObjectDisposedException){}catch(AggregateException){}
        },null,50,50)){
            Action<bool> activity=delegate(bool beat){
                abort.Token.ThrowIfCancellationRequested();
                last=timer.ElapsedMilliseconds;
                if(received<0)received=last;
                if(beat){beats++;Relay(stream,": keep-alive\n\n");}
                else if(first<0)first=last;
            };
            try{
                if(chatApi&&!normal){Fail(stream,"此对话接口不支持远程压缩。请新建对话或改用 Responses。",400);return;}
                using(var post=new HttpRequestMessage(HttpMethod.Post,endpoint+(chatApi?"/chat/completions":route.Substring(3)))){
                    LabDrawing drawing=null;
                    if(normal&&MayDraw(body)){
                        try{drawing=LabDrawing.Prepare(body);}
                        catch{Fail(stream,"无法读取绘图请求，请缩小图片或新开对话。",400);return;}
                    }
                    if(drawing!=null){
                        if(chatApi){Fail(stream,"绘图需要支持绘图工具的响应接口。",400);return;}
                        body=drawing.Post;
                        if(session=="")session=drawing.Owner;
                        else drawing.Owner=session;
                        Signal(session,"正在发送绘图请求…");
                    }
                    if(chatApi){
                        try{body=ChatBridge.Request(body);}
                        catch(InvalidDataException){Fail(stream,"当前工具或附件无法转换为聊天格式，请改用响应接口。",400);return;}
                    }
                    abort.Token.ThrowIfCancellationRequested();
                    post.Content=Content(body,pack);
                    if(pack)post.Headers.TryAddWithoutValidation("X-Magpie-Trace",id);
                    post.Content.Headers.ContentType=new System.Net.Http.Headers.MediaTypeHeaderValue("application/json");
                    post.Headers.ConnectionClose=true;
                    post.Headers.ExpectContinue=false;
                    post.Headers.TryAddWithoutValidation("Cache-Control","no-cache, no-transform");
                    if(UseParts&&pack&&!chatApi&&normal){
                        post.Headers.TryAddWithoutValidation("Accept-Encoding","gzip");
                        post.Headers.TryAddWithoutValidation("X-Bench-Stream","gzip-v1");
                    }else post.Headers.TryAddWithoutValidation("Accept-Encoding","identity");
                    // 校验每一段的回执。只有下方最终 POST 可以调用模型，失败不重放。
                    if(closed||abort.IsCancellationRequested||Disconnected(socket))return;
                    Log((normal?"start response":"start compact")+" id="+id+" bytes="+body.Length+" wire="+post.Content.Headers.ContentLength);
                    logged=true;
                    if(UseParts && pack && !chatApi && post.Content.Headers.ContentLength>=PartsThreshold){
                        try{
                            UploadParts(post,body,normal,session,id,abort.Token);
                        }catch(Exception ex){
                            if(closed||abort.IsCancellationRequested||Disconnected(socket)){cancelled=true;return;}
                            var error=ex as UploadError;
                            status=error==null?0:error.Status;
                            result=RelayResult.Failed;
                            Fail(stream,UploadReason(status),status==0?502:status);
                            return;
                        }
                        if(closed||abort.IsCancellationRequested||Disconnected(socket)){cancelled=true;return;}
                    }
                    using(var response=client.SendAsync(post,HttpCompletionOption.ResponseHeadersRead,abort.Token).GetAwaiter().GetResult()){
                        status=(int)response.StatusCode;
                        headersAt=timer.ElapsedMilliseconds;
                        if(!response.IsSuccessStatusCode){
                            result=RelayResult.Failed;
                            Fail(stream,"网关 HTTP "+status+" · "+Problem(status),status);
                            return;
                        }
                        string mime=response.Content.Headers.ContentType==null?"":response.Content.Headers.ContentType.MediaType;
                        bool events=String.Equals(mime,"text/event-stream",StringComparison.OrdinalIgnoreCase);
                        if(!events&&(drawing!=null||!String.Equals(mime,"application/json",StringComparison.OrdinalIgnoreCase))){
                            result=RelayResult.Failed;
                            Fail(stream,"中转返回了无法解析的响应。",502);return;
                        }
                        using(var input=response.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
                        using(abort.Token.Register(input.Dispose)){
                            if(input.CanTimeout)input.ReadTimeout=610000;
                            abort.Token.ThrowIfCancellationRequested();
                            started=true;
                            Relay(stream,"HTTP/1.1 200 OK\r\nContent-Type: "+(chatApi||events?"text/event-stream":"application/json")+"\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n");
                            if(chatApi)result=ChatBridge.RelayWithStatus(input,stream,events,activity);
                            else if(events){
                                try{result=Responses(UseParts&&pack&&normal?new Incremental(input):input,stream,drawing,session,activity);}
                                catch(IOException){
                                    if(abort.IsCancellationRequested||Disconnected(socket))throw;
                                    result=RelayResult.Lost;
                                }
                                catch(InvalidDataException){result=RelayResult.Lost;}
                                catch(DecoderFallbackException){result=RelayResult.Lost;}
                                if(result==RelayResult.Lost&&!abort.IsCancellationRequested&&!Disconnected(socket))
                                    InterruptedFrame(stream);
                            }
                            else result=JsonReply(input,stream,activity,!normal);
                            settled=true;
                        }
                    }
                }
            }catch(DownstreamClosed){
                cancelled=true;
            }catch(Exception){
                if(!settled&&(abort.IsCancellationRequested||closed||Disconnected(socket)))cancelled=true;
                else if(!started&&result==RelayResult.Lost){
                    status=timer.Elapsed.TotalMinutes>=9.9?504:502;
                    result=RelayResult.Failed;
                    Fail(stream,"网关 HTTP "+status+" · "+Problem(status),status);
                }
            }finally{
                if(logged){
                    // 桥报告失败后 Codex 会立刻关连接。清理阶段的关流不得覆盖已确定的断流结果。
                    if(!settled&&result==RelayResult.Lost&&(abort.IsCancellationRequested||closed||Disconnected(socket)))cancelled=true;
                    string label=result==RelayResult.Complete?"complete":cancelled?"client_closed":
                        result==RelayResult.Lost?"stream_lost":"gateway_error";
                    Log("end "+label+" http="+status+" elapsed_ms="+timer.ElapsedMilliseconds+" first_ms="+first+" last_ms="+last+
                        " id="+id+" headers_ms="+headersAt+" received_ms="+received+" beats="+beats+
                        (result==RelayResult.Incomplete?" terminal=incomplete":""));
                }
            }
        }
    }
}
