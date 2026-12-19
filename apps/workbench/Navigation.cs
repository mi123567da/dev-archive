using System;
using System.Linq;
using System.Windows;
using System.Windows.Input;
using System.Windows.Controls;
using System.Text.RegularExpressions;

public sealed partial class Shell {
    void ResizeSpace(){
        var page=F<Grid>("Conversation");
        bool compact=page.ActualWidth>0&&page.ActualWidth<535;
        double inset=compact?13:page.ActualWidth<640?22:32;
        F<Grid>("Composer").Margin=new Thickness(inset,0,inset,compact?10:14);
        F<Grid>("FeedInner").Margin=new Thickness(inset-2,0,inset-2,0);
        bool low=page.ActualHeight>0&&page.ActualHeight<625;
        F<ScrollViewer>("StageScroll").MaxHeight=low?44:105;
        F<ScrollViewer>("StepRegion").MaxHeight=low?42:112;
        F<ScrollViewer>("FileStrip").MaxHeight=low?56:114;
        Input.MaxHeight=low?58:129;
    }
    void ResizeControls(){
        double available=F<Grid>("ComposerActions").ActualWidth;
        if(available<=0)return;
        bool two=available<353;
        var bar=F<StackPanel>("Choices");
        int col=two?0:2;
        if(Grid.GetColumn(bar)!=col){
            Grid.SetColumn(bar,col);Grid.SetColumnSpan(bar,two?5:1);
            Grid.SetRow(bar,two?0:1);
            bar.Margin=two?new Thickness(0,0,0,4):new Thickness();
        }
        bool small=!two&&available<445;
        Label("StudioLabel").Visibility=small&&available<410?Visibility.Collapsed:Visibility.Visible;
        Label("StopCaption").Visibility=small&&available<390?Visibility.Collapsed:Visibility.Visible;
        bool caption=turn!=""||F<Border>("DrawMode").Visibility==Visibility.Visible;
        Label("SendText").Visibility=caption&&!small?Visibility.Visible:Visibility.Collapsed;
    }
    void SwitchRunning(bool backward){
        if(rpc==null||sending||offline||!F<Grid>("Conversation").IsVisible)return;
        // Work only with loaded jobs. Keyboard navigation must never resume or start a request.
        var running=recentItems.Where(r=>jobs.ContainsKey(r.Id)).Select(r=>jobs[r.Id])
            .Concat(jobs.Values).Where(j=>j.Turn!="").Distinct().ToList();
        if(running.Count==0||running.Count==1&&running[0]==visible)return;
        int index=running.IndexOf(visible);
        if(index<0)index=backward?running.Count-1:0;
        else index=(index+(backward?-1:1)+running.Count)%running.Count;
        if(scope=="已归档"||scope=="已置顶")scope="全部";
        if(Search.Text!="")Search.Clear();
        Activate(running[index]);Input.Focus();
    }
    void SetupNavigation(){
        Btn("QuickMenu").Click+=delegate{if(F<Grid>("Conversation").IsVisible)new QuickPanel(this).Open();};
        F<ScrollViewer>("Feed").ScrollChanged+=delegate(object sender,ScrollChangedEventArgs e){
            if(e.OriginalSource==sender)RefreshJump();
        };
        F<ScrollViewer>("Feed").SizeChanged+=delegate{ResizeWelcome();};
        Btn("JumpLatest").Click+=delegate{Scroll(visible,true);Input.Focus();};
        Window.PreviewKeyDown+=delegate(object sender,KeyEventArgs e){
            if(!F<Grid>("Conversation").IsVisible||e.Handled||FindChatHasFocus)return;
            if(e.Key==Key.Tab&&(Keyboard.Modifiers==ModifierKeys.Control||Keyboard.Modifiers==(ModifierKeys.Control|ModifierKeys.Shift))){
                e.Handled=true;
                if(!e.IsRepeat)SwitchRunning((Keyboard.Modifiers&ModifierKeys.Shift)!=0);
                return;
            }
            if(e.Key==Key.End&&Keyboard.Modifiers==ModifierKeys.Control&&
               (!Input.IsKeyboardFocusWithin||Input.Text.Length==0)){
                e.Handled=true;Scroll(visible,true);
            }
        };
    }
    void ResizeWelcome(){
        var feed=F<ScrollViewer>("Feed");
        double height=feed.ActualHeight;
        var icon=F<ContentControl>("WelcomeIcon");
        bool room=height==0||height>119;
        icon.Visibility=room?Visibility.Visible:Visibility.Collapsed;
        F<StackPanel>("Welcome").Visibility=Feed.Children.Count==0&&(height==0||height>73)?Visibility.Visible:Visibility.Collapsed;
    }
    void RefreshJump(){
        var view=F<ScrollViewer>("Feed");
        F<Border>("JumpBadge").Visibility=Feed.Children.Count>0&&view.ScrollableHeight-view.VerticalOffset>126?Visibility.Visible:Visibility.Collapsed;
    }
    void RecallMessage(string text){
        if(sending||offline||Input.IsReadOnly)return;
        string current=Input.Text;
        bool files=Regex.IsMatch(text,@"(?m)^\[(?:图片|附件)\](?: |$)");
        string prompt=Regex.Replace(text,@"(?m)^\[(?:图片|附件)\](?: .*)?$","").TrimEnd();
        if(prompt!=""){
            Input.BeginChange();
            try{
                if(current.Length==0){Input.Text=prompt;Input.CaretIndex=prompt.Length;}
                else{
                    Input.Select(current.Length,0);
                    Input.SelectedText=(current.EndsWith("\n",StringComparison.Ordinal)?"":"\n")+prompt;
                    Input.CaretIndex=Input.Text.Length;
                }
            }finally{Input.EndChange();}
        }
        if(files)Status("仅放回文字，需要的附件请重新添加。");
        Input.Focus();Input.ScrollToEnd();
    }
}
