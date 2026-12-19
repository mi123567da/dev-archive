using System;
using System.IO;
using System.Text;
using System.Threading;
using Microsoft.Win32;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
class PwshThemeSync {
    const string Day = "Pwsh-Day-Composer.hlsl", Night = "Pwsh-Night-Composer.hlsl";
    const string Stop = @"Local\PwshThemeSync_7315_Stop";
    const string Root = @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
    static readonly string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState");
    static readonly string path = Path.Combine(dir, "settings.json");
    static readonly Regex prop = new Regex("(\"experimental\\.pixelShaderPath\"\\s*:\\s*\")Pwsh-(?:Day|Night)-Composer\\.hlsl\"");
    [DllImport("advapi32.dll")] static extern int RegNotifyChangeKeyValue(Microsoft.Win32.SafeHandles.SafeRegistryHandle key,bool subtree, int flags, Microsoft.Win32.SafeHandles.SafeWaitHandle evt, bool async);
    static bool Apply(bool day) {
        string file = day ? Day : Night;
        if (!File.Exists(Path.Combine(dir,file))) return false;
        byte[] raw=File.ReadAllBytes(path);
        var utf=new UTF8Encoding(false,true);
        string orig=utf.GetString(raw);
        if (!Regex.IsMatch(orig, "\"theme\"\\s*:\\s*\"system\"")) return false;
        if (prop.Matches(orig).Count!=2) return false;
        string s=prop.Replace(orig, m=>m.Groups[1].Value + file + "\"");
        if (s==orig) return true;
        string tmp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
        try {
            File.WriteAllBytes(tmp,utf.GetBytes(s));
            if(utf.GetString(File.ReadAllBytes(path))!=orig) throw new IOException();
            File.Replace(tmp,path,null);
        } finally { if(File.Exists(tmp))File.Delete(tmp); }
        return true;
    }
    static void Main(string[] args) {
        try {
            if(args.Length>0 && args[0]=="--stop") {
                using(var h=EventWaitHandle.OpenExisting(Stop))h.Set();
                return;
            }
            bool first;
            using(var mutex=new Mutex(true,@"Local\PwshThemeSync_7315",out first)){
                if(!first)return;
                using(var quit=new EventWaitHandle(false,EventResetMode.ManualReset,Stop))
                using(var changed=new AutoResetEvent(false))
                using(var key=Registry.CurrentUser.OpenSubKey(Root,false)) {
                    if(key==null)return;
                    int last=-1;
                    for(;;) {
                        if(RegNotifyChangeKeyValue(key.Handle,false,4,changed.SafeWaitHandle,true)!=0) return;
                        int theme=Convert.ToInt32(key.GetValue("AppsUseLightTheme",1));
                        if(theme!=last){
                            for(int i=0;i<6;i++){
                                try {if(Apply(theme!=0)){last=theme; break;}}
                                catch(IOException){} catch(UnauthorizedAccessException){}
                                if(quit.WaitOne(200))return;
                            }
                        }
                        if(WaitHandle.WaitAny(new WaitHandle[]{quit,changed})==0 || quit.WaitOne(100))return;
                    }
                }
            }
        } catch(Exception ex) {
            try{File.WriteAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"SyncError.txt"),DateTime.Now.ToString("s")+" "+ex.GetType().Name);}catch{}
        }
    }
}