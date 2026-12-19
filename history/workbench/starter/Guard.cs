using System;
using System.IO;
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
    bool stopped;
    public readonly string Token = Guid.NewGuid().ToString("N");
    public readonly string Url;
    public LabGuard(string destination,string key) {
        endpoint = destination;
        client = new HttpClient(new HttpClientHandler {AllowAutoRedirect=false,UseCookies=false});
        client.Timeout = TimeSpan.FromMinutes(10);
        client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer",key);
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
                using (TcpClient socket=listener.AcceptTcpClient()) {
                    socket.ReceiveTimeout=15000;
                    socket.SendTimeout=30000;
                    using (NetworkStream stream=socket.GetStream()) Handle(stream);
                }
            } catch (Exception) { if (closed) return; }
        }
    }
    static void Write(Stream stream,string text) {
        byte[] bytes=Encoding.UTF8.GetBytes(text);
        stream.Write(bytes,0,bytes.Length);
    }
    public event Action<string> Error;
    void Fail(Stream stream,string reason) {
        if (Error!=null) Error(reason);
        Write(stream,"HTTP/1.1 403 Forbidden\r\nConnection: close\r\nContent-Type: application/json\r\n\r\n{\"error\":{\"type\":\"invalid_request_error\",\"message\":\""+reason+". Stopped. Check connection and budget before manual restart.\"}}");
    }
    void Handle(NetworkStream stream) {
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
            Fail(stream,"Route unavailable");return;
        }
        int length=-1;
        bool authenticated=false;
        foreach (string line in headers) {
            int index=line.IndexOf(':');
            if (index<0) continue;
            string name=line.Substring(0,index).ToLowerInvariant();
            string value=line.Substring(index+1).Trim();
            if (name=="authorization") authenticated=value=="Bearer "+Token;
            if (name=="content-length") length=int.Parse(value);
        }
        if (length<1 || length>67108864) {Fail(stream,"Invalid local request size");return;}
        byte[] body=new byte[length];
        for (int offset=0;offset<length;) {
            int count=stream.Read(body,offset,length-offset);
            if (count==0) return;
            offset+=count;
        }
        if (!authenticated) {Fail(stream,"Local session mismatch");return;}
        if (stopped) {Fail(stream,"Previous request failed");return;}
        stopped=true;
        bool started=false;
        try {
            using (var post=new HttpRequestMessage(HttpMethod.Post,endpoint+request[1].Substring(3))) {
                post.Content=new ByteArrayContent(body);
                post.Content.Headers.ContentType=new System.Net.Http.Headers.MediaTypeHeaderValue("application/json");
                post.Headers.ConnectionClose=true;
                post.Headers.ExpectContinue=false;
                using (var response=client.SendAsync(post,HttpCompletionOption.ResponseHeadersRead).GetAwaiter().GetResult()) {
                    if (!response.IsSuccessStatusCode) {Fail(stream,"Gateway HTTP "+(int)response.StatusCode);return;}
                    string mime=response.Content.Headers.ContentType.MediaType;
                    bool events=mime=="text/event-stream";
                    if (!events && mime!="application/json") {Fail(stream,"Unexpected response");return;}
                    using (var input=response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()) {
                        if (input.CanTimeout) input.ReadTimeout=600000;
                        started=true;
                        Write(stream,"HTTP/1.1 200 OK\r\nContent-Type: "+mime+"\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n");
                        if (!events) {
                            input.CopyTo(stream);
                            stopped=false;
                            return;
                        }
                        using (var reader=new StreamReader(input,Encoding.UTF8)) {
                            string line;
                            bool complete=false;
                            while ((line=reader.ReadLine())!=null) {
                                if (line=="event: response.completed" || (line.StartsWith("data:") && Regex.IsMatch(line,"\"type\"\\s*:\\s*\"response.completed\""))) complete=true;
                                Write(stream,line+"\n");
                                if (complete && line.Length==0) {stopped=false;return;}
                            }
                        }
                    }
                }
            }
        } catch (Exception) { if (!started) Fail(stream,"Gateway unavailable"); }
    }
}
