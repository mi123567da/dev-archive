using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Diagnostics;

using System.Windows;
using System.Windows.Markup;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

public static class Launcher {
    internal static readonly string root=Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
    internal static readonly string runtime=Path.Combine(root,"程序文件");
    internal const string templateUrl="https://example.invalid/v1";
    internal static string endpoint=templateUrl;
    internal static Route route=new Route();
    internal static bool LabParts;
    internal static string Home {get{return Path.Combine(state,"profiles",route.Scope,"codex");}}
    internal static byte[] Resource(string name) {
        using (Stream input=Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        using (var output=new MemoryStream()) { input.CopyTo(output);return output.ToArray(); }
    }
    internal const string slot="Manual";
    internal static readonly string state=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"BenchDesktop4");
    internal static readonly string saved=Path.Combine(state,"connection.bin");
    internal static readonly byte[] salt=Encoding.UTF8.GetBytes("BENCH.Windows.profile/4");
    static string Core(){
        var pinned="";
        var candidates=new System.Collections.Generic.List<string>{Path.Combine(runtime,@"codex\bin\codex.exe")};
        if(Development.Installed){
            // The bootstrap has checked the release record. Keep using the
            // tested engine even when a global npm update installs another one.
            var record=Path.Combine(root,"版本记录.txt");
            if(File.Exists(record)&&new FileInfo(record).Length<=32768){
                var line=File.ReadLines(record).Take(5).LastOrDefault()??"";
                var match=Regex.Match(line,@"^引擎摘要（SHA-256） ([a-f0-9]{64})$");
                if(match.Success)pinned=match.Groups[1].Value;
            }
            if(pinned=="")throw new IOException("此版本的引擎验收记录不完整，请通过个人版启动器检查版本。");
            candidates.Add(Path.GetFullPath(Path.Combine(root,@"..\..\程序文件\codex\bin\codex.exe")));
            candidates.Add(Path.GetFullPath(Path.Combine(root,@"..\..\..\交付\程序文件\codex\bin\codex.exe")));
        }
        string modules=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),@"npm\node_modules\@openai");
        foreach(var sub in new[]{@"codex\node_modules\@openai\codex-win32-x64","codex-win32-x64","codex"})
            candidates.Add(Path.Combine(modules,sub,@"vendor\x86_64-pc-windows-msvc\bin\codex.exe"));
        foreach(var file in candidates){
            if(!File.Exists(file))continue;
            if(pinned=="")return file;
            try{using(var stream=File.OpenRead(file))if(Development.Digest(stream)==pinned)return file;}
            catch(IOException){}catch(UnauthorizedAccessException){}
        }
        throw new IOException(pinned==""
            ?"未找到 Codex。请右键旧版快捷方式，选择「打开文件所在的位置」，将新版 EXE 放到「程序文件」旁再启动。新电脑请先解压运行包。"
            :"找不到已验收的 Codex 引擎。请将配套运行包中的「程序文件」解压到个人版启动器旁边。");
    }
    // Probe just the two address families, with no HTTP data or credentials.
    // The real request still uses the configured hostname, normal TLS and proxy.
    static async Task<bool> Reachable(IPAddress address,int port) {
        try{
            using(var socket=new TcpClient(address.AddressFamily)){
                var dial=socket.ConnectAsync(address,port);
                if(await Task.WhenAny(dial,Task.Delay(1800)).ConfigureAwait(false)!=dial){
                    socket.Close();
                    try{await dial.ConfigureAwait(false);}catch{}
                    return false;
                }
                await dial.ConfigureAwait(false);
                return true;
            }
        }catch(Exception){return false;}
    }
    static void PreferReachableLabNetwork(HttpWebRequest request) {
        if(route.Kind!=0||endpoint!=templateUrl)return;
        try{
            Uri target=request.RequestUri;
            if(request.Proxy!=null&&!request.Proxy.IsBypassed(target))return;
            var point=request.ServicePoint;
            if(point.Address.Host!=target.Host||point.Address.Port!=target.Port)return;
            point.BindIPEndPointDelegate=null;
            var addresses=Dns.GetHostAddresses(target.DnsSafeHost);
            var four=addresses.FirstOrDefault(a=>a.AddressFamily==AddressFamily.InterNetwork);
            var six=addresses.FirstOrDefault(a=>a.AddressFamily==AddressFamily.InterNetworkV6);
            if(four==null||six==null)return;
            var v4=Reachable(four,target.Port);var v6=Reachable(six,target.Port);
            int first=Task.WaitAny(new Task[]{v4,v6},2000);
            if(first<0)return;
            var done=first==0?v4:v6;
            var alt=done==v4?v6:v4;
            if(!done.Result){if(!alt.Wait(1900)||!alt.Result)return;done=alt;}
            var prefer=done==v4?AddressFamily.InterNetwork:AddressFamily.InterNetworkV6;
            point.BindIPEndPointDelegate=delegate(ServicePoint p,IPEndPoint dest,int attempt){
                if(dest.AddressFamily!=prefer)throw new SocketException((int)SocketError.AddressFamilyNotSupported);
                return null;
            };
        }catch(Exception){} // DNS and platform failures fall back to normal connection handling.
    }
    internal static string Check(string key) {
        LabParts=false;
        Core();
        if(route.Kind==0 && (key.Length<20||key.Length>512))throw new Exception("请填写完整的实验室密钥。");
        if(route.ManualModel!=""){
            ModelCatalog.Manual(route.ManualModel);
            return "指定模型";
        }
        return ReadModels(key,route.Kind==0?2:0,Stopwatch.StartNew());
    }
    // Only the read-only laboratory handshake can be repeated. Never resubmit a turn.
    static string ReadModels(string key,int retries,Stopwatch timer){
        var request=(HttpWebRequest)WebRequest.Create(endpoint+"/models");
        if(key!="")request.Headers["Authorization"]="Bearer "+key;
        if(request.RequestUri.IsLoopback)request.Proxy=null;
        request.AllowAutoRedirect=false;
        request.Timeout=(int)Math.Max(1000L,26000L-timer.ElapsedMilliseconds);
        request.ReadWriteTimeout=request.Timeout;
        PreferReachableLabNetwork(request);
        request.AutomaticDecompression=DecompressionMethods.GZip|DecompressionMethods.Deflate;
        try {
            using(var response=(HttpWebResponse)request.GetResponse())
            using(var reader=new StreamReader(response.GetResponseStream())) {
                if(response.StatusCode!=HttpStatusCode.OK)throw new IOException("模型列表无法读取。请核对接口地址，暂不支持重定向。");
                char[] buf=new char[8192];var text=new StringBuilder();int count;
                while((count=reader.Read(buf,0,buf.Length))!=0){
                    text.Append(buf,0,count);
                    if(text.Length>4000000)throw new IOException("模型列表过大。请在自定义连接中直接指定模型。");
                }
                try{ModelCatalog.Read(text.ToString());}
                catch(ArgumentException){throw new IOException("接口未返回模型列表。请核对 /v1 地址，或在自定义连接中指定模型。");}
                LabParts=route.Kind==0 && !route.Chat && response.Headers["X-Bench-Upload"]=="parts-v1";
                return "已连接";
            }
        } catch(WebException error) {
            using(var reply=error.Response as HttpWebResponse){
                bool interrupted=error.Status==WebExceptionStatus.ConnectFailure||
                    error.Status==WebExceptionStatus.Timeout||error.Status==WebExceptionStatus.ConnectionClosed||
                    error.Status==WebExceptionStatus.ReceiveFailure||error.Status==WebExceptionStatus.KeepAliveFailure;
                int pause=LabGuard.RecoveryDelay(3-retries,timer.ElapsedMilliseconds);
                if(retries>0&&timer.ElapsedMilliseconds+pause<25000&&(reply!=null?LabGuard.Transient((int)reply.StatusCode):interrupted)){
                    if(reply!=null)reply.Close();
                    System.Threading.Thread.Sleep(pause);
                    return ReadModels(key,retries-1,timer);
                }
                if(reply!=null && reply.StatusCode==HttpStatusCode.Unauthorized)throw new Exception("密钥无效或已停用，请核对密钥和地址。");
                if(reply!=null && route.Kind>1 && (int)reply.StatusCode==404)throw new Exception("此接口不提供模型列表。请在上方填写具体模型 ID。");
                if(reply!=null)throw new Exception(LabGuard.Problem((int)reply.StatusCode));
                throw new Exception("无法连接"+route.Title+"。请检查网络与服务是否在线。");
            }
        }
    }
    public static string Sandbox(int permission) {
        return new[]{"read-only","workspace-write","danger-full-access"}[permission];
    }
    static void InstallRules(string home) {
        byte[] rules=Resource("agent.md");
        string path=Path.Combine(home,"AGENTS.md");
        if(!File.Exists(path)) { File.WriteAllBytes(path,rules);return; }
        var old=File.ReadAllBytes(path);
        if(old.SequenceEqual(rules))return;
        string block=Encoding.UTF8.GetString(rules).TrimStart('\uFEFF').Trim();
        string text=File.ReadAllText(path);
        if(text.Contains(block))return;
        string backup=path+".before-"+Guid.NewGuid().ToString("N");
        string tmp=path+"."+Guid.NewGuid().ToString("N");
        File.WriteAllText(tmp,text.TrimEnd()+"\n\n"+block+"\n",new UTF8Encoding(false));
        File.Replace(tmp,path,backup);
    }
    internal static ProcessStartInfo Configure(string url,string token,string folder,bool chat,int permission) {
        string home=Home;
        Directory.CreateDirectory(home);
        InstallRules(home);
        string settings=Encoding.UTF8.GetString(Resource("config.toml")).TrimStart('\uFEFF').Replace(templateUrl,url);
        if (!settings.Contains(url)) throw new Exception("连接配置错误。");
        settings="developer_instructions = \"你的助手名是炸酱面。被问及名字时使用这个名字。界面中模型的 BENCH 前缀仅是显示名，具体型号不变。\"\n"+settings.Replace("read-only",Sandbox(permission));
        // The native image skill and our dynamic tool have distinct lifecycles.
        // Old threads can lack dynamic tools. Never claim an image was created
        // unless the renderer actually returned it.
        if(chat&&!route.Chat)
            settings=settings.Replace("具体型号不变。","具体型号不变。若本轮有 bench_image，它是独立的 Image 工具。按需直接调用，内置图片工具的开关不代表它的状态。用户指定云端构图时不得用代码或本机代画，遵守停用绘图和仅讨论要求。未获得图片时如实说明原因。");
        if(chat)settings=settings.Replace("具体型号不变。","具体型号不变。用户要求三维模型、打印件或可旋转的实物文件时，交付真实可加载的三维几何文件。适配的形体优先用本轮可用的 bench_mesh，其余按需求用可用建模工具生成并验证。不可用 SVG、效果图、换扩展名或不相干的简单形体代替模型。需要实际画面时优先使用已注册的 bench_image，除非用户明确指定矢量等方式，否则不要用 SVG 或脚本代画。工具不可用时说清限制。");
        settings=settings.TrimEnd()+"\nstream_idle_timeout_ms = 600000\n";
        if (permission==2) settings=settings.Replace("on-request","never");
        settings=settings.Replace(ModelCatalog.Default,ModelCatalog.Model);
        if(!chat && ModelCatalog.Effort!="")settings="model_reasoning_effort = \""+ModelCatalog.Effort+"\"\n"+settings;
        if(permission!=2)settings+="\n[features]\nprefer_mxc = true\n";
        settings+=Extensions.Settings(home,route);
        string exe=Core();
        string vendor=Directory.GetParent(Path.GetDirectoryName(exe)).FullName;
        File.WriteAllText(Path.Combine(home,"config.toml"),settings,new UTF8Encoding(false));
        var info=new ProcessStartInfo(exe,chat?"--no-daemon app-server --listen stdio://":"--no-daemon") {
            UseShellExecute=false,WorkingDirectory=folder,CreateNoWindow=chat,
            RedirectStandardInput=chat,RedirectStandardOutput=chat,RedirectStandardError=chat
        };
        if(chat){info.StandardOutputEncoding=new UTF8Encoding(false);info.StandardErrorEncoding=new UTF8Encoding(false);}
        var env=info.EnvironmentVariables;
        foreach(string n in env.Keys.Cast<string>().ToArray())
            if(Regex.IsMatch(n,@"(?i)(?:^(?:OPENAI|CODEX|MAGPIE|ANTHROPIC|GEMINI|CLAUDE|BENCH|AGY|OLLAMA|AZURE_OPENAI|DASHSCOPE|DEEPSEEK)_|TOKEN|BEARER|COOKIE|CREDENTIAL|PRIVATE|PASSWORD|PASSWD|SECRET|AUTH|(?:^|_)KEY$|_API_KEY|ACCESS_KEY|^NODE_OPTIONS$|^PYTHONSTARTUP$)"))env.Remove(n);
        env["MAGPIE_LAB_KEY"]=token; // ephemeral loopback secret, excluded from child shells
        env["CODEX_HOME"]=home;
        env["BENCH_VIDEO_ENCODER"]=Assembly.GetExecutingAssembly().Location;
        env["CODEX_MANAGED_PACKAGE_ROOT"]=vendor;
        env["PATH"]=Path.Combine(vendor,"codex-path")+";"+env["PATH"];
        env["NO_PROXY"]="127.0.0.1,localhost";
        return info;
    }
    static readonly object traceGate = new object();
    public static void TraceConnection(string message) {
        lock(traceGate) TraceSerialized(message);
    }
    static void TraceSerialized(string message) {
        try {
            var path=Path.Combine(state,"connection.log");
            if(File.Exists(path)&&new FileInfo(path).Length>384000)File.WriteAllText(path,"");
            File.AppendAllText(path, DateTimeOffset.Now.ToString("yyyy-MM-dd HH:mm:ss zzz")+" "+message+Environment.NewLine);
        } catch(IOException){} catch(UnauthorizedAccessException){}
    }
    internal static bool SignalExisting(string name){
        try{
            using(var signal=System.Threading.EventWaitHandle.OpenExisting(name,System.Security.AccessControl.EventWaitHandleRights.Modify))return signal.Set();
        }catch(System.Threading.WaitHandleCannotBeOpenedException){return false;}
        catch(UnauthorizedAccessException){return false;}
    }
    internal static void RestoreWindow(Window window){
        if(window.Dispatcher.HasShutdownStarted||!window.IsLoaded)return;
        if(window.WindowState==WindowState.Minimized)window.WindowState=WindowState.Normal;
        window.Activate();
    }
    [STAThread] public static void Main() {
        // The CLI encoder is independent of the UI, saved connection and instance mutex.
        string[] args=Environment.GetCommandLineArgs().Skip(1).ToArray();
        if(args.Length>0&&args[0]=="--encode-video"){
            try{Environment.ExitCode=Task.Run(()=>VideoEncoder.Run(args)).GetAwaiter().GetResult();}
            catch(Exception ex){Console.Error.WriteLine("MP4 encoding failed: "+ex.GetType().Name);Environment.ExitCode=1;}
            return;
        }
        ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
        bool created;
        using(var mutex=new System.Threading.Mutex(true,@"Local\BenchDesktop4_"+slot,out created)) {
            string signalName=@"Local\BenchDesktop4_Activate_"+slot;
            if(!created){
                if(!SignalExisting(signalName))MessageBox.Show("已打开一个窗口。若正在更新，请先退出旧版，再双击新前端。","炸酱面");
                return;
            }
            try {
                Directory.CreateDirectory(state);
                var app=new Application();
                var shell=new Shell();
                using(var signal=new System.Threading.EventWaitHandle(false,System.Threading.EventResetMode.AutoReset,signalName)){
                    var listen=System.Threading.ThreadPool.RegisterWaitForSingleObject(signal,delegate(object stateObject,bool expired){
                        if(!app.Dispatcher.HasShutdownStarted)
                            app.Dispatcher.BeginInvoke(new Action(()=>RestoreWindow(shell.Window)));
                    },null,-1,false);
                    try{app.Run(shell.Window);}finally{listen.Unregister(null);}
                }
            } catch(Exception ex) {MessageBox.Show(ex.GetBaseException().Message,"炸酱面");}
        }
    }
}

