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
    void UploadParts(HttpRequestMessage post,byte[] raw,bool normal,string session,string id,CancellationToken cancel){
        var time=Stopwatch.StartNew();
        int size=checked((int)post.Content.Headers.ContentLength.Value);
        int offset=0,step=64*1024,parts=0,last=-1;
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
                    using(var part=new HttpRequestMessage(HttpMethod.Post,endpoint+"/bench/upload"))
                    using(var limit=CancellationTokenSource.CreateLinkedTokenSource(cancel)){
                        part.Content=new ByteArrayContent(buffer,0,count);
                        part.Content.Headers.ContentType=new MediaTypeHeaderValue("application/octet-stream");
                        part.Headers.ExpectContinue=false;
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
                            if(code!=204)throw new UploadError(code>=400&&code<=599?code:502);
                            if(!ValidAck(ack,offset+count))throw new UploadError(502);
                        }
                    }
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
