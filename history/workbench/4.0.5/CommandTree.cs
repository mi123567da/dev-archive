using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Management;
using System.Runtime.InteropServices;
using System.Threading;

// Only used when the user presses Stop in full access mode. The engine can
// terminate PowerShell but leave its grandchildren running. A private Windows
// job groups the uniquely identified command, never the engine or a session.
// No kill-on-close, no process-name sweep, no privileges or persistence.
internal sealed class CommandTree:IDisposable {
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attributes,string name);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
    [DllImport("kernel32.dll")] static extern bool IsProcessInJob(IntPtr process,IntPtr job,out bool result);
    [DllImport("kernel32.dll")] static extern bool TerminateJobObject(IntPtr job,uint code);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access,bool inherit,int id);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr process,out long created,out long exited,out long kernel,out long user);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr handle,uint ms);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("shell32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CommandLineToArgvW(string line,out int count);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr memory);
    const string EncodingPrefix="try { [Console]::OutputEncoding=[System.Text.Encoding]::UTF8 } catch {}";
    IntPtr job;
    readonly List<IntPtr> pinned=new List<IntPtr>();
    sealed class Node {internal int Id;internal long Born;internal string Command;internal IntPtr Handle;}
    static string Script(string line){
        if(String.IsNullOrEmpty(line))return null;
        int n;
        IntPtr p=CommandLineToArgvW(line,out n);
        if(p==IntPtr.Zero)return null;
        try{
            if(n<3||n>4)return null;
            Func<int,string> arg=i=>Marshal.PtrToStringUni(Marshal.ReadIntPtr(p,i*IntPtr.Size));
            if(n==4&&!String.Equals(arg(1),"-NoProfile",StringComparison.OrdinalIgnoreCase))return null;
            if(!String.Equals(arg(n-2),"-Command",StringComparison.OrdinalIgnoreCase))return null;
            string cmd=arg(n-1);
            if(cmd.StartsWith(EncodingPrefix+"\r\n",StringComparison.Ordinal))return cmd.Substring(EncodingPrefix.Length+2);
            if(cmd.StartsWith(EncodingPrefix+"\n",StringComparison.Ordinal))return cmd.Substring(EncodingPrefix.Length+1);
            return cmd;
        }finally{LocalFree(p);}
    }
    static List<Node> Children(int parent,bool root){
        string query="SELECT ProcessId,CreationDate"+(root?",CommandLine":"")+" FROM Win32_Process WHERE ParentProcessId="+parent;
        if(root)query+=" AND (Name='pwsh.exe' OR Name='powershell.exe')";
        var nodes=new List<Node>();
        using(var search=new ManagementObjectSearcher(query)){
            search.Options.Timeout=TimeSpan.FromMilliseconds(450);
            using(var rows=search.Get())foreach(ManagementObject row in rows)using(row){
                if(nodes.Count>=64)throw new InvalidOperationException();
                nodes.Add(new Node{Id=Convert.ToInt32(row["ProcessId"]),
                    // .NET Framework returns an unspecified local DateTime.
                    Born=ManagementDateTimeConverter.ToDateTime((string)row["CreationDate"]).ToFileTime(),
                    Command=root?Script(row["CommandLine"] as string):null});
            }
        }
        return nodes;
    }
    void Bind(Node node,long parentBorn){
        // Verify the exact creation time from the OS handle before associating
        // the process. Never reopen a numeric PID to terminate it later.
        const uint rights=0x00100000|0x1000|0x0100|1; // sync, query limited, set quota, terminate
        IntPtr h=OpenProcess(rights,false,node.Id);
        if(h==IntPtr.Zero)throw new InvalidOperationException();
        pinned.Add(h);node.Handle=h;
        long created,exited,k,u;
        if(!GetProcessTimes(h,out created,out exited,out k,out u)||created<parentBorn||
           Math.Abs(created-node.Born)>=10||WaitForSingleObject(h,0)!=258)throw new InvalidOperationException();
        bool assigned;
        if(!IsProcessInJob(h,job,out assigned)||(!assigned&&!AssignProcessToJobObject(job,h)))
            throw new InvalidOperationException();
    }
    internal static CommandTree Capture(Process engine,string script,CancellationToken stop){
        var result=new CommandTree();
        try{
            if(String.IsNullOrWhiteSpace(script)||engine==null||engine.HasExited)return null;
            var matches=Children(engine.Id,true).Where(x=>String.Equals(x.Command,script,StringComparison.Ordinal)).ToList();
            if(matches.Count!=1||engine.HasExited)return null;
            stop.ThrowIfCancellationRequested();
            result.job=CreateJobObject(IntPtr.Zero,null);
            if(result.job==IntPtr.Zero)return null;
            result.Bind(matches[0],engine.StartTime.ToFileTimeUtc());
            // New descendants inherit this job. Include the ones already
            // running at click time, only while their parent is still pinned.
            for(int i=0;i<matches.Count;i++){
                stop.ThrowIfCancellationRequested();
                var parent=matches[i];
                var children=Children(parent.Id,false);
                if(WaitForSingleObject(parent.Handle,0)!=258)throw new InvalidOperationException();
                foreach(var child in children){
                    if(matches.Count>=64)throw new InvalidOperationException();
                    result.Bind(child,parent.Born);matches.Add(child);
                }
            }
            if(engine.HasExited)throw new InvalidOperationException();
            return result;
        }catch{result.Dispose();return null;}
    }
    internal bool StopAndVerify(){
        if(job==IntPtr.Zero||!TerminateJobObject(job,1))return false;
        var clock=Stopwatch.StartNew();
        foreach(var h in pinned)
            if(WaitForSingleObject(h,(uint)Math.Max(0L,650L-clock.ElapsedMilliseconds))!=0)return false;
        return true;
    }
    public void Dispose(){
        foreach(var handle in pinned)CloseHandle(handle);
        pinned.Clear();
        if(job!=IntPtr.Zero){CloseHandle(job);job=IntPtr.Zero;}
    }
}
