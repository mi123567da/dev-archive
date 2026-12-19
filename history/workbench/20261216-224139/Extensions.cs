using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Threading.Tasks;

internal static class Extensions {
    internal sealed class Entry{
        internal string Id,Label,Path;
        internal bool IsMcp;
    }
    static bool Normal(string dir) {
        try{return (File.GetAttributes(dir)&FileAttributes.ReparsePoint)==0;}
        catch{return false;}
    }
    internal static List<Entry> Available(){
        var list=new List<Entry>();
        // Only simple unauthenticated local URLs, or the official documentation server.
        // Never copy commands, header/env blocks, private providers, tokens or disabled servers.
        string toml="";
        try{toml=Route.Config();}catch(IOException){}catch(UnauthorizedAccessException){}
        foreach(Match m in Regex.Matches(toml,@"(?m)^\s*\[mcp_servers\.([A-Za-z0-9_-]{1,80})\][ \t]*\r?\n((?:(?!^[ \t]*\[)[^\n]*\n?)*)",RegexOptions.None,TimeSpan.FromSeconds(1))){
            string key=m.Groups[1].Value,block=m.Groups[2].Value;
            if(Regex.IsMatch(block,@"(?im)^[ \t]*(enabled\s*=\s*false|command|args|env|http_headers|bearer_token|headers|oauth|disabled_tools|enabled_tools|default_tools_approval_mode)"))continue;
            if(Regex.IsMatch(toml,@"(?m)^\s*\[mcp_servers\."+Regex.Escape(key)+@"\."))continue;
            string url=Route.Quoted(block,"url");Uri u;
            if(!Uri.TryCreate(url,UriKind.Absolute,out u)||u.UserInfo!=""||url.Length>190||!Regex.IsMatch(url,@"^https?://[A-Za-z0-9.:\[\]-]+/[A-Za-z0-9._/\-]*$"))continue;
            if(!Route.Local(u) && url!="https://developers.openai.com/mcp")continue;
            list.Add(new Entry{Id="mcp."+key,Label="MCP     "+key,Path=url,IsMcp=true});
        }
        foreach(string src in new[]{Route.UserCodex,Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".agents")}){
            string root=Path.Combine(src,"skills");
            if(!Directory.Exists(root)||!Normal(root))continue;
            try{
                foreach(string dir in Directory.GetDirectories(root).OrderBy(s=>s).Take(1500)){
                    string name=Path.GetFileName(dir);var f=Path.Combine(dir,"SKILL.md");
                    if(name.StartsWith(".")||!File.Exists(f)||!Normal(dir)||!Normal(f)||list.Any(x=>x.Id=="skill."+name))continue;
                    list.Add(new Entry{Id="skill."+name,Label="Skill     "+name,Path=dir});
                }
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        return list;
    }
    internal static List<Entry> Selected(Route a){
        if(!a.UseLocal||a.Selection.Length==0)return new List<Entry>();
        var list=Available().Where(x=>a.Selection.Contains(x.Id)).ToList();
        if(list.Count!=a.Selection.Distinct().Count())throw new IOException("有选中的扩展已不可用。请在「更多选项」中核对，或暂时关闭复用。");
        return list;
    }
    internal static string Settings(string home,Route a){
        var entries=Selected(a);
        a.SkillRoots=entries.Where(e=>!e.IsMcp).Select(e=>e.Path).ToArray();
        if(a.SkillRoots.Length>0 && !a.Gui)throw new IOException("复用指定技能需要聊天窗口，请切换打开方式。");
        var lines=new StringBuilder();
        foreach(var x in entries.Where(e=>e.IsMcp)){
            lines.Append("\n[mcp_servers.").Append(x.Id.Substring(4)).Append("]\nurl = \"").Append(x.Path).Append("\"\nstartup_timeout_sec = 20\ntool_timeout_sec = 100\n");
        }
        return lines.ToString();
    }
}
public sealed partial class Shell {
    readonly HashSet<string> extensions=new HashSet<string>();
    void InitExtensions(){
        F<CheckBox>("LocalTools").Checked+=delegate{RefreshExtensions();};
        F<CheckBox>("LocalTools").Unchecked+=delegate{RefreshExtensions();};
        Btn("SelectExtensions").Click+=delegate{
            try{ChooseExtensions();}catch{Label("Notice").Text="未能读取本机扩展。没有改动你的设置。";}
        };
    }
    void RefreshExtensions(){
        F<StackPanel>("LocalSelect").Visibility=F<CheckBox>("LocalTools").IsChecked==true?Visibility.Visible:Visibility.Collapsed;
        Btn("SelectExtensions").Content=extensions.Count==0?"选择扩展…":"已选 "+extensions.Count+" 项   ·   更改";
    }
    Window UtilityWindow(string name,double width,double height){
        var w=new Window{Owner=Window,Title=name,ShowInTaskbar=false,Width=Math.Min(width,SystemParameters.WorkArea.Width*.93),Height=Math.Min(height,SystemParameters.WorkArea.Height*.92),
            WindowStartupLocation=WindowStartupLocation.CenterOwner,FontFamily=Window.FontFamily,FontSize=14,Foreground=Window.Foreground,Background=Brushes.White,UseLayoutRounding=true};
        w.Resources[typeof(Button)]=Window.FindResource(typeof(Button));
        return w;
    }
    void ChooseExtensions(){
        var options=Extensions.Available();
        var w=UtilityWindow("选用本机扩展",492,594);
        var panel=new DockPanel{Margin=new Thickness(20)};
        var top=new StackPanel();
        var summary=new TextBlock{Text="本机扩展",FontSize=20,FontWeight=FontWeights.SemiBold};
        top.Children.Add(summary);
        top.Children.Add(new TextBlock{Text="从个人 Codex 目录读取技能和可复用的 HTTP 工具。只勾选可信项目，按原路径加载。",FontSize=13,TextWrapping=TextWrapping.Wrap,Foreground=ColorOf("#655F58"),Margin=new Thickness(0,6,0,13)});
        var query=new TextBox{Padding=new Thickness(8,6,8,6),ToolTip="筛选名称",VerticalContentAlignment=VerticalAlignment.Center};
        AutomationProperties.SetName(query,"筛选扩展");
        top.Children.Add(query);DockPanel.SetDock(top,Dock.Top);panel.Children.Add(top);
        var bottom=new DockPanel{Margin=new Thickness(0,12,0,0)};
        Button save=new Button{Content="应用选择",Style=(Style)Window.FindResource("primary"),MinWidth=104,Height=36,IsDefault=true};
        Button cancel=new Button{Content="取消",IsCancel=true,Padding=new Thickness(15,5,15,5),Margin=new Thickness(0,0,8,0)};
        DockPanel.SetDock(save,Dock.Right);bottom.Children.Add(save);DockPanel.SetDock(cancel,Dock.Right);bottom.Children.Add(cancel);
        var count=new TextBlock{VerticalAlignment=VerticalAlignment.Center,Foreground=ColorOf("#635C55"),FontSize=13};
        bottom.Children.Add(count);DockPanel.SetDock(bottom,Dock.Bottom);panel.Children.Add(bottom);
        var list=new StackPanel();var checks=new List<CheckBox>();
        var selection=new HashSet<string>(extensions.Where(x=>options.Any(o=>o.Id==x)));
        Action changed=()=>count.Text="已选择 "+selection.Count+" 项";changed();
        foreach(var x in options){
            var c=new CheckBox{Content=x.Label,ToolTip=x.Path,IsChecked=selection.Contains(x.Id),Margin=new Thickness(3,7,3,7),VerticalContentAlignment=VerticalAlignment.Center};
            c.Checked+=delegate{selection.Add(x.Id);changed();};
            c.Unchecked+=delegate{selection.Remove(x.Id);changed();};
            list.Children.Add(c);checks.Add(c);
        }
        TextBlock empty=new TextBlock{Margin=new Thickness(3,15,3,0),TextWrapping=TextWrapping.Wrap,Foreground=ColorOf("#726860"),
            Text="没有匹配的扩展。可在用户目录的 .codex\\skills 下添加技能，或在本机 Codex 中配置支持的 HTTP MCP。",Visibility=options.Count==0?Visibility.Visible:Visibility.Collapsed};
        list.Children.Add(empty);
        query.TextChanged+=delegate{
            foreach(var c in checks)c.Visibility=c.Content.ToString().IndexOf(query.Text.Trim(),StringComparison.OrdinalIgnoreCase)>=0?Visibility.Visible:Visibility.Collapsed;
            empty.Visibility=checks.Any(c=>c.Visibility==Visibility.Visible)?Visibility.Collapsed:Visibility.Visible;
        };
        var scroll=new ScrollViewer{Content=list,Margin=new Thickness(0,9,0,0),VerticalScrollBarVisibility=ScrollBarVisibility.Auto};panel.Children.Add(scroll);
        save.Click+=delegate{extensions.Clear();extensions.UnionWith(selection);RefreshExtensions();w.DialogResult=true;};
        w.Content=panel;w.Loaded+=delegate{query.Focus();};w.ShowDialog();
    }
    async Task ShowInventory(){
        var current=rpc;if(current==null)return;
        string here=thread;
        var lines=new List<string>();
        try{
            var answer=await current.Call("skills/list",new {cwds=new[]{folder},forceReload=true});
            if(current!=rpc||closing)return;
            foreach(var g in Json.Items(answer,"data"))foreach(var e in Json.Items(g,"skills")){
                if(Json.Str(e,"enabled")!="False")lines.Add("Skill    "+Json.Str(e,"name"));
            }
            var inventory=await current.Call("mcpServerStatus/list",new{detail="toolsAndAuthOnly",threadId=here==""?null:here});
            if(current!=rpc||closing)return;
            foreach(var m in Json.Items(inventory,"data")){
                int n=Json.Map(Json.Get(m,"tools")).Count;
                if(n==0)n=Json.Items(m,"tools").Length;
                lines.Insert(0,"MCP    "+Json.Str(m,"name")+"    ·    "+n+" 个工具");
            }
            var w=UtilityWindow("可用技能与工具",468,490);
            var list=new StackPanel{Margin=new Thickness(19,12,18,16)};
            list.Children.Add(new TextBlock{Text="技能与工具",FontWeight=FontWeights.SemiBold,FontSize=19,Margin=new Thickness(0,0,0,8)});
            list.Children.Add(new TextBlock{Text="按名称向助手提出要求即可使用。需要更改时，请到「连接与权限 → 更多选项」。",TextWrapping=TextWrapping.Wrap,Foreground=ColorOf("#68615A"),Margin=new Thickness(0,0,0,14)});
            foreach(string line in lines.DefaultIfEmpty("当前没有可用的扩展。"))list.Children.Add(new TextBlock{Text=line,Margin=new Thickness(0,5,0,5),TextWrapping=TextWrapping.Wrap});
            w.Content=new ScrollViewer{Content=list,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};w.ShowDialog();
        }catch(Exception e){if(current==rpc&&!closing)Status("未能读取可用扩展  ·  "+Cut(Json.Clean(e.Message),90));}
    }
    void ReviewChanges(){
        if(closing||string.IsNullOrEmpty(folder))return;
        try{ChangeReview.Open(Window,folder,Path.Combine(Launcher.state,"改动备份"),permission!=0&&!Running&&!sending&&!offline);}
        catch(Exception ex){Status("无法查看改动  ·  "+Cut(Json.Clean(ex.Message),130));}
    }
    async Task CompactNow(){
        var current=rpc;
        if(current==null||thread==""||turn!=""||sending||Launcher.route.Chat)return;
        var j=visible;sending=true;State();
        try{Status("正在整理对话上下文…");await current.Call("thread/compact/start",new {threadId=j.Id});}
        catch(Exception ex){if(!closing&&current==rpc)StatusFor(j,"无法整理上下文  ·  "+Cut(Json.Clean(ex.Message),110));}
        finally{if(!closing&&current==rpc){sending=false;State();}}
    }
}
