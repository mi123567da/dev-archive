using System;
using System.Linq;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using Obj=System.Collections.Generic.Dictionary<string,object>;

// Keep a prompt on the originating job. A prompt in a background task never
// steals keyboard focus or blocks a different task. Never submit on a timer.
public sealed partial class Shell {
    void AskInThread(Job job,Obj request,object id){
        var client=rpc;
        string turnId=Json.Str(request,"turnId");
        var qs=Json.Items(request,"questions");
        if(job==null||job.Turn==""||job.Turn!=turnId||job.Stopping||qs.Length==0||qs.Length>20){
            client.Write(new {id=id,result=new {answers=new Obj()}});return;
        }
        if(job.PendingAnswers.ContainsKey(id))return;
        var form=new StackPanel();
        var card=new Border{Child=form,Background=ColorOf("#FFFCF9"),BorderThickness=new Thickness(1),BorderBrush=ColorOf("#E2D8CF"),
            CornerRadius=new CornerRadius(14),Padding=new Thickness(16,13,16,12),Margin=new Thickness(0,8,0,12)};
        var label=new TextBlock{Text="需要你补充",Foreground=ColorOf("#9B452F"),FontWeight=FontWeights.SemiBold,FontSize=13};
        form.Children.Add(label);
        var fields=new Dictionary<string,Func<string>>();
        var validate=new TextBlock{Foreground=ColorOf("#9B452F"),TextWrapping=TextWrapping.Wrap,FontSize=12,Margin=new Thickness(0,7,0,0)};
        foreach(var question in qs){
            string key=Json.Str(question,"id"),title=Json.Str(question,"question");
            if(key==""||fields.ContainsKey(key))continue;
            var heading=new TextBlock{Text=Cut(Json.Clean(title),2500),TextWrapping=TextWrapping.Wrap,FontSize=15,
                Margin=new Thickness(0,11,0,6),FontWeight=FontWeights.SemiBold};
            form.Children.Add(heading);
            if(Object.Equals(Json.Get(question,"isSecret"),true)){
                form.Children.Add(new TextBlock{Text="涉及敏感信息，请在相应应用中自行设置。本项将留空。",TextWrapping=TextWrapping.Wrap,FontSize=13});
                continue;
            }
            var choices=Json.Items(question,"options");
            var buttons=new List<RadioButton>();
            string group="Question_"+Guid.NewGuid().ToString("N");
            foreach(var choice in choices.Take(30)){
                string text=Json.Str(choice,"label"),explain=Json.Clean(Json.Str(choice,"description"));
                if(text=="")continue;
                var content=new StackPanel();
                content.Children.Add(new TextBlock{Text=Cut(Json.Clean(text),400),TextWrapping=TextWrapping.Wrap});
                if(explain!="")content.Children.Add(new TextBlock{Text=Cut(explain,800),TextWrapping=TextWrapping.Wrap,FontSize=12.5,
                    Foreground=ColorOf("#625D58"),Margin=new Thickness(0,3,0,0)});
                var option=new RadioButton{GroupName=group,Content=content,Tag=text,VerticalContentAlignment=VerticalAlignment.Top,
                    HorizontalContentAlignment=HorizontalAlignment.Stretch,Padding=new Thickness(6,0,0,0),Margin=new Thickness(2,5,0,4)};
                AutomationProperties.SetName(option,Json.Clean(text+" "+explain));
                option.Checked+=delegate{validate.Text="";};
                buttons.Add(option);form.Children.Add(option);
            }
            var input=new TextBox{TextWrapping=TextWrapping.Wrap,Padding=new Thickness(9,7,9,7),MaxHeight=95,
                VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Margin=new Thickness(0,4,0,0),AcceptsReturn=true,ToolTip="输入你的回答"};
            if(buttons.Count==0||Object.Equals(Json.Get(question,"isOther"),true)){
                if(buttons.Count>0)form.Children.Add(new TextBlock{Text="或输入其他回答",FontSize=12,Foreground=ColorOf("#615A54"),Margin=new Thickness(0,4,0,0)});
                AutomationProperties.SetName(input,heading.Text);
                input.TextChanged+=delegate{validate.Text="";if(input.Text.Length>0)foreach(var b in buttons)b.IsChecked=false;};
                foreach(var b in buttons)b.Checked+=delegate{validate.Text="";input.Clear();};
                input.BorderThickness=new Thickness(0);input.Padding=new Thickness(0);input.Margin=new Thickness(0);
                form.Children.Add(new Border{Style=(Style)Window.FindResource("field"),Child=input,Margin=new Thickness(0,4,0,0)});
            }
            fields[key]=delegate{
                var selected=buttons.FirstOrDefault(b=>b.IsChecked==true);
                return selected==null?input.Text.Trim():(string)selected.Tag;
            };
        }
        var row=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,4,0,0)};
        var skip=new Button{Content="跳过",Padding=new Thickness(13,6,13,6)};
        var submit=new Button{Content="提交回答",Style=(Style)Window.FindResource("primary"),Margin=new Thickness(6,0,0,0),Padding=new Thickness(14,6,14,6)};
        row.Children.Add(skip);
        if(fields.Count>0)row.Children.Add(submit);
        form.Children.Add(validate);form.Children.Add(row);
        bool resolved=false;
        Action<string> finish=delegate(string state){
            if(resolved)return;
            resolved=true;job.PendingAnswers.Remove(id);
            card.Child=new TextBlock{Text=state,Foreground=ColorOf("#635B55"),TextWrapping=TextWrapping.Wrap,FontSize=13};
            card.Padding=new Thickness(13,8,13,8);Filter();
        };
        Action<bool> reply=delegate(bool send){
            if(resolved)return;
            if(closing||rpc!=client||offline||job.Turn!=turnId||job.Stopping){finish("问题已结束");return;}
            var answers=new Obj();
            foreach(var pair in fields){
                string answer=send?pair.Value():"";
                if(send&&answer.Length>12000){validate.Text="回答超过 12000 字符，请分段发送。";return;}
                if(send&&answer==""){validate.Text="还有问题未回答，请选择、填写或跳过。";return;}
                answers[pair.Key]=new {answers=answer==""?new string[0]:new[]{answer}};
            }
            try{
                submit.IsEnabled=skip.IsEnabled=false;
                client.Write(new {id=id,result=new {answers=answers}});
                finish(send?"已提交回答":"已跳过问题");
                Phase(job,job.PendingAnswers.Count>0?"还有问题等待补充…":"等待任务继续…");
            }catch{
                validate.Text="未确认送达，请核对连接和任务状态。";
                submit.IsEnabled=skip.IsEnabled=true;
            }
        };
        submit.Click+=delegate{reply(true);};skip.Click+=delegate{reply(false);};
        job.PendingAnswers[id]=finish;job.Messages.Children.Add(card);
        Phase(job,"等待你补充信息…");Filter();
        if(job==visible){Layout();Scroll(job,true);}
    }
    void ExpireQuestions(Job job){
        foreach(var finish in job.PendingAnswers.Values.ToArray())finish("问题已结束");
    }
}

