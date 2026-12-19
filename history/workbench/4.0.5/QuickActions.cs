using System;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

public sealed partial class Shell {
    void SetupQuickActions() {
        SetupTerminal();
        Window.PreviewKeyDown-=QuickActionsKey;
        Window.PreviewKeyDown+=QuickActionsKey;
    }

    void QuickActionsKey(object sender,KeyEventArgs e) {
        if(e.Handled || e.Key!=Key.P || e.KeyboardDevice.Modifiers!=ModifierKeys.Control ||
           !F<Grid>("Conversation").IsVisible)return;
        e.Handled=true;
        if(!e.IsRepeat)new QuickPanel(this).Open();
    }

    // Keep the query in its own input scope. In particular, pasting here must
    // never reach the conversation's attachment or send handlers.
    sealed class QuickPanel {
        sealed class Entry {
            public FrameworkElement Source;
            public Button Row;
            public KeyGesture Shortcut;
            public string Keywords;
            public Func<bool> Available;
            public Action Run;
        }
        readonly Shell shell;
        readonly Window win;
        readonly Border surface;
        readonly TextBox query=new TextBox{Name="QuickQuery",FontSize=16,BorderThickness=new Thickness(0),
            Background=Brushes.Transparent,VerticalContentAlignment=VerticalAlignment.Center};
        readonly TextBlock hint=new TextBlock{Text="搜索常用操作",IsHitTestVisible=false,VerticalAlignment=VerticalAlignment.Center};
        readonly StackPanel rows=new StackPanel{Name="QuickResults"};
        readonly TextBlock empty=new TextBlock{Text="没有匹配的操作",HorizontalAlignment=HorizontalAlignment.Center,
            Margin=new Thickness(0,22,0,0),Visibility=Visibility.Collapsed};
        readonly List<Entry> entries=new List<Entry>();
        readonly Brush muted,accent,selected;
        Entry current,chosen,stop;
        string confirmTurn;
        Button confirm;

