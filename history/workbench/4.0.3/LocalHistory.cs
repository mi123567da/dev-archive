using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Threading;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;
using Obj = System.Collections.Generic.Dictionary<string, object>;

internal static class LocalHistory
{
    internal sealed class Entry
    {
        public string Source,Title,Path;
        public DateTime Updated;
        internal int Index = -1;
        internal string Session;
        internal FileInfo Snapshot;
    }
    internal sealed class Line { public string Role,Text; }

    const int MB = 1048576;
    // BENCH 3 kept its own Codex home beside, not inside, the new profile.
    static string PreviousRoot {
        get { return Path.Combine(Path.GetDirectoryName(Launcher.state),@"MagpieLabV2\Manual\codex\sessions"); }
    }
    // Only historical image receipts may look here. Never enumerate old
    // drawings, infer another folder from the text, or copy a whole directory.
    internal static string PreviousPicture(string name){
        if(String.IsNullOrEmpty(name)||!System.Text.RegularExpressions.Regex.IsMatch(
            name,@"\ABENCH_[a-f0-9]{32}\.(png|jpg)\z"))return null;
        try{
            string path=Path.Combine(Path.GetDirectoryName(Launcher.state),@"MagpieLabV2\Manual\生成图片",name);
            return Local(path)?path:null;
        }catch(IOException){}catch(UnauthorizedAccessException){}catch(System.Security.SecurityException){}
        return null;
    }
    internal static string ThreadKey(Entry e){
        if(e==null||e.Path==null)return "";
        string file=Path.GetFileNameWithoutExtension(e.Path);
        Guid key;
        if(!file.StartsWith("rollout-",StringComparison.OrdinalIgnoreCase)||file.Length<45
           ||!Guid.TryParseExact(file.Substring(file.Length-36),"D",out key))return "";
        return key.ToString("D");
    }
    // 0.177.4 resolves paginated history against its own session tree even
    // after reopening a fork. Keep its one parent rollout, never a credential,
    // database, config or the old Codex home. Never overwrite an existing file.
    internal static FileStream StagePrevious(Entry e,string home){
        string key=ThreadKey(e);
        var root=Path.GetFullPath(PreviousRoot)+Path.DirectorySeparatorChar;
        if(key==""||e.Source!="炸酱面 3"||e.Snapshot==null||!Local(e.Path)||
           !Path.GetFullPath(e.Path).StartsWith(root,StringComparison.OrdinalIgnoreCase))
            throw new IOException("请选择旧版的本机会话。");
        var pieces=Path.GetFullPath(e.Path).Substring(root.Length).Split(Path.DirectorySeparatorChar);
        if(pieces.Length!=4||!System.Text.RegularExpressions.Regex.IsMatch(String.Join("/",pieces),
            @"\A[0-9]{4}/[0-9]{2}/[0-9]{2}/rollout-[0-9T-]+-"+key+@"\.jsonl\z",System.Text.RegularExpressions.RegexOptions.IgnoreCase))
            throw new IOException("记录文件名与历史格式不一致。");
        using(var read=new FileStream(e.Path,FileMode.Open,FileAccess.Read,FileShare.Read)){
            if(read.Length!=e.Snapshot.Length||File.GetLastWriteTimeUtc(e.Path)!=e.Snapshot.LastWriteTimeUtc)
                throw new IOException("原对话已更新，请重新搜索。");
            using(var reader=new StreamReader(read,Encoding.UTF8,true,8192,true)){
                var first=Parser().DeserializeObject(Rows(reader,CancellationToken.None).FirstOrDefault()??"{}");
                if(S(first,"type")!="session_meta"||!String.Equals(S(Get(first,"payload"),"id"),key,StringComparison.OrdinalIgnoreCase))
                    throw new IOException("未能确认原始会话编号。");
            }
            read.Position=0;
            var dest=new DirectoryInfo(home);
            if(!DrivePath(dest.FullName)||!LocalDirectory(dest))throw new IOException("会话目录不可用。");
            foreach(string part in new[]{"sessions",pieces[0],pieces[1],pieces[2]}){
                dest=dest.CreateSubdirectory(part);
                if(!LocalDirectory(dest))throw new IOException("会话目录不可用。");
            }
            string target=Path.Combine(dest.FullName,pieces[3]);
            if(!File.Exists(target)){
                string tmp=Path.Combine(dest.FullName,".import-"+Guid.NewGuid().ToString("N")+".part");
                bool own=false;
                try{
                    using(var output=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                        own=true;read.CopyTo(output);output.Flush(true);
                    }
                    File.Move(tmp,target);own=false;
                }finally{if(own)try{File.Delete(tmp);}catch(IOException){}}
            }
            if(!Local(target))throw new IOException("无法确认历史副本。");
            var slot=new FileStream(target,FileMode.Open,FileAccess.Read,FileShare.Read);
            try{
                read.Position=0;
                using(var hash=System.Security.Cryptography.SHA256.Create()){
                    if(slot.Length!=read.Length||!hash.ComputeHash(read).SequenceEqual(hash.ComputeHash(slot)))
                        throw new IOException("同名历史内容发生变化，未覆盖原副本。");
                }
                return slot;
            }catch{slot.Dispose();throw;}
        }
    }
    static readonly string Home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
    static readonly string Db = Path.Combine(Home, @".local\share\opencode\opencode.db");
    static readonly string[] Extensions = {".json",".jsonl",".md",".markdown",".txt"};
    static readonly HashSet<string> Headers = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "assistant","user","用户","助手","你","炸酱面","system","developer","tool","tool_result","tool_use",
        "thinking","reasoning","analysis","commentary","系统","系统提示词","开发者","工具","工具结果","推理","思考","分析"
    };
    static readonly string[] Noise = {
        "# AGENTS.md instructions", "<environment_context", "<permissions instructions",
        "<user_instructions", "<developer_instructions", "<system-reminder", "<system_instruction",
        "<local-command-", "<command-name>", "<task-notification>", "<turn_aborted>",
        "<subagent_notification>", "<collaboration_mode>", "<skills_instructions>", "<tool_result",
        "<system>", "<think>", "<reasoning>", "<INSTRUCTIONS>", "<functions."
    };
    static object Get(object obj,string name)
    {
        var d=obj as Obj;
        object v;
        return d!=null && d.TryGetValue(name,out v) ? v : null;
    }
    static string S(object o,string key) { return Get(o,key) as string ?? ""; }
    static bool Flag(object o,string key) { return Object.Equals(Get(o,key),true); }
    static object[] Items(object o) { return o as object[] ?? new object[0]; }
    static JavaScriptSerializer Parser()
    {
        return new JavaScriptSerializer { MaxJsonLength=8*MB, RecursionLimit=64 };
    }
    static bool DrivePath(string path)
    {
        return !String.IsNullOrWhiteSpace(path) && path.Length>=3 && path[1]==':' &&
            (path[2]=='\\' || path[2]=='/') && path.IndexOf(':',2)<0;
    }
    static bool LocalDirectory(DirectoryInfo dir)
    {
        if(new DriveInfo(dir.Root.FullName).DriveType==DriveType.Network) return false;
        // Check ancestors before inspecting their descendants, including the scan roots.
        var parents=new Stack<DirectoryInfo>();
        for(var p=dir;p!=null;p=p.Parent) parents.Push(p);
        foreach(var p in parents)
            if((p.Attributes & (FileAttributes.ReparsePoint|FileAttributes.Offline))!=0) return false;
        return true;
    }
    static bool Local(string path)
    {
        if(!DrivePath(path)) return false;
        var f=new FileInfo(path);
        if(!LocalDirectory(f.Directory)) return false;
        string n=f.Name.ToLowerInvariant();
        return !n.StartsWith(".env") && !new[]{"auth","credential","secret","token","password","cookie","api_key","apikey","private_key","oauth","keychain","config.json","settings.json"}.Any(n.Contains)
            && f.Exists && (f.Attributes & (FileAttributes.ReparsePoint|FileAttributes.Offline))==0;
    }
    static void Scan(List<Entry> files,string source,string root,string pattern,int depth,CancellationToken ct,ref int budget)
    {
        if(budget<=0) return;
        try {
            ct.ThrowIfCancellationRequested();
            if(!DrivePath(root) || !LocalDirectory(new DirectoryInfo(root))) return;
            if(depth>0) {
                foreach(string dir in Directory.EnumerateDirectories(root).Take(512).OrderByDescending(x=>x,StringComparer.OrdinalIgnoreCase)) {
                    ct.ThrowIfCancellationRequested();
                    if(--budget<0) break;
                    Scan(files,source,dir,pattern,depth-1,ct,ref budget);
                }
            } else {
                foreach(string file in Directory.EnumerateFiles(root,pattern)) {
                    ct.ThrowIfCancellationRequested();
                    if(--budget<0) break;
                    if(Extensions.Contains(Path.GetExtension(file).ToLowerInvariant()))
                        files.Add(new Entry {Source=source,Path=file,Updated=File.GetLastWriteTime(file)});
                }
            }
        } catch(OperationCanceledException) {throw;} catch(IOException) {} catch(UnauthorizedAccessException) {}
    }
    static bool Hit(string s,string q)
    {
        return (s??"").IndexOf(q,StringComparison.OrdinalIgnoreCase)>=0;
    }
    static void Add(List<Entry> results,Entry e,List<Line> lines,string q,CancellationToken ct,FileInfo snapshot=null,string displayName=null)
    {
        if(lines.Count==0 || (e.Session==null && results.Count>=600)) return;
        string t=String.IsNullOrWhiteSpace(e.Title) ? (lines.FirstOrDefault(l=>l.Role=="user")??lines[0]).Text : e.Title;
        if(!Hit(t,q) && !Hit(displayName??Path.GetFileNameWithoutExtension(e.Path),q) &&
           !lines.Any(l=>{ct.ThrowIfCancellationRequested();return Hit(l.Text,q);})) return;
        // Do not truncate the searchable title or let preview reads mutate cached entries.
        results.Add(new Entry{Source=e.Source,Path=e.Path,Updated=e.Updated,Index=e.Index,Session=e.Session,Snapshot=snapshot,
            Title=t.Substring(0,Math.Min(100,t.Length)).Replace('\r',' ').Replace('\n',' ').Trim()});
    }
    // Owned by one search dialog. Keep only displayable text, never serialized rows or a disk index.
    internal sealed class SearchCache
    {
        sealed class Batch
        {
            internal DateTime Stamp;
            internal long Length;
            internal int Cost;
            internal string Source,Name;
            internal readonly List<KeyValuePair<Entry,List<Line>>> Chats=new List<KeyValuePair<Entry,List<Line>>>();
        }
        readonly Dictionary<string,Batch> files=new Dictionary<string,Batch>(StringComparer.OrdinalIgnoreCase);
        readonly Func<string,string> clean;
        int left=8*MB; // UTF-16 characters, including an allowance for objects
        internal SearchCache(Func<string,string> cleanText) {clean=cleanText;}
        internal List<Line> Lookup(Entry item)
        {
            Batch batch;
            if(files.TryGetValue(item.Path,out batch) && batch.Length==item.Snapshot.Length &&
               batch.Stamp==item.Snapshot.LastWriteTimeUtc)
                foreach(var chat in batch.Chats)
                    if(chat.Key.Index==item.Index && chat.Key.Source==item.Source) return chat.Value;
            return null;
        }
        internal int Prepare(Entry e,List<Line> lines,CancellationToken ct)
        {
            if(!String.IsNullOrEmpty(e.Title)) e.Title=clean(e.Title);
            int cost=128+(e.Title??"").Length;
            foreach(var line in lines) {
                ct.ThrowIfCancellationRequested();
                line.Text=clean(line.Text);
                cost+=32+line.Text.Length;
            }
            return cost;
        }
        internal void Match(Entry file,FileInfo info,List<Entry> results,string q,CancellationToken ct)
        {
            Batch batch;
            if(files.TryGetValue(file.Path,out batch)) {
                if(batch.Source==file.Source && batch.Length==info.Length && batch.Stamp==info.LastWriteTimeUtc) {
                    // A cached match still needs current read access to the selected file.
                    using(var access=info.Open(FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
                        foreach(var chat in batch.Chats) {
                            ct.ThrowIfCancellationRequested();
                            Add(results,chat.Key,chat.Value,q,ct,info,batch.Name);
                        }
                    }
                    return;
                }
                files.Remove(file.Path);
                left+=batch.Cost;
            }
            batch=new Batch{Stamp=info.LastWriteTimeUtc,Length=info.Length,Source=file.Source,Cost=128+file.Path.Length,
                Name=clean(Path.GetFileNameWithoutExtension(file.Path))};
            Load(file,(entry,lines)=>{
                batch.Cost+=Prepare(entry,lines,ct);
                if(batch.Cost<=left) batch.Chats.Add(new KeyValuePair<Entry,List<Line>>(entry,lines));
                Add(results,entry,lines,q,ct,info,batch.Name);
            },ct);
            ct.ThrowIfCancellationRequested();
            if(batch.Cost<=left && files.Count<664) {
                files[file.Path]=batch;
                left-=batch.Cost;
            }
        }
    }
    internal static List<Entry> Find(string query,string[] imports,bool others,CancellationToken cancel,SearchCache cache=null)
    {
        cancel.ThrowIfCancellationRequested();
        string q=(query??"").Trim();
        var files=new List<Entry>();
        var results=new List<Entry>();
        int b=1200;
        Scan(files,"炸酱面",Path.Combine(Launcher.Home,"sessions"),"rollout-*.jsonl",3,cancel,ref b);
        b=1000; Scan(files,"炸酱面 3",PreviousRoot,"rollout-*.jsonl",3,cancel,ref b);
        // Keep copied ancestors out of search results without hiding a branch.
        var legacyKeys=new HashSet<string>(files.Where(e=>e.Source=="炸酱面 3").Select(ThreadKey).Where(k=>k!=""));
        if(legacyKeys.Count!=0)files.RemoveAll(e=>e.Source=="炸酱面"&&legacyKeys.Contains(ThreadKey(e)));
        if(others) {
            b=1600; Scan(files,"Codex",Path.Combine(Home,@".codex\sessions"),"rollout-*.jsonl",3,cancel,ref b);
            b=900; Scan(files,"Claude Code",Path.Combine(Home,@".claude\projects"),"*.jsonl",1,cancel,ref b);
            b=900;
            try {
                string tmp=Path.Combine(Home,@".gemini\tmp");
                if(DrivePath(tmp) && LocalDirectory(new DirectoryInfo(tmp)))
                    foreach(string dir in Directory.EnumerateDirectories(tmp).Take(256)) {
                        cancel.ThrowIfCancellationRequested();
                        if(b<=0) break;
                        Scan(files,"Gemini CLI",Path.Combine(dir,"chats"),"session-*.json*",0,cancel,ref b);
                    }
            } catch(IOException) {} catch(UnauthorizedAccessException) {}
        }
        var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        long remaining=192L*MB;
        foreach(var e in (imports??new string[0]).Take(64).Select(p=>new Entry{Source="导入",Path=p})
                      .Concat(files.OrderByDescending(x=>x.Updated).Take(600))) {
            cancel.ThrowIfCancellationRequested();
            if(remaining<=0 || results.Count>=600) break;
            try {
                if(!Local(e.Path) || !Extensions.Contains(Path.GetExtension(e.Path).ToLowerInvariant())) continue;
                e.Path=Path.GetFullPath(e.Path);
                if(!seen.Add(e.Path)) continue;
                var info=new FileInfo(e.Path);
                e.Updated=info.LastWriteTime;
                remaining-=Math.Min(info.Length,16*MB);
                if(cache!=null) cache.Match(e,info,results,q,cancel);
                else Load(e,(item,lines)=>Add(results,item,lines,q,cancel,info),cancel);
            } catch(OperationCanceledException) {throw;} catch(Exception) { /* unreadable or invalid export */ }
        }
        if(others) try { OpenCode(null,results,q,cancel,cache); }
        catch(OperationCanceledException) {throw;} catch(Exception) {}
        cancel.ThrowIfCancellationRequested();
        return results.OrderByDescending(x=>x.Updated).Take(600).ToList();
    }
    internal static List<Line> Read(Entry item,CancellationToken ct=default(CancellationToken),SearchCache cache=null)
    {
        ct.ThrowIfCancellationRequested();
        try {
            if(item!=null && Local(item.Path)) {
                if(item.Session!=null && item.Path==Db) return OpenCode(item,null,"",ct);
                if(item.Snapshot!=null) {
                    // A rewritten export can put a different conversation at the same array index.
                    var info=new FileInfo(item.Path);
                    if(info.Length!=item.Snapshot.Length || info.LastWriteTimeUtc!=item.Snapshot.LastWriteTimeUtc)
                        return new List<Line>();
                    var lines=cache==null?null:cache.Lookup(item);
                    if(lines!=null) using(var access=info.Open(FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
                        ct.ThrowIfCancellationRequested();
                        return lines;
                    }
                }
                if(Extensions.Contains(Path.GetExtension(item.Path).ToLowerInvariant()))
                    return Load(new Entry{Path=item.Path,Index=item.Index},null,ct);
            }
        } catch(OperationCanceledException) {throw;} catch(Exception) {}
        ct.ThrowIfCancellationRequested();
        return new List<Line>();
    }

    sealed class Chat
    {
        internal readonly List<Line> Lines=new List<Line>();
        int left=MB;
        internal bool Full {get {return left<=0 || Lines.Count>=2000;}}
        // A single turn may have both a context block and a real question.
        internal static string VisibleText(string s)
        {
            if(String.IsNullOrWhiteSpace(s)) return "";
            s=s.Trim();
            int marker=s.LastIndexOf("\n\n[炸酱面 · 本轮视频制作]\n",StringComparison.Ordinal);
            if(marker>0&&s.IndexOf("BENCH_VIDEO_ENCODER",marker,StringComparison.Ordinal)>0)s=s.Substring(0,marker);
            if(Noise.Any(n=>s.StartsWith(n,StringComparison.OrdinalIgnoreCase))) return "";
            int end=s.IndexOf("<system-reminder>",StringComparison.OrdinalIgnoreCase);
            return end<0 ? s : s.Substring(0,end).TrimEnd();
        }
        // Both the envelope and its payload can carry visibility flags.
        internal static bool Hidden(object row)
        {
            string c=S(row,"content_type");
            return (c!="" && c!="text" && c!="multimodal_text") ||
                Flag(row,"isMeta") || Flag(row,"isSidechain") || Flag(row,"isCompactSummary") ||
                Flag(row,"isApiErrorMessage") || Flag(row,"synthetic") || Flag(row,"ignored") || Flag(row,"thought") ||
                Flag(Get(row,"metadata"),"is_visually_hidden_from_conversation") ||
                (S(row,"recipient")!="" && S(row,"recipient")!="all") ||
                (S(row,"channel")!="" && S(row,"channel")!="final") || S(row,"phase")=="commentary";
        }
        static bool TextBlock(object block)
        {
            if(block is string) return true;
            string t=S(block,"type");
            return (t=="" || t=="text" || t=="input_text" || t=="output_text") && !Hidden(block);
        }
        internal void Put(string role,string s)
        {
            if(Full || (role!="user" && role!="assistant")) return;
            s=VisibleText(s);
            if(s.Length==0) return;
            int len=Math.Min(Math.Min(left,65536),s.Length);
            Lines.Add(new Line{Role=role,Text=s.Substring(0,len)});
            left-=len;
        }
        internal void Message(object row,CancellationToken ct)
        {
            ct.ThrowIfCancellationRequested();
            if(Full || Hidden(row)) return;
            object outer=row;
            string kind=S(row,"type");
            if(kind=="response_item") {
                row=Get(row,"payload");
                if(S(row,"type")!="message") return;
            } else if(kind=="user" || kind=="assistant" || kind=="gemini") {
                row=Get(row,"message") as Obj ?? row;
            } else if(kind!="" && kind!="message" && kind!="text" && kind!="input_text" && kind!="output_text") return;
            if(row!=outer && (S(row,"type")=="message" ? Hidden(row) : !TextBlock(row))) return;
            string role=S(row,"role");
            if(role=="") role=S(Get(row,"author"),"role");
            if(role=="") role=kind;
            if(role=="gemini" || role=="model") role="assistant";
            if(role!="user" && role!="assistant") return;
            object body=Get(row,"content")??Get(row,"parts")??Get(row,"text")??Get(row,"message");
            if(body is Obj) {
                if(!TextBlock(body)) return;
                body=Get(body,"parts")??Get(body,"text");
            }
            if(body is string) { Put(role,(string)body); return; }
            var text=new StringBuilder();
            foreach(object block in Items(body)) {
                ct.ThrowIfCancellationRequested();
                if(!TextBlock(block)) continue;
                string part=VisibleText(block as string ?? S(block,"text"));
                if(part.Length>0) text.AppendLine(part);
                if(text.Length>=65536) break;
            }
            Put(role,text.ToString());
        }
        internal void Conversation(object root,CancellationToken ct)
        {
            if(Hidden(root)) return;
            var map=Get(root,"mapping") as Obj;
            if(map!=null) {
                string id=S(root,"current_node");
                var branch=new Stack<object>();
                var seen=new HashSet<string>();
                while(id!="" && seen.Add(id) && branch.Count<5000) {
                    ct.ThrowIfCancellationRequested();
                    object node=Get(map,id);
                    branch.Push(Hidden(node)?null:Get(node,"message"));
                    id=S(node,"parent");
                }
                foreach(var m in branch) {if(Full) break; Message(m,ct);}
            } else {
                object rows=Get(root,"messages")??root;
                if(rows is object[]) {foreach(var m in Items(rows)) {if(Full) break; Message(m,ct);}}
                else Message(rows,ct);
            }
        }
    }

    static IEnumerable<string> Rows(StreamReader reader,CancellationToken ct,bool keepEmpty=false)
    {
        char[] buf=new char[8192];
        var row=new StringBuilder();
        int n,total=0,count=0;
        bool skip=false,afterCR=false;
        while(total<16*MB && (n=reader.Read(buf,0,buf.Length))>0) {
            ct.ThrowIfCancellationRequested();
            total+=n;
            int start=0;
            for(int i=0;i<=n;i++) {
                if(i<n && afterCR) {
                    afterCR=false;
                    if(buf[i]=='\n') {start=i+1;continue;}
                }
                if(i<n && buf[i]!='\n' && buf[i]!='\r') continue;
                if(row.Length+i-start>MB) skip=true;
                if(!skip) row.Append(buf,start,i-start);
                if(i==n) break;
                afterCR=buf[i]=='\r';
                ct.ThrowIfCancellationRequested();
                if(!skip && (keepEmpty || row.Length>0)) yield return row.ToString();
                if(++count>=30000) yield break;
                row.Clear(); skip=false; start=i+1;
            }
        }
        ct.ThrowIfCancellationRequested();
        if(!skip && row.Length>0 && total<16*MB) yield return row.ToString();
    }
    static List<Line> Load(Entry e,Action<Entry,List<Line>> emit,CancellationToken ct)
    {
        var chat=new Chat();
        string ext=Path.GetExtension(e.Path).ToLowerInvariant();
        var json=Parser();
        using(var fs=new FileStream(e.Path,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
        using(var reader=new StreamReader(fs,Encoding.UTF8,true)) {
            if(ext==".json") {
                if(fs.Length>8*MB) return chat.Lines;
                string data=reader.ReadToEnd();
                ct.ThrowIfCancellationRequested();
                object root=json.DeserializeObject(data);
                ct.ThrowIfCancellationRequested();
                if(Chat.Hidden(root)) return chat.Lines;
                var many=Items(Get(root,"conversations")??root);
                if(many.Take(600).Any(x=>Get(x,"mapping")!=null || Get(x,"messages")!=null)) {
                    if(emit==null) {
                        if(e.Index>=0 && e.Index<many.Length) chat.Conversation(many[e.Index],ct);
                        return chat.Lines;
                    }
                    for(int i=0;i<many.Length && i<600;i++) {
                        ct.ThrowIfCancellationRequested();
                        if(Get(many[i],"mapping")==null && Get(many[i],"messages")==null) continue;
                        var one=new Chat();
                        one.Conversation(many[i],ct);
                        var sub=new Entry{Source=Get(many[i],"mapping")!=null?"ChatGPT":e.Source,
                            Path=e.Path,Index=i,Updated=e.Updated,Title=Chat.VisibleText(S(many[i],"title"))};
                        object stamp=Get(many[i],"update_time");
                        if(stamp is decimal || stamp is double || stamp is int || stamp is long) {
                            double sec=Convert.ToDouble(stamp);
                            if(sec>0 && sec<10000000000) sub.Updated=new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc).AddSeconds(sec).ToLocalTime();
                        }
                        emit(sub,one.Lines);
                    }
                    return chat.Lines;
                }
                e.Title=Chat.VisibleText(S(root,"title"));
                chat.Conversation(root,ct);
            } else if(ext==".jsonl") {
                foreach(var line in Rows(reader,ct)) {
                    if(chat.Full) break;
                    try {chat.Message(json.DeserializeObject(line),ct);}
                    catch(ArgumentException) {} catch(InvalidOperationException) {}
                }
            } else {
                e.Title=Path.GetFileNameWithoutExtension(e.Path);
                var body=new StringBuilder();
                string role="user",fence=null;
                bool firstHeader=true;
                int firstFencedHeader=-1;
                foreach(string str in Rows(reader,ct,true)) {
                    if(chat.Full) break;
                    string s=str.TrimStart('#',' ','*','\t');
                    int split=s.IndexOfAny(new[]{':','：'});
                    string header=(split<0?s:s.Substring(0,split)).Trim(' ','*').ToLowerInvariant();
                    bool native=header=="你" || header=="炸酱面";
                    bool isHeader=(split>=0 || str.TrimStart().StartsWith("#") || (native && ext==".txt")) && Headers.Contains(header);
                    string line=str;
                    if(fence!=null) {
                        if(MarkdownFence.Closes(line,fence)) { fence=null; firstFencedHeader=-1; }
                        else if(isHeader && firstFencedHeader<0) firstFencedHeader=body.Length;
                    } else {
                        if(isHeader) {
                            string previous=body.ToString().Trim();
                            if(firstHeader && native && split<0 &&
                                previous.Length!=0 && previous.IndexOf('\n')<0) {
                                string title=Chat.VisibleText(previous);
                                e.Title=title.StartsWith("# ")?Chat.VisibleText(title.Substring(2)):title;
                            }
                            else chat.Put(role,previous);
                            firstHeader=false;
                            body.Clear();
                            role=header=="用户" || header=="你"?"user":header=="助手" || header=="炸酱面"?"assistant":header;
                            if(split<0) continue;
                            line=s.Substring(split+1).TrimStart('*',' ');
                        }
                        fence=MarkdownFence.Open(line);
                    }
                    if(body.Length<65536) body.AppendLine(line);
                }
                // A truncated export must not expose hidden roles after an unmatched opening fence.
                if(firstFencedHeader>=0) body.Length=firstFencedHeader;
                chat.Put(role,body.ToString());
            }
        }
        ct.ThrowIfCancellationRequested();
        if(emit!=null) emit(e,chat.Lines);
        return chat.Lines;
    }

    // Immutable URI avoids creating SQLite sidecar files. Never execute user SQL.
    const string Sql="winsqlite3.dll";
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_open_v2(byte[] name,out IntPtr db,int flags,IntPtr vfs);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_prepare16_v2(IntPtr db,[MarshalAs(UnmanagedType.LPWStr)] string sql,int size,out IntPtr stmt,IntPtr tail);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_step(IntPtr stmt);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern IntPtr sqlite3_column_text16(IntPtr stmt,int index);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern long sqlite3_column_int64(IntPtr stmt,int index);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_finalize(IntPtr stmt);
    [DllImport(Sql,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_close(IntPtr db);
    static string Col(IntPtr stmt,int index)
    {
        return Marshal.PtrToStringUni(sqlite3_column_text16(stmt,index))??"";
    }
    static List<Line> OpenCode(Entry selected,List<Entry> results,string query,CancellationToken ct,SearchCache cache=null)
    {
        var empty=new List<Line>();
        if(!Local(Db)) return empty;
        IntPtr db=IntPtr.Zero,stmt=IntPtr.Zero;
        try {
            var uri=Encoding.UTF8.GetBytes(new Uri(Db).AbsoluteUri+"?immutable=1&mode=ro\0");
            if(sqlite3_open_v2(uri,out db,65,IntPtr.Zero)!=0) return empty;
            var entries=new List<Entry>();
            if(selected!=null) entries.Add(selected);
            else {
                if(sqlite3_prepare16_v2(db,"SELECT id,substr(title,1,256),time_updated FROM session WHERE parent_id IS NULL ORDER BY time_updated DESC LIMIT 150",-1,out stmt,IntPtr.Zero)!=0) return empty;
                while(sqlite3_step(stmt)==100) {
                    ct.ThrowIfCancellationRequested();
                    entries.Add(new Entry{Source="OpenCode",Path=Db,Session=Col(stmt,0),Title=Col(stmt,1),
                        Updated=new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc).AddMilliseconds(sqlite3_column_int64(stmt,2)).ToLocalTime()});
                }
                sqlite3_finalize(stmt); stmt=IntPtr.Zero;
            }
            int budget=20000;
            foreach(Entry e in entries) {
                ct.ThrowIfCancellationRequested();
                if(budget<=0) break;
                if(!System.Text.RegularExpressions.Regex.IsMatch(e.Session,@"\Ases_[a-zA-Z0-9_-]{1,120}\z")) continue;
                string sql="SELECT json_extract(m.data,'$.role'),substr(json_extract(p.data,'$.text'),1,65536) "+
                    "FROM message m JOIN part p ON p.message_id=m.id WHERE m.session_id='"+e.Session+"' "+
                    "AND json_extract(p.data,'$.type')='text' AND NOT coalesce(json_extract(p.data,'$.synthetic'),0) "+
                    "AND NOT coalesce(json_extract(p.data,'$.ignored'),0) AND NOT coalesce(json_extract(m.data,'$.summary')=1,0) "+
                    "ORDER BY m.time_created,m.id,p.id LIMIT 2000";
                if(sqlite3_prepare16_v2(db,sql,-1,out stmt,IntPtr.Zero)!=0) break;
                var chat=new Chat();
                while(!chat.Full && budget-->0 && sqlite3_step(stmt)==100) {
                    ct.ThrowIfCancellationRequested();
                    chat.Put(Col(stmt,0),Col(stmt,1));
                }
                sqlite3_finalize(stmt); stmt=IntPtr.Zero;
                if(selected!=null) return chat.Lines;
                if(cache!=null) cache.Prepare(e,chat.Lines,ct);
                Add(results,e,chat.Lines,query,ct);
            }
        } finally {
            if(stmt!=IntPtr.Zero) sqlite3_finalize(stmt);
            if(db!=IntPtr.Zero) sqlite3_close(db);
        }
        return empty;
    }
}
