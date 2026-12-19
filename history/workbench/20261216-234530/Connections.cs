using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using Obj=System.Collections.Generic.Dictionary<string,object>;

// A credential is only meaningful together with its exact API root and wire format.
internal sealed class Route {
    internal const string Loopback="http://127.0.0.1:3425/v1";
    internal int Kind;
    internal string Base=Launcher.templateUrl,ManualModel="",Scope="setup";
    internal bool UseLocal,Gui=true;
    internal string[] SkillRoots=new string[0];
    internal string[] Selection=new string[0];
    internal string Title{get{return new[]{"实验室","本机 Magpie","自定义连接","自定义连接"}[Kind];}}
    internal bool Chat{get{return Kind==3;}}
    internal static string ValidateBase(string text){
        Uri u;
        text=text.Trim().TrimEnd('/');
        if(text.Length>400 || text.IndexOfAny(new[]{'\\','?','#','@',' ','\t','\r','\n'})!=-1 ||
           !Uri.TryCreate(text,UriKind.Absolute,out u) || u.UserInfo!=""|| u.Host==""||
           (u.Scheme!="https" && !(u.Scheme=="http"&&Local(u))))
            throw new IOException("请填 HTTPS 接口根地址。HTTP 只适用于本机 127.0.0.1、localhost 或 [::1]。");
        if(Regex.IsMatch(u.AbsolutePath,@"(?i)/(?:chat/completions|responses|models)$"))
            throw new IOException("请填写接口根地址，例如以 /v1 结束的地址，去掉最后的请求路径。");
        return u.AbsoluteUri.TrimEnd('/');
    }
    internal static bool Local(Uri uri){return uri.Host=="127.0.0.1"||uri.Host=="localhost"||uri.Host=="[::1]";}
    internal void Init(string code){
        if(Kind<0||Kind>3)throw new IOException("请先选择连接方式。");
        if(Kind==0)Base=Launcher.templateUrl;
        else if(Kind==1)Base=Loopback;
        else Base=ValidateBase(Base);
        if(Kind<2)ManualModel="";
        if(ManualModel!=""&&!ModelCatalog.Valid(ManualModel))throw new IOException("请核对模型 ID，示例为 codex/gpt-6.3-astra。");
        if(code.Length>2048||code.Any(c=>c<=32||c>=127))throw new IOException("请核对密钥，去掉空格、引号和换行。");
        if(code==""&&Kind!=1&&!Local(new Uri(Base)))throw new IOException("请填写当前服务的密钥。");
        using(var hash=SHA256.Create())Scope=BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(Kind+"\n"+Base+"\n"+code))).Replace("-","").Substring(0,32);
    }
    internal static readonly string UserCodex=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".codex");
    internal static string Config(){
        string file=Path.Combine(UserCodex,"config.toml");
        if(!File.Exists(file)||new FileInfo(file).Length>2000000)return "";
        return File.ReadAllText(file);
    }
    internal static string Quoted(string block,string field){
        var match=Regex.Match(block,@"(?m)^[ \t]*"+Regex.Escape(field)+@"\s*=\s*[""']([^""'\\\r\n]+)[""'][ \t]*(?:#[^\r\n]*)?\r?$");
        return match.Success?match.Groups[1].Value:"";
    }
    internal string Resolve(string code){
        if(Kind!=1||code!="")return code;
        var parts=Regex.Split(Config(),@"(?m)^[ \t]*\[model_providers\.magpie\][ \t]*\r?$");
        if(parts.Length==2){
            string section=Regex.Split(parts[1],@"(?m)^[ \t]*\[")[0];
            var key=Quoted(section,"experimental_bearer_token");
            if(Quoted(section,"base_url").TrimEnd('/')==Loopback && Base==Loopback && key.Length>0 && key.Length<=2048 && key.All(c=>c>=33&&c<127))return key;
        }
        throw new IOException("没找到匹配本机端口的 Magpie 配置。请启动 Magpie 并填入本机密钥，或切换到自定义连接。");
    }
}
public sealed partial class Shell {
    string profile{get{return Launcher.saved;}}
    bool filling;
    Route SelectedRoute(){
        return new Route{Kind=F<ComboBox>("Service").SelectedIndex,Base=F<TextBox>("ApiRoot").Text.Trim(),
            ManualModel=F<TextBox>("CustomModel").Text.Trim(),Selection=extensions.ToArray(),UseLocal=F<CheckBox>("LocalTools").IsChecked==true};
    }
    void UpdateService(){
        int kind=F<ComboBox>("Service").SelectedIndex;
        F<StackPanel>("CustomFields").Visibility=kind>1?Visibility.Visible:Visibility.Collapsed;
        Label("CodeLabel").Text=kind==0?"实验室密钥":kind==1?"本机密钥 · 留空读取本机 Magpie 配置":"API 密钥 · 本机无鉴权可留空";
        Label("ServiceNote").Text=kind==0?"连接实验室中转，文件和命令在这台电脑上处理。":kind==1?"仅连接 127.0.0.1:3425，不会更改现有配置。":kind==2?"支持流式 Responses API，填入接口根地址即可。":"兼容常见文字、工具调用和看图，绘图请用 Responses。";
        if(!filling){F<PasswordBox>("Code").Clear();F<TextBox>("ApiRoot").Clear();F<TextBox>("CustomModel").Clear();
            extensions.Clear();F<CheckBox>("LocalTools").IsChecked=false;Label("Notice").Text="";ModelCatalog.Model=ModelCatalog.Default;ModelCatalog.Effort="";}
    }
    void ConnectForm(){
        InitExtensions();Label("WelcomeTitle").Text=Product.Welcome;
        Window.Title="炸酱面  ·  "+Product.Version;
        Label("ConnectVersion").Text="连接你的工作区     /     "+Product.Version;
        F<ComboBox>("Service").SelectionChanged+=delegate{UpdateService();};
        F<TextBox>("ApiRoot").TextChanged+=delegate{
            if(!filling){F<PasswordBox>("Code").Clear();extensions.Clear();F<CheckBox>("LocalTools").IsChecked=false;RefreshExtensions();ModelCatalog.Model=ModelCatalog.Default;ModelCatalog.Effort="";}
        };
        UpdateService();
        if(Development.Installed&&!File.Exists(profile)){
            try{
                var local=new Route{Kind=1};local.Init("");
                if(local.Resolve("")!="")F<ComboBox>("Service").SelectedIndex=1;
            }catch{ /* A standalone lab copy or unavailable Magpie keeps the lab entry. */ }
        }
        Btn("ImportOld").Visibility=File.Exists(OldActivation)?Visibility.Visible:Visibility.Collapsed;
        Btn("ImportOld").Click+=delegate{LoadOld();};
    }
    static string OldActivation {get{return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"MagpieLabV2\Manual\activation.bin");}}
    void LoadOld(){
        try{
            if(MessageBox.Show(Window,"只从本机旧版读取实验室密钥和上次的目录。旧版文件保持原样，进入前请核对权限。","沿用 3.x 设置",MessageBoxButton.OKCancel,MessageBoxImage.Question,MessageBoxResult.Cancel)!=MessageBoxResult.OK)return;
            var key=Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(OldActivation),new byte[16],DataProtectionScope.CurrentUser));
            if(key.Length<20)throw new IOException();
            F<ComboBox>("Service").SelectedIndex=0;F<PasswordBox>("Code").Password=key;
            string f=Path.Combine(Path.GetDirectoryName(OldActivation),"last-folder.txt");
            if(File.Exists(f)){string dir=File.ReadAllText(f).Trim();if(Directory.Exists(dir))F<TextBox>("Folder").Text=dir;}
            Label("Notice").Text="已读取。请核对工作目录和权限。进入后按 Ctrl+K，选中旧对话即可接着聊。";
        }catch{Label("Notice").Text="旧版密钥不可读，请使用分发给你的密钥。";}
    }
    void RememberSession(string path,int mode,bool chat){
        var a=Launcher.route;
        string payload=new JavaScriptSerializer().Serialize(new {path=path,mode=mode,chat=chat,model=ModelCatalog.Model,effort=ModelCatalog.Effort,
            kind=a.Kind,url=a.Base,pin=a.ManualModel,extensions=a.UseLocal,selected=a.Selection,secret=F<PasswordBox>("Code").Password.Trim(),version=4});
        WritePrivateFile(profile,ProtectedData.Protect(Encoding.UTF8.GetBytes(payload),Launcher.salt,DataProtectionScope.CurrentUser));
    }
    bool LoadProfile(){
        if(!File.Exists(profile))return false;
        filling=true;
        try{
            byte[] data=ProtectedData.Unprotect(File.ReadAllBytes(profile),Launcher.salt,DataProtectionScope.CurrentUser);
            var p=new JavaScriptSerializer().Deserialize<Obj>(Encoding.UTF8.GetString(data));
            var r=new Route{Kind=(int)p["kind"],Base=Json.Str(p,"url"),ManualModel=Json.Str(p,"pin"),UseLocal=(bool)p["extensions"]};
            string path=Json.Str(p,"path"),code=Json.Str(p,"secret");int mode=(int)p["mode"];
            r.Init(code);
            if((int)p["version"]!=4 || r.Base!=Json.Str(p,"url") || mode<0 || mode>2)throw new IOException();
            if(!Directory.Exists(path)){
                F<PasswordBox>("Code").Clear();extensions.Clear();F<CheckBox>("LocalTools").IsChecked=false;
                F<ComboBox>("Permission").SelectedIndex=1;
                Label("Notice").Text="上次的目录不可用。请重新选择工作目录，核对连接和权限。";return false;
            }
            F<ComboBox>("Service").SelectedIndex=r.Kind;
            extensions.Clear();foreach(var e in Json.Items(p,"selected"))extensions.Add(Convert.ToString(e));F<CheckBox>("LocalTools").IsChecked=r.UseLocal;RefreshExtensions();
            if(r.Kind>1){F<TextBox>("ApiRoot").Text=r.Base;F<TextBox>("CustomModel").Text=r.ManualModel;}
            F<PasswordBox>("Code").Password=code;F<CheckBox>("Remember").IsChecked=true;
            F<RadioButton>((bool)p["chat"]?"ChatMode":"ConsoleMode").IsChecked=true;
            F<ComboBox>("Permission").SelectedIndex=mode;
            ModelCatalog.Model=Json.Str(p,"model");ModelCatalog.Effort=Json.Str(p,"effort");
            F<TextBox>("Folder").Text=path;F<TextBox>("Folder").CaretIndex=path.Length;return true;
        }catch{Label("Notice").Text="无法读取上次保存的设置。请核对地址，重新输入密钥。";return false;}
        finally{filling=false;}
    }
}