        public QuickPanel(Shell owner) {
            shell=owner;
            muted=shell.ColorOf("#706A65");accent=shell.ColorOf("#B03322");selected=shell.ColorOf("#FDF1EE");
            var host=shell.Window;
            var area=SystemParameters.WorkArea;
            win=new Window{Owner=host,Title="常用操作",ShowInTaskbar=false,WindowStyle=WindowStyle.None,
                ResizeMode=ResizeMode.NoResize,WindowStartupLocation=WindowStartupLocation.CenterOwner,
                AllowsTransparency=true,Background=new SolidColorBrush(Color.FromArgb(9,28,21,18)),UseLayoutRounding=true,
                Width=Math.Max(1,host.ActualWidth),Height=Math.Max(1,host.ActualHeight),
                FontFamily=host.FontFamily,FontSize=14,Foreground=host.Foreground};
            win.Resources[typeof(Button)]=host.FindResource(typeof(Button));
            KeyboardNavigation.SetTabNavigation(win,KeyboardNavigationMode.Cycle);
            var body=new DockPanel{Margin=new Thickness(10,8,10,8)};
            var frame=new Grid{Margin=new Thickness(14)};
            frame.Children.Add(new Border{Background=Brushes.White,CornerRadius=new CornerRadius(16),
                Effect=new System.Windows.Media.Effects.DropShadowEffect{BlurRadius=18,ShadowDepth=2,Opacity=.16}});
            surface=new Border{Background=Brushes.White,BorderBrush=shell.ColorOf("#E4DFD8"),
                BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(16),Child=body};
            frame.Children.Add(surface);
            // ShowDialog disables the owner, so a small window cannot see outside clicks.
            // A translucent owner-sized hit area dismisses the panel without clicking through.
            var dismiss=new Grid{Background=Brushes.Transparent,Name="QuickBackdrop"};
            frame.HorizontalAlignment=HorizontalAlignment.Center;
            frame.VerticalAlignment=VerticalAlignment.Center;
            frame.Width=Math.Max(1,Math.Min(572,.95*Math.Min(host.ActualWidth,area.Width))-28);
            frame.Height=Math.Max(1,Math.Min(486,.94*Math.Min(host.ActualHeight,area.Height))-28);
            dismiss.Children.Add(frame);win.Content=dismiss;
            dismiss.PreviewMouseDown+=delegate(object sender,MouseButtonEventArgs e){
                if(!InsideCard(e.GetPosition(surface))){e.Handled=true;Dismiss();}
            };
            dismiss.PreviewTouchDown+=delegate(object sender,TouchEventArgs e){
                if(!InsideCard(e.GetTouchPoint(surface).Position)){e.Handled=true;Dismiss();}
            };
            bool leaving=false;
            win.Closing+=delegate{leaving=true;};
            win.Deactivated+=delegate{
                if(leaving||!win.IsVisible)return;
                win.Dispatcher.BeginInvoke(new Action(delegate{
                    if(!leaving&&win.IsVisible&&!win.IsActive)Dismiss();
                }));
            };

            var bar=new DockPanel{Margin=new Thickness(10,0,0,7),Height=42};
            var esc=new Button{Content="Esc",FontSize=12,Foreground=muted,ToolTip="关闭常用操作",
                VerticalAlignment=VerticalAlignment.Center,Padding=new Thickness(9,4,9,4),Background=shell.ColorOf("#F7F5F2")};
            AutomationProperties.SetName(esc,"关闭常用操作");
            esc.Click+=delegate{win.Close();};
            DockPanel.SetDock(esc,Dock.Right);bar.Children.Add(esc);
            bar.Children.Add(new System.Windows.Shapes.Path{Data=Geometry.Parse("M15,9 A6,6 0 1 1 3,9 A6,6 0 1 1 15,9 M13.5,13.5 L18,18"),
                Stroke=muted,StrokeThickness=1.7,Width=21,Height=21,VerticalAlignment=VerticalAlignment.Center});
            var field=new Grid{Margin=new Thickness(9,0,8,0)};
            hint.Foreground=muted;hint.Margin=new Thickness(2,0,0,0);
            AutomationProperties.SetName(query,"搜索常用操作");
            field.Children.Add(hint);field.Children.Add(query);bar.Children.Add(field);
            DockPanel.SetDock(bar,Dock.Top);body.Children.Add(bar);
            var footer=new Border{BorderBrush=shell.ColorOf("#EEEAE5"),BorderThickness=new Thickness(0,1,0,0),
                Padding=new Thickness(9,8,9,4),Child=new TextBlock{Foreground=muted,FontSize=12,
                    Text="↑ ↓ 选择     Enter 执行     Alt 组合键仅在面板内有效",TextWrapping=TextWrapping.Wrap}};
            DockPanel.SetDock(footer,Dock.Bottom);body.Children.Add(footer);
            empty.Foreground=muted;rows.Children.Add(empty);
            body.Children.Add(new ScrollViewer{Content=rows,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,Focusable=false});

            // Ctrl+N and Ctrl+K are also available with the sidebar collapsed.
            AddButton("NewChat","新对话","新建 聊天 new chat",Key.N,true);
            AddButton("SearchAll","搜索对话","搜索聊天记录 全文 历史 查找 search history",Key.K,true);
            if(!shell.IsDevelopment)
                AddButton("OpenCli","打开 Codex CLI","命令行 终端 terminal fork 分支 Ctrl+Shift+T",Key.L,false);
            AddButton("Picture","添加附件","文件 图片 上传 attach file image",Key.A,false);
            var options=shell.Btn("NewChat").Tag as Action[];
            if(options!=null&&options.Length==3){
                Func<bool> ready=()=>shell.Btn("NewChat").IsEnabled;
                Add(shell.Btn("SearchAll"),"在当前对话查找","页内搜索 查找消息 Ctrl+F find",Key.F,true,()=>true,options[2]);
                Add(shell.Btn("Send"),"保存对话文字","导出 TXT Markdown 保存对话 Ctrl+S",Key.S,true,ready,options[0]);
                Add(shell.Btn("Send"),"复制最近一条回复","复制回答 copy Ctrl+Shift+C",Key.C,false,ready,options[1]);
            }
            var tools=shell.Btn("Draw").Tag as Action[];
            var create=shell.Btn("Draw");
            bool inVideo=shell.F<Border>("DrawMode").IsVisible&&shell.F<TextBlock>("CreationHint").Text.StartsWith("制作视频");
            string drawName=!inVideo&&shell.F<Border>("DrawMode").IsVisible?"退出绘图模式":"进入绘图模式";
            if(tools==null)AddButton("Draw",drawName,"画图 生成图片 /画图 draw image",Key.D,false);
            else{
                Func<bool> ready=()=>create.IsVisible&&create.IsEnabled;
                Add(create,drawName,"画图 生成图片 /画图 draw image",Key.D,false,ready,tools[0]);
                if(tools.Length>4)Add(create,inVideo?"退出视频模式":"制作视频","生成视频 短片 动画 MP4 /视频 video film",Key.R,false,ready,tools[4]);
                Add(create,"动态壁纸","动图 图片特效 壁纸 wallpaper",Key.W,false,ready,tools[1]);
                Add(create,"基础建模","三维 3D 建模 圆柱 花瓶 STL",Key.B,false,ready,tools[2]);
                Add(create,"预览三维模型","打开 OBJ STL 3D 模型",Key.V,false,ready,tools[3]);
            }
            Add(shell.Btn("TaskActions"),"查看改动与回退","变更 Git diff 撤销 文件",Key.G,false,()=>shell.rpc!=null,shell.ReviewChanges);
            Add(shell.Btn("Settings"),"技能与工具","MCP Skills 可用扩展",Key.E,false,()=>shell.rpc!=null&&!shell.offline,async ()=>await shell.ShowInventory());
            Add(shell.Btn("TaskActions"),"整理对话上下文","压缩 compact 长对话",Key.U,false,()=>shell.rpc!=null&&shell.thread!=""&&shell.turn==""&&!shell.sending&&!Launcher.route.Chat,async ()=>await shell.CompactNow());
            if(Development.Installed&&shell.CanDevelop())
                Add(shell.Btn("Settings"),"改进炸酱面","开发副本 反馈 修改源码 本地构建 update improve",Key.I,false,shell.CanDevelop,async ()=>await shell.OpenDevelopment());
            AddPicker(shell.Models,"选择模型","切换 模型 model",Key.M);
            AddPicker(shell.Efforts,"思考强度","选择思考 推理 深度 effort reasoning",Key.T);
            bool shown=shell.F<Border>("Sidebar").IsVisible;
            AddButton(shown?"Fold":"Unfold",shown?"收起侧栏":"展开侧栏","侧边栏 切换 sidebar",Key.B,true);
            stop=AddButton("Stop","停止当前任务","停止生成 中断 取消 stop cancel",Key.S,false);
            query.TextChanged+=delegate{Refresh(true);};
            win.PreviewKeyDown+=OnKey;
            win.Loaded+=delegate{Refresh(true);query.Focus();};
        }

