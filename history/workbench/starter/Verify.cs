using System;
using System.IO;
using System.Reflection;
using System.Diagnostics;
using System.Windows.Forms;
using System.Net;
class Verify {
    static Type launcher;
    static object Run(string method,params object[] args) {
        return launcher.GetMethod(method,BindingFlags.NonPublic|BindingFlags.Static).Invoke(null,args);
    }
    [STAThread] static int Main(string[] args) {
        ServicePointManager.SecurityProtocol=SecurityProtocolType.Tls12;
        var assembly=Assembly.LoadFile(Path.GetFullPath(args[0]));
        launcher=assembly.GetType("Launcher");
        string key=Run("Unlock",Console.ReadLine()).ToString();
        if (args[1]=="check") {
            Console.WriteLine(Run("Check",key));
            using(var form=(Form)Activator.CreateInstance(launcher)) {
                foreach(Control control in form.Controls) if(control.Bottom>form.ClientSize.Height || control.Right>form.ClientSize.Width) throw new Exception("layout");
            }
            return 0;
        }
        int agent=int.Parse(args[1]);
        int permission=int.Parse(args[2]);
        using(var guard=(IDisposable)Activator.CreateInstance(assembly.GetType("LabGuard"),args[3],key)) {
            var url=guard.GetType().GetField("Url").GetValue(guard);
            var token=guard.GetType().GetField("Token").GetValue(guard);
            var info=(ProcessStartInfo)Run("Configure",url,token,Environment.CurrentDirectory,agent,permission);
            if(info.EnvironmentVariables["MAGPIE_LAB_KEY"]==key) throw new Exception("secret exposed");
            if(args[4]=="config") return 0;
            info.Arguments+=agent==0?" exec --ephemeral --skip-git-repo-check --color never \"Reply exactly LAB_OK. Do not use tools.\"":" --no-tools --no-session --no-context-files -p \"Reply exactly LAB_OK. Do not use tools.\"";
            using(var process=Process.Start(info)) {process.WaitForExit();return process.ExitCode;}
        }
    }
}
