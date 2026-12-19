using System;
using System.IO;
using System.IO.Compression;
using System.Web.Script.Serialization;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Net.Http;
using System.Threading;
using System.Text.RegularExpressions;

public sealed class LabGuard : IDisposable {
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
        client = new HttpClient(new HttpClientHandler {AllowAutoRedirect=false,UseCookies=false,UseProxy=!new Uri(destination).IsLoopback});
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
        }catch(Exception){if(!closed)Log("end local_io_error");}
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
            case 502:return "上游服务连接中断。请先核对已执行的步骤，再继续任务。";
            case 503:return "中转或模型服务暂时不可用，请稍后再试。";
            case 504:
            case 524:return "等待上游响应超时。请先核对已执行的步骤，再继续任务。";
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
    static byte[] Pack(byte[] raw) {
        if(raw.Length<32768)return raw;
        using(var buffer=new MemoryStream()){
            using(var gzip=new GZipStream(buffer,CompressionLevel.Fastest,true))
                gzip.Write(raw,0,raw.Length);
            return buffer.Length < raw.Length*0.9 ? buffer.ToArray() : raw;
        }
    }
    // After the entire POST is read, this connection carries one response only.
    // Codex closes its local HTTP stream when steering. Abort the matching upstream
    // request, never replay it. Each task owns its stream and its failure status.
    static bool Disconnected(Socket socket) {
        try { return socket.Poll(0,SelectMode.SelectRead) && socket.Available==0; }
        catch (SocketException) { return true; }
        catch (ObjectDisposedException) { return true; }
    }
    sealed class DownstreamClosed : IOException {}
    static void Relay(Stream stream,string text) {
        try { Write(stream,text); }
        catch (IOException) { throw new DownstreamClosed(); }
    }
    void Handle(NetworkStream stream,Socket socket) {
        var buffer=new StringBuilder();
        while (buffer.Length<32768) {
            int value=stream.ReadByte();
            if (value<0) return;
            buffer.Append((char)value);
            if (value==10 && buffer.Length>=4 && buffer.ToString(buffer.Length-4,4)=="\r\n\r\n") break;
        }
        string[] headers=buffer.ToString().Split(new[]{"\r\n"},StringSplitOptions.None);
        string[] request=headers[0].Split(' ');
        if (request.Length!=3 || request[0]!="POST" || (request[1]!="/v1/responses" && request[1]!="/v1/responses/compact")) {
            Fail(stream,"Route unavailable",403);return;
        }
        int length=-1;
        string session="";
        bool authenticated=false;
        foreach (string line in headers) {
            int index=line.IndexOf(':');
            if (index<0) continue;
            string name=line.Substring(0,index).ToLowerInvariant();
            string value=line.Substring(index+1).Trim();
            if (name=="authorization") authenticated=value=="Bearer "+Token;
            if (name=="content-length") length=int.Parse(value);
            if (name=="session_id"||name=="session-id"||name=="thread-id"||name=="thread_id"||name=="x-codex-thread-id"){
                Guid guid;
                if(Guid.TryParse(value,out guid))session=guid.ToString("D");
            }
        }
        if (length<1 || length>67108864) {Fail(stream,"Invalid local request size");return;}
        if (!authenticated) {Fail(stream,"Local session mismatch",401);return;}
        byte[] body=new byte[length];
        for (int offset=0;offset<length;) {
            int count=stream.Read(body,offset,length-offset);
            if (count==0) return;
            offset+=count;
        }
        if(!closed&&!Disconnected(socket))Forward(stream,socket,body,request[1],session);
    }
    void Forward(NetworkStream stream,Socket socket,byte[] body,string route,string session){
        bool stopped=true;
        bool started=false, failure=false, success=false;
        long first=-1,last=-1;
        int status=0,beats=0,wire=body.Length;
        long received=-1,headersAt=-1;
        string id=Guid.NewGuid().ToString("N").Substring(0,12);
        var timer=System.Diagnostics.Stopwatch.StartNew();
        bool steering= route=="/v1/responses";
        if (steering && Disconnected(socket)) { stopped=false;return; }
        using (var abort=new CancellationTokenSource())
        using (var watch=new Timer(delegate(object state) {
            if (!steering || !Disconnected(socket)) return;
            try { abort.Cancel(); } catch (ObjectDisposedException) {} catch (AggregateException) {}
        },null,steering?50:Timeout.Infinite,50)) {
            try {
                if(chatApi&&!steering){failure=true;Fail(stream,"此对话接口不支持远程压缩。请新建对话或改用 Responses。",400);return;}
                using (var post=new HttpRequestMessage(HttpMethod.Post,endpoint+(chatApi?"/chat/completions":route.Substring(3)))) {
                    LabDrawing drawing=null;
                    if(steering){
                        try{drawing=LabDrawing.Prepare(body);}
                        catch{failure=true;Fail(stream,"无法读取绘图请求，请缩小图片或新开对话。",400);return;}
                    }
                    if(drawing!=null){
                        body=drawing.Post;
                        if(session=="")session=drawing.Owner;
                        Signal(session,"正在发送绘图请求…");
                    }
                    if(chatApi){
                        if(drawing!=null){failure=true;Fail(stream,"绘图需要支持 image_generation 的 Responses 接口。",400);return;}
                        try{body=ChatBridge.Request(body);}catch(Exception){failure=true;Fail(stream,"当前工具或附件无法转换为 Chat Completions。请改用 Responses。",400);return;}
                    }
                    byte[] payload=pack?Pack(body):body;
                    wire=payload.Length;
                    post.Content=new ByteArrayContent(payload);
                    if(!Object.ReferenceEquals(payload,body))post.Content.Headers.ContentEncoding.Add("gzip");
                    if(pack)post.Headers.TryAddWithoutValidation("X-Magpie-Trace",id);
                    post.Content.Headers.ContentType=new System.Net.Http.Headers.MediaTypeHeaderValue("application/json");
                    post.Headers.ConnectionClose=true;
                    post.Headers.ExpectContinue=false;
                    post.Headers.TryAddWithoutValidation("Cache-Control","no-cache, no-transform");
                    post.Headers.TryAddWithoutValidation("Accept-Encoding","identity");
                    Log((steering?"start response":"start compact")+" id="+id+" bytes="+body.Length+" wire="+wire);
                    using (var response=client.SendAsync(post,HttpCompletionOption.ResponseHeadersRead,abort.Token).GetAwaiter().GetResult()) {
                        status=(int)response.StatusCode;headersAt=timer.ElapsedMilliseconds;
                        if (!response.IsSuccessStatusCode) {
                            failure=true;
                            Fail(stream,"Gateway HTTP "+status+" · "+Problem(status),status);
                            return;
                        }
                        string mime=response.Content.Headers.ContentType==null?"":response.Content.Headers.ContentType.MediaType;
                        bool events=mime=="text/event-stream";
                        if (!events && (drawing!=null||mime!="application/json")) {
                            failure=true; Fail(stream,"中转返回了无法解析的响应。",502);return;
                        }
                        using (var input=response.Content.ReadAsStreamAsync().GetAwaiter().GetResult())
                        using (abort.Token.Register(input.Dispose)) {
                            if (input.CanTimeout) input.ReadTimeout=610000;
                            started=true;
                            Relay(stream,"HTTP/1.1 200 OK\r\nContent-Type: "+(chatApi?"text/event-stream":mime)+"\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n");
                            if(chatApi){
                                ChatBridge.Relay(input,stream,events);
                                success=true;stopped=false;return;
                            }
                            if (!events) {
                                input.CopyTo(stream);success=true;
                                stopped=false;
                                return;
                            }
                            using (var reader=new StreamReader(input,Encoding.UTF8)) {
                                string line;
                                bool complete=false;
                                while ((line=reader.ReadLine())!=null) {
                                    if(received<0)received=timer.ElapsedMilliseconds;
                                    if(line.StartsWith(":"))beats++;
                                    else if(line.Length!=0 && first<0)first=timer.ElapsedMilliseconds;
                                    last=timer.ElapsedMilliseconds;
                                    bool data=line.StartsWith("data:");
                                    if(drawing!=null){
                                        if(line.StartsWith(":"))Relay(stream,": keep-alive\n\n");
                                        if(!data||line.Length<=5)continue;
                                        bool ended;
                                        string output=drawing.Consume(line.Substring(5).Trim(),out ended);
                                        if(drawing.Stage!="")Signal(session,drawing.Stage);
                                        if(output.Length>0)Relay(stream,output);
                                        if(ended){
                                            success=drawing.Saved;stopped=failure=!success;
                                            return;
                                        }
                                        continue;
                                    }
                                    if (line=="event: response.failed" || line=="event: error" || line=="event: response.incomplete" ||
                                        (data && Regex.IsMatch(line,"\"type\"\\s*:\\s*\"(response\\.failed|response\\.incomplete|error)\""))) failure=true;
                                    if (line=="event: response.completed" || (data && Regex.IsMatch(line,"\"type\"\\s*:\\s*\"response\\.completed\""))) complete=true;
                                    Relay(stream,line+"\n");
                                    if (complete && line.Length==0) { stopped=failure;success=!failure;return; }
                                }
                            }
                        }
                    }
                }
            } catch (DownstreamClosed) {
                if (steering && !failure) stopped=false;
            } catch (Exception) {
                if (!failure && steering && (abort.IsCancellationRequested || Disconnected(socket))) stopped=false;
                else if (!started && !failure) {
                    status=timer.Elapsed.TotalMinutes>=9.9?504:502;
                    failure=true;Fail(stream,"Gateway HTTP "+status+" · "+Problem(status),status);
                }
            } finally {
                if (abort.IsCancellationRequested && !failure) stopped=false;
                string result=success?"complete":stopped?(failure?"gateway_error":"stream_lost"):"client_closed";
                Log("end "+result+" http="+status+" elapsed_ms="+timer.ElapsedMilliseconds+" first_ms="+first+" last_ms="+last+" id="+id+" headers_ms="+headersAt+" received_ms="+received+" beats="+beats);
            }
        }
    }
}
