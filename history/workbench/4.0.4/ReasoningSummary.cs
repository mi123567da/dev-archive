using System;
using System.Linq;
using System.Collections.Generic;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

public sealed partial class Shell {
    // Only the app-server's public summary channel belongs here. In particular,
    // never read raw reasoning, item.content, tool input or an encrypted payload.
    // A new turn releases the buffers. No extra copy enters chat/search/storage.
    sealed class SummaryCard {
        internal readonly SortedDictionary<int,string> Parts=new SortedDictionary<int,string>();
        internal Expander Panel;
        internal TextBox Body;
        internal TextBlock Preview;
        internal int Size;
        internal bool Pending,Done,Trimmed,Interacted;
    }
    sealed class SummarySet {
        internal string Turn;
        internal readonly Dictionary<string,SummaryCard> Items=new Dictionary<string,SummaryCard>();
    }
    readonly ConditionalWeakTable<Job,SummarySet> summaries=new ConditionalWeakTable<Job,SummarySet>();
    const int SummaryLength=32768;
    static string SummaryValue(SummaryCard card){
        string text=String.Join("\n\n",card.Parts.Values.Where(v=>!String.IsNullOrWhiteSpace(v)).Select(v=>v.Trim()));
        if(text.Length==0)return "";
        // A summary is inert plain text. Drop a common heading wrapper without
        // turning markdown links, images, HTML or embedded commands into actions.
        if(text.Contains("**"))text=System.Text.RegularExpressions.Regex.Replace(text,@"(?m)^\*\*([^\r\n*]{1,220})\*\*[ \t]*\r?$","$1");
        return Json.Clean(text)+(card.Trimmed?"\n…（摘要过长，已截断显示）":"");
    }
    SummaryCard GetSummary(Job j,string turnId,string itemId){
        if(String.IsNullOrWhiteSpace(itemId)||itemId.Length>256||String.IsNullOrWhiteSpace(turnId))return null;
        SummarySet state=summaries.GetValue(j,k=>new SummarySet());
        if(state.Turn!=turnId){state.Items.Clear();state.Turn=turnId;}
        SummaryCard card;
        if(!state.Items.TryGetValue(itemId,out card)){
            if(state.Items.Count>=120)return null;
            card=new SummaryCard();state.Items.Add(itemId,card);
        }
        return card;
    }
    static void AddSummaryPart(SummaryCard card,int index,string value){
        if(String.IsNullOrEmpty(value)||index<0||index>=256)return;
        int size=Math.Min(SummaryLength-card.Size,value.Length);
        if(size<value.Length){
            card.Trimmed=true;
            if(size>0&&Char.IsHighSurrogate(value[size-1]))size--;
        }
        if(size<=0)return;
        string before;card.Parts.TryGetValue(index,out before);
        card.Parts[index]=before+value.Substring(0,size);
        card.Size+=size;
    }
    void ShowSummary(Job j,SummaryCard c,bool history){
        c.Pending=false;
        if(closing)return;
        string text=SummaryValue(c);
        if(text=="")return;
        if(c.Panel==null){
            var body=new TextBox{IsReadOnly=true,IsUndoEnabled=false,Focusable=true,AcceptsReturn=true,
                FontSize=13.5,Foreground=ColorOf("#56514D"),Background=Brushes.Transparent,
                BorderThickness=new Thickness(0),TextWrapping=TextWrapping.Wrap,Padding=new Thickness(0,3,9,4),
                VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled,
                MaxHeight=180,VerticalContentAlignment=VerticalAlignment.Top};
            AutomationProperties.SetAutomationId(body,"ReasoningBody");
            AutomationProperties.SetName(body,"模型返回的公开摘要");
            var title=new DockPanel{LastChildFill=true,VerticalAlignment=VerticalAlignment.Center};
            var label=new TextBlock{Text="思考摘要",Foreground=ColorOf("#615B54"),FontWeight=FontWeights.SemiBold,FontSize=13};
            DockPanel.SetDock(label,Dock.Left);title.Children.Add(label);
            c.Preview=new TextBlock{TextTrimming=TextTrimming.CharacterEllipsis,Foreground=ColorOf("#79726A"),FontSize=12.5,Margin=new Thickness(10,0,0,0),Visibility=Visibility.Collapsed};
            title.Children.Add(c.Preview);
            var holder=new Border{Child=body,Margin=new Thickness(10,2,1,1),Padding=new Thickness(12,0,0,0),
                BorderThickness=new Thickness(2,0,0,0),BorderBrush=ColorOf("#E2DBD1")};
            var panel=new Expander{Header=title,Content=holder,IsExpanded=!history,Tag="reasoning-summary",
                HorizontalAlignment=HorizontalAlignment.Stretch,HorizontalContentAlignment=HorizontalAlignment.Stretch,
                Margin=new Thickness(0,6,0,6),BorderThickness=new Thickness(0),Background=Brushes.Transparent};
            var style=Window.TryFindResource("SummaryDisclosure") as Style;
            if(style!=null)panel.Style=style;
            AutomationProperties.SetAutomationId(panel,"ReasoningSummary");
            AutomationProperties.SetName(panel,"思考摘要");
            c.Body=body;c.Panel=panel;
            panel.Expanded+=delegate{c.Interacted=true;c.Preview.Visibility=Visibility.Collapsed;};
            panel.Collapsed+=delegate{c.Interacted=true;c.Preview.Visibility=Visibility.Visible;};
            body.GotKeyboardFocus+=delegate{c.Interacted=true;};
            body.PreviewMouseWheel+=delegate(object sender,MouseWheelEventArgs e){
                if((j.HistoryOwner??j)!=visible)return;
                if(e.Delta>0?body.VerticalOffset>0:body.VerticalOffset+body.ViewportHeight+1<body.ExtentHeight)return;
                var feed=F<ScrollViewer>("Feed");
                feed.ScrollToVerticalOffset(feed.VerticalOffset-e.Delta*0.65);e.Handled=true;
            };
            j.Group="";j.Details=null;j.Summary=null;
            j.Messages.Children.Add(panel);
        }
        if(c.Body.Text!=text){
            var box=c.Body;bool follow=box.SelectionLength==0&&!box.IsKeyboardFocusWithin&&box.VerticalOffset+box.ViewportHeight+6>=box.ExtentHeight;
            int start=box.SelectionStart,count=box.SelectionLength;
            box.Text=text;
            if(count>0&&start<text.Length)box.Select(start,Math.Min(count,text.Length-start));
            else if(follow&&c.Panel.IsExpanded&&text.Length>200)box.ScrollToEnd();
            string line=text.Split('\n')[0].Trim(' ','*','#','\r');
            c.Preview.Text=Cut(line,68);
        }
        if((history||c.Done)&&!c.Interacted)c.Panel.IsExpanded=false;
        c.Preview.Visibility=c.Panel.IsExpanded?Visibility.Collapsed:Visibility.Visible;
        if(!history&&!j.Reading)Scroll(j);
    }
    void SummaryDelta(Job j,string turnId,object data){
        if(turnId==""||j.Turn!=turnId||j.Stopping||j.Drawing)return;
        string id=Json.Get(data,"itemId") as string,value=Json.Get(data,"delta") as string;
        var n=Json.Get(data,"summaryIndex");
        if(String.IsNullOrEmpty(value)||!(n is int||n is long))return;
        long index=Convert.ToInt64(n);if(index<0||index>=256)return;
        var card=GetSummary(j,turnId,id);
        if(card==null||card.Done||card.Size>=SummaryLength&&card.Trimmed)return;
        AddSummaryPart(card,(int)index,value);
        j.LastUpdate=j.Watch.ElapsedMilliseconds;
        if(card.Pending)return;
        card.Pending=true;
        Window.Dispatcher.BeginInvoke(DispatcherPriority.Background,new Action(()=>{
            if(card.Pending&&!card.Done&&j.Turn==turnId&&!j.Stopping)ShowSummary(j,card,false);
        }));
    }
    void SummaryItem(Job j,string turnId,object item,bool history=false,bool active=false){
        if(turnId==""||(!history&&(j.Turn!=turnId||j.Stopping||j.Drawing)))return;
        var id=Json.Get(item,"id") as string;
        if(String.IsNullOrWhiteSpace(id))return;
        var card=history&&!active?new SummaryCard():GetSummary(j,turnId,id);
        if(card==null||card.Done)return;
        var parts=Json.Items(item,"summary");
        if(parts.Any(v=>v is string&&!String.IsNullOrWhiteSpace((string)v))){
            card.Parts.Clear();card.Size=0;card.Trimmed=false;
            for(int i=0;i<parts.Length&&i<256&&card.Size<SummaryLength;i++)AddSummaryPart(card,i,parts[i] as string);
        }
        card.Done=!active;
        ShowSummary(j,card,history&&!active);
        if(card.Done){card.Parts.Clear();card.Size=0;}
    }
    void FinishSummaries(Job j){
        SummarySet state;
        if(!summaries.TryGetValue(j,out state))return;
        foreach(var card in state.Items.Values){
            if(!card.Done){
                card.Done=true;
                if(!j.Stopping||card.Panel!=null)ShowSummary(j,card,false);
                card.Parts.Clear();
            }
        }
        summaries.Remove(j);
    }
}
