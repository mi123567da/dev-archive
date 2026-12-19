using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Threading.Tasks;

// Only a versioned local installation has a matching, hash-checked source archive.
// The standalone lab frontend never advertises development or deployment actions.
internal static class Development {
    static string Versions {get{return Path.GetDirectoryName(Launcher.root);}}
    internal static bool Installed {
        get{
            try{
                return Path.GetFileName(Versions)=="版本"&&Path.GetFileName(Launcher.root)==Product.Version&&
                    File.Exists(Path.Combine(Versions,"current.json"))&&File.Exists(Path.Combine(Launcher.root,"源码.zip"));
            }catch{return false;}
        }
    }
    internal static string Digest(Stream file){
        using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(file)).Replace("-","").ToLowerInvariant();
    }
    static void Plain(string path){
        if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)throw new IOException("请使用普通本机目录。");
    }
    static void Folder(string path){
        Directory.CreateDirectory(path);Plain(path);
    }
    static void Check(bool ok){
        if(!ok)throw new InvalidDataException("程序、源码或版本记录不一致，请用桌面启动器打开当前稳定版。");
    }
    static string Summary(){
        // Only numeric counts from locally generated transport records. No bodies,
        // messages, request IDs, file names or secrets are copied into the fork.
        try{
            var p=Path.Combine(Launcher.state,"connection.log");
            if(!File.Exists(p))return "";
            Plain(p);
            string lines;
            using(var file=new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.ReadWrite)){
                file.Position=Math.Max(0,file.Length-131072);
                using(var reader=new StreamReader(file))lines=reader.ReadToEnd();
            }
            var events=Regex.Matches(lines,@"(?m) end ([a-z_]+) http=(\d{1,3}) ").Cast<Match>().Reverse().Take(100).ToArray();
            if(events.Length==0)return "";
            int limit=events.Count(a=>a.Groups[2].Value=="429"),server=events.Count(a=>a.Groups[2].Value.StartsWith("5"));
            int cut=events.Count(a=>Regex.IsMatch(a.Groups[1].Value,@"timeout|disconnect|incomplete|truncated"));
            return "本机最近 "+events.Length+" 条连接结果中，限流 "+limit+" 次，服务端 5xx "+server+" 次，断流或超时 "+cut+" 次。仅供选择复现方向，不能据此判断根因。";
        }catch{return "";}
    }
    static void Expand(ZipArchive zip,string root){
        long total=0;
        Check(zip.Entries.Count>0&&zip.Entries.Count<5000);
        foreach(var entry in zip.Entries){
            Check(entry.FullName.StartsWith("源码/",StringComparison.Ordinal)&&entry.Length<33554432&&(total+=entry.Length)<134217728);
            string path=root;
            foreach(string item in entry.FullName.Split('/').Skip(1)){
                Check(item.Length>0&&item==item.Trim()&&item!="."&&item!=".."&&!item.EndsWith(".")&&item.IndexOfAny(Path.GetInvalidFileNameChars())<0&&
                    !Regex.IsMatch(item,@"(?i)^(?:aux|con|prn|nul|com[0-9]|lpt[0-9])(?:\.|$)"));
                path=Path.Combine(path,item);
            }
            Check(Path.GetFullPath(path).StartsWith(root+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase));
            Folder(Path.GetDirectoryName(path));
            using(var src=entry.Open())using(var dst=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                src.CopyTo(dst);Check(dst.Length==entry.Length);
            }
        }
        foreach(string item in new[]{"build.py","Launcher.cs","Product.cs","Shell.xaml","验证\\Resources.cs","发布\\release.py"})
            Check(File.Exists(Path.Combine(root,item)));
    }
    internal static string Create(){
        Check(Installed);
        string top=Path.GetDirectoryName(Versions);
        Plain(top);Plain(Versions);Plain(Launcher.root);
        string manifest=Path.Combine(Versions,"current.json");
        Plain(manifest);Check(new FileInfo(manifest).Length<=2048);
        var bytes=File.ReadAllBytes(manifest);
        var data=new JavaScriptSerializer().DeserializeObject(Encoding.ASCII.GetString(bytes));
        Check(Json.Str(data,"version")==Product.Version);
        string record;
        using(var mem=new MemoryStream(bytes))record=Path.Combine(Versions,"历史",Digest(mem)+".json");
        Check(File.ReadAllBytes(record).SequenceEqual(bytes));
        string filename=Path.Combine(Launcher.root,"源码.zip");
        Plain(filename);
        using(var exe=File.OpenRead(System.Reflection.Assembly.GetExecutingAssembly().Location))Check(Digest(exe)==Json.Str(data,"sha256"));
        using(var src=new FileStream(filename,FileMode.Open,FileAccess.Read,FileShare.Read)){
            Check(src.Length<134217728&&Digest(src)==Json.Str(data,"source_sha256"));src.Position=0;
            string path=Path.Combine(top,"改进");Folder(path);
            string dev=Path.Combine(path,DateTime.Now.ToString("yyyyMMdd-HHmmss")+"-"+Guid.NewGuid().ToString("N").Substring(0,7));
            Check(!Directory.Exists(dev));Folder(dev);
            string target=Path.Combine(dev,"源码");Folder(target);
            using(var archive=new ZipArchive(src,ZipArchiveMode.Read,true))Expand(archive,target);
            string memo="# 炸酱面 "+Product.Version+" 改进副本\n\n"+
                "仅在本目录操作。先复现反馈，再修改，最后验证。保留失败用例和简短说明，记录哪些功能仍未验证。"+
                "不要登录、读取个人配置、修改权限、调用付费服务、自动更新或切换稳定版。\n\n"+
                "升级版本时同步修改 Product.cs，Version 用三段数字，AssemblyVersion 和 AssemblyFileVersion 均在末尾追加 .0。不要修改已发布的版本。\n\n"+
                "从本目录运行 python -B -X utf8 build.py --out 候选，再运行 python -B -X utf8 verify.py --candidate 候选 。"+
                "不要将运行时、日志、会话或密钥放入源码包。发布须单独审查，详见 发布/使用说明.md 。\n\n"+Summary()+"\n";
            File.WriteAllText(Path.Combine(target,"AGENTS.md"),memo,new UTF8Encoding(false));
            return target;
        }
    }
}
public sealed partial class Shell {
    string previousWorkspace;
    int previousMode;
    bool IsDevelopment {get{return previousWorkspace!=null;}}
    bool CanDevelop(){return !IsDevelopment&&Btn("OpenCli").Tag==null&&rpc!=null&&!busy&&!closing&&!offline&&!Running&&!sending&&permission>0&&
        F<CheckBox>("Remember").IsChecked==true&&File.Exists(profile);}
    void EndDevelopment(){
        if(!IsDevelopment)return;
        F<TextBox>("Folder").Text=previousWorkspace;
        F<ComboBox>("Permission").SelectedIndex=previousMode;
        previousWorkspace=null;
    }
    async Task OpenDevelopment(){
        if(!CanDevelop())return;
        if(MessageBox.Show(Window,"将解压已校验的源码副本，并用当前连接在新目录中打开。副本只允许工作区写入，暂不加载外部扩展。改动不会替换稳定版，发送前可以编辑任务。继续吗？",
            "改进炸酱面",MessageBoxButton.OKCancel,MessageBoxImage.Question,MessageBoxResult.Cancel)!=MessageBoxResult.OK)return;
        if(!CanDevelop()||!CanLeave("打开副本"))return;
        string path;
        try{
            sending=true;State();
            path=await Task.Run(()=>Development.Create());
        }catch(Exception ex){Status("未能创建开发副本  ·  "+Json.Clean(ex.Message));return;}
        finally{sending=false;State();}
        if(!CanDevelop())return;
        await EnterDevelopment(path);
    }
    async Task EnterDevelopment(string path){
        if(!CanDevelop())return;
        string previous=folder;int old=permission;
        Disconnect();
        previousWorkspace=previous;previousMode=old;
        F<TextBox>("Folder").Text=path;
        F<ComboBox>("Permission").SelectedIndex=1;
        await Launch(true);
        if(closing)return;
        if(!IsDevelopment||rpc==null||offline){EndDevelopment();return;}
        Draft("请在当前副本里改进炸酱面。先复现问题，再修改并完成本地构建和回归测试。保留改动摘要，不要发布或替换稳定版。\n\n我的反馈：");
        Status("独立副本  ·  在末尾写下反馈再发送。返回设置可切回原工作区。");
    }
}

