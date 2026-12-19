using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Threading.Tasks;
using System.Windows.Threading;
using Mark=System.Windows.Shapes.Path;
public sealed partial class Shell {
    Brush ColorOf(string s){return (Brush)new BrushConverter().ConvertFromString(s);}
    Mark Icon(string path,string color){
        return new Mark{Data=Geometry.Parse(path),Stroke=ColorOf(color),StrokeLineJoin=PenLineJoin.Round,
            StrokeStartLineCap=PenLineCap.Round,StrokeEndLineCap=PenLineCap.Round,Width=20,Height=20,StrokeThickness=1.5,
            VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
    }
    void Scroll(Job j,bool force=false) {
        if(j!=visible)return;
        var view=F<ScrollViewer>("Feed");
        if(!force&&view.ScrollableHeight-view.VerticalOffset>125)return;
        if(j.ScrollPending)return;
        j.ScrollPending=true;
        Window.Dispatcher.BeginInvoke(DispatcherPriority.Background,new Action(()=>{j.ScrollPending=false;if(visible==j)view.ScrollToEnd();}));
    }
    Answer Bubble(Job j,string who,string text) {
        bool user=who=="你",err=who=="提示";
        j.Group="";j.Details=null;j.Summary=null;
        var block=new DockPanel{LastChildFill=true,Margin=user?new Thickness(68,10,0,16):new Thickness(0,6,0,6)};
        var answer=user||err?null:new Answer{Text=text};
        if(answer!=null){
            answer.Rendered=delegate{Scroll(j);};
            answer.PreviewMouseWheel+=delegate(object sender,System.Windows.Input.MouseWheelEventArgs e){
                if((System.Windows.Input.Keyboard.Modifiers&System.Windows.Input.ModifierKeys.Control)!=0)return;
                var child=e.OriginalSource as DependencyObject;
                while(child is Visual && child!=answer){
                    var region=child as ScrollViewer;
                    if(region!=null&&((e.Delta<0&&region.VerticalOffset<region.ScrollableHeight-1)||(e.Delta>0&&region.VerticalOffset>1)))return;
                    child=VisualTreeHelper.GetParent(child);
                }
                var view=F<ScrollViewer>("Feed");view.ScrollToVerticalOffset(view.VerticalOffset-e.Delta*.72);e.Handled=true;
            };
        }
        var content=new TextBox{TextWrapping=TextWrapping.Wrap,BorderThickness=new Thickness(0),IsReadOnly=true,IsReadOnlyCaretVisible=true,Text=text,FontSize=16,
            Foreground=ColorOf(err?"#913D24":"#242529"),Background=Brushes.Transparent,Padding=new Thickness(0),AcceptsReturn=true,IsTabStop=false};
        TextBlock.SetLineHeight(content,25);
        var symbol=Icon("M8,7 H15 Q17,7 17,9 V15 Q17,17 15,17 H9 Q7,17 7,15 V9 Q7,7 8,7 M4,13 Q2.5,13 2.5,11 V5 Q2.5,3 4.5,3 H11 Q13,3 13,4.5","#787B82");
        var copy=new Button{Content=symbol,ToolTip="复制",Padding=new Thickness(4),Margin=new Thickness(0,3,3,0),
            HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Center,Opacity=user?0:1};
        System.Windows.Automation.AutomationProperties.SetName(copy,"复制消息");
        bool simple=false;
        Border frame=null;
        if(answer!=null)copy.ToolTip="复制原始 Markdown";
        copy.Click+=async delegate{try{Markdown.Put(answer==null?content.Text:simple?answer.Plain:answer.Text);symbol.Data=Geometry.Parse("M3,10 L8,15 17,5");await Task.Delay(950);}catch{copy.ToolTip="未能复制，请重试";}finally{symbol.Data=Geometry.Parse("M8,7 H15 Q17,7 17,9 V15 Q17,17 15,17 H9 Q7,17 7,15 V9 Q7,7 8,7 M4,13 Q2.5,13 2.5,11 V5 Q2.5,3 4.5,3 H11 Q13,3 13,4.5");}};
        if(user){
            block.HorizontalAlignment=HorizontalAlignment.Right;
            block.MouseEnter+=delegate{copy.Opacity=1;};block.MouseLeave+=delegate{copy.Opacity=0;};
            copy.GotKeyboardFocus+=delegate{copy.Opacity=1;};copy.LostKeyboardFocus+=delegate{copy.Opacity=0;};
        }
        DockPanel.SetDock(copy,user?Dock.Left:Dock.Bottom);
        if(user){
            var actions=new StackPanel{Orientation=Orientation.Horizontal,VerticalAlignment=VerticalAlignment.Center};
            var edit=new Button{Content=Icon("M13,4 L16,7 M3,17 L4,13 L14.5,2.5 Q15.5,1.5 17,3 Q18.5,4.5 17.5,5.5 L7,16 Z","#787B82"),
                ToolTip="将消息文字放回输入框，不会直接发送",Padding=new Thickness(4),Opacity=0,Margin=new Thickness(0,3,1,0)};
            System.Windows.Automation.AutomationProperties.SetName(edit,"再次编辑消息");
            block.MouseEnter+=delegate{edit.Opacity=1;};block.MouseLeave+=delegate{if(!edit.IsKeyboardFocused)edit.Opacity=0;};
            edit.GotKeyboardFocus+=delegate{edit.Opacity=1;};edit.LostKeyboardFocus+=delegate{edit.Opacity=0;};
            edit.Click+=delegate{if((j.HistoryOwner??j)==visible)RecallMessage(content.Text);};
            actions.Children.Add(edit);actions.Children.Add(copy);
            DockPanel.SetDock(actions,Dock.Left);block.Children.Add(actions);
        }
        else if(answer!=null){
            var actions=new StackPanel{Orientation=Orientation.Horizontal};
            DockPanel.SetDock(actions,Dock.Bottom);actions.Children.Add(copy);
            var toggle=new Button{Content="纯文本",ToolTip="去掉排版标记，查看可复制的纯文本",FontSize=12,Foreground=ColorOf("#5F5A55"),Padding=new Thickness(8,4,8,4),Margin=new Thickness(3,3,0,0)};
            TextBox plain=null;
            toggle.Click+=delegate{
                simple=!simple;
                if(simple){
                    plain=Markdown.PlainBox(answer.Plain,false);
                    frame.Child=Markdown.PanelBox(plain,"纯文本");
                    plain.Focus();
                }else{
                    frame.Child=answer;plain=null;
                }
                toggle.Content=simple?"排版视图":"纯文本";
                toggle.ToolTip=simple?"返回排版视图":"去掉排版标记，查看可复制的纯文本";
                copy.ToolTip=simple?"复制纯文本":"复制原始 Markdown";
                frame.BringIntoView();
            };
            answer.Rendered+=delegate{if(simple&&plain!=null)plain.Text=answer.Plain;};
            actions.Children.Add(toggle);
            var export=new Button{Content="复制表格",ToolTip="按列复制，可直接粘贴到 Excel",FontSize=12,Foreground=ColorOf("#636A73"),Padding=new Thickness(7,4,7,4),Margin=new Thickness(3,3,0,0)};
            export.Visibility=answer.HasTable?Visibility.Visible:Visibility.Collapsed;
            answer.Rendered+=delegate{export.Visibility=answer.HasTable?Visibility.Visible:Visibility.Collapsed;};
            export.Click+=async delegate{try{Markdown.Put(answer.Tabular);export.Content="已复制";await Task.Delay(900);}catch{export.ToolTip="复制失败，请重试";}finally{export.Content="复制表格";}};
            actions.Children.Add(export);block.Children.Add(actions);
        }
        block.Children.Add(frame=new Border{Child=answer==null?(UIElement)content:answer,CornerRadius=new CornerRadius(16),Background=ColorOf(user?"#F3F0EB":err?"#FEF2EC":"#FFFFFF"),
            Padding=user||err?new Thickness(14,9,14,9):new Thickness(0)});
        if(!err)j.Spoken.Add(new Spoken{From=who,Body=user?text:null,Reply=answer});
        j.Messages.Children.Add(block);
        if(j==visible){Layout();Scroll(j,user);}
        return answer;
    }
    Answer Reply(Job j,string id) {
        Answer box;
        if(!j.Texts.TryGetValue(id,out box))j.Texts[id]=box=Bubble(j,"炸酱面","");
        return box;
    }
    void AgentEvent(Job j,object item,bool live){
        string type=Json.Str(item,"type"),id=Json.Str(item,"id");
        if(type=="subAgentActivity"){
            string kind=Json.Str(item,"kind"),path=Json.Str(item,"agentPath");
            if(id!=""&&!j.AgentSignals.Add(id+"|"+kind))return;
            string title=kind=="started"?"已派出子代理":kind=="interrupted"?"子代理已中断":kind=="completed"?"子代理已完成":"已向子代理发送补充要求";
            if(live)Phase(j,title);
            string model=Json.Str(item,"model");
            string detail=path+(model==""?"":"  ·  "+ChoiceLabel(model,Json.Str(item,"reasoningEffort")));
            Activity(j,"子代理",title,detail,kind);
            return;
        }
        string action=Json.Str(item,"tool"),state=Json.Str(item,"status");
        string text=action=="spawnAgent"?"分派任务":action=="wait"?"等待子代理":action=="sendInput"?"发送补充要求":action=="resumeAgent"?"恢复子代理":action=="closeAgent"?"结束子代理":"子代理协作";
        if(live)Phase(j,state=="failed"?"子代理操作未完成":text+"  ·  已返回");
        Activity(j,"子代理",text,Json.Str(item,"prompt"),state);
    }
    void Activity(Job j,string kind,string desc,string detail,string status) {
        if(j.Group!=kind||j.Details==null){
            j.Group=kind;j.Count=0;j.Failures=0;
            var stack=new StackPanel{Margin=new Thickness(0,2,0,7)};
            var inline=new StackPanel{Orientation=Orientation.Horizontal};
            inline.Children.Add(Icon(kind=="命令"?"M3,5 L8,10 3,15 M10,15 H17":kind=="文件"?"M2,6 Q2,4 4,4 H8 L10,6 H16 Q18,6 18,8 V14.5 Q18,16.5 16,16.5 H4 Q2,16.5 2,14.5 Z M2.5,8.5 H17.5":"M7,5 H17 M7,10 H17 M7,15 H17 M3,5 H3.5 M3,10 H3.5 M3,15 H3.5","#777B83"));
            j.Summary=new TextBlock{Foreground=ColorOf("#666B72"),FontSize=13,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(6,0,4,0)};
            inline.Children.Add(j.Summary);
            var arrow=Icon("M8,5 L13,10 8,15","#868A8F");inline.Children.Add(arrow);
            var toggle=new Button{Content=inline,HorizontalAlignment=HorizontalAlignment.Left,Padding=new Thickness(4,5,7,5),ToolTip="展开或收起详情"};
            System.Windows.Automation.AutomationProperties.SetName(toggle,"展开或收起"+kind+"详情");
            var details=j.Details=new StackPanel{Visibility=Visibility.Collapsed};
            toggle.Click+=delegate{
                bool open=details.Visibility!=Visibility.Visible;
                details.Visibility=open?Visibility.Visible:Visibility.Collapsed;
                arrow.Data=Geometry.Parse(open?"M6,8 L10,12 14,8":"M8,5 L13,10 8,15");
            };
            stack.Children.Add(toggle);stack.Children.Add(details);
            j.Messages.Children.Add(stack);
        }
        bool failed=status=="failed"||status=="declined"||status=="error";
        if(failed)j.Failures++;j.Count++;
        j.Summary.Text=(kind=="命令"?"已执行 "+j.Count+" 条命令":kind=="文件"?"已处理 "+j.Count+" 次文件变更":kind=="工具"?"已调用 "+j.Count+" 次工具":"子代理活动 · "+j.Count+" 次")+(j.Failures>0?"  ·  "+j.Failures+" 次失败":"");
        if(j.Failures>0)j.Summary.Foreground=ColorOf("#AC4827");
        var entry=new TextBox{Text=Cut(Json.Clean((failed?"执行失败\n":"")+desc+"\n"+detail).Trim(),8000),IsReadOnly=true,
            FontFamily=new FontFamily("Consolas, Microsoft YaHei UI"),FontSize=13,TextWrapping=TextWrapping.Wrap,MaxHeight=215,
            VerticalScrollBarVisibility=ScrollBarVisibility.Auto,BorderThickness=new Thickness(0),Foreground=ColorOf(failed?"#A74127":"#4A4C53"),
            Padding=new Thickness(9),Background=Brushes.Transparent};
        j.Details.Children.Add(new Border{CornerRadius=new CornerRadius(8),Background=ColorOf("#F6F7F8"),Margin=new Thickness(0,3,0,2),Child=entry});
        if(j==visible){Layout();Scroll(j);}
    }
}

