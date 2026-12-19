using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

public sealed partial class Shell {
    static bool ModelFile(string path){
        string ext=Path.GetExtension(path);
        return String.Equals(ext,".obj",StringComparison.OrdinalIgnoreCase)||String.Equals(ext,".stl",StringComparison.OrdinalIgnoreCase);
    }
    Film.Kind Media(string text){
        if(turn!=""||String.IsNullOrWhiteSpace(text))return Film.Kind.Chat;
        if(visible.ManualChat)return Film.CloudVideo(text)?Film.Kind.Chat:Film.Command(text);
        return Film.Route(text,visible.Files.Any(a=>a.Picture));
    }
    bool Motion(string text){return Media(text)==Film.Kind.Wallpaper;}
    bool Video(string text){return Media(text)==Film.Kind.Video;}
    static string CaptionForMotion(string text){return Film.Description(text).Trim();}
    void StartVideo(string reference=null){
        if(turn!=""||sending||closing||offline||rpc==null){
            Status("请等待当前任务结束，或在新对话中制作视频。");return;
        }
        string prior=Input.Text.TrimStart();
        if(reference==null&&Video(prior)){CancelDrawing();return;}
        if(reference!=null&&!visible.Files.Any(a=>String.Equals(a.Path,reference,StringComparison.OrdinalIgnoreCase))){
            Attach(reference);
            if(!visible.Files.Any(a=>String.Equals(a.Path,reference,StringComparison.OrdinalIgnoreCase)))return;
        }
        visible.ManualChat=false;
        string body=Film.Description(prior);
        if(reference!=null&&body.Trim()=="")body="以这张图为参考做一段 8 秒的短片，";
        Draft("/视频 "+body);
    }
    static string StillPrompt(string description){
        return "/画图 请创作一张可作为循环动态壁纸底图的静态画面。按下面的主体、构图和氛围绘制，保留完整主体，不加播放器或界面。原始描述为\n"+CaptionForMotion(description);
    }
    bool LocalMotion(string text){
        return visible.Files.Any(f=>f.Picture)||CaptionForMotion(text)=="";
    }
    void WallpaperForDraft(){
        var pic=visible.Files.FirstOrDefault(f=>f.Picture);
        if(pic!=null)VerifyFile(pic);
        Wallpaper.Open(Window,pic==null?null:pic.Path);
    }
    void LocalModel(){
        var file=visible.Files.FirstOrDefault(f=>ModelFile(f.Path));
        if(file!=null)VerifyFile(file);
        ModelViewer.Open(Window,file==null?null:file.Path);
    }
    void StudioGuard(Action action){
        try{action();}catch(Exception e){Status("无法打开创作工具  ·  "+Cut(Json.Clean(e.Message),125));}
    }
    bool TryLocalCreation(string text){
        if(visible.ManualChat||turn!="")return false;
        Action operation=null;
        if(text=="/建模")operation=()=>ShapeStudio.Open(Window);
        else if(text=="/预览模型")operation=LocalModel;
        else if(Motion(text)&&LocalMotion(text))operation=WallpaperForDraft;
        if(operation==null)return false;
        StudioGuard(operation);
        return true;
    }
    void ViewPhoto(string path,System.Windows.Media.Imaging.BitmapSource source){
        PhotoViewer.Open(Window,path,source,p=>StudioGuard(()=>Wallpaper.Open(Window,p)));
    }
    void SetupStudio(){
        ChatLinks.FullImage=ViewPhoto;
        ChatLinks.MovieOpen=MoviePreview.Open;
        ChatLinks.ModelOpen=delegate(Window win,string path){ModelViewer.Open(win,path);};
        Btn("Draw").Tag=new Action[]{ToggleDraw,()=>StudioGuard(WallpaperForDraft),()=>StudioGuard(()=>ShapeStudio.Open(Window)),()=>StudioGuard(LocalModel),()=>StartVideo()};
        Btn("Draw").Click+=delegate{
            var menu=BuildStudioMenu();
            menu.PlacementTarget=Btn("Draw");
            menu.Placement=PlacementMode.Top;
            menu.VerticalOffset=-5;menu.HorizontalOffset=-5;
            menu.IsOpen=true;
        };
    }
    ContextMenu BuildStudioMenu(){
        var menu=Menu();
        menu.MinWidth=199;
        bool inDraw=DrawingPrompt(Input.Text.Trim()).StartsWith("/画图");
        Option(menu,inDraw?"切换到对话":"生成图片",()=>{ToggleDraw();return Task.FromResult(true);},turn==""&&!sending&&!offline&&rpc!=null);
        Option(menu,Video(Input.Text.Trim())?"退出视频模式":visible.Files.Any(f=>f.Picture)?"参考图片做视频":"制作视频",()=>{StartVideo();return Task.FromResult(true);},turn==""&&!sending&&!offline&&rpc!=null);
        Option(menu,visible.Files.Any(f=>f.Picture)?"用首张图做动态壁纸":"动态壁纸",()=>{WallpaperForDraft();return Task.FromResult(true);},!sending);
        if(!Launcher.route.Chat&&!IsDevelopment&&permission>0)
            Option(menu,"描述生成 3D 模型",()=>{
                if(turn!=""||sending)return Task.FromResult(false);
                string note=Input.Text.Trim();
                const string lead="生成可旋转的 STL 三维模型，";
                if(!note.StartsWith(lead,StringComparison.Ordinal))Draft(lead+note);
                return Task.FromResult(true);
            },turn==""&&!sending);
        Option(menu,"基础建模",()=>{ShapeStudio.Open(Window);return Task.FromResult(true);},!sending);
        Option(menu,visible.Files.Any(f=>ModelFile(f.Path))?"预览附件中的模型":"打开 OBJ 或 STL",()=>{LocalModel();return Task.FromResult(true);},!sending);
        return menu;
    }
    void RenderCreationMode(bool draw,bool active){
        string text=Input.Text.Trim();
        var kind=Media(text);bool motion=kind==Film.Kind.Wallpaper,video=kind==Film.Kind.Video;
        bool model=!active&&!visible.ManualChat&&(text=="/建模"||text=="/预览模型");
        bool local=motion&&LocalMotion(text);
        bool cloud=!active&&!visible.ManualChat&&Film.CloudUnavailable(text);
        bool board=draw&&Film.Storyboard(text);
        bool shown=draw||motion||video||model||cloud;
        F<Border>("DrawMode").Visibility=shown?Visibility.Visible:Visibility.Collapsed;
        Btn("Draw").Background=shown?ColorOf("#FDF1EE"):Brushes.Transparent;
        if(!shown)return;
        bool missing=video&&Film.Description(text).Trim()==""&&visible.Files.Count==0;
        bool locked=video&&permission==0;
        string hint=cloud?"未接入云端视频，不能直接出片。可以改为“用 Image 生成分镜图”":
            board?"Image  ·  云端分镜构图，消耗一次绘图额度。仅出图，不在本机制作视频":
            locked?"只读模式无法写入视频，请切换到可写工作区":
            video?(missing?"制作视频   ·   描述主体动作、镜头和时长，或添加参考图":"制作视频   ·   由助手在本机渲染，优先导出 MP4"):
            model?"本机建模与预览，不发送消息":
            local?(visible.Files.Any(f=>f.Picture)?"用首张图做动态壁纸，不上传附件":"从本机选图制作动态壁纸"):
            motion?"先生成底图，再加动效导出循环视频":"绘图模式   ·   仅使用本次描述和参考图，将消耗绘图额度";
        Label("CreationHint").Text=hint;Label("CreationHint").ToolTip=hint;
        if(missing||locked||cloud)Btn("Send").IsEnabled=false;
        string name=board?"构图":cloud?"出片":video?"制作":local||model?"打开":motion?"生成底图":"生成";
        Label("SendText").Visibility=Visibility.Visible;Label("SendText").Text=name;
        Btn("Send").ToolTip=hint;System.Windows.Automation.AutomationProperties.SetName(Btn("Send"),board?"生成分镜图":video?"制作视频":draw&&!motion?"生成图片":name);
        if((draw||motion)&&!local&&visible.Files.Any(f=>!f.Picture)){
            Btn("Send").IsEnabled=false;
            Label("CreationHint").Text="请切换到对话以使用非图片附件";
        }
    }
}

