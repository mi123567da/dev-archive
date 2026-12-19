using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Threading.Tasks;
using Obj=System.Collections.Generic.Dictionary<string,object>;

// A drawing is one isolated Responses request. The normal agent and its other
// tools never receive the binary output or handle a failed drawing as a task.
internal sealed class LabDrawing {
    internal const string BoardPrefix="已生成分镜图 · ";
    bool board;
    internal const string Prefix="已生成图片 · ";
    internal static string Root {get{return Path.Combine(Launcher.state,"生成图片");}}
    readonly JavaScriptSerializer json=new JavaScriptSerializer{MaxJsonLength=67108864,RecursionLimit=190};
    readonly string id=Guid.NewGuid().ToString("N");
    string path,problem,format;
    byte[] original;
    internal bool Ready {get{return original!=null||Saved;}}
    internal byte[] Post;
    internal string Owner="",Stage="";
    internal bool Saved {get{return path!=null;}}
    internal static LabDrawing Prepare(byte[] bytes){
        string body=Encoding.UTF8.GetString(bytes);
        if(!body.Contains("/画图")&&body.IndexOf(@"\u753b\u56fe",StringComparison.OrdinalIgnoreCase)<0)return null;
        var d=new LabDrawing();
        object src=d.json.DeserializeObject(body);
        Guid owner;
        if(Guid.TryParse(Json.Str(src,"prompt_cache_key"),out owner))d.Owner=owner.ToString("D");
        var last=Json.Items(src,"input").LastOrDefault(x=>Json.Str(x,"type")!="additional_tools");
        if(Json.Str(last,"role")!="user"||Json.Str(last,"type")!="message")return null;
        var parts=Json.Items(last,"content");
        string text=parts.Where(x=>Json.Str(x,"type")=="input_text").Select(x=>Json.Str(x,"text").Trim()).FirstOrDefault(x=>x.StartsWith("/画图 ",StringComparison.Ordinal))??"";
        if(!text.StartsWith("/画图 ",StringComparison.Ordinal))return null;
        string brief=text.Substring(4).Trim();
        d.board=Film.Storyboard(brief);
        var content=new List<object>{new {type="input_text",text=brief}};
        foreach(var part in parts.Where(x=>Json.Str(x,"type")=="input_image")){
            var url=Json.Str(part,"image_url");
            if(!url.StartsWith("data:image/",StringComparison.OrdinalIgnoreCase))throw new InvalidDataException();
            content.Add(new{type="input_image",image_url=url});
        }
        d.Post=Encoding.UTF8.GetBytes(d.json.Serialize(new {
            model=Json.Str(src,"model"),instructions=d.board?Film.StoryInstruction:"Use the image_generation tool once to create the requested image. Return the generated image. Do not write code or use external tools.",
            input=new[]{new {type="message",role="user",content=content}},tools=new[]{new {type="image_generation"}},
            tool_choice="auto",stream=true,store=false
        }));
        return d;
    }
    // Validate and cache only the completed file. Never open an arbitrary path
    // or URL from the model output. The transcript stores a short local receipt.
    void Capture(object item){
        if(Ready||problem!=null||Json.Str(item,"type")!="image_generation_call")return;
        string data=Json.Str(item,"result");
        if(data==""||Json.Str(item,"status")!="completed")return;
        try{
            if(data.Length>33554432)throw new InvalidDataException();
            byte[] raw=Convert.FromBase64String(data);
            string ext;
            using(var stream=new MemoryStream(raw,false)){
                var decoder=BitmapDecoder.Create(stream,BitmapCreateOptions.IgnoreColorProfile,BitmapCacheOption.None);
                ext=decoder is PngBitmapDecoder?".png":decoder is JpegBitmapDecoder?".jpg":"";
                var frame=decoder.Frames[0];
                if(ext==""||frame.PixelWidth<1||frame.PixelHeight<1||frame.PixelWidth>8192||frame.PixelHeight>8192||
                    (long)frame.PixelWidth*frame.PixelHeight>32000000)throw new InvalidDataException();
                frame.CopyPixels(new Int32Rect(0,0,1,1),new byte[32],32,0);
            }
            RasterCheck.Validate(raw);
            original=raw;format=ext;
        }catch(Exception){problem="图片数据不完整、过大或格式不支持，未保存。";}
    }
    // A completed image item can still be followed by a failed model response.
    // Do not create even a temporary file until the stream confirms success.
    // Bind an output reference to the exact bytes and the Codex conversation.
    // A generated text path, an edited file or another thread is not an input.
    static string Stamped(string key,string thread,byte[] data){
        byte[] prefix=Encoding.UTF8.GetBytes(thread+"|"+key+"|");
        using(var sha=System.Security.Cryptography.SHA256.Create()){
            sha.TransformBlock(prefix,0,prefix.Length,prefix,0);
            sha.TransformBlock(data,0,data.Length,data,0);
            sha.TransformFinalBlock(new byte[0],0,0);
            return key+BitConverter.ToString(sha.Hash).Replace("-","").ToLowerInvariant().Substring(0,32-key.Length);
        }
    }
    internal static bool Matches(string owner,string name,byte[] raw){
        Guid guid;
        if(!Guid.TryParse(owner,out guid)||!Regex.IsMatch(name,@"\ABENCH_[0-9a-f]{32}\.(?:png|jpg)\z"))return false;
        return name.Substring(4,32)==Stamped(name.Substring(4,10),guid.ToString("D"),raw);
    }
    void Publish(){
        if(original==null||Saved)return;
        try{
            Directory.CreateDirectory(Root);
            string safe=Owner==""?id:Stamped(id.Substring(0,10),Owner,original);
            string file=Path.Combine(Root,"BENCH_"+safe+format),tmp=file+".part";
            bool ours=false;
            try{
                using(var output=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                    ours=true;output.Write(original,0,original.Length);
                }
                File.Move(tmp,file);ours=false;path=file;
            }finally{if(ours)try{File.Delete(tmp);}catch{}}
        }catch(UnauthorizedAccessException){problem="图片目录不可写，请检查当前账户的权限。";}
        catch(IOException){problem="图片保存失败，请检查磁盘空间和文件夹权限。";}
        finally{original=null;}
    }
    string Event(string type,object values){
        return "event: "+type+"\ndata: "+json.Serialize(values)+"\n\n";
    }
    internal string Consume(string data,out bool ended){
        ended=false;
        if(data=="[DONE]")data="{\"type\":\"response.completed\"}";
        object a=json.DeserializeObject(data);
        string tag=Json.Str(a,"type");
        Stage="";
        if(tag=="response.created")Stage=board?"Image 已接收分镜请求…":"绘图请求已接收，等待生成…";
        if(tag=="response.image_generation_call.in_progress")Stage="绘图工具已启动…";
        if(tag=="response.image_generation_call.generating")Stage=board?"Image 正在生成分镜构图…":"正在生成图片…";
        if(tag=="response.image_generation_call.partial_image")Stage="已收到预览数据，等待原图…";
        if(tag=="response.image_generation_call.completed")Stage="正在接收原图…";
        object response=Json.Get(a,"response");
        if(tag=="response.output_item.done"){Capture(Json.Get(a,"item"));if(Ready)Stage="已收到原图，正在确认结果…";}
        if(tag=="response.created")return Event(tag,new{type=tag,response=new{id="resp_"+id,status="in_progress",output=new object[0]}});
        if(tag!="response.completed"&&tag!="response.failed"&&tag!="response.incomplete"&&tag!="error")return "";
        ended=true;
        if(tag=="response.completed"&&Json.Get(a,"error")==null&&Json.Get(response,"error")==null&&
           (Json.Str(response,"status")==""||Json.Str(response,"status")=="completed")){
            foreach(var item in Json.Items(response,"output"))Capture(item);
            Publish();
        }else original=null;
        if(!Saved){
            var err=Json.Get(response,"error")??Json.Get(a,"error");
            var reason=Json.Str(err,"code")+" "+Json.Str(err,"message");
            string http=Regex.Match(reason,@"\b[45]\d\d\b").Value;
            string desc=problem??(http!=""?"Gateway HTTP "+http:Regex.IsMatch(reason,"safety|policy|moderation",RegexOptions.IgnoreCase)?"当前绘图请求未通过内容审核。":"中转没有返回完整图片，请检查所选模型的绘图权限或调整描述。");
            return Event("response.failed",new{type="response.failed",response=new{id="resp_"+id,status="failed",error=new{code="image_generation_failed",message=desc}}});
        }
        string msg="msg_"+id;
        var result=new {type="message",role="assistant",id=msg,status="completed",content=new[]{new {type="output_text",text=(board?BoardPrefix:Prefix)+Path.GetFileName(path),annotations=new object[0]}}};
        return Event("response.output_item.added",new{type="response.output_item.added",output_index=0,item=new {type="message",role="assistant",id=msg,status="in_progress",content=new object[0]}})
            +Event("response.output_item.done",new{type="response.output_item.done",output_index=0,item=result})
            +Event("response.completed",new{type="response.completed",response=new{id="resp_"+id,status="completed",output=new[]{result},usage=Json.Get(response,"usage")}});
    }
}

