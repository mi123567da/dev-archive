using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Collections.Generic;
using System.Collections.Concurrent;

public sealed partial class Shell {
    readonly DispatcherTimer turnClock=new DispatcherTimer(DispatcherPriority.Background){Interval=TimeSpan.FromSeconds(1)};
    // Stage arrives off the UI thread. Capture the turn before queuing its update.
    readonly ConcurrentDictionary<string,string> progressTurns=new ConcurrentDictionary<string,string>();
    void SetupTurnDisplay(){
        Btn("ContinueTask").Click+=async delegate{
            if(!visible.CanContinue||thread==""||turn!=""||sending||offline||closing||stopping||rpc==null)return;
            await Submit(true);
        };
        Btn("StageToggle").Click+=delegate{
            visible.ShowStages=!visible.ShowStages;
            if(visible.ShowStages){visible.Expanded=false;RenderPlan();}
            RefreshProgress();
        };
        turnClock.Tick+=delegate{UpdateTime();};
    }
    static string TimeMark(Job j){
        TimeSpan t=j.Watch.Elapsed;
        return (t.TotalHours>=1?((int)t.TotalHours).ToString()+":":"")+t.Minutes.ToString("00")+":"+t.Seconds.ToString("00");
    }
    void UpdateTime(){
        var j=visible;
        if(j.Milestones.Count==0)return;
        bool waiting=j.Watch.IsRunning&&!j.Stopping&&j.Watch.ElapsedMilliseconds-j.LastUpdate>=20000;
        string title=(waiting?"等待更新  ":j.Watch.IsRunning?"任务进度  ":"查看进度  ")+TimeMark(j)+(j.ShowStages?"  ⌃":"  ⌄");
        if(!Object.Equals(Btn("StageToggle").Content,title))Btn("StageToggle").Content=title;
    }
    void RefreshProgress(){
        var j=visible;
        bool has=j.Milestones.Count>0;
        bool show=has&&j.ShowStages;
        if(!closing&&j.Watch.IsRunning){if(!turnClock.IsEnabled)turnClock.Start();}
        else turnClock.Stop();
        Btn("StageToggle").Visibility=has?Visibility.Visible:Visibility.Collapsed;
        F<Border>("StagePanel").Visibility=show?Visibility.Visible:Visibility.Collapsed;
        if(show){
            Label("StageText").Text=String.Join("\n",j.Milestones);
            F<ScrollViewer>("StageScroll").ScrollToEnd();
        }else Label("StageText").Text="";
        UpdateTime();
    }
    void StartTurn(Job j,string id){
        if(String.IsNullOrWhiteSpace(id)||j.FinishedTurn==id||j.Turn!=""||j.EndedTurns.Contains(id))return;
        j.Turn=j.LastTurn=id;
        j.CanContinue=false;
        progressTurns[j.Id]=id;
        j.PictureCalls.Clear();j.FailedImagePrompt="";j.ImageIncomplete=false;j.MeshIncomplete=false;
        j.ActiveCommands.Clear();j.CheckingStop=j.StopWarning=false;j.DeferredEnd=null;
        j.Stopping=j.Failed=j.Interrupted=false;
        j.Milestones.Clear();j.LastPhase="";j.Writing=false;j.CommandCount=0;j.Watch.Restart();
        j.Change="";j.Expanded=false;j.ShowStages=false;
        if(j.StartedModel==""){j.StartedModel=j.Model;j.StartedEffort=j.Effort;}
        UpdatePlan(j,new Dictionary<string,object>());
        Milestone(j,"已提交  ·  "+ChoiceLabel(j.StartedModel,j.StartedEffort));
        Phase(j,j.Board?"Image  ·  正在提交云端分镜…":j.MakingVideo?"视频任务已提交，等待助手处理…":j.Drawing?"绘图请求已提交，等待返回…":"已提交任务，等待模型返回…");
    }
    void Milestone(Job j,string stage){
        if(stage==""||stage==j.LastPhase)return;
        j.LastUpdate=j.Watch.ElapsedMilliseconds;
        j.LastPhase=stage;
        if(j.Milestones.Count>=60)j.Milestones.RemoveAt(1);
        j.Milestones.Add(TimeMark(j)+"    "+Cut(Json.Clean(stage),156));
        if(visible==j)RefreshProgress();
    }
    static int UploadPercent(string stage){
        if(!stage.StartsWith("正在上传 · ",StringComparison.Ordinal))return -1;
        var match=System.Text.RegularExpressions.Regex.Match(stage,@"\A正在上传 · (100|[1-9]?[0-9])%\z");
        return match.Success?int.Parse(match.Groups[1].Value):-1;
    }
    void Phase(Job j,string stage){
        if(j.Turn==""||j.Stopping||j.LastPhase==stage)return;
        if((j.Drawing||j.AutoImage!=null)&&(stage=="正在思考…"||stage=="正在回复…"))return;
        int percent=UploadPercent(stage);
        if(percent>=0){
            int prior=UploadPercent(j.LastPhase);
            if(percent<=prior)return;
            if(prior>=0&&j.Milestones.Count>0)j.Milestones.RemoveAt(j.Milestones.Count-1);
        }
        Milestone(j,stage);StatusFor(j,stage);
    }
    void Writing(Job j){
        j.LastUpdate=j.Watch.ElapsedMilliseconds;
        if(j.Writing||j.Drawing)return;
        j.Writing=true;Phase(j,"正在回复…");
    }
    void EndTurn(Job j,string state){
        string ended;
        progressTurns.TryRemove(j.Id,out ended);
        FinishSummaries(j);
        ExpireQuestions(j);
        j.CancelImage();
        j.FinishedTurn=j.Turn;
        if(j.Turn!=""){
            j.EndedTurns.Enqueue(j.Turn);
            if(j.EndedTurns.Count>100)j.EndedTurns.Dequeue();
        }
        j.Watch.Stop();
        Milestone(j,state=="failed"?"任务失败":state=="interrupted"?(j.StopWarning?"回合已中断，命令状态未确认":"已停止"):j.IncompleteLabel??"已完成");
        j.Turn="";j.Stopping=false;j.Drawing=j.MakingVideo=j.Board=j.VideoImage=false;j.Unread=j!=visible;
    }
    // Only a valid local thread id and a fixed phase label cross into the UI.
    // No request text, reasoning content, credentials or raw event payloads.
    void ConnectProgress(LabGuard local){
        progressTurns.Clear();
        local.Stage+=delegate(string id,string step){
            string expected;
            if(Window.Dispatcher.HasShutdownStarted||String.IsNullOrEmpty(id)||String.IsNullOrEmpty(step)||
               !progressTurns.TryGetValue(id,out expected))return;
            Window.Dispatcher.BeginInvoke(new Action(()=>{
                Job j;
                if(closing||offline||guard!=local||!jobs.TryGetValue(id,out j)||j.Turn==""||j.Turn!=expected||j.Stopping)return;
                if(j.AutoImage!=null&&j.AutoImage.IsCancellationRequested)return;
                if(!j.Drawing&&j.AutoImage==null&&step!="上传完成，等待模型返回…"&&UploadPercent(step)<0)return;
                Phase(j,step);
            }));
        };
    }
}
