using System;
using System.Text.RegularExpressions;

// Keep the local wallpaper editor, standalone image request and a normal full
// agent video turn distinct. Only explicit wallpaper requests open the editor.
internal static class Film {
    const RegexOptions Flags=RegexOptions.CultureInvariant|RegexOptions.IgnoreCase;
    static readonly TimeSpan Budget=TimeSpan.FromMilliseconds(35);
    static Regex Rule(string rule){return new Regex(rule,Flags,Budget);}
    static readonly Regex FilmCmd=Rule(@"^/(?:视频|短片|video)(?=$|[\s:：])[\s:：]*");
    static readonly Regex WallCmd=Rule(@"^/(?:壁纸|wallpaper)(?=$|[\s:：])[\s:：]*");
    static readonly Regex ImageCmd=Rule(@"^/(?:画图|image|imagegen)(?=$|[\s:：])[\s:：]*");
    static readonly Regex VideoTerms=Rule(@"视频|短片|微电影|短电影|动画(?!片?风格|风|感|版图片)|公益片|预告片|宣传片|纪录片|广告片|小电影|短剧|MP4|\b(?:videos?|film|animation|movie|mp4)\b");
    static readonly Regex WallTerms=Rule(@"动态壁纸|视频壁纸|桌面动效|live wallpaper");
    static readonly Regex NegativeWall=Rule(@"(?:不(?:用|想要?|需要|做|是|要|再|用做|做成)|别(?:做|用|生成)?|拒绝|避免|不要做成|不能是|并非|而非)\s*.{0,9}?(?:动态壁纸|视频壁纸|桌面动效|壁纸)");
    static readonly Regex CreativeVerb=Rule(@"(?:制作|创作|创造|生成|拍摄|做成|做个|做一|想要|画个|画一|设计|做|渲染|拍|出个|导出|输出|合成|给我|帮我|我要|来段|来个|来一|弄个|整一|搞个|制成|变成|转成|变为|改成|剪成|动起来|剪一|做段|做部|[0-9一二三四五六七八九十]+\s*秒|\b(?:create|generate|animate|render|make|produce|turn|convert)\b)");
    static readonly Regex Meta=Rule(@"[?？]\s*$|(?:行不行|可以吗|能做吗|能生成吗|能不能做视频|可否做视频|能调动|支持吗|有哪些|可以做什么|多少钱|收费|价格|费用|怎么|如何|为啥|为什么|教程|使用方法|请问|介绍一下|你能|可以生成视频吗|能生成视频吗|可以做视频吗|会做视频吗|配音功能|请教|报错|失败|有问题|打不开|效果比较好|用不了|不能用|是不是|能否支持|能不能支持|区别|原理|有没有办法|有什么办法|修好|修复|解析|研究|分析|检测|审核|总结|讲解|解读|提取|压缩|合并|分割|转码|转格式|播放器|编辑器|剪辑软件|管理软件|软件|网站|功能|接口|插件|模型能|模型可以|价格|选型|开源|视频(?:生成|编辑|剪辑|处理|播放|提取|分析)?(?:工具|平台|模型|程序|助手|项目|上传|下载|转|去水印|的(?:问题|内容|时长|字幕|文件|原理))|示例代码|代码示例|源码|写(?:一段|个)?代码|怎么实现|方案对比|\b(?:why|how to|can (?:i|you) (?:make|generate) videos?\??$|compress|describe|analy[sz]e|error|debug|tutorial|price|generator|api)\b)");
    static readonly Regex Planning=Rule(@"(?:视频|短片|动画|微电影|宣传片|广告片|预告片|影片)(?:的|用的|制作|拍摄|生成)?\s*(?:文案|脚本|剧本|台词|解说词|配音稿|创意|分镜|提示词|教程|剪辑|字幕|摘要|大纲|方案|策划|标题|介绍|素材|链接|解析|笔记|配音|prompt)|(?:帮我写|只写|写个|写一|仅需|只要|先给|只给|先做).{0,65}?(?:文案|脚本|提示词|分镜|方案|代码|思路|大纲)|(?:不要|不用|不需要|别|无需|禁止|先不|暂不|不许|不能|不想).{0,10}?(?:生成|制作|拍摄|渲染|创建|输出|做成|做|给我|导出|调用|画|绘制|生图)(?![成的]?动态壁纸|[成的]?壁纸|[成的]?视频壁纸)|(?:不要|不用|不需要|无需|不要做|别做|禁止|不想要?)\s*(?:视频(?!壁纸)|动画|短片|图片|画图|绘图)|\b(?:video|movie|animation) (?:prompt|script|tool|storyboard|software|summary|editor|tutorial|analysis)\b");
    static readonly Regex Still=Rule(@"(?:视频|短片|电影|动画|微电影|影片|宣传片|广告片|预告片|动漫)(?:里|中|用|用的|中的|里的|的|风格的?)?(?:一张|一个)?(?:图标|封面|海报|主视觉|缩略图|插画|图片|壁纸|剧照|截图|首帧|尾帧|分镜图)|(?:画|设计|做|生成|来|给我)(?:一张|一个)?(?:海报|封面|插画|缩略图|配图|概念图|首帧图).{0,46}(?:视频|电影|动画|短片)|\b(?:video|film|movie|animation) (?:cover|poster|thumbnail|image)\b");
    static readonly Regex ToFilm=Rule(@"(?:做成|变成|剪成|转成|做个|做一|合成|生成|制作|创作|创造|拍摄|生成一|拍一|渲染|来一|导出|做段|做|拍).{0,74}?(?:视频|短片|微电影|动画|电影|预告片|宣传片|广告片|纪录片|短剧)|(?:图片|画面|它|这张图|这只|这个|照片|图中|主体).{0,23}动起来");
    static readonly Regex Animate=Rule(@"(?:让|把|帮我|请).{0,70}?(?:动起来|跑起来|飞起来|跳起来|活动起来)|^animate\s+(?:the|this|my|that)\b");
    // A cloud composition is one isolated Image call. It must never acquire the
    // local production guide, even in a /视频 request or a read-only workspace.
    static readonly Regex OnlyCloud=Rule(@"(?:不(?:要|许|准|用|能|想|可|需要|得)?|别|禁止|切勿|避免|无需|拒绝|莫|严禁|勿|不允许)\s*(?:使用?|拿|调用|走|通过|依赖|再)?\s*(?:在|让)?\s*(?:我(?:的)?|本机的|这台|你(?:的)?)?\s*(?:本地|本机|我的电脑|电脑上|机器上|本台|客户端|离线|自己电脑|端侧|本电脑|ffmpeg|blender|python|脚本|代码)(?!色彩|特色|风格)|(?:只|仅|全程|必须|要求|限定|纯|只能|完全|全部|请|都|走|直接)(?:能|要|限于?|用|使用|在|走|通过|靠|调用|允许|线上)?\s*(?:云端|云上|在线|线上|远端|远程|云渲染)|(?:云端|线上|在线)(?:生成|跑|渲染|制作)|\b(?:no local|do not (?:run|render|use|process) (?:it )?local|cloud[ -]only|online only)\b");
    static readonly Regex UseImage=Rule(@"(?:使用|通过|调动|调用|交给|借助|让|用|请|要|走|靠|启用|利用|基于|拿)\s*(?:(?:内置的?|云端的?|在线的?|你的|官方的?|openai|gpt|工具|自带的?|chatgpt)\s*[-_ ]*)*(?:image(?:gen(?:eration)?|_gen(?:eration)?|[-_]\d+)?(?![a-z_])|生图工具|绘图工具|图片生成工具)|(?:^|[\s、，。,:：])image(?:gen|_generation)?\s*(?:来|负责|直接|帮我|工具|为我)?\s*(?:构图|绘制|画|生图|生成|渲染|出图|作画)|\buse (?:the )?image(?:gen|_generation)? (?:tool|to (?:draw|compose|render|design))\b");
    static readonly Regex VisualAim=Rule(@"构图|绘制|绘画|绘图|画图|画一|画个|生图|出图|渲染|作画|创作|插画|海报|视觉稿|图片|图像|关键帧|首帧|尾帧|帧图|画面|配图|分镜|概念图|主视觉|封面|剧照|场景图|\b(?:storyboard|keyframes?|composition|artwork|draw|compose|illustrat\w*|render)\b");
    static readonly Regex NoPicture=Rule(@"(?:不要|不用|不许|不能|不必|禁止|拒绝|别|不(?:需要|想|希望|允许|准备|打算|用)|无需|勿|先不|暂不|并非|并不|不再|避免|不是|不)\s*(?:再|去|给我|直接|实际|真的?|也|来|自动|继续|真的去|现在|再去|擅自|进行|任何|手动|强制|必须|另外|额外|使用|调用|用|启动|开|让|做|提供|生成|绘制|输出|出|靠|执行|要|通过|给|上|走|\s){0,8}(?:image|绘图|画|图|生图|出图|构图|作图|绘制|分镜图|图像|云端|插画|海报|渲染(?!视频))|(?:不要|禁止|不许|不想|不打算|别|不需要)(?:调用|生成|渲染|制作|做|画)(?:任何|这个|这部|这个)?(?:视频|短片|宣传片|图片|图像|分镜)|(?:不要|别|禁止|不许|不想|无需).{0,4}(?:花钱|付费|扣费|消费|消耗|调用工具)|(?:只|仅|先|单纯|帮我)(?:要|给|想要|需要|看|写|想|做|求|返回|输出|打算|整理|改|生成|提供|设计)?[^，。！？\r\n]{0,22}(?:提示词|思路|步骤|教程|文字|文案|分镜脚本|大纲|脚本|方案|台词|代码|演示稿|规划|预算)|(?:问题|报价|收费|教程|提示词|脚本|需求文档|改写|优化这段|翻译|润色|讨论|评估|能否|可以吗|是不是|能不能|要不要|可不可以|能不|必须吗|能用吗|可否|是否|行不行|原话|原句|复现|为什么|例如|举例|测试用例|举个例子|接口|怎么|如何|多少钱|失败|不生效|报错|网页|PPT|写程序|[?？]|(?:吗|么|呢)[。！!]?\s*$)|\b(?:no image|do not (?:use|draw|generate)|don['’]t (?:use|draw|generate)|prompt only|how|why|can you)\b");
    // Keep ordinary jobs with several deliverables on the agent path.
    static readonly Regex MultiTask=Rule(@"(?:编程|修复|实现|开发|项目|代码|源文件|程序|软件|应用|网站|网页|嵌入|写入|替换|文档|课件|PPT|HTML|Word|Python|打包|编译|集成|调试|日志|阅读|仓库|改成图标|安装包|前端|后端)");
    static readonly Regex FrameWords=Rule(@"构图|分镜|图像|画面|配图|概念图|场景图|插画|生图|绘图|画图|出图|关键帧|帧图|首帧|尾帧|剧照|主视觉|storyboard|keyframe|compose");
    internal static bool WantsImage(string text){
        if(String.IsNullOrWhiteSpace(text)||text.Length>6000)return false;
        try{return UseImage.IsMatch(text)&&VisualAim.IsMatch(text)&&!NoPicture.IsMatch(text)&&!Meta.IsMatch(text);}
        catch(RegexMatchTimeoutException){return false;}
    }
    internal static bool MixedRequest(string text){
        if(String.IsNullOrWhiteSpace(text))return false;
        try{return MultiTask.IsMatch(text)&&UseImage.IsMatch(text);}
        catch(RegexMatchTimeoutException){return true;}
    }
    internal static bool CloudVideo(string text){
        if(String.IsNullOrWhiteSpace(text))return false;
        try{return OnlyCloud.IsMatch(text)&&(Command(text)==Kind.Video||VideoTerms.IsMatch(text)||Animate.IsMatch(text));}
        catch(RegexMatchTimeoutException){return true;}
    }
    internal static bool Storyboard(string text){
        if(!CloudVideo(text)||!WantsImage(text))return false;
        // "用 image 渲染视频" alone cannot be fulfilled by a still image.
        try{return FrameWords.IsMatch(text)&&!MultiTask.IsMatch(text);}
        catch(RegexMatchTimeoutException){return false;}
    }
    internal static bool CloudUnavailable(string text){
        if(!CloudVideo(text)||Command(text)==Kind.Picture||Storyboard(text))return false;
        try{
            if(Command(text)==Kind.Video)return true;
            if(Meta.IsMatch(text)||Still.IsMatch(text)||Regex.IsMatch(text,@"提示词|文案|脚本|方案|大纲|解说词|分镜表|写一段|翻译|润色|分析|解释|只用文字|只(?:要|写|需|输出|给)文字|(?:不要|别|禁止|不用|无需|不需要)\s*(?:再|直接|实际)?\s*(?:制作|做|生成|拍|渲染|生成一段)?\s*(?:动画|电影|短片|视频|宣传片|成片)|[?？]|吗[。！]?$",Flags,Budget))return false;
            return ToFilm.IsMatch(text)||Animate.IsMatch(text)||CreativeVerb.IsMatch(text);
        }catch(RegexMatchTimeoutException){return true;}
    }
    internal const string StoryInstruction="Use image_generation exactly once. Make ONE original cinematic storyboard image for the film brief below. You are responsible for composition and art direction only, do not render or create a movie. Respect explicit requests for a single keyframe or a specified format. Otherwise make one wide contact sheet with four beautiful, contiguous widescreen stills in a precise 2 by 2 grid. Direct a sequence with different shot scales, one recurring visual motif across match cuts, evocative local details, coherent lighting and a memorable final shot. Preserve the given subject and location. Keep the frames free of captions, labels, logos, typography, UI and margins unless requested. Return the generated image only.";
    internal enum Kind { Chat, Picture, Video, Wallpaper }
    internal static Kind Command(string s){
        if(String.IsNullOrEmpty(s)||s[0]!='/')return Kind.Chat;
        if(FilmCmd.IsMatch(s))return Kind.Video;
        if(WallCmd.IsMatch(s))return Kind.Wallpaper;
        if(ImageCmd.IsMatch(s)||s.StartsWith("/画图",StringComparison.Ordinal))return Kind.Picture;
        return Kind.Chat;
    }
    internal static string Description(string s){
        s=(s??"").TrimStart();
        switch(Command(s)){
            case Kind.Video:return FilmCmd.Replace(s,"",1);
            case Kind.Wallpaper:return WallCmd.Replace(s,"",1);
            case Kind.Picture:return s.StartsWith("/画图",StringComparison.Ordinal)?s.Substring(3).TrimStart(' ','\t','\r','\n',':','：'):ImageCmd.Replace(s,"",1);
            default:return s;
        }
    }
    // True for all media-adjacent questions that should not be mistaken for a
    // standalone paid image request, including "把这张图片做成视频".
    internal static bool NoAutoImage(string s){
        if(String.IsNullOrWhiteSpace(s))return false;
        if(s.Length>1600)return true;
        try{
            if(Regex.IsMatch(s,@"(?i)(?:能不能|可以|能否|支持|会).{0,16}(?:绘图|画图|生图|调(?:动|用)|出图|绘制|生成图片|画一张图)(?:[吗嘛么呢呀啊]|[?？])|(?:不要|别|不用|不需要|先不|不想|无需|并非|不是)\s*(?:画|生图|生成.{0,5}?(?:图|照片)|绘制|出图|调用|用\s*image)|必须要|如何调用|有必要吗|你能画什么|可以画什么|能画吗|(?:画图|绘图|生图|出图|画一张图|生成图片)(?:吗|嘛|么|呢|能不能|可以吗|行不行)[?？。！!]*$|(?:画图|绘图|生图|生成图片)(?:要|需要|必须|会不会|时|的?方式|的?方法|的?区别|用什么)|(?:[?？]|吗|么)\s*$",Flags,Budget))return true;
            if(!VideoTerms.IsMatch(s)&&!Animate.IsMatch(s))return false;
            return !Still.IsMatch(s)||Planning.IsMatch(s)||Meta.IsMatch(s);
        }catch(RegexMatchTimeoutException){return true;}
    }
    internal static Kind Route(string raw,bool hasPhoto){
        if(String.IsNullOrWhiteSpace(raw))return Kind.Chat;
        string s=raw.Trim();
        if(Storyboard(s))return Kind.Picture;
        if(CloudVideo(s))return Command(s)==Kind.Picture?Kind.Picture:Kind.Chat;
        if(s[0]=='/')return Command(s);
        if(s.Length>1600)return Kind.Chat;
        try{
            bool wallpaper=WallTerms.IsMatch(s)&&!NegativeWall.IsMatch(s);
            bool video=VideoTerms.IsMatch(s);
            bool animate=hasPhoto&&Animate.IsMatch(s);
            if(!wallpaper&&!video&&!animate)return Kind.Chat;
            if(Meta.IsMatch(s)||Planning.IsMatch(s))return Kind.Chat;
            if(wallpaper&&CreativeVerb.IsMatch(s))return Kind.Wallpaper;
            if(Still.IsMatch(s)||!CreativeVerb.IsMatch(s)&&!animate)return Kind.Chat;
            if(animate||ToFilm.IsMatch(s)||Regex.IsMatch(s,@"\b(?:create|generate|make|produce|render|animate|convert|turn)\b.{0,110}\b(?:movie|video|animation|film|mp4)\b|^(?:生成|做|制作|导出|渲染).{0,40}mp4|(?:视频|短片|动画).{0,12}(?:做出来|生成出来)|(?:我想要?|给我|我要|来个|来段|弄个|搞个|整一|整段|出个).{0,56}(?:短片|动画|宣传片|广告片|视频)",Flags,Budget))return Kind.Video;
        }catch(RegexMatchTimeoutException){}
        return Kind.Chat;
    }
    // This note belongs only to the command that requested a film. Do not
    // extend every chat's developer instructions or change the signed-in model.
    internal const string Guide="\n\n[炸酱面 · 本轮视频制作]\n"+
        "按上面的具体要求制作并交付可播放的本地成片，优先尊重给定风格、时长、画幅和素材。当前实验室没有接入专用视频生成接口。使用现有的本机工具和代码完成，勿用其他账号或付费服务。若明确要求专用模型或真实拍摄且无法满足，说明限制，不要冒充。\n"+
        "先检查环境与素材，在工作目录下创建独立子目录，保留原件。设计有开始、发展、收尾的连贯镜头。让主体产生合理的动作、姿态和遮挡变化，配合有动机的镜头调度、空间纵深、光影和节奏。可用 Blender、WebGL 或代码逐帧渲染。参考图用于构图和角色设计，不把单图平移缩放、粒子壁纸或幻灯片当成成片。默认约 8 秒，16:9，1280×720 或更高，24 fps，优先 H.264 MP4。\n"+
        "可先试渲开头、中间、结尾并校正，再批量渲染。优先用已有 FFmpeg 编码。若没有，可用前端内置的 Windows 编码器合成无声 MP4。将同尺寸偶数宽高 PNG 或 JPG 帧按固定宽度编号放在独立目录。Python 示例 subprocess.run([os.environ['BENCH_VIDEO_ENCODER'],'--encode-video',frames_dir,new_mp4,'24'],check=True)，两个路径都传本机绝对路径，输出用新的文件名。也可用 PowerShell 的 & $env:BENCH_VIDEO_ENCODER --encode-video $frames $out 24 | Out-Null，检查 $LASTEXITCODE。无需额外安装。\n"+
        "保留渲染源文件和成片，检查时长、帧数、尺寸和首中末帧，确认文件可读且动作有变化。失败时如实说明，禁止只交说明、代码或一张图就声称完成。成功后用 [播放成片](<相对于工作目录的实际文件路径.mp4>) 返回文件链接，说明使用的制作方法及是否有声音。";
    internal static string WithGuide(string text){
        if(CloudVideo(text))throw new InvalidOperationException("当前未连接云端视频服务，不会启动本地制作。");
        string prompt=Description(text).Trim();
        if(prompt=="")prompt="以本次附件为参考创作一段有主体动作和镜头推进的短片。";
        if(prompt.StartsWith("/画图",StringComparison.Ordinal))prompt="以这个画面为起点，制作短片。"+prompt;
        return prompt+Guide;
    }
    internal static string UserText(string text){
        int start=text.IndexOf(Guide,StringComparison.Ordinal);
        if(start<0)return text;
        int end=start+Guide.Length;
        if(end!=text.Length&&!text.Substring(end).StartsWith("\n\n[本机附件 · ",StringComparison.Ordinal))return text;
        return text.Remove(start,Guide.Length);
    }
}

