using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

public sealed partial class Shell {
    readonly List<string> imports=new List<string>();
    readonly string sourceSettings=Path.Combine(Launcher.state,"search-local-agents.flag");
    bool otherSources;
    Window library;
    readonly SemaphoreSlim archiveReader=new SemaphoreSlim(1,1);
    async Task<T> ArchiveWork<T>(CancellationToken token,Func<T> work){
        // Only one deserializer at a time, including a newly reopened dialog.
        await archiveReader.WaitAsync(token).ConfigureAwait(false);
        try{return await Task.Run(work,token).ConfigureAwait(false);}
        finally{archiveReader.Release();}
    }
    void InitArchiveSearch(){otherSources=File.Exists(sourceSettings);}
    static void At(Grid grid,FrameworkElement child,int row,int col=0,int span=1){
        Grid.SetRow(child,row);Grid.SetColumn(child,col);Grid.SetColumnSpan(child,span);grid.Children.Add(child);
    }
    Button ActionButton(string label){
        return new Button{Content=label,Margin=new Thickness(5,0,0,0),Background=ColorOf("#F5F2EE"),Padding=new Thickness(12,7,12,7),FontSize=13};
    }
    void OpenArchiveSearch(){
        if(library!=null){library.Activate();return;}
        var area=SystemParameters.WorkArea;
        var win=library=new Window{Owner=Window,Title="搜索聊天记录",ShowInTaskbar=false,Icon=Window.Icon,
            Width=Math.Min(982,area.Width*.94),Height=Math.Min(674,area.Height*.91),MinWidth=Math.Min(690,area.Width*.93),
            MinHeight=Math.Min(415,area.Height*.9),FontFamily=Window.FontFamily,Background=Brushes.White,Foreground=ColorOf("#292726"),
            WindowStartupLocation=WindowStartupLocation.CenterOwner};
        win.Resources[typeof(Button)]=Window.FindResource(typeof(Button));
        win.Resources["primary"]=Window.FindResource("primary");
        var root=new Grid{Margin=new Thickness(20,14,20,16)};
        win.Content=root;
        foreach(int width in new[]{265,0})root.ColumnDefinitions.Add(new ColumnDefinition{Width=width==0?new GridLength(1,GridUnitType.Star):new GridLength(width)});
        for(int n=0;n<5;n++)root.RowDefinitions.Add(new RowDefinition{Height=n==3?new GridLength(1,GridUnitType.Star):GridLength.Auto});
        var header=new DockPanel{Margin=new Thickness(0,0,0,12)};
        var add=ActionButton("导入记录…");DockPanel.SetDock(add,Dock.Right);header.Children.Add(add);
        var ext=new CheckBox{Content="包含其他本机 Agent",IsChecked=otherSources,VerticalAlignment=VerticalAlignment.Center,FontSize=13,VerticalContentAlignment=VerticalAlignment.Center,Margin=new Thickness(12,0,10,0),ToolTip="查找当前用户的 Codex、Claude Code、Gemini CLI 和 OpenCode 可读记录"};
        DockPanel.SetDock(ext,Dock.Right);header.Children.Add(ext);
        header.Children.Add(new TextBlock{Text="搜索聊天记录",FontSize=20,FontWeight=FontWeights.SemiBold,VerticalAlignment=VerticalAlignment.Center});
        At(root,header,0,0,2);
        var query=new TextBox{Name="Query",Text=Search.Text,FontSize=15,BorderThickness=new Thickness(0),Background=Brushes.Transparent,Padding=new Thickness(0,4,0,4)};
        var hint=new TextBlock{Text="搜索标题或消息正文",IsHitTestVisible=false,Foreground=ColorOf("#918982"),VerticalAlignment=VerticalAlignment.Center};
        var fields=new Grid();fields.Children.Add(query);fields.Children.Add(hint);
        At(root,new Border{BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(10),Padding=new Thickness(12,5,12,5),BorderBrush=ColorOf("#E2B3A7"),Child=fields},1,0,2);
        var count=new TextBlock{Text="正在读取本机记录…",Foreground=ColorOf("#786E68"),Margin=new Thickness(2,10,0,10),FontSize=12,TextWrapping=TextWrapping.Wrap};
        At(root,count,2,0,2);
        var list=new ListBox{Name="Results",BorderThickness=new Thickness(0),Background=ColorOf("#F8F6F3"),Padding=new Thickness(4),HorizontalContentAlignment=HorizontalAlignment.Stretch};
        ScrollViewer.SetHorizontalScrollBarVisibility(list,ScrollBarVisibility.Disabled);
        At(root,list,3);
        var text=new TextBox{Name="Transcript",IsReadOnly=true,IsUndoEnabled=false,BorderThickness=new Thickness(0),TextWrapping=TextWrapping.Wrap,FontSize=14,Padding=new Thickness(16,6,4,8),VerticalScrollBarVisibility=ScrollBarVisibility.Auto,SelectionBrush=ColorOf("#F59B81")};
        TextBlock.SetLineHeight(text,23);At(root,text,3,1);
        var footer=new DockPanel{Margin=new Thickness(0,12,0,0)};
        var resume=ActionButton("接着聊");resume.Name="ResumeHistory";
        System.Windows.Automation.AutomationProperties.SetAutomationId(resume,"ResumeHistory");
        resume.Visibility=Visibility.Collapsed;resume.IsEnabled=false;
        DockPanel.SetDock(resume,Dock.Right);footer.Children.Add(resume);
        var paste=ActionButton("引用选中内容");paste.IsEnabled=false;paste.ToolTip="插入当前草稿，不会自动发送";DockPanel.SetDock(paste,Dock.Right);footer.Children.Add(paste);
        var next=ActionButton("下一个匹配");DockPanel.SetDock(next,Dock.Right);footer.Children.Add(next);
        footer.Children.Add(new TextBlock{FontSize=12,TextWrapping=TextWrapping.Wrap,Foreground=ColorOf("#716A63"),VerticalAlignment=VerticalAlignment.Center,Text="只读搜索 · 接着聊会复制当前选中的旧会话"});
        At(root,footer,4,0,2);
        CancellationTokenSource pending=null,preview=null;
        Func<string,string> display=s=>Json.Clean(UserText(s));
        var cache=new LocalHistory.SearchCache(display);
        string needle="";
        Action<bool> locate=advance=>{
            if(needle=="")return;
            int i=advance?text.SelectionStart+Math.Max(1,text.SelectionLength):0;
            int at=text.Text.IndexOf(needle,Math.Min(text.Text.Length,i),StringComparison.OrdinalIgnoreCase);
            if(at<0&&advance)at=text.Text.IndexOf(needle,StringComparison.OrdinalIgnoreCase);
            if(at>=0){text.Select(at,needle.Length);int line=text.GetLineIndexFromCharacterIndex(at);if(line>=0)text.ScrollToLine(Math.Max(0,line-2));}
        };
        next.Click+=delegate{locate(true);text.Focus();};
        text.IsInactiveSelectionHighlightEnabled=true;
        text.SelectionChanged+=delegate{paste.IsEnabled=text.SelectionLength!=0&&!sending;};
        paste.Click+=delegate{
            if(sending||text.SelectionLength==0)return;
            string selected=text.SelectedText;
            win.Close();visible.ManualChat=true;
            Input.SelectedText="\n> "+selected.Replace("\r","").Replace("\n","\n> ")+"\n";
            Input.CaretIndex=Input.SelectionStart+Input.SelectionLength;Input.Focus();
        };
        resume.Click+=async delegate{
            var selected=list.SelectedItem as ListBoxItem;
            if(selected==null||closing||sending||offline||rpc==null||!resume.IsEnabled)return;
            var entry=selected.Tag as LocalHistory.Entry;
            if(entry==null)return;
            var found=recentItems.FirstOrDefault(v=>v.Id==LocalHistory.ThreadKey(entry));
            if(entry.Source=="炸酱面"&&found!=null){
                win.Close();await OpenRecent(found);return;
            }
            if(entry.Source!="炸酱面 3")return;
            resume.IsEnabled=false;
            win.Close();
            await ContinuePrevious(entry);
        };
        list.SelectionChanged+=async delegate{
            resume.IsEnabled=false;resume.Visibility=Visibility.Collapsed;
            if(preview!=null)preview.Cancel();
            var row=list.SelectedItem as ListBoxItem;
            text.Clear();
            if(row==null||library!=win)return;
            var item=(LocalHistory.Entry)row.Tag;
            var index=cache;
            var source=preview=new CancellationTokenSource();var token=source.Token;
            try{
                string result=await ArchiveWork(token,()=>{
                    var sb=new StringBuilder();
                    foreach(var line in LocalHistory.Read(item,token,index)){
                        token.ThrowIfCancellationRequested();
                        sb.AppendLine(line.Role=="user"?"你":item.Source+"  ·  助手");
                        sb.AppendLine(display(line.Text)).AppendLine();
                    }
                    return sb.ToString();
                });
                if(token.IsCancellationRequested||preview!=source||library!=win)return;
                if(result.Length!=0&&!sending&&!closing&&!offline&&rpc!=null){
                    string id=LocalHistory.ThreadKey(item);
                    bool older=item.Source=="炸酱面 3";
                    if(id!=""&&(older||item.Source=="炸酱面"&&recentItems.Any(v=>v.Id==id))){
                        resume.Content=older?"接着聊":"打开对话";
                        resume.ToolTip=older?"在当前工作区创建副本，原对话保持不变。下次发送会使用旧上下文。":"返回当前工作区的原对话";
                        resume.Visibility=Visibility.Visible;resume.IsEnabled=true;
                    }
                }
                text.Text=result.Length==0?"记录已变更、已移动或没有可显示的消息。请重新搜索。":result;text.ScrollToHome();
                await win.Dispatcher.InvokeAsync(new Action(()=>{if(preview==source&&library==win&&!token.IsCancellationRequested)locate(false);}));
            }catch(OperationCanceledException){}
            catch{if(preview==source&&library==win&&!token.IsCancellationRequested)text.Text="记录无法读取。可从原软件导出后重新导入。";}
            finally{if(preview==source)preview=null;source.Dispose();}
        };
        Func<bool,Task> refresh=async typing=>{
            if(library!=win)return;
            if(pending!=null)pending.Cancel();
            if(preview!=null)preview.Cancel();
            var source=pending=new CancellationTokenSource();var token=source.Token;
            var index=cache;
            var targets=imports.ToArray();var include=otherSources;
            string q=query.Text.Trim();needle=q;hint.Visibility=q==""?Visibility.Visible:Visibility.Hidden;next.IsEnabled=q!="";
            resume.IsEnabled=false;resume.Visibility=Visibility.Collapsed;
            count.Text="正在搜索本机记录…";list.Items.Clear();text.Clear();
            try{
                if(typing)await Task.Delay(160,token);
                var entries=await ArchiveWork(token,()=>LocalHistory.Find(q,targets,include,token,index));
                if(token.IsCancellationRequested||pending!=source||library!=win)return;
                foreach(var item in entries){
                    var card=new StackPanel{Margin=new Thickness(7,6,7,6)};
                    card.Children.Add(new TextBlock{Text=Cut(Json.Clean(item.Title),80),FontSize=13.5,TextTrimming=TextTrimming.CharacterEllipsis,Foreground=ColorOf("#302C29")});
                    card.Children.Add(new TextBlock{Text=item.Source+"   ·   "+item.Updated.ToString("yyyy-MM-dd HH:mm"),FontSize=11.5,Foreground=ColorOf("#746C65"),Margin=new Thickness(0,4,0,0)});
                    list.Items.Add(new ListBoxItem{Tag=item,Content=card,ToolTip=item.Source+" · "+Json.Clean(Path.GetFileName(item.Path)),HorizontalContentAlignment=HorizontalAlignment.Stretch});
                }
                count.Text=entries.Count+" 条匹配   ·   "+(include?"含其他 Agent":"含炸酱面 3.x")+"   ·   搜索近期可读记录，大文件或加密会话可能略过";
                if(list.Items.Count!=0)list.SelectedIndex=0;
                else text.Text="没有找到匹配的对话。\n\n可勾选其他本机 Agent，或导入对话导出文件。\n支持 JSON、JSONL、Markdown 和 TXT。";
            }catch(OperationCanceledException){}catch{if(pending==source&&library==win&&!token.IsCancellationRequested)count.Text="读取失败，请检查导出格式和文件权限。";}
            finally{if(pending==source)pending=null;source.Dispose();}
        };
        query.TextChanged+=async delegate{await refresh(true);};
        query.KeyDown+=delegate(object o,KeyEventArgs e){if(e.Key==Key.Enter){locate(true);e.Handled=true;}};
        ext.Click+=async delegate{
            otherSources=ext.IsChecked==true;
            try{if(otherSources)File.WriteAllText(sourceSettings,"enabled");else if(File.Exists(sourceSettings))File.Delete(sourceSettings);}catch{}
            cache=new LocalHistory.SearchCache(display);
            await refresh(false);
        };
        add.Click+=async delegate{
            var dlg=new OpenFileDialog{Multiselect=true,Title="选择聊天导出文件",Filter="聊天记录|*.json;*.jsonl;*.md;*.markdown;*.txt"};
            if(dlg.ShowDialog(win)!=true)return;
            foreach(string p in dlg.FileNames)if(!imports.Contains(p,StringComparer.OrdinalIgnoreCase)&&imports.Count<64)imports.Add(p);
            cache=new LocalHistory.SearchCache(display);
            if(query.Text.Length!=0)query.Clear();else await refresh(false);
        };
        win.PreviewKeyDown+=delegate(object sender,KeyEventArgs e){
            if(e.Key==Key.Escape){win.Close();e.Handled=true;}
            if(e.Key==Key.F&&Keyboard.Modifiers==ModifierKeys.Control){query.Focus();query.SelectAll();e.Handled=true;}
        };
        win.Closed+=delegate{
            if(library==win)library=null;
            if(pending!=null)pending.Cancel();
            if(preview!=null)preview.Cancel();
            cache=null;
        };
        win.Loaded+=async delegate{query.Focus();query.SelectAll();await refresh(false);};
        win.ShowDialog();
    }
    async Task ContinuePrevious(LocalHistory.Entry entry){
        var current=rpc;
        if(current==null||closing||sending||offline)return;
        string home=Launcher.Home,workspace=folder;
        sending=true;State();Status("正在打开旧对话副本…");
        try{
            object reply;
            using(var staged=await Task.Run(()=>LocalHistory.StagePrevious(entry,home))){
                if(current!=rpc||closing||offline||workspace!=folder||home!=Launcher.Home)return;
                reply=await current.Call("thread/fork",new{
                    threadId=LocalHistory.ThreadKey(entry),path=staged.Name,cwd=workspace,
                    runtimeWorkspaceRoots=new[]{workspace},modelProvider="magpie",model=ModelCatalog.Model,
                    sandbox=Launcher.Sandbox(permission),approvalPolicy=permission==2?"never":"on-request",
                    ephemeral=false,excludeTurns=true,deferGoalContinuation=true});
            }
            if(current!=rpc||closing||offline)return;
            var info=Json.Get(reply,"thread");
            string id=Json.Str(info,"id");
            Guid test;
            if(!Guid.TryParse(id,out test)||id==LocalHistory.ThreadKey(entry)||jobs.ContainsKey(id))
                throw new IOException("旧会话副本编号无效。");
            string name=Cut(Json.Clean(entry.Title),80);
            ++scopeRequest;scope="全部";Search.Clear();
            await Resume(id,name);
            if(current==rpc&&!closing&&!offline&&visible.Id==id){
                Pin(visible);Status("旧对话副本 · 原记录已保留，发送时将包含历史上下文");
                Input.Focus();
            }
        }catch(PathTooLongException){
            if(current==rpc&&!closing)Status("本机的会话保存路径过长，原记录已保留。可在全文搜索中引用文字。");
        }catch(Exception){
            if(current==rpc&&!closing)Status("无法创建旧对话副本。原记录已保留，可在全文搜索中选中文字引用。");
        }finally{if(current==rpc&&!closing){sending=false;State();}}
    }
    void SentImages(Job j,IEnumerable<string> paths){
        var row=new WrapPanel{HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(60,0,0,10)};
        foreach(var name in paths.Where(x=>!String.IsNullOrWhiteSpace(x)).Take(24)){
            string p=name,label="图片",reason="格式不支持或读取失败";
            try{
                if(p.Length<3||p[1]!=':'||(p[2]!='\\'&&p[2]!='/')||p.IndexOf(':',2)>=0||!PictureFile(p))continue;
                label=Path.GetFileName(p);
                if(new DriveInfo(p.Substring(0,3)).DriveType==DriveType.Network)continue;
                var info=new FileInfo(p);
                if(!info.Exists)reason="文件已移动或无法访问";
                else if((info.Attributes&(FileAttributes.ReparsePoint|FileAttributes.Offline))!=0)reason="文件不在本机或无法访问";
                else if(info.Length>24L*1024*1024)reason="图片超过 24 MiB";
                else{
                    var thumb=new Image{Source=LoadDrawing(p,260),MaxWidth=144,MaxHeight=106,Stretch=Stretch.Uniform};
                    var b=new Button{Content=thumb,Padding=new Thickness(3),Margin=new Thickness(3),ToolTip="单击查看原图"};
                    b.Click+=delegate{PreviewDrawing(j,p);};row.Children.Add(b);continue;
                }
            }catch{ /* Keep the attachment visible without exposing its path or exception. */ }
            var note=new TextBlock{Text=label+"\n图片不可用 · "+reason,MaxWidth=180,TextWrapping=TextWrapping.Wrap,
                Foreground=ColorOf("#716A63"),FontSize=12,Margin=new Thickness(7,5,7,5)};
            row.Children.Add(new Border{Child=note,Background=ColorOf("#F8F6F3"),CornerRadius=new CornerRadius(6),Margin=new Thickness(3)});
        }
        if(row.Children.Count>0){j.Messages.Children.Add(row);Scroll(j);}
    }
}

