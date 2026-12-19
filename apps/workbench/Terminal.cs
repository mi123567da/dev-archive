using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

public sealed partial class Shell {
    Process terminalChild;
    void SetupTerminal() {
        var button=Btn("OpenCli");
        button.Click+=async delegate{await OpenTerminal();};
        Window.PreviewKeyDown+=delegate(object sender,KeyEventArgs e){
            if(e.Handled||e.Key!=Key.T||Keyboard.Modifiers!=(ModifierKeys.Control|ModifierKeys.Shift)||!button.IsVisible)return;
            e.Handled=true;
            if(!e.IsRepeat&&button.IsEnabled)button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        };
    }

    // Share the already verified engine and local guard. No new config writes,
    // real key on the command line, shell expansion or implicit first prompt.
    ProcessStartInfo TerminalInfo() {
        var source=agentStart;
        if(source==null||!File.Exists(source.FileName)||!Directory.Exists(folder))
            throw new IOException("找不到引擎或当前工作目录。");
        string model=visible.Model==""?ModelCatalog.Model:visible.Model;
        var selected=ModelCatalog.Models.FirstOrDefault(m=>m.Id==model);
        string effort=visible.Effort??"";
        if(!ModelCatalog.Valid(model)||selected==null||!selected.Levels.Any(x=>x.Id==effort))
            throw new IOException("请重新选择模型和思考强度。");
        string args="--no-daemon --model "+model+" --sandbox "+Launcher.Sandbox(permission)+
            " --ask-for-approval "+(permission==2?"never":"on-request");
        if(effort!="")args+=" -c model_reasoning_effort="+effort;
        if(thread!=""&&turn==""){
            Guid branch;
            if(!Guid.TryParseExact(thread,"D",out branch)||branch==Guid.Empty)
                throw new IOException("无法确认原会话编号，请从新对话打开终端。");
            args+=" fork "+branch.ToString("D");
        }
        var info=new ProcessStartInfo(source.FileName,args){
            UseShellExecute=false,CreateNoWindow=false,WorkingDirectory=folder
        };
        info.EnvironmentVariables.Clear();
        foreach(string name in source.EnvironmentVariables.Keys)
            info.EnvironmentVariables[name]=source.EnvironmentVariables[name];
        return info;
    }

    async Task OpenTerminal() {
        Button button=Btn("OpenCli");
        if(terminalChild!=null||button.Tag!=null||!button.IsEnabled||closing||offline||rpc==null||guard==null||
            sending||stopping||IsDevelopment||!F<Grid>("Conversation").IsVisible)return;
        object lease=new object();
        button.Tag=lease;
        Rpc owner=rpc;
        Job origin=visible;
        bool fork=thread!=""&&turn=="";
        State();
        try{
            var info=TerminalInfo();
            using(var proc=Process.Start(info)){
                if(proc==null)throw new IOException("系统无法启动 Codex CLI。");
                terminalChild=proc;
                if(origin.Turn=="")StatusFor(origin,fork?"已打开 CLI 分支，原对话保留。":"已打开独立终端，请保留此窗口。");
                await Task.Run(()=>proc.WaitForExit());
                if(closing||rpc!=owner)return;
                if(origin.Turn==""&&visible==origin)
                    StatusFor(origin,proc.ExitCode==0?"终端已退出":"终端已退出（"+proc.ExitCode+"），原对话已保留。");
            }
            if(!offline&&!closing&&rpc==owner)await RefreshHistory();
        }catch(Exception e){
            if(!closing&&rpc==owner&&visible==origin)
                Status("终端操作未完成 · "+(e is IOException?Json.Clean(e.Message):"请检查 Codex 和工作目录。"));
        }finally{
            if(button.Tag==lease){button.Tag=null;terminalChild=null;}
            if(!closing)State();
        }
    }
}