public sealed partial class Shell {
    static readonly Regex VisualRequest=new Regex(
        @"^(?:(?:麻烦|请|可以|能不能|能否|帮忙|帮我|给我|为我|你|我想要|我需要|直接|再|试着|(?:用|使用|调用)\s*(?:image(?:gen)?|生图工具|绘图工具|图片工具|AI)\s*来?)[\s，,]*)*(?:画(?:一下|一张|一幅|一个|个|一只|一碗|一份|一副|张|幅|出|只|一条|条|一朵|朵|一棵|棵|一座|座|一匹|一艘|一辆|辆|一片|一颗|颗|一枚|一杯)|(?:画图|生图|绘图)(?:[，,。！!？?：:\s]|$)|(?:创作|创造|生成|绘制|制作|设计|做|画|出|整|来|渲染|想要|要)(?:出|一下|一张|一幅|一个|张|个|幅|一副|一组|一份|一款)?[^，,。；;！？!?\r\n]{0,180}?(?:图像|图片|图标|插画|照片|壁纸|海报|头像|封面|漫画|油画|水彩画|国画|山水画|效果图|场景图|风景图|logo|图(?:$|[，。,！!？?：:；;\s]))|(?:draw|make|create|generate|paint)\s+(?:me\s+)?(?:an?\s+)?(?:picture|illustration|image|portrait|photo|logo|poster|painting)\b)",
        RegexOptions.IgnoreCase|RegexOptions.CultureInvariant,TimeSpan.FromMilliseconds(80));
    static string DrawText(string text){
        if(String.IsNullOrWhiteSpace(text))return text;
        string request=text.Trim();
        if(Film.Storyboard(request))return "/画图 "+Film.Description(request);
        if(Film.Command(request)==Film.Kind.Picture)return "/画图 "+Film.Description(request);
        if(request[0]=='/'||Film.NoAutoImage(request)||Film.MixedRequest(request))return text;
        // A photo may be the reference for a physical object. Never replace
        // a requested geometry file with an illustration of that object.
        if(Regex.IsMatch(request,@"(?i)(?<![a-z0-9])(?:STL|OBJ|GLB|GLTF|STEP|3MF|FBX|BLEND)(?![a-z0-9])|建模|三维打印|3D\s*打印|(?:三维|3D|可旋转|可打印)(?:的)?(?:实体|几何)?模型(?!的?(?:效果图|渲染图|图片|海报))"))return text;
        string test=Regex.Replace(request.Substring(0,Math.Min(request.Length,520)),@"(?:不要|别|不需要|不用|禁止|无需|拒绝|不要用|不能用|不用写|不使用|不许用)\s*(?:使用|用|生成|写|输出|提供|返回)?\s*(?:(?:svg|python|html|mermaid)(?:\s*代码)?|代码|矢量图|程序(?!员)|脚本|向量图)", "",RegexOptions.IgnoreCase);
        // Questions and software requests should never spend an image request.
        if(Regex.IsMatch(test,@"为什么|为啥|是什么原因|什么原因|失败了?吗|是怎么回事|什么情况|(?:图片|图像|照片|生图|画图|绘图|生成图|出图)(?:一直|总是|时|后|经常|怎么|的)?(?:出错|超时|失败|报错|没反应|不显示|卡住|打不开|不可用|不能用|用不了|有问题)|(?:图片|图像|照片|画图|绘图|生图).{0,16}(?:工具|应用|系统|软件|编辑器|助手|小程序|代码|模块|按钮|模型|功能|项目|脚本|费用|收费|多少钱|价格|额度|原理|的原因)|\b(?:why|fails?|broken|error|tool|editor|app|tutorial|API|troubleshoot|debug)\b",RegexOptions.IgnoreCase))return text;
        // A picture can be the input to an analysis or a feature of another deliverable.
        if(Regex.IsMatch(test,@"网站|页面|插件|组件|接口|源码|编程|程序(?!员)|算法|上传(?!的)|下载图片|图片管理|图片预览|图片展示|图片搜索|图片查看|图片库|图床|演示文稿|文档|论文|识别|提取|解读|解析|分析|检查|描述(?:这|一下|图片|图像|附件)|(?:图片|图像|照片|附件)的?(?:文字|内容|摘要|描述|说明|总结|解说|标题|信息)|OCR|\b(?:code|script|website|webpage|report|upload|javascript|css)\b",RegexOptions.IgnoreCase))return text;
        if(Regex.IsMatch(test,@"一篇|一份报告|文案|说明文|报告|幻灯片|PPT|Word文档|网页|图片编辑器|软件|思维导图|流程图|架构图|时序图|拓扑图|关系图|甘特图|分布图|原理图|电路图|数据图|UML|折线图|统计图|散点图|柱状图|饼图|曲线图|表格|图表|代码|函数|坐标系|教程|怎么|如何|mermaid|python|svg|html|提示词|脚本|生成器|识别图片|图片上传|图片压缩|图片处理|图片下载|画图功能|绘图功能|图片转|图片的程序|图片的工具|图像处理|不要(?:画图|生成|绘图)|生图工具的",RegexOptions.IgnoreCase))return text;
        if(Film.WantsImage(test))return "/画图 "+text;
        try{if(VisualRequest.IsMatch(test))return "/画图 "+text;}catch(RegexMatchTimeoutException){}
        return text;
    }
    string DrawingPrompt(string text){
        if(Film.Command(text)==Film.Kind.Picture)return DrawText(text);
        if(visible.ManualChat||turn!=""||Video(text)||Motion(text))return text;
        return DrawText(text);
    }
    void CancelDrawing(){
        visible.ManualChat=true;
        string s=Input.Text.TrimStart();
        if(Film.Command(s)!=Film.Kind.Chat)Draft(Film.Description(s));
        State();Input.Focus();
    }
    void ToggleDraw(){
        if(DrawingPrompt(Input.Text.Trim()).StartsWith("/画图",StringComparison.Ordinal)){CancelDrawing();return;}
        visible.ManualChat=false;
        Draft("/画图 "+Film.Description(Input.Text));
    }
    static BitmapImage LoadDrawing(string path,int width){
        var info=new FileInfo(path);
        if(!info.Exists||info.Length>25165824||(info.Attributes&FileAttributes.ReparsePoint)!=0)throw new FileNotFoundException();
        var bmp=new BitmapImage();
        using(var stream=File.OpenRead(path)){
            bmp.BeginInit();bmp.CacheOption=BitmapCacheOption.OnLoad;bmp.StreamSource=stream;
            if(width>0)bmp.DecodePixelWidth=width;
            bmp.EndInit();bmp.Freeze();
        }
        return bmp;
    }
    async void PreviewDrawing(Job j,string file){
        try{
            var bitmap=await Task.Run(()=>LoadDrawing(file,0));
            if(!closing&&j==visible)ViewPhoto(file,bitmap);
        }catch{StatusFor(j,"无法预览原图，请检查图片文件是否仍可读取。");}
    }
    bool ShowDrawing(Job j,string text,bool fromHistory=false){
        bool board=text.StartsWith(LabDrawing.BoardPrefix,StringComparison.Ordinal);
        if(!board&&!text.StartsWith(LabDrawing.Prefix,StringComparison.Ordinal))return false;
        string name=text.Substring((board?LabDrawing.BoardPrefix:LabDrawing.Prefix).Length).Trim();
        if(!ValidPictureName(name))return false;
        string file=Path.Combine(LabDrawing.Root,name);
        // A 3.x image can be viewed in place and manually attached. It must
        // never be used as the implicit tool reference for this new profile.
        bool previous=false;
        if(fromHistory&&!File.Exists(file)){
            string old=LocalHistory.PreviousPicture(name);
            if(old!=null){file=old;previous=true;}
        }
        j.RecentPicture=previous?"":name;
        BitmapImage preview;
        try{preview=LoadDrawing(file,640);}
        catch{Bubble(j,"提示","找不到生成的图片，文件可能已被移动或删除。\n"+file);return true;}
        j.Group="";j.Details=null;j.Summary=null;
        var panel=new StackPanel{Margin=new Thickness(0,8,0,14),HorizontalAlignment=HorizontalAlignment.Left,MaxWidth=510,Tag="generated-image"};
        if(board)panel.Children.Add(new TextBlock{Text="Image  ·  云端分镜构图",FontSize=14,FontWeight=FontWeights.SemiBold,Foreground=ColorOf("#34312F"),Margin=new Thickness(1,0,0,7)});
        var image=new Image{Source=preview,MaxHeight=368,HorizontalAlignment=HorizontalAlignment.Left,Stretch=Stretch.Uniform,Cursor=System.Windows.Input.Cursors.Hand,ToolTip="单击放大 · Esc 关闭\n"+file};
        image.MouseLeftButtonUp+=delegate(object sender,System.Windows.Input.MouseButtonEventArgs e){
            e.Handled=true;PreviewDrawing(j.HistoryOwner??j,file);
        };
        System.Windows.Automation.AutomationProperties.SetName(image,"生成的图片");
        panel.Children.Add(new Border{Child=image,HorizontalAlignment=HorizontalAlignment.Left,BorderThickness=new Thickness(1),BorderBrush=ColorOf("#E5DFD6"),CornerRadius=new CornerRadius(6),Padding=new Thickness(3)});
        if(board)panel.Children.Add(new TextBlock{Text="已完成构图。当前未接入云端视频服务，未制作成片。",TextWrapping=TextWrapping.Wrap,FontSize=12,Foreground=ColorOf("#69645F"),Margin=new Thickness(1,7,0,0)});
        var row=new WrapPanel{Margin=new Thickness(0,5,0,0)};
        var copy=new Button{Content="复制图片",ToolTip="复制原图到剪贴板"};
        var save=new Button{Content="另存为",ToolTip="保存一份原图"};
        var locate=new Button{Content="打开文件夹",ToolTip=file};
        var movie=new Button{Content="做视频",ToolTip="将这张图带入视频草稿，填写动作和镜头后发送"};
        movie.Click+=delegate{if(visible==(j.HistoryOwner??j))StudioGuard(()=>StartVideo(file));};
        var edit=new Button{Content="改这张图",ToolTip="将原图添加到草稿，填写想改的地方后发送"};
        edit.Click+=delegate{
            if(visible!=(j.HistoryOwner??j)||closing||offline||rpc==null)return;
            if(turn!=""||sending){Status("等当前任务结束后，再编辑这张图。");return;}
            if(Launcher.route.Chat){Status("改图需要支持绘图的 Responses 模型。");return;}
            if(visible.Files.Any(a=>!a.Picture)||Video(Input.Text.Trim())||Motion(Input.Text.Trim())){
                Status("请先处理原来的文件或视频草稿。");return;
            }
            if(!visible.Files.Any(a=>String.Equals(a.Path,file,StringComparison.OrdinalIgnoreCase))){
                Attach(file);
                if(!visible.Files.Any(a=>String.Equals(a.Path,file,StringComparison.OrdinalIgnoreCase)))return;
            }
            visible.ManualChat=false;
            Draft("/画图 "+Film.Description(Input.Text.TrimStart()));
        };
        foreach(var b in new[]{edit,copy,save,locate,movie}){
            b.Foreground=ColorOf("#4E565B");b.Padding=new Thickness(9,5,9,5);b.FontSize=13;
            b.Margin=new Thickness(0,0,4,0);row.Children.Add(b);
        }
        copy.Click+=async delegate{
            try{Clipboard.SetImage(LoadDrawing(file,0));copy.Content="已复制";await Task.Delay(1150);}
            catch{StatusFor(j,"无法复制原图，请检查文件和剪贴板。");}finally{copy.Content="复制图片";}
        };
        save.Click+=delegate{
            var dlg=new Microsoft.Win32.SaveFileDialog{FileName="炸酱面-"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+Path.GetExtension(file),Filter=name.EndsWith(".png")?"PNG 图片|*.png":"JPEG 图片|*.jpg",OverwritePrompt=true};
            try{if(dlg.ShowDialog(Window)==true){
                if(!String.Equals(file,dlg.FileName,StringComparison.OrdinalIgnoreCase))File.Copy(file,dlg.FileName,true);
                StatusFor(j,"已保存到  "+dlg.FileName);
            }}catch{StatusFor(j,"保存失败，请选择可写的文件夹。");}
        };
        locate.Click+=delegate{
            try{System.Diagnostics.Process.Start("explorer.exe","/select,\""+file+"\"");}
            catch{StatusFor(j,"图片位置  "+file);}
        };
        j.Spoken.Add(new Spoken{From="炸酱面",Body="[已生成图片] "+name});
        panel.Children.Add(row);j.Messages.Children.Add(panel);
        if(j==visible){Layout();Scroll(j);}
        return true;
    }
}
