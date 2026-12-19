using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;

record Command(string Name, string Exe, string[] Args, string Cwd, string StdoutFile, string StderrFile);
record Manifest(int OwnerPid, long? OwnerStartTime, double MaxSeconds, string Mode, string StopFile, string EventsFile, Command[] Commands, string? ReadyFile, double StartupMaxSeconds = 30);
class Program {
 static readonly JsonSerializerOptions Json = new() { PropertyNameCaseInsensitive = true };
 static readonly Stopwatch Clock = Stopwatch.StartNew();
 static FileStream? Events;
 static void Emit(string type, object? data = null) {
  var line = JsonSerializer.Serialize(new { type, timestamp = DateTimeOffset.UtcNow.ToString("O"), elapsedSeconds = Clock.Elapsed.TotalSeconds, data }) + "\n";
  var bytes = Encoding.UTF8.GetBytes(line); Events!.Write(bytes); Events.Flush(true);
 }
 static void Check(bool ok, string operation) { if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error(), operation); }
 static string Quote(string value) {
  var b = new StringBuilder("\""); int slashes=0;
  foreach (char c in value) { if (c=='\\') { slashes++; continue; } if(c=='"') { b.Append('\\', slashes*2+1).Append(c); slashes=0; } else { b.Append('\\',slashes).Append(c); slashes=0; } }
  return b.Append('\\',slashes*2).Append('"').ToString();
 }
 static IntPtr Output(string path, bool input = false) {
  var sa = new SA { length=Marshal.SizeOf<SA>(), inherit=true };
  var h=CreateFileW(path,input?0x80000000u:0x40000000u,3,ref sa,input?3u:2u,0x80,IntPtr.Zero);
  if(h==new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error(),"Open output " + path); return h;
 }
 static bool OwnerAlive(IntPtr owner, long? expected) {
  if(owner==IntPtr.Zero || WaitForSingleObject(owner,0)!=258) return false;
  if(expected.HasValue) { Check(GetProcessTimes(owner,out var created,out _,out _,out _),"Owner identity"); return (long)(((ulong)created.high<<32)|created.low)==expected; } return true;
 }
 static uint Active(IntPtr job) { Check(QueryInformationJobObject(job,1,out var info,(uint)Marshal.SizeOf<Accounting>(),IntPtr.Zero),"Query job"); return info.active; }
 static int Main(string[] args) {
  IntPtr job=IntPtr.Zero, owner=IntPtr.Zero; var children=new List<(Command command, PI pi)>(); var exited=new HashSet<uint>(); bool cleanupVerified=false; int code=1; string terminal="failure"; string reason=""; double actualSeconds=0;
  try {
   if(args.Length!=1) throw new ArgumentException("Expected manifest JSON path");
   var m=JsonSerializer.Deserialize<Manifest>(File.ReadAllText(args[0]),Json) ?? throw new ArgumentException("Empty manifest");
   Events=new FileStream(m.EventsFile,FileMode.Create,FileAccess.Write,FileShare.ReadWrite);
   if(m.MaxSeconds<=0 || m.Commands.Length==0 || (m.Mode!="completion" && m.Mode!="duration")) throw new ArgumentException("Invalid manifest");
   if(m.Mode=="completion" && m.Commands.Length!=1) throw new ArgumentException("Completion mode accepts one command");
   owner=OpenProcess(0x00100000|0x0400,false,m.OwnerPid);
   if(!OwnerAlive(owner,m.OwnerStartTime)) throw new InvalidOperationException("Owner already exited or identity changed");
   job=CreateJobObjectW(IntPtr.Zero,null); Check(job!=IntPtr.Zero,"Create job");
   var limit=new Limits(); limit.basic.flags=0x2000;
   Check(SetInformationJobObject(job,9,ref limit,(uint)Marshal.SizeOf<Limits>()),"Kill-on-close job limit");
   foreach(var c in m.Commands) {
    if(File.Exists(m.StopFile) || !OwnerAlive(owner,m.OwnerStartTime)) { terminal="cancelled"; reason="Cancelled before launch"; code=2; break; }
    IntPtr stdout=IntPtr.Zero,stderr=IntPtr.Zero,stdin=IntPtr.Zero; PI pi=default;
    try {
     stdout=Output(c.StdoutFile); stderr=Output(c.StderrFile); stdin=Output("NUL",true);
     var si=new SI { size=Marshal.SizeOf<SI>(),flags=0x100,stdout=stdout,stderr=stderr,stdin=stdin };
     var commandLine=new StringBuilder(string.Join(" ",new[]{c.Exe}.Concat(c.Args??[]).Select(Quote)));
     Check(CreateProcessW(c.Exe,commandLine,IntPtr.Zero,IntPtr.Zero,true,0x00000004|0x08000000,IntPtr.Zero,c.Cwd,ref si,out pi),"Create suspended " + c.Name);
     if(!AssignProcessToJobObject(job,pi.process)) { var error=Marshal.GetLastWin32Error(); Check(TerminateProcess(pi.process,1),"Terminate unassigned suspended child"); if(WaitForSingleObject(pi.process,5000)!=0) throw new InvalidOperationException("Unable to verify suspended child cleanup"); throw new Win32Exception(error,"Attach suspended child to job"); }
     children.Add((c,pi));
     if(ResumeThread(pi.thread)==uint.MaxValue) throw new Win32Exception(Marshal.GetLastWin32Error(),"Resume child");
     Emit("started",new { name=c.Name,pid=pi.pid,exe=c.Exe });
    } finally { foreach(var h in new[]{stdout,stderr,stdin}) if(h!=IntPtr.Zero) CloseHandle(h); if(pi.thread!=IntPtr.Zero) CloseHandle(pi.thread); if(pi.process!=IntPtr.Zero && !children.Any(x=>x.pi.process==pi.process)) CloseHandle(pi.process); }
   }
   var startup=Stopwatch.StartNew(); var run=new Stopwatch(); bool ready=m.ReadyFile==null; if(ready)run.Start();
   while(terminal!="cancelled") {
    if(File.Exists(m.StopFile) || !OwnerAlive(owner,m.OwnerStartTime)) { terminal="cancelled"; reason="Stop requested or owner exited"; code=2; break; }
    if(!ready && File.Exists(m.ReadyFile!)) {ready=true;run.Start();Emit("ready",new {source="verified load readiness file",startupSeconds=startup.Elapsed.TotalSeconds});}
    if(!ready && startup.Elapsed.TotalSeconds>=m.StartupMaxSeconds) {terminal="failure";reason="Load readiness timeout";code=1;break;}
    bool failed=false;
    foreach(var c in children) if(!exited.Contains(c.pi.pid) && WaitForSingleObject(c.pi.process,0)==0) {
     Check(GetExitCodeProcess(c.pi.process,out var exit),"Read child exit"); exited.Add(c.pi.pid); Emit("exited",new { name=c.command.Name,pid=c.pi.pid,code=exit });
     if(m.Mode=="completion") { code=exit==0?0:1; terminal=exit==0?"complete":"failure"; reason="Command exited with code " + exit; failed=true; break; }
     terminal="failure";reason="Premature exit: " + c.command.Name + " (" + exit + ")";code=1;failed=true;break;
    }
    if(failed) break;
    if(ready && run.Elapsed.TotalSeconds>=m.MaxSeconds) { code=m.Mode=="duration"?0:1; terminal=code==0?"complete":"failure";reason=code==0?"Duration reached":"Command timeout";break; }
    actualSeconds=run.Elapsed.TotalSeconds;
    Thread.Sleep(40);
   }
   run.Stop(); actualSeconds=run.Elapsed.TotalSeconds;
  } catch(Exception e) { reason=e.Message;code=1;terminal="failure"; }
  finally {
   if(job!=IntPtr.Zero) {
    try { Check(TerminateJobObject(job,0xC000013A),"Terminate owned job"); var cleanup=Stopwatch.StartNew(); while(Active(job)>0 && cleanup.Elapsed.TotalSeconds<10) Thread.Sleep(25); if(Active(job)>0) throw new InvalidOperationException("Owned job still has active processes after cleanup"); cleanupVerified=true; }
    catch(Exception e) { code=1;terminal="failure";reason += "; cleanup: " + e.Message; }
    CloseHandle(job);
   }
   foreach(var c in children) { if(!exited.Contains(c.pi.pid) && WaitForSingleObject(c.pi.process,0)==0 && GetExitCodeProcess(c.pi.process,out var exit)) { try { Emit("exited",new {name=c.command.Name,pid=c.pi.pid,code=exit,forced=true}); } catch {} } CloseHandle(c.pi.process); }
   if(owner!=IntPtr.Zero) CloseHandle(owner);
   if(Events!=null) { try { Emit(terminal,new {code,reason,cleanupVerified,actualSeconds}); } catch { code=1; } Events.Dispose(); }
   else Console.Error.WriteLine(reason);
  }
  return code;
 }
 [StructLayout(LayoutKind.Sequential)] struct SA { public int length; public IntPtr descriptor; [MarshalAs(UnmanagedType.Bool)] public bool inherit; }
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] struct SI { public int size; public IntPtr reserved,desktop,title; public uint x,y,xsize,ysize,xchars,ychars,fill,flags;public ushort show,reserved2;public IntPtr reservedPointer,stdin,stdout,stderr; }
 [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr process,thread;public uint pid,tid; }
 [StructLayout(LayoutKind.Sequential)] struct FT {public uint low,high;}
 [StructLayout(LayoutKind.Sequential)] struct BasicLimit {public long perProcess,perJob;public uint flags;public UIntPtr min,max;public uint active;public UIntPtr affinity;public uint priority,scheduling;}
 [StructLayout(LayoutKind.Sequential)] struct IO {public ulong readOps,writeOps,otherOps,readBytes,writeBytes,otherBytes;}
 [StructLayout(LayoutKind.Sequential)] struct Limits {public BasicLimit basic;public IO io;public UIntPtr processMemory,jobMemory,peakProcess,peakJob;}
 [StructLayout(LayoutKind.Sequential)] struct Accounting {public long user,kernel,periodUser,periodKernel;public uint faults,total,active,terminated;}
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObjectW(IntPtr attr,string? name);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetInformationJobObject(IntPtr job,int kind,ref Limits info,uint length);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool QueryInformationJobObject(IntPtr job,int kind,out Accounting info,uint length,IntPtr returned);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateJobObject(IntPtr job,uint code);
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern bool CreateProcessW(string exe,StringBuilder command,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string cwd,ref SI startup,out PI pi);
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern IntPtr CreateFileW(string path,uint access,uint share,ref SA attr,uint disposition,uint flags,IntPtr template);
 [DllImport("kernel32.dll",SetLastError=true)] static extern uint ResumeThread(IntPtr thread);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool TerminateProcess(IntPtr process,uint code);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetExitCodeProcess(IntPtr process,out uint code);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetProcessTimes(IntPtr process,out FT created,out FT exited,out FT kernel,out FT user);
 [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenProcess(uint access,bool inherit,int pid);
 [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr handle,uint milliseconds);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
}
