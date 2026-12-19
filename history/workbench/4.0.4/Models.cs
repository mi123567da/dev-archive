using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Collections.Generic;
using System.Web.Script.Serialization;
public sealed class Choice {
    public string Id{get;set;}
    public string Name{get;set;}
    public List<Choice> Levels=new List<Choice>();
    public override string ToString(){return Name;}
}
static class ModelCatalog {
    internal const string Default="codex/gpt-6.3-astra";
    static readonly string[] ids={Default,"codex/gpt-6.2-sol","codex/gpt-6.1-terra"};
    static readonly string[] names={"BENCH-6.3 Astra","BENCH-6.2 Sol","BENCH-6.1 Terra"};
    static readonly string[] levels={"low","medium","high","xhigh","max","ultra","persistent"};
    static readonly string[] captions={"低","中","高","超高","最高","极致","持续"};
    internal static List<Choice> Models=new List<Choice>();
    internal static string Model=Default,Effort="";
    internal static bool Valid(string id){return id!=null&&System.Text.RegularExpressions.Regex.IsMatch(id,@"\A[A-Za-z0-9][A-Za-z0-9_./:@+\-]{0,159}\z");}
    static string Display(string id){
        string a=id.StartsWith("codex/gpt-",StringComparison.OrdinalIgnoreCase)?id.Substring(6):id;
        return System.Text.RegularExpressions.Regex.Replace(a,@"(?i)\bgpt(?=-|$)","BENCH");
    }
    internal static void Manual(string model){
        if(!Valid(model))throw new IOException("模型 ID 格式不正确。");
        Read(new JavaScriptSerializer().Serialize(new {data=new[]{new {id=model,reasoning_levels=new[]{"low","medium","high","xhigh"}}}}));
    }
    internal static void Read(string json){
        var root=new JavaScriptSerializer{MaxJsonLength=4000000}.DeserializeObject(json);
        var models=new List<Choice>();
        foreach(var row in Json.Items(root,"data")){
            var id=Json.Str(row,"id");int index=Array.IndexOf(ids,id);
            if(!Valid(id)||models.Any(x=>x.Id==id))continue;
            var model=new Choice{Id=id,Name=index>=0?names[index]:Display(id)};
            model.Levels.Add(new Choice{Id="",Name="思考 · 自动"});
            var supported=Json.Items(row,"reasoning_levels").Select(n=>Convert.ToString(n)).Concat(
                Json.Items(row,"supported_reasoning_levels").Select(o=>Json.Str(o,"effort"))).Distinct().ToList();
            for(int k=0;k<levels.Length;k++)if(supported.Contains(levels[k]))
                model.Levels.Add(new Choice{Id=levels[k],Name="思考 · "+captions[k]});
            models.Add(model);
        }
        if(models.Count==0)throw new Exception("没有可用模型。请核对密钥、接口和可用模型 ID。");
        Models=models.OrderBy(m=>Array.IndexOf(ids,m.Id)>=0?Array.IndexOf(ids,m.Id):ids.Length).ToList();
        var selected=Models.FirstOrDefault(m=>m.Id==Model)??Models[0];
        Model=selected.Id;if(!selected.Levels.Any(e=>e.Id==Effort))Effort="";
    }
}
public sealed partial class Shell {
    // Keep the selected options apart from the immutable options of a running turn.
    readonly Dictionary<string,string[]> threadChoices=new Dictionary<string,string[]>();
    void KeepChoice(Job j){
        if(j.Id==""||j.Model=="")return;
        threadChoices[j.Id]=new[]{j.Model,j.Effort};
    }
    Job RestoreChoice(string id,string title){
        var j=new Job{Id=id,Title=title};
        string[] pair;
        if(threadChoices.TryGetValue(id,out pair)){j.Model=pair[0];j.Effort=pair[1];}
        return j;
    }
    string ChoiceLabel(string model,string effort){
        var m=ModelCatalog.Models.FirstOrDefault(it=>it.Id==model);
        if(m==null)return "默认模型";
        var level=m.Levels.FirstOrDefault(it=>it.Id==effort);
        return m.Name+" · "+(level==null?"自动":level.Name.Replace("思考 · ",""));
    }
    void RefreshChoiceNotice(){
        var j=visible;
        bool active=j.Turn!=""&&j.StartedModel!="";
        bool changed=active&&(j.StartedModel!=j.Model||j.StartedEffort!=j.Effort);
        var next=Label("NextChoice");
        next.Visibility=changed?Visibility.Visible:Visibility.Collapsed;
        string tip=active?"本轮使用 "+ChoiceLabel(j.StartedModel,j.StartedEffort)+"。更改会在下一轮生效，追加要求不切换。":"选择模型和思考强度";
        if(changed){
            next.Text="下轮生效";
            tip+="\n下一轮  "+ChoiceLabel(j.Model,j.Effort);
        }
        string selected=ChoiceLabel(j.Model,j.Effort);
        next.ToolTip=Efforts.ToolTip=tip;
        Models.ToolTip=selected+"\n"+j.Model+"\n"+tip;
        System.Windows.Automation.AutomationProperties.SetName(Models,"模型 "+selected);
    }
    bool picking;
    ComboBox Models {get{return F<ComboBox>("ModelPicker");}}
    ComboBox Efforts {get{return F<ComboBox>("EffortPicker");}}
    void SetupChoices(){
        Models.SelectionChanged+=delegate{
            if(picking||Models.SelectedItem==null)return;
            var m=(Choice)Models.SelectedItem;
            picking=true;
            Efforts.ItemsSource=m.Levels;
            Efforts.SelectedItem=m.Levels.FirstOrDefault(v=>v.Id==visible.Effort)??m.Levels[0];
            picking=false;RememberChoice();
        };
        Efforts.SelectionChanged+=delegate{if(!picking)RememberChoice();};
    }
    void ShowChoices(Job job){
        if(ModelCatalog.Models.Count==0)return;
        picking=true;
        Models.ItemsSource=ModelCatalog.Models;
        var model=ModelCatalog.Models.FirstOrDefault(m=>m.Id==(job.Model==""?ModelCatalog.Model:job.Model))??ModelCatalog.Models[0];
        string level=job.Model==""?ModelCatalog.Effort:job.Effort;
        var effort=model.Levels.FirstOrDefault(e=>e.Id==level)??model.Levels[0];
        Models.SelectedItem=model;Efforts.ItemsSource=model.Levels;Efforts.SelectedItem=effort;
        job.Model=model.Id;job.Effort=effort.Id;RefreshChoiceNotice();
        picking=false;
    }
    void RememberChoice(){
        if(Models.SelectedItem==null||Efforts.SelectedItem==null)return;
        visible.Model=ModelCatalog.Model=((Choice)Models.SelectedItem).Id;
        visible.Effort=ModelCatalog.Effort=((Choice)Efforts.SelectedItem).Id;
        KeepChoice(visible);RefreshChoiceNotice();
        if(!IsDevelopment&&F<CheckBox>("Remember").IsChecked==true&&File.Exists(profile)){
            try{RememberSession(folder,permission,true);}
            catch{Status("选项已更改，但未能保存到本机。");}
        }
        Input.Focus();
    }
}

