using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;
using System.Net;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Reflection;
using System.Web.Script.Serialization;

public class Launcher:Form {
    internal static readonly string root=Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
    internal static readonly string runtime=Path.Combine(root,"程序文件");
    internal const string templateUrl="https://example.invalid/v1";
    internal const string endpoint=templateUrl;
    internal static byte[] Resource(string name) {
        using (Stream input=Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
        using (var output=new MemoryStream()) { input.CopyTo(output);return output.ToArray(); }
    }
    internal static readonly string slot=Encoding.ASCII.GetString(Resource("slot"));
    internal static readonly string state=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"MagpieLabV2",slot);
    static readonly string saved=Path.Combine(state,"activation.bin");
    static readonly byte[] payload=Resource("payload");
    static readonly byte[] salt=payload.Take(16).ToArray();
    internal static string Unlock(string password) {
        if (slot=="通用" || slot=="Manual") return password.Trim();
        using (var kdf=new Rfc2898DeriveBytes(password.Trim().Replace("-","").ToUpperInvariant(),salt,180000,HashAlgorithmName.SHA256))
        using (var aes=Aes.Create()) {
            aes.Key=kdf.GetBytes(32);
            aes.IV=payload.Skip(16).Take(16).ToArray();
            using (var mac=new HMACSHA256(kdf.GetBytes(32))) {
                if (!mac.ComputeHash(payload,0,payload.Length-32).SequenceEqual(payload.Skip(payload.Length-32))) throw new Exception("激活码不正确，请核对密钥字母和激活码。");
            }
            return Encoding.UTF8.GetString(aes.CreateDecryptor().TransformFinalBlock(payload,32,payload.Length-64));
        }
    }
    internal static string Check(string key) {
        if (!key.StartsWith("sk-magpie-key-") || key.Length<26) throw new Exception("请填写有效密钥。");
        bool manual=slot=="Manual";
        var request=(HttpWebRequest)WebRequest.Create(endpoint+(manual?"/models":"/magpie/limit"));
        request.Headers["Authorization"]="Bearer "+key;
        request.AllowAutoRedirect=false;
        request.Timeout=15000;
        request.ReadWriteTimeout=15000;
        try {
            using(var response=request.GetResponse())
            using(var reader=new StreamReader(response.GetResponseStream())) {
                string text=reader.ReadToEnd();
                if (manual) {
                    if (!text.Contains("codex/gpt-6.3-astra")) throw new Exception("当前密钥不能使用指定模型。");
                    return "已连接";
                }
                dynamic data=new JavaScriptSerializer().DeserializeObject(text);
                if (data["key"]!="lab100-"+slot || data["limit"]["period"]!="total" || data["limit"]["costLimit"]!=100) throw new Exception("额度配置有变，请联系分发人。");
                decimal left=Convert.ToDecimal(data["limit"]["costLeft"]);
                if (left<=0 || data["limit"]["spent"]) throw new Exception("100 美元等值额度已用完。");
                return "已连接    剩余 $"+left.ToString("0.00")+" / $100";
            }
        } catch(WebException error) {
            var reply=error.Response as HttpWebResponse;
            if (reply!=null && reply.StatusCode==HttpStatusCode.Unauthorized) throw new Exception("密钥无效或已停用，请联系分发人。");
            throw new Exception("连接失败，请检查网络并确认笔记本中转在线。");
        }
    }
    internal static ProcessStartInfo Configure(string url,string token,string folder,int agent,int permission) {
        string home=Path.Combine(state,agent==0?"codex":"omp");
        Directory.CreateDirectory(home);
        string template=agent==0?"config.toml":"models.yml";
        string settings=Encoding.UTF8.GetString(Resource(template)).Replace(endpoint,url);
        if (!settings.Contains(url)) throw new Exception("连接配置错误。");
        string options=Encoding.UTF8.GetString(Resource("no-retry.yml"));
        if (agent==0) {
            string mode=new[]{"read-only","workspace-write","danger-full-access"}[permission];
            settings=settings.Replace("read-only",mode);
            if (permission==2) settings=settings.Replace("on-request","never");
        } else if (permission==2) options=options.Replace("always-ask","yolo");
        File.WriteAllText(Path.Combine(home,template),settings);
        string overlay=Path.Combine(home,"config.yml");
        if (agent==1) File.WriteAllText(overlay,options);
        string executable=Path.Combine(runtime,agent==0?@"codex\bin\codex.exe":"omp.exe");
        string arguments=agent==0?"--no-daemon":"--config \""+overlay+"\" --model magpie:codex/gpt-6.3-astra --no-extensions --no-skills --no-title --no-judge --no-spotlight";
        if (agent==1 && permission==0) arguments+=" --no-tools";
        var info=new ProcessStartInfo(executable,arguments){UseShellExecute=false,WorkingDirectory=folder};
        var env=info.EnvironmentVariables;
        foreach(string name in new[]{"OPENAI_API_KEY","OPENAI_BASE_URL","CODEX_API_KEY","CODEX_THREAD_ID","OMP_PROFILE"}) env.Remove(name);
        env["MAGPIE_LAB_KEY"]=token;
        env["CODEX_HOME"]=Path.Combine(state,"codex");
        env["PI_CODING_AGENT_DIR"]=Path.Combine(state,"omp");
        env["CODEX_MANAGED_PACKAGE_ROOT"]=Path.Combine(runtime,"codex");
        env["PATH"]=Path.Combine(runtime,@"codex\codex-path")+";"+env["PATH"];
        env["NO_PROXY"]="127.0.0.1,localhost";
        return info;
    }
    TextBox code=new TextBox{UseSystemPasswordChar=true};
    TextBox folder=new TextBox();
    ComboBox agent=new ComboBox(), permission=new ComboBox();
    CheckBox remember=new CheckBox{Text="仅在此 Windows 账户记住",Checked=true};
    Label status=new Label(),hint=new Label();
    Button start=new Button{Text="检测并启动",BackColor=Color.FromArgb(21,94,168),ForeColor=Color.White,FlatStyle=FlatStyle.Flat};
    bool busy;
    void Place(Control control,int left,int top,int width,int height) {
        control.SetBounds(left,top,width,height);
        Controls.Add(control);
    }
    void Caption(string text,int top) {Place(new Label{Text=text,ForeColor=Color.FromArgb(51,70,92)},24,top,480,24);}
    public Launcher() {
        Directory.CreateDirectory(state);
        bool manual=slot=="Manual";
        Text=manual?"Magpie · 通用版 2.1":"密钥 "+slot+"  ·  额度 100 刀";
        Font=new Font("Microsoft YaHei UI",10);
        BackColor=Color.FromArgb(246,249,252);
        ClientSize=new Size(540,465);
        AutoScaleMode=AutoScaleMode.Dpi;
        StartPosition=FormStartPosition.CenterScreen;
        FormBorderStyle=FormBorderStyle.FixedDialog;
        MaximizeBox=false;
        Place(new Label{Text=Text,Font=new Font(Font.FontFamily,16,FontStyle.Bold),ForeColor=Color.FromArgb(20,62,105)},22,15,490,36);
        Caption(manual?"输入 Magpie 密钥":"输入分发人提供的激活码",63);
        Place(code,24,89,247,31);
        Place(remember,282,87,235,32);
        Caption("工作文件夹",132);
        folder.Text=Path.Combine(state,"工作区");
        string recent=Path.Combine(state,"last-folder.txt");
        if (File.Exists(recent) && Directory.Exists(File.ReadAllText(recent))) folder.Text=File.ReadAllText(recent);
        Directory.CreateDirectory(folder.Text);
        Place(folder,24,158,397,32);
        Button browse=new Button{Text="选择…"};
        Place(browse,430,156,86,32);
        browse.Click+=delegate{using(var picker=new FolderBrowserDialog()){if(picker.ShowDialog()==DialogResult.OK)folder.Text=picker.SelectedPath;}};
        Caption("客户端和本次权限",202);
        agent.DropDownStyle=permission.DropDownStyle=ComboBoxStyle.DropDownList;
        Place(agent,24,230,165,32);
        Place(permission,199,230,317,32);
        agent.Items.AddRange(new object[]{"Codex CLI","OMP"});
        agent.SelectedIndexChanged+=delegate {
            permission.Items.Clear();
            permission.Items.AddRange(agent.SelectedIndex==0?new object[]{"只读","工作区可写，按需确认","完全访问，不再询问"}:new object[]{"仅对话，禁用工具","使用工具前询问","完全访问，不再询问"});
            permission.SelectedIndex=-1;
            hint.Text="请选择权限。仅处理允许发往外部模型的内容。";
        };
        permission.SelectedIndexChanged+=delegate{
            hint.Text=permission.SelectedIndex==2?"完全访问可在当前用户权限内执行命令、修改或删除文件。":"仅处理允许发往外部模型的内容。";
        };
        agent.SelectedIndex=0;
        Place(hint,24,271,495,46);
        Place(start,24,321,492,48);
        Place(status,24,384,494,66);
        status.Text="失败后停止转发，请检查原因再手动启动。";
        if (File.Exists(saved)) {
            try {code.Text=Encoding.UTF8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(saved),salt,DataProtectionScope.CurrentUser));}
            catch {status.Text="请重新输入激活信息。";}
        }
        remember.CheckedChanged+=delegate{if(!remember.Checked && File.Exists(saved))File.Delete(saved);};
        start.Click+=async delegate{await Launch();};
        FormClosing+=delegate(object sender,FormClosingEventArgs args){if(busy){args.Cancel=true;status.Text="请先退出客户端，再关闭本窗口。";}};
        AcceptButton=start;
    }
    async Task Launch() {
        if (busy)return;
        int choice=permission.SelectedIndex,app=agent.SelectedIndex;
        if(choice<0){status.Text="请先选择本次权限。";return;}
        if(!Directory.Exists(folder.Text)){status.Text="请选择存在的工作文件夹。";return;}
        string password=code.Text;
        if(string.IsNullOrWhiteSpace(password)){status.Text="请填写激活信息。";return;}
        busy=true;
        foreach(Control item in Controls) if(!(item is Label))item.Enabled=false;
        try {
            status.Text="正在检测连接…";
            string key=await Task.Run(()=>Unlock(password));
            string message=await Task.Run(()=>Check(key));
            if(remember.Checked) File.WriteAllBytes(saved,ProtectedData.Protect(Encoding.UTF8.GetBytes(password),salt,DataProtectionScope.CurrentUser));
            using(var guard=new LabGuard(endpoint,key)) {
                guard.Error+=reason=>BeginInvoke(new Action(()=>status.Text="本次连接已停止："+reason+"。请先退出客户端。"));
                var info=Configure(guard.Url,guard.Token,folder.Text,app,choice);
                File.WriteAllText(Path.Combine(state,"last-folder.txt"),folder.Text);
                using(var process=Process.Start(info)) {
                    status.Text=message+"\n客户端运行中，请保留此窗口。";
                    await Task.Run(()=>process.WaitForExit());
                    status.Text=process.ExitCode==0?"客户端已退出。":"客户端已停止，请检查连接、权限和额度后再手动启动。";
                }
            }
        } catch(Exception error){status.Text=error.Message;}
        finally {
            busy=false;
            foreach(Control item in Controls)item.Enabled=true;
            permission.SelectedIndex=-1;
        }
    }
    [STAThread] public static void Main() {
        ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
        bool created;
        using(var mutex=new System.Threading.Mutex(true,@"Local\MagpieLabV2_"+slot,out created)) {
            if (!created) {MessageBox.Show("此密钥的启动窗口已经打开。");return;}
            Application.EnableVisualStyles();
            Application.Run(new Launcher());
        }
    }
}