        bool InsideCard(Point p){
            return p.X>=0&&p.Y>=0&&p.X<surface.ActualWidth&&p.Y<surface.ActualHeight;
        }
        void Dismiss(){
            chosen=null;
            if(win.IsVisible)win.Close();
        }

        Entry AddButton(string name,string title,string aliases,Key key,bool global) {
            var button=shell.Btn(name);
            return Add(button,title,aliases,key,global,
                ()=>button.IsEnabled && (global || button.IsVisible),
                ()=>button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent,button)));
        }
        void AddPicker(ComboBox box,string title,string aliases,Key key) {
            Add(box,title,aliases,key,false,()=>box.IsEnabled && box.IsVisible && box.HasItems,
                ()=>{box.Focus();box.IsDropDownOpen=true;});
        }
        Entry Add(FrameworkElement source,string title,string aliases,Key key,bool global,Func<bool> enabled,Action action) {
            var shortcut=new KeyGesture(key,global?ModifierKeys.Control:ModifierKeys.Alt);
            string keys=(global?"Ctrl+":"Alt+")+key;
            var line=new DockPanel();
            var tip=new TextBlock{Text=keys,Foreground=muted,FontSize=12,VerticalAlignment=VerticalAlignment.Center,
                Margin=new Thickness(12,0,0,0)};
            DockPanel.SetDock(tip,Dock.Right);line.Children.Add(tip);
            line.Children.Add(new TextBlock{Text=title,TextTrimming=TextTrimming.CharacterEllipsis,VerticalAlignment=VerticalAlignment.Center});
            var row=new Button{Name="Quick"+source.Name,Content=line,Height=41,Margin=new Thickness(0,1,0,1),
                HorizontalContentAlignment=HorizontalAlignment.Stretch,Padding=new Thickness(13,5,13,5),Focusable=false};
            AutomationProperties.SetName(row,title);
            AutomationProperties.SetAcceleratorKey(row,keys);
            var entry=new Entry{Source=source,Row=row,Shortcut=shortcut,Keywords=title+" "+aliases+" "+keys+" "+keys.Replace("+",""),
                Available=enabled,Run=action};
            row.Click+=delegate{Choose(entry);};
            rows.Children.Add(row);entries.Add(entry);
            return entry;
        }

        static bool Selectable(Entry item) {
            return item!=null && item.Row.Visibility==Visibility.Visible && item.Row.IsEnabled;
        }
        void Select(Entry item) {
            if(current!=null) {
                current.Row.Background=Brushes.Transparent;
                current.Row.Foreground=win.Foreground;
            }
            current=item;
            if(item==null)return;
            item.Row.Background=selected;item.Row.Foreground=accent;
            item.Row.BringIntoView();
        }
        void Refresh(bool reset) {
            if(confirm!=null) {
                confirm.IsEnabled=shell.turn==confirmTurn && stop.Available();
                return;
            }
            string[] terms=query.Text.Split((char[])null,StringSplitOptions.RemoveEmptyEntries);
            hint.Visibility=query.Text.Length==0?Visibility.Visible:Visibility.Hidden;
            bool any=false;
            foreach(var item in entries) {
                bool match=terms.All(t=>item.Keywords.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0);
                any|=match;
                item.Row.Visibility=match?Visibility.Visible:Visibility.Collapsed;
                item.Row.IsEnabled=item.Available();
            }
            empty.Visibility=any?Visibility.Collapsed:Visibility.Visible;
            if(reset || !Selectable(current))Select(entries.FirstOrDefault(Selectable));
        }
        void OnKey(object sender,KeyEventArgs e) {
            var key=e.Key==Key.System?e.SystemKey:e.Key;
            var modifiers=e.KeyboardDevice.Modifiers;
            if(key==Key.Escape || (key==Key.P && modifiers==ModifierKeys.Control)) {
                e.Handled=true;if(!e.IsRepeat)win.Close();return;
            }
            if(confirmTurn!=null)return;
            if(modifiers==ModifierKeys.None && (key==Key.Up || key==Key.Down)) {
                e.Handled=true;
                var options=entries.Where(Selectable).ToList();
                if(options.Count!=0) {
                    int index=options.IndexOf(current)+(key==Key.Up?-1:1);
                    Select(options[(index+options.Count)%options.Count]);
                }
                query.Focus();return;
            }
            if(modifiers==ModifierKeys.None && key==Key.Return && query.IsKeyboardFocusWithin) {
                e.Handled=true;if(!e.IsRepeat)Choose(current);return;
            }
            foreach(var item in entries) {
                if(item.Shortcut.Key!=key || item.Shortcut.Modifiers!=modifiers)continue;
                e.Handled=true;if(!e.IsRepeat)Choose(item);return;
            }
        }
        void Choose(Entry item) {
            if(!Selectable(item) || !item.Available())return;
            if(item==stop) {
                if(String.IsNullOrEmpty(shell.turn))return;
                confirmTurn=shell.turn;
                var prompt=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(12)};
                prompt.Children.Add(new TextBlock{Text="确定停止当前任务？",FontSize=17,FontWeight=FontWeights.SemiBold,
                    HorizontalAlignment=HorizontalAlignment.Center,Margin=new Thickness(0,0,0,18)});
                var buttons=new WrapPanel{HorizontalAlignment=HorizontalAlignment.Center};
                var cancel=new Button{Name="QuickCancel",Content="取消",Padding=new Thickness(18,8,18,8)};
                confirm=new Button{Name="QuickConfirm",Content="确认停止",Background=selected,Foreground=accent,
                    Margin=new Thickness(10,0,0,0),Padding=new Thickness(18,8,18,8)};
                cancel.Click+=delegate{win.Close();};
                confirm.Click+=delegate{
                    if(shell.turn==confirmTurn && stop.Available())chosen=stop;
                    win.Close();
                };
                buttons.Children.Add(cancel);buttons.Children.Add(confirm);prompt.Children.Add(buttons);
                surface.Child=prompt;
                cancel.Focus();return;
            }
            chosen=item;
            win.Close();
        }

        void StateChanged(object sender,DependencyPropertyChangedEventArgs e){Refresh(false);}
        void ChoicesChanged(object sender,NotifyCollectionChangedEventArgs e){Refresh(false);}
        public void Open() {
            var focus=Keyboard.FocusedElement as UIElement;
            foreach(var item in entries) {
                item.Source.IsEnabledChanged+=StateChanged;
                item.Source.IsVisibleChanged+=StateChanged;
                var box=item.Source as ComboBox;
                if(box!=null)((INotifyCollectionChanged)box.Items).CollectionChanged+=ChoicesChanged;
            }
            try {win.ShowDialog();}
            finally {
                foreach(var item in entries) {
                    item.Source.IsEnabledChanged-=StateChanged;
                    item.Source.IsVisibleChanged-=StateChanged;
                    var box=item.Source as ComboBox;
                    if(box!=null)((INotifyCollectionChanged)box.Items).CollectionChanged-=ChoicesChanged;
                }
            }
            if(!shell.F<Grid>("Conversation").IsVisible)return;
            if(focus!=null && focus.IsVisible && focus.IsEnabled)focus.Focus();
            // Only invoke the original controls once the modal owner is enabled again.
            if(chosen!=null && chosen.Available() && (chosen!=stop || shell.turn==confirmTurn))chosen.Run();
        }
    }
}
