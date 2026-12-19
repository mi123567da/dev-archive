using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Controls;
using System.Windows.Input;
using System.Collections.Generic;
using System.Threading.Tasks;
using Obj=System.Collections.Generic.Dictionary<string,object>;

public sealed partial class Shell {
    sealed class Job {
        public string Model="",Effort="",Id="",Turn="",Title="新对话",Draft="",Progress="",Change="";
        public string OlderCursor="";
        public Button Earlier;
        public bool CanContinue;
        public readonly Dictionary<object,Action<string>> PendingAnswers=new Dictionary<object,Action<string>>();
        public Task<bool> PageLoading;
        public Job HistoryOwner;
        public readonly HashSet<string> AgentSignals=new HashSet<string>();
        public readonly HashSet<string> HistoryIds=new HashSet<string>();
        public readonly List<Spoken> Spoken=new List<Spoken>();
        public readonly List<Attachment> Files=new List<Attachment>();
        public bool ManualChat,Drawing,RestoredDraft,MakingVideo,Board,VideoImage;
        public System.Threading.CancellationTokenSource AutoImage;
        public object AutoImageId;
        public string RecentPicture="",FailedImagePrompt="";
        public bool ImageIncomplete,MeshIncomplete,SkipImage;
        public string IncompleteLabel {get{return MeshIncomplete?"回复已完成，建模未成功":ImageIncomplete?"回复已完成，绘图未成功":null;}}
        public Attachment[] PictureInputs;
        public readonly HashSet<string> PictureCalls=new HashSet<string>();
        public readonly HashSet<string> ShownPictures=new HashSet<string>();
        public void CancelImage(){if(AutoImage!=null)try{AutoImage.Cancel();}catch{}}
        public string StartedModel="",StartedEffort="",LastPhase="",LastTurn="",FinishedTurn="";
        public readonly System.Diagnostics.Stopwatch Watch=new System.Diagnostics.Stopwatch();
        public readonly List<string> Milestones=new List<string>();
        public bool ShowStages,Writing;
        public int CommandCount;
        public readonly Dictionary<string,string> ActiveCommands=new Dictionary<string,string>();
        public bool CheckingStop,StopWarning;
        public Obj DeferredEnd;
        public long LastUpdate;
        public bool ScrollPending,Stopping,Unread,Failed,Interrupted;
        public object[] Plan=new object[0];public bool Expanded;public int PlanDone;
        public double Offset;
        public bool Reading;
        public long RecentlyRead;
        public int Selection=-1,SelectedLength;
        public readonly Queue<string> EndedTurns=new Queue<string>();
        public readonly StackPanel Messages=new StackPanel();
        public readonly Dictionary<string,Answer> Texts=new Dictionary<string,Answer>();
        public StackPanel Details;
        public TextBlock Summary;
        public string Group="";
        public int Count,Failures;
    }
    readonly Dictionary<string,Job> jobs=new Dictionary<string,Job>();
    Job visible=new Job();
    string thread {get{return visible.Id;}set{visible.Id=value;}}
    string turn {get{return visible.Turn;}set{visible.Turn=value;}}
    bool stopping {get{return visible.Stopping;}set{visible.Stopping=value;}}
    Job freshDraft;
    StackPanel Feed {get{return visible.Messages;}}
    TextBox Search {get{return F<TextBox>("Search");}}
    bool folded,expanded;
    bool Running {get{return jobs.Values.Any(j=>j.Turn!="");}}
    string connected="";
    void Layout(){
        bool open=F<Grid>("Conversation").Visibility==Visibility.Visible;
        bool show=open&&!folded&&(Window.ActualWidth>=810||expanded);
        F<Border>("Sidebar").Visibility=show?Visibility.Visible:Visibility.Collapsed;
        F<ColumnDefinition>("Rail").Width=new GridLength(!show?0:Window.ActualWidth<930?208:236);
        Btn("Unfold").Visibility=show?Visibility.Collapsed:Visibility.Visible;
        F<StackPanel>("FormFields").Width=Math.Max(260,Math.Min(416,Window.ActualWidth-95));
        bool empty=Feed.Children.Count==0;
        ResizeWelcome();
        F<Grid>("Below").Visibility=empty?Visibility.Visible:Visibility.Collapsed;
        F<Grid>("Conversation").RowDefinitions[3].Height=empty?new GridLength(.94,GridUnitType.Star):GridLength.Auto;
    }
    void Toggle(bool show){folded=!show;expanded=show;Layout();}
    void InitWorkspace(){
        Window.SizeChanged+=delegate{Layout();};
        F<Grid>("Conversation").SizeChanged+=delegate{ResizeSpace();};
        F<Grid>("ComposerActions").SizeChanged+=delegate{ResizeControls();};
        Btn("Unfold").Click+=delegate{Toggle(true);};
        Btn("Fold").Click+=delegate{Toggle(false);};
        Btn("QuickNew").Click+=delegate{NewThread();};
        Search.TextChanged+=delegate{Filter();};
        Search.PreviewKeyDown+=delegate(object s,KeyEventArgs e){
            if(e.Key==Key.Escape){Search.Clear();Input.Focus();e.Handled=true;}
            if(e.Key==Key.Return&&History.Items.Count>0&&History.IsEnabled){History.SelectedIndex=0;Input.Focus();e.Handled=true;}
        };
        Window.PreviewKeyDown+=delegate(object s,KeyEventArgs e){
            if(Keyboard.Modifiers!=ModifierKeys.Control||!F<Grid>("Conversation").IsVisible)return;
            if(e.Key==Key.B)Toggle(F<Border>("Sidebar").Visibility!=Visibility.Visible);
            else if(e.Key==Key.K&&Btn("SearchAll").IsEnabled){OpenArchiveSearch();}
            else if(e.Key==Key.N&&Btn("NewChat").IsEnabled)NewThread();
            else return;
            e.Handled=true;
        };
        Btn("EarlierThreads").Click+=async delegate{await EarlierThreads();};
        Filter();Layout();
    }
    readonly List<Recent> recentItems=new List<Recent>();
    void Filter(){
        bool was=listing;listing=true;
        try{
            string query=Search.Text.Trim();
            Label("SearchHint").Visibility=Label("SearchKey").Visibility=Search.Text.Length==0?Visibility.Visible:Visibility.Collapsed;
            History.Items.Clear();
            Label("RecentLabel").Text=scope=="全部"?"最近对话":scope;
            if(scope=="已归档"){
                // 归档首屏独立取数，进入列表前与续页采用同样的有效性和去重规则。
                var seen=new HashSet<string>(StringComparer.Ordinal);
                archived.RemoveAll(x=>String.IsNullOrWhiteSpace(x.Id)||String.IsNullOrWhiteSpace(x.Title)||!seen.Add(x.Id));
            }
            var set=scope=="已归档"?archived:recentItems;
            foreach(var item in set.OrderByDescending(x=>favorites.Contains(x.Id))){
                bool pinned=favorites.Contains(item.Id);
                if(scope=="已置顶"&&!pinned)continue;
                if(scope=="运行中"&&(!jobs.ContainsKey(item.Id)||jobs[item.Id].Turn==""))continue;
                item.Star=pinned?"★  ":"";
                if(query.Length!=0&&item.Title.IndexOf(query,StringComparison.OrdinalIgnoreCase)<0)continue;
                Job job;
                if(jobs.TryGetValue(item.Id,out job)){
                    item.Age=job.Stopping?"停止中":job.PendingAnswers.Count>0?"待回答":job.Turn!=""?"运行中":job.Failed?"失败":job.Interrupted?"已停止":job.MeshIncomplete?"建模未完成":job.ImageIncomplete?"绘图未完成":job.Unread?"已完成":item.Time;
                    bool unsent=job!=visible&&(job.Draft.Length>0||job.Files.Count>0);
                    if(unsent&&job.Turn==""&&!job.Failed)item.Age="草稿";
                    item.Tone=job.PendingAnswers.Count>0?"#A6472E":job.Failed||job.IncompleteLabel!=null&&!job.Interrupted&&job.Turn==""?"#AB442C":job.Turn!=""?"#13775D":job.Unread?"#2867B0":"#736D66";
                }else{item.Age=savedDrafts.ContainsKey(item.Id)?"草稿":item.Time;item.Tone="#736D66";}
                History.Items.Add(item);if(item.Id==thread)History.SelectedItem=item;
            }
            UpdateThreadButton();
            Label("EmptyHistory").Text=query.Length!=0?"没有匹配的对话":scope=="运行中"?"暂无运行中的任务":scope=="已归档"?"暂无归档":scope=="已置顶"?"右键对话可置顶":"还没有对话";
            Label("EmptyHistory").Visibility=History.Items.Count==0?Visibility.Visible:Visibility.Collapsed;
        }finally{listing=was;}
    }
    static string Age(string stamp){
        long seconds;
        if(!long.TryParse(stamp,out seconds)||seconds<1||seconds>253402300799L)return "";
        var d=DateTimeOffset.FromUnixTimeSeconds(seconds).LocalDateTime;
        var dt=DateTime.Now-d;
        if(dt.TotalMinutes<1)return "刚刚";
        if(dt.TotalMinutes<60)return ((int)dt.TotalMinutes)+" 分";
        if(d.Date==DateTime.Today)return d.ToString("HH:mm");
        if(d.Date==DateTime.Today.AddDays(-1))return "昨天";
        return d.ToString("M/d");
    }
    void Pin(Job j){
        recentItems.RemoveAll(x=>x.Id==j.Id);
        recentItems.Insert(0,new Recent{Id=j.Id,Title=j.Title,Time="刚刚"});Filter();
    }
    long readingSequence;
    static bool Evictable(Job j){
        return j.Id!=""&&j.Turn==""&&!j.Unread&&!j.Failed&&j.Draft.Length==0&&j.Files.Count==0&&!j.Stopping;
    }
    void Activate(Job j){
        var sc=F<ScrollViewer>("Feed");
        var before=visible;
        if(before!=j)CloseFindChat();
        CaptureEditor(before);before.Offset=sc.VerticalOffset;
        before.Reading=sc.ScrollableHeight-before.Offset>125;
        before.RecentlyRead=++readingSequence;
        if(before!=j&&before.RestoredDraft&&before.Draft==""){
            ForgetDraft(before.Id);before.RestoredDraft=false;
        }
        var host=F<StackPanel>("Messages");
        host.Children.Clear();host.Children.Add(j.Messages);
        if(before!=j&&before.Id==""&&(before.Draft!=""||before.Files.Count>0))freshDraft=before;
        if(j==freshDraft)freshDraft=null;
        DraftBadges();
        visible=j;ShowChoices(j);RenderPlan();RefreshProgress();RefreshJump();
        bool bottom=!j.Reading&&(j.Unread||j.Turn!="");
        j.Unread=false;
        Label("PageTitle").Text=j.Title;Label("PageTitle").ToolTip=j.Title;
        if(before!=j)ShowEditor(j);
        RenderFiles();
        Status(j.Progress);Layout();State();Filter();
        // Keep at most three idle, scrolled-back views. Preserve running jobs and drafts independently.
        if(before!=j&&!before.Reading&&Evictable(before))jobs.Remove(before.Id);
        foreach(var idle in jobs.Values.Where(x=>x!=j&&x.Reading&&Evictable(x)).OrderByDescending(x=>x.RecentlyRead).Skip(3).ToArray())
            jobs.Remove(idle.Id);
        Window.Dispatcher.BeginInvoke(new Action(()=>{if(visible==j){if(bottom)sc.ScrollToEnd();else sc.ScrollToVerticalOffset(j.Offset);}}));
    }
    void NewThread(){
        if(sending||offline)return;
        ++scopeRequest;scope="全部";Search.Clear();
        if(visible.Id==""&&(Input.Text!=""||visible.Files.Count>0)){
            Status("当前是未发送的草稿。发送或清空后可另开对话。");Input.Focus();return;
        }
        Activate(freshDraft??new Job());Input.Focus();
    }
    async Task OpenRecent(Recent value){
        if(sending||closing){Filter();return;}
        if(value==null||value.Id==thread||listing)return;
        if(archived.Contains(value)){
            if(MessageBox.Show(Window,"恢复此对话到最近列表？","恢复归档",MessageBoxButton.YesNo,MessageBoxImage.Question)==MessageBoxResult.Yes)
                try{await Archive(value,false);}catch(Exception e){Status(Json.Clean(e.Message));}
            else Filter();
            return;
        }
        Job j;
        if(jobs.TryGetValue(value.Id,out j))Activate(j);
        else await Resume(value.Id,value.Title);
    }
    void Status(string v){StatusFor(visible,v);}
    void StatusFor(Job j,string v){
        j=j.HistoryOwner??j;
        j.Progress=Json.Clean(v);
        if(visible!=j)return;
        Label("Progress").Text=Cut(j.Progress,200);
        Label("Progress").ToolTip=Cut(j.Progress,1400);
        F<DockPanel>("StatusRow").Visibility=v==""&&j.Plan.Length==0?Visibility.Collapsed:Visibility.Visible;
        F<System.Windows.Shapes.Ellipse>("ActivityDot").Fill=ColorOf(j.Failed||offline||(j.IncompleteLabel!=null&&j.Turn==""&&!j.Interrupted)?"#BB542D":"#229565");
    }
    void EndAll(){
        offline=true;
        foreach(var j in jobs.Values){ExpireQuestions(j);if(j.Turn!=""){j.Turn="";j.Stopping=false;j.Failed=true;j.Progress="连接已断开";j.Watch.Stop();}}
        RefreshProgress();State();Filter();Status("炸酱面任务进程已退出，请在「连接与权限」中重新打开。");
    }
}


