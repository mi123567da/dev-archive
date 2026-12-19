using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Threading;

// Lab only, after an authenticated /models capability response. Small requests
// and arbitrary Responses/Chat endpoints retain their original single POST.
public sealed partial class LabGuard {
    internal bool UseParts;
    const int PartsThreshold=128*1024;
    const int LargestPart=256*1024;
    sealed class UploadError : Exception {
        internal readonly int Status;
        internal UploadError(int status){Status=status;}
    }
    static string UploadReason(int status){
        if(status==401||status==403||status==413||status==429)
            return Problem(status)+"本次请求尚未提交模型。";
        if(status==409)return "上传已过期或分段不完整，本次请求尚未提交模型。";
        return "分段上传中断"+(status==0?"":"（HTTP "+status+"）")+"，本次请求尚未提交模型。";
    }
    static string Number(int value){return value.ToString(CultureInfo.InvariantCulture);}
    static bool ValidAck(HttpResponseMessage response,int next){
        System.Collections.Generic.IEnumerable<string> values;
        if(!response.Headers.TryGetValues("X-Bench-Next",out values))return false;
        using(var e=values.GetEnumerator())return e.MoveNext()&&e.Current==Number(next)&&!e.MoveNext();
    }
    // A different tunnel connection may already work. On two rapid failures,
    // leave one attempt for the edge to reconnect (observed gap 9-17 seconds).
    internal static int RecoveryDelay(int attempt,long elapsedMs){
        return attempt==1?450:(int)Math.Max(750L,18000L-elapsedMs);
    }
    internal static bool Transient(int status){
        return status==502||status==503||status==504||status==520||status==522||status==524;
    }
    int SendPart(byte[] buffer,int count,string id,string uid,int offset,int size,string digest,string codec,
                 bool normal,bool retry,CancellationToken cancel){
        using(var part=new HttpRequestMessage(HttpMethod.Post,endpoint+"/bench/upload"))
        using(var limit=CancellationTokenSource.CreateLinkedTokenSource(cancel)){
            part.Content=new ByteArrayContent(buffer,0,count);
            part.Content.Headers.ContentType=new MediaTypeHeaderValue("application/octet-stream");
            part.Headers.ExpectContinue=false;
            if(retry)part.Headers.ConnectionClose=true;
            part.Headers.Add("Cache-Control","no-store, no-transform");
            part.Headers.Add("X-Magpie-Trace",id);
            part.Headers.Add("X-Bench-Upload-Id",uid);
            part.Headers.Add("X-Bench-Offset",Number(offset));
            part.Headers.Add("X-Bench-Size",Number(size));
            part.Headers.Add("X-Bench-Sha256",digest);
            part.Headers.Add("X-Bench-Codec",codec);
            part.Headers.Add("X-Bench-Route",normal?"responses":"compact");
            limit.CancelAfter(60000);
            using(var ack=client.SendAsync(part,HttpCompletionOption.ResponseHeadersRead,limit.Token).GetAwaiter().GetResult()){
                int code=(int)ack.StatusCode;
                if(code==204&&!ValidAck(ack,offset+count))throw new UploadError(502);
                if(code<400 && code!=204)throw new UploadError(502);
                return code;
            }
        }
    }
    void UploadParts(HttpRequestMessage post,byte[] raw,bool normal,string session,string id,CancellationToken cancel){
        var time=Stopwatch.StartNew();
        int size=checked((int)post.Content.Headers.ContentLength.Value);
        int recoveries=0,offset=0,step=64*1024,parts=0,last=-1;
        long failedAt=0;
        string uid=Guid.NewGuid().ToString("N");
        string codec=post.Content.Headers.ContentEncoding.Contains("gzip")?"gzip":"identity";
        string digest;
        using(var hash=SHA256.Create())digest=BitConverter.ToString(hash.ComputeHash(raw)).Replace("-","").ToLowerInvariant();
        var buffer=new byte[LargestPart];
        Signal(session,"正在上传 · 0%");
        try{
            using(var input=post.Content.ReadAsStreamAsync().GetAwaiter().GetResult()){
                while(offset<size){
                    cancel.ThrowIfCancellationRequested();
                    int count=Math.Min(step,size-offset);
                    for(int filled=0;filled<count;){
                        int n=input.Read(buffer,filled,count-filled);
                        if(n==0)throw new EndOfStreamException();
                        filled+=n;
                    }
                    long before=time.ElapsedMilliseconds;
                    // /bench/upload only stages bytes. Never retry the commit or any model POST.
                    bool retry=false,restart=false;
                    while(true){
                        int status;
                        cancel.ThrowIfCancellationRequested();
                        try{
                            status=SendPart(buffer,count,id,uid,offset,size,digest,codec,normal,retry,cancel);
                        }catch(Exception ex){
                            cancel.ThrowIfCancellationRequested();
                            if(closed||!(ex is HttpRequestException||ex is IOException||ex is OperationCanceledException))throw;
                            status=0;
                        }
                        if(status==204)break;
                        // The prior write may have arrived without its receipt. Never infer
                        // success from 409. Abandon the uncommitted id and verify a fresh upload.
                        restart=retry&&status==409&&input.CanSeek;
                        if((!restart&&status!=0&&!Transient(status))||recoveries>=2)throw new UploadError(status);
                        if(recoveries==0)failedAt=time.ElapsedMilliseconds;
                        recoveries++;
                        Log("upload_recovery id="+id+" http="+status+" attempt="+recoveries+" restart="+(restart?"1":"0"));
                        Signal(session,restart?"正在重新上传，尚未提交模型…":"正在恢复上传连接…");
                        int pause=restart?100:RecoveryDelay(recoveries,time.ElapsedMilliseconds-failedAt);
                        if(cancel.WaitHandle.WaitOne(pause))cancel.ThrowIfCancellationRequested();
                        if(restart){
                            uid=Guid.NewGuid().ToString("N");
                            input.Position=0;offset=parts=last=0;step=64*1024;
                            break;
                        }
                        retry=true;
                    }
                    if(restart)continue;
                    offset+=count;parts++;
                    // Fast links grow to 256 KiB. Slow links back off to 16 KiB.
                    long elapsed=time.ElapsedMilliseconds-before;
                    if(elapsed<1600)step=Math.Min(LargestPart,step*2);
                    else if(elapsed>5000)step=Math.Max(16*1024,step/2);
                    int percent=(int)(100L*offset/size);
                    if(percent!=last && percent<100 && percent>0){
                        Signal(session,"正在上传 · "+Number(percent)+"%");last=percent;
                    }
                }
            }
            cancel.ThrowIfCancellationRequested();
            post.Content.Dispose();
            post.Content=new ByteArrayContent(new byte[0]);
            post.Content.Headers.ContentType=new MediaTypeHeaderValue("application/json");
            post.Headers.Add("X-Bench-Commit",uid);
            Signal(session,"上传完成，等待模型返回…");
        }finally{
            Log("parts id="+id+" count="+parts+" ack="+offset+" wire="+size+" ms="+time.ElapsedMilliseconds);
        }
    }
}
