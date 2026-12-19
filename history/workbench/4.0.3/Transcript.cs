using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Win32;

public sealed partial class Shell {
    sealed class Spoken {
        public string From;
        public string Body;
        public Answer Reply;
        public string AsText(bool plain){
            if(Reply==null)return Body??"";
            return plain?Reply.Plain:Reply.Text;
        }
    }
    static string TranscriptText(Job j,bool plain){
        var text=new StringBuilder();
        string title=j.Title.Replace('\n',' ').Replace('\r',' ').Trim();
        text.Append(plain?"":"# ").AppendLine(title.Length>0?title:"炸酱面 · 对话记录");
        foreach(var line in j.Spoken){
            string body=line.AsText(plain);
            if(String.IsNullOrWhiteSpace(body))continue;
            text.AppendLine().Append(plain?"":"## ").AppendLine(line.From).AppendLine().AppendLine(body.TrimEnd('\r','\n'));
        }
        return text.ToString();
    }
    static void WriteTranscript(string path,string data){
        string full=Path.GetFullPath(path);
        if(!Regex.IsMatch(full,@"(?i)^[a-z]:\\[^:]+\.(md|txt)\z")||new DriveInfo(Path.GetPathRoot(full)).DriveType!=DriveType.Fixed)
            throw new IOException("请选择本机磁盘上的 .md 或 .txt 文件。");
        for(var current=new DirectoryInfo(Path.GetDirectoryName(full));current!=null;current=current.Parent)
            if((current.Attributes&FileAttributes.ReparsePoint)!=0)throw new IOException("请改用本机普通目录。");
        string tmp=Path.Combine(Path.GetDirectoryName(full),".bench-"+Guid.NewGuid().ToString("N")+".tmp");
        bool created=false;
        try{
            using(var stream=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                created=true;using(var writer=new StreamWriter(stream,new UTF8Encoding(true)))writer.Write(data);
            }
            if(File.Exists(full)){
                if((File.GetAttributes(full)&FileAttributes.ReparsePoint)!=0)throw new IOException("无法覆盖链接文件。");
                File.Replace(tmp,full,null);
            }else File.Move(tmp,full);
            created=false;
        }finally{if(created)try{File.Delete(tmp);}catch{}}
    }
    async void ExportTranscript(){
        Job source=visible;
        if(source.OlderCursor!=""&&!await ReadAllPages(source))return;
        if(source.Spoken.Count==0){Status("当前对话还没有文字可保存。");return;}
        try{
            var picker=new SaveFileDialog{Title="保存对话文字（不含附件、图片和执行记录）",OverwritePrompt=true,AddExtension=true,
                FileName="炸酱面-对话-"+DateTime.Now.ToString("yyyyMMdd-HHmm"),DefaultExt=".md",
                Filter="Markdown 格式 (*.md)|*.md|纯文本 (*.txt)|*.txt"};
            if(picker.ShowDialog(Window)!=true)return;
            string target=picker.FileName;
            WriteTranscript(target,TranscriptText(source,String.Equals(Path.GetExtension(target),".txt",StringComparison.OrdinalIgnoreCase)));
            StatusFor(source,"已保存对话文字  ·  "+Path.GetFileName(target));
        }catch(Exception ex){StatusFor(source,"无法保存对话  ·  "+Cut(Json.Clean(ex.Message),140));}
    }
    void LastResponse(){
        try{
            var last=visible.Spoken.LastOrDefault(x=>x.Reply!=null&&!String.IsNullOrWhiteSpace(x.Reply.Text));
            if(last==null){Status("当前还没有可复制的回复。");return;}
            Markdown.Put(last.AsText(false));Status("已复制最近一条回复");
        }catch{Status("剪贴板正忙，稍后可重新复制。");}
    }
    void DraftBadges(){
        bool has=freshDraft!=null&&(freshDraft.Files.Count!=0||freshDraft.Draft!="");
        Label("FreshLabel").Text=has?"继续草稿":"新对话";
        string tip=has?"继续编辑未发送的新对话   Ctrl+N":"新对话   Ctrl+N";
        Btn("NewChat").ToolTip=Btn("QuickNew").ToolTip=tip;
    }
    void SetupTranscript(){
        Btn("NewChat").Tag=new Action[]{ExportTranscript,LastResponse,FindInChat};
        Input.ToolTip="Enter 发送   ·   Shift+Enter 换行   ·   输入框空白时按 ↑ 取回上一条文字";
        Window.PreviewKeyDown+=delegate(object sender,KeyEventArgs e){
            if(e.Handled||!F<Grid>("Conversation").IsVisible||sending)return;
            if(e.Key==Key.S&&Keyboard.Modifiers==ModifierKeys.Control){
                e.Handled=true;if(!e.IsRepeat)ExportTranscript();
            }else if(e.Key==Key.C&&Keyboard.Modifiers==(ModifierKeys.Control|ModifierKeys.Shift)){
                e.Handled=true;if(!e.IsRepeat)LastResponse();
            }
        };
        Input.PreviewKeyDown+=Recapture;
    }
    void Recapture(object sender,KeyEventArgs e){
        if(e.Handled||e.IsRepeat||e.Key!=Key.Up||Keyboard.Modifiers!=ModifierKeys.None||Input.Text.Length!=0||sending||Input.IsReadOnly||offline)return;
        var last=visible.Spoken.LastOrDefault(item=>item.From=="你"&&!String.IsNullOrWhiteSpace(item.Body));
        if(last==null)return;
        e.Handled=true;RecallMessage(last.Body);
    }
}
