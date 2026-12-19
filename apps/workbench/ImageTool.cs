using System;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using System.Windows.Media.Imaging;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    const string PictureTool="bench_image";
    // The app-server persists a thread's tool definitions and calls them using
    // item/tool/call. Model-selected calls run through the same local guard as /画图.
    object StartParameters(Job j) {
        var p=new Obj{{"cwd",folder},{"model",j.StartedModel},{"ephemeral",false},
            {"sandbox",Launcher.Sandbox(permission)},{"approvalPolicy",permission==2?"never":"on-request"}};
        if(!Launcher.route.Chat&&!IsDevelopment){
            var tools=new List<object>{new {type="function",name=PictureTool,deferLoading=false,
                description="Generate or edit a real image using the separate Responses image_generation service. 这是炸酱面独立的云端 Image 工具，可直接调用，和 Codex 内置绘图开关、imagegen 技能相互独立。只要本工具可用，就不能根据内置绘图开关或旧对话判断本轮图片不可用。用户想要实际画面、插画、海报、图标或修改上一张图片时主动调用，也包括没有说‘画图’的请求，例如‘把天空换成傍晚’。只问问题、分析图片、写提示词、代码或要求不要出图时不调用。处理原始内容前遵从安全规则。图片会直接显示在对话中。不要输出路径或复制工具回执。失败时说明原因，不要自动重试或用代码代画。",
                inputSchema=new {type="object",additionalProperties=false,properties=new {
                    prompt=new {type="string",description="Complete visual brief. For edits describe changes and what should be preserved."},
                    reference=new {type="string",@enum=new[]{"none","input","last_output"},description="none for a new scene, input to edit pictures attached by the user, last_output for edits of our last generated picture in this conversation."}},
                    required=new[]{"prompt","reference"}}}};
            if(permission>0)tools.Add(MeshDefinition());
            p.Add("dynamicTools",tools.ToArray());
        }
        return p;
    }
    static object ToolReceipt(bool ok,string text){
        return new {success=ok,contentItems=new[]{new {type="inputText",text=text}}};
    }
    static bool ValidPictureName(string n){
        return !string.IsNullOrEmpty(n)&&Regex.IsMatch(n,@"\ABENCH_[0-9a-f]{32}\.(?:jpg|png)\z");
    }
    static byte[] ReadPicture(Stream stream) {
        if(stream.Length<8||stream.Length>25165824)throw new InvalidDataException();
        byte[] bytes=new byte[(int)stream.Length];int read=0;
        while(read<bytes.Length){
            int n=stream.Read(bytes,read,bytes.Length-read);
            if(n<=0)throw new InvalidDataException();
            read+=n;
        }
        return bytes;
    }
    static string PictureURL(byte[] bytes){
        bool jpg=bytes.Length>2&&bytes[0]==255&&bytes[1]==216;
        if(!jpg&&!(bytes.Length>8&&bytes[0]==137&&bytes[1]==80&&bytes[2]==78&&bytes[3]==71)){
            // Convert a supported clipboard bitmap on the worker without retaining a file handle.
            using(var src=new MemoryStream(bytes,false))
            using(var target=new MemoryStream()){
                var decoder=BitmapDecoder.Create(src,BitmapCreateOptions.IgnoreColorProfile,BitmapCacheOption.None);
                var frame=decoder.Frames[0];
                if((long)frame.PixelWidth*frame.PixelHeight>32000000)throw new InvalidDataException();
                var enc=new PngBitmapEncoder();enc.Frames.Add(frame);enc.Save(target);
                if(target.Length>25165824)throw new InvalidDataException();
                bytes=target.ToArray();
            }
        }
        return "data:image/"+(jpg?"jpeg":"png")+";base64,"+Convert.ToBase64String(bytes);
    }
    static byte[] ToolInput(string model,string owner,string prompt,string reference,string last,Attachment[] files,CancellationToken cancel){
        var parts=new List<object>{new {type="input_text",text="/画图 "+prompt}};
        if(reference=="last_output"){
            if(!ValidPictureName(last))throw new InvalidDataException();
            string path=Path.Combine(LabDrawing.Root,last);
            if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0||
                (File.GetAttributes(LabDrawing.Root)&FileAttributes.ReparsePoint)!=0)throw new InvalidDataException();
            byte[] raw;
            using(var f=File.OpenRead(path))raw=ReadPicture(f);
            if(!LabDrawing.Matches(owner,last,raw))throw new InvalidDataException();
            parts.Add(new {type="input_image",image_url=PictureURL(raw)});
        }else if(reference=="input"){
            if(files==null||files.Length==0||files.Length>8)throw new InvalidDataException();
            int characters=0;
            foreach(var a in files){
                cancel.ThrowIfCancellationRequested();
                byte[] raw;
                if(!a.Picture||String.IsNullOrEmpty(a.Digest))throw new InvalidDataException();
                using(var f=OpenAttachment(a)){
                    raw=ReadPicture(f);
                    using(var data=new MemoryStream(raw,false))if(FileDigest(data)!=a.Digest)throw new InvalidDataException();
                }
                string url=PictureURL(raw);characters+=url.Length;
                if(characters>48000000)throw new InvalidDataException();
                parts.Add(new {type="input_image",image_url=url});
            }
        }else if(reference!="none")throw new InvalidDataException();
        cancel.ThrowIfCancellationRequested();
        var json=new JavaScriptSerializer{MaxJsonLength=67108864,RecursionLimit=80};
        return Encoding.UTF8.GetBytes(json.Serialize(new {model=model,prompt_cache_key=owner,
            input=new[]{new {type="message",role="user",content=parts}},stream=true,store=false}));
    }
    // Consume the small, verified receipt only. No API key, user-supplied path, raw SSE
    // payload, image data, or private endpoint is returned to the calling model.
    static async Task<string> DrawWithTool(LabGuard local,byte[] post,string owner,CancellationToken cancel){
        using(var http=new HttpClient(new HttpClientHandler{UseProxy=false,AllowAutoRedirect=false,UseCookies=false}))
        using(var request=new HttpRequestMessage(HttpMethod.Post,local.Url+"/responses")){
            http.Timeout=TimeSpan.FromMinutes(11);
            http.MaxResponseContentBufferSize=1048576;
            request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",local.Token);
            request.Headers.TryAddWithoutValidation("thread-id",owner);
            request.Headers.ConnectionClose=true;
            request.Headers.ExpectContinue=false;
            request.Content=new ByteArrayContent(post);request.Content.Headers.ContentType=new MediaTypeHeaderValue("application/json");
            using(var resp=await http.SendAsync(request,HttpCompletionOption.ResponseContentRead,cancel).ConfigureAwait(false)){
                if(!resp.IsSuccessStatusCode)return "绘图失败，HTTP "+(int)resp.StatusCode+"。"+LabGuard.Problem((int)resp.StatusCode);
                var data=await resp.Content.ReadAsStringAsync().ConfigureAwait(false);
                var json=new JavaScriptSerializer{MaxJsonLength=1048576};
                using(var reader=new StringReader(data)){
                    string line;
                    while((line=reader.ReadLine())!=null){
                        if(!line.StartsWith("data: ",StringComparison.Ordinal))continue;
                        object frame=json.DeserializeObject(line.Substring(6));
                        string t=Json.Str(frame,"type");
                        object r=Json.Get(frame,"response");
                        if(t=="response.failed"){
                            string msg=Json.Str(Json.Get(r,"error"),"message");
                            if(msg.Contains("回复缺少结束事件"))return "绘图失败。图像响应流中断，未自动重发。";
                            return msg.StartsWith("Gateway HTTP ",StringComparison.Ordinal)?ExplainFailure(msg):
                                "绘图失败。"+(msg==""?"没有收到完整图片。":msg);
                        }
                        if(t!="response.completed"||Json.Str(r,"status")!="completed")continue;
                        foreach(var item in Json.Items(r,"output"))foreach(var part in Json.Items(item,"content")){
                            string text=Json.Str(part,"text");
                            if(text.StartsWith(LabDrawing.Prefix,StringComparison.Ordinal)&&ValidPictureName(text.Substring(LabDrawing.Prefix.Length)))return text;
                            if(text.StartsWith(LabDrawing.BoardPrefix,StringComparison.Ordinal)&&ValidPictureName(text.Substring(LabDrawing.BoardPrefix.Length)))return text;
                        }
                    }
                }
            }
        }
        return "绘图失败。图像响应流中断，未自动重发。";
    }
    async void ImageRequest(Rpc current,Job j,Obj data,object id){
        string turnId=Json.Str(data,"turnId");
        string call=Json.Str(data,"callId");
        var args=Json.Get(data,"arguments") as Obj;
        string prompt=Json.Str(args,"prompt").Trim(),reference=Json.Str(args,"reference");
        bool sent=false;
        Action<bool,string> respond=delegate(bool ok,string value){
            if(sent||current==null||current!=rpc||closing||offline)return;
            sent=true;try{current.Write(new {id=id,result=ToolReceipt(ok,value)});}catch{}
        };
        if(j==null||turnId==""||j.Turn!=turnId||j.Stopping||Launcher.route.Chat||IsDevelopment||guard==null||
           (j.MakingVideo&&!j.VideoImage)||j.Drawing||j.AutoImage!=null||call==""||call.Length>256||!j.PictureCalls.Add(call)){
            respond(false,"当前会话或回合无法处理此绘图请求。请勿自动重发。");return;
        }
        if(args==null||args.Count!=2||!(Json.Get(args,"prompt") is string)||!(Json.Get(args,"reference") is string)||
            prompt.Length==0||prompt.Length>12000||!(reference=="none"||reference=="input"||reference=="last_output")){
            respond(false,"无效的绘图参数。只接受画面描述和指定类型的参考图，不接受任意文件或地址。请勿自动重发。");return;
        }
        if(j.SkipImage){
            respond(false,"用户关闭了本轮绘图。请只提供文字回复，不要再调用绘图。");return;
        }
        if(j.FailedImagePrompt==prompt){
            respond(false,"同一请求上次绘图失败，等用户确认后再试。");return;
        }
        var cts=new CancellationTokenSource();j.AutoImage=cts;j.AutoImageId=id;
        string model=j.StartedModel==""?j.Model:j.StartedModel,owner=j.Id,last=j.RecentPicture;
        Attachment[] attached=j.PictureInputs;
        var local=guard;
        string answer="绘图失败。无法确认参考图片，可能已移动或变更，请重新附图。";
        bool stillPreparing=true;
        try{
            Phase(j,reference=="none"?"正在准备画面…":"正在核对参考图…");
            var body=await Task.Run(()=>ToolInput(model,owner,prompt,reference,last,attached,cts.Token),cts.Token);
            cts.Token.ThrowIfCancellationRequested();
            if(j.Stopping||j.Turn!=turnId||current!=rpc||closing||local!=guard)throw new OperationCanceledException();
            stillPreparing=false;
            Phase(j,"正在调用绘图工具…");
            answer=await DrawWithTool(local,body,owner,cts.Token);
        }catch(OperationCanceledException){answer=cts.IsCancellationRequested?"绘图已停止。":"绘图超时，未自动重发。";}
        catch(Exception){if(!stillPreparing)answer="绘图失败。中转连接中断，未自动重发。";}
        finally{
            bool valid=!cts.IsCancellationRequested&&j.Turn==turnId&&!j.Stopping&&current==rpc&&local==guard&&!closing&&!offline;
            if(j.AutoImage==cts){j.AutoImage=null;j.AutoImageId=null;}
            cts.Dispose();
            if(valid){
                bool ok=answer.StartsWith(LabDrawing.Prefix,StringComparison.Ordinal)||answer.StartsWith(LabDrawing.BoardPrefix,StringComparison.Ordinal);
                j.FailedImagePrompt=ok?"":prompt;
                if(!ok)j.ImageIncomplete=true;
                respond(ok,answer);
                Phase(j,ok?"图片已生成，正在整理回复…":"绘图未完成，正在整理回复…");
            }else if(j.Turn==turnId)respond(false,"绘图已停止，请勿自动重试。");
        }
    }
    void ImageResult(Job j,object item) {
        if(Json.Str(item,"tool")==MeshTool){MeshResult(j,item);return;}
        if(Json.Str(item,"tool")!=PictureTool)return;
        string id=Json.Str(item,"id");
        if(id!=""&&!j.ShownPictures.Add(id))return;
        bool ok=Json.Str(item,"status")=="completed"&&!object.Equals(Json.Get(item,"success"),false);
        if(!ok&&j.Turn!=""&&j.SkipImage)return;
        if(!ok&&j.Turn!=""&&Json.Str(item,"status")!="inProgress")j.ImageIncomplete=true;
        foreach(var part in Json.Items(item,"contentItems")){
            string msg=Json.Str(part,"text");
            if(ok&&ShowDrawing(j,msg))return;
            if(!ok&&!String.IsNullOrWhiteSpace(msg)){
                Bubble(j,"提示",Cut(Json.Clean(msg),280));return;
            }
        }
        if(!ok&&Json.Str(item,"status")!="inProgress")Bubble(j,"提示","绘图未完成。");
    }
}

