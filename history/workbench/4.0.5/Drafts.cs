using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;

public sealed partial class Shell {
    // Only unsent text and editor metadata. Never serialize attachments, chat history or the sign-in key.
    sealed class DraftText {
        public string Id,Title,Body,Model,Effort;
        public int Cursor,Selection;
        public bool Chat,HadFiles;
    }
    readonly Dictionary<string,DraftText> savedDrafts=new Dictionary<string,DraftText>();
    string draftFile;
    byte[] draftEntropy;
    bool draftUnusable;
    const int DraftLimit=16777216;
    static JavaScriptSerializer DraftJson(){return new JavaScriptSerializer{MaxJsonLength=DraftLimit,RecursionLimit=15};}
    static void WritePrivateFile(string path,byte[] data){
        string tmp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
        try{
            using(var output=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                output.Write(data,0,data.Length);output.Flush(true);
            }
            if(File.Exists(path))File.Replace(tmp,path,null);else File.Move(tmp,path);
        }finally{try{if(File.Exists(tmp))File.Delete(tmp);}catch(IOException){}}
    }
    void CaptureEditor(Job j){
        j.Draft=Input.Text;j.Selection=Input.SelectionStart;j.SelectedLength=Input.SelectionLength;
    }
    void ShowEditor(Job j){
        bool undo=Input.IsUndoEnabled;
        Input.IsUndoEnabled=false;
        try{
            Input.Text=j.Draft;
            int pos=j.Selection<0?Input.Text.Length:Math.Min(j.Selection,Input.Text.Length);
            Input.Select(pos,Math.Max(0,Math.Min(j.SelectedLength,Input.Text.Length-pos)));
        }finally{Input.IsUndoEnabled=undo;}
    }
    void Suggest(string template){
        if(sending||Input.IsReadOnly)return;
        if(String.IsNullOrEmpty(Input.Text))Draft(template);
        else {
            string prefix=template.TrimEnd()+"\n";
            if(!Input.Text.StartsWith(prefix,StringComparison.Ordinal)){
                Input.Select(0,0);Input.SelectedText=prefix;
            }
            Input.CaretIndex=Input.Text.Length;Input.Focus();
        }
    }
    void ClearDraftScope(){
        savedDrafts.Clear();draftFile=null;draftUnusable=false;
        if(draftEntropy!=null)Array.Clear(draftEntropy,0,draftEntropy.Length);
        draftEntropy=null;
    }
    void SetDraftScope(string key){
        ClearDraftScope();
        string dir=Path.GetFullPath(folder).TrimEnd('\\','/').ToUpperInvariant();
        using(var sha=SHA256.Create()){
            draftEntropy=sha.ComputeHash(Encoding.UTF8.GetBytes("BENCH.LocalDraft.v1\0"+Launcher.slot+"\0"+dir+"\0"+key));
            string tag=BitConverter.ToString(sha.ComputeHash(draftEntropy)).Replace("-","").Substring(0,32);
            draftFile=Path.Combine(Launcher.state,"draft-"+tag+".bin");
        }
    }
    void ReadDrafts(){
        savedDrafts.Clear();draftUnusable=false;
        if(draftFile==null||!File.Exists(draftFile))return;
        try{
            var f=new FileInfo(draftFile);
            if(f.Length>DraftLimit||(f.Attributes&FileAttributes.ReparsePoint)!=0)throw new InvalidDataException();
            byte[] bytes=ProtectedData.Unprotect(File.ReadAllBytes(draftFile),draftEntropy,DataProtectionScope.CurrentUser);
            var list=DraftJson().Deserialize<DraftText[]>(Encoding.UTF8.GetString(bytes));
            foreach(var v in list){
                if(v==null||v.Id==null||v.Id.Length>512||String.IsNullOrEmpty(v.Body))throw new InvalidDataException();
                savedDrafts.Add(v.Id,v);
            }
            if(savedDrafts.ContainsKey("")){
                freshDraft=new Job();RecoverDraft(freshDraft);
            }
        }catch(Exception){
            savedDrafts.Clear();draftUnusable=true;
        }
    }
    void IncludeDrafts(List<Recent> all){
        var extra=new List<Recent>();
        foreach(var v in savedDrafts.Values){
            if(v.Id!=""&&!all.Any(i=>i.Id==v.Id))
                extra.Add(new Recent{Id=v.Id,Title=String.IsNullOrWhiteSpace(v.Title)?"未发送的草稿":v.Title,Time="草稿"});
        }
        all.InsertRange(0,extra);
    }
    void RecoverDraft(Job j){
        DraftText v;if(!savedDrafts.TryGetValue(j.Id,out v))return;
        j.RestoredDraft=true;j.Draft=v.Body;j.Selection=v.Cursor;j.SelectedLength=v.Selection;j.ManualChat=v.Chat;
        j.Model=v.Model??"";j.Effort=v.Effort??"";
        j.Progress=v.HadFiles?"已恢复本机草稿，发送前请重新添加附件。":"已恢复本机草稿，尚未发送。";
    }
    void PersistDrafts(Dictionary<string,DraftText> data){
        if(draftFile==null)throw new IOException("请重新连接后再保存草稿。");
        if(data.Count==0){if(File.Exists(draftFile))File.Delete(draftFile);return;}
        byte[] encoded=Encoding.UTF8.GetBytes(DraftJson().Serialize(data.Values.ToArray()));
        byte[] blob=ProtectedData.Protect(encoded,draftEntropy,DataProtectionScope.CurrentUser);
        if(blob.Length>DraftLimit)throw new IOException("文字过多，请先将长文另存为本机文件。");
        WritePrivateFile(draftFile,blob);
    }
    IEnumerable<Job> DraftJobs(){
        return jobs.Values.Concat(new[]{visible,freshDraft}).Where(x=>x!=null).Distinct();
    }
    Dictionary<string,DraftText> CollectDrafts(){
        CaptureEditor(visible);
        var result=new Dictionary<string,DraftText>(savedDrafts);
        foreach(var j in DraftJobs()){
            if(j.Draft==""){result.Remove(j.Id);continue;}
            DraftText previous;savedDrafts.TryGetValue(j.Id,out previous);
            result[j.Id]=new DraftText{Id=j.Id,Body=j.Draft,Title=j.Title,Cursor=j.Selection,Selection=j.SelectedLength,
                Chat=j.ManualChat,Model=j.Model,Effort=j.Effort,HadFiles=j.Files.Count>0||(previous!=null&&previous.HadFiles)};
        }
        return result;
    }
    void StoreDrafts(bool save){
        var data=save?CollectDrafts():new Dictionary<string,DraftText>();
        PersistDrafts(data);savedDrafts.Clear();
        foreach(var p in data)savedDrafts.Add(p.Key,p.Value);
        draftUnusable=false;
    }
    void ForgetDraft(string id){
        if(!savedDrafts.Remove(id))return;
        try{PersistDrafts(savedDrafts);}catch{Status("本机旧草稿未能删除，下次请核对已发内容。");}
    }
    void BindNewDraft(string id){
        DraftText d;if(!savedDrafts.TryGetValue("",out d))return;
        savedDrafts.Remove("");d.Id=id;d.Title=visible.Title;savedDrafts[id]=d;
        try{PersistDrafts(savedDrafts);}catch{Status("草稿暂时只保留在当前窗口中。");}
    }
    bool CanLeave(string verb){
        if(Btn("OpenCli").Tag!=null&&MessageBox.Show(Window,"Codex CLI 仍在使用当前连接。"+verb+"会断开终端的连接，确定继续吗？",
            "终端仍在运行",MessageBoxButton.YesNo,MessageBoxImage.Warning,MessageBoxResult.No)!=MessageBoxResult.Yes)return false;
        if(draftFile==null)return true;
        var text=CollectDrafts();
        int files=DraftJobs().Sum(x=>x.Files.Count);
        bool changed=text.Count!=savedDrafts.Count||text.Any(pair=>{
            DraftText old;
            return !savedDrafts.TryGetValue(pair.Key,out old)||old.Body!=pair.Value.Body||
                old.Chat!=pair.Value.Chat||old.Effort!=pair.Value.Effort||old.Model!=pair.Value.Model;
        });
        if(!changed&&files==0)return true;
        try{
            if(text.Count==0){
                if(files>0&&MessageBox.Show(Window,"还有 "+files+" 个附件没有发送。要放弃附件并"+verb+"吗？","尚有附件",
                    MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes)return false;
                if(savedDrafts.Count!=0)StoreDrafts(false);
                return true;
            }
            string note="有 "+text.Count+" 份未发送的文字。"+verb+"前要保留在这台电脑上吗？\n\n是　加密保存文字，下次用相同密钥打开这个目录时恢复。\n否　放弃本工作区的文字草稿。\n取消　回到当前窗口。";
            if(files>0)note+="\n\n"+files+" 个附件不会保存，下次需要重新添加。";
            if(draftUnusable)note+="\n无法读取上次的草稿，选择保存会覆盖它。";
            var answer=MessageBox.Show(Window,note,"保留草稿",MessageBoxButton.YesNoCancel,MessageBoxImage.Question,MessageBoxResult.Cancel);
            if(answer==MessageBoxResult.Cancel||answer==MessageBoxResult.None)return false;
            if(!draftUnusable||answer==MessageBoxResult.Yes)StoreDrafts(answer==MessageBoxResult.Yes);
            return true;
        }catch(Exception){
            MessageBox.Show(Window,"草稿未能更新，已保留当前窗口。请先复制文字，检查本机保存目录和剩余空间。","无法更新草稿",MessageBoxButton.OK,MessageBoxImage.Warning);
            return false;
        }
    }
}
