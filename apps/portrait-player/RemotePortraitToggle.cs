using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

static class RemotePortraitToggle {
    static readonly string Viewer = ResolveViewer();
    static string ResolveViewer() {
        foreach(var process in Process.GetProcessesByName("MusicPortrait")) {
            using(process) {try {var path=process.MainModule.FileName;if(File.Exists(path))return path;}catch{}}
        }
        return @"./assets/placeholder.exe";
    }
    const string ShowEvent = @"Local\Codex.MusicPortrait.Show";
    static readonly string LogFile = Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"RemotePortraitToggle.log");
    delegate bool WindowProc(IntPtr hwnd, IntPtr param);
    [DllImport("user32.dll")] static extern bool EnumWindows(WindowProc callback,IntPtr param);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int count);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd,int command);
    [DllImport("user32.dll",SetLastError=true)] static extern IntPtr SendMessageTimeout(IntPtr hwnd,uint message,IntPtr wparam,IntPtr lparam,uint flags,uint timeout,out IntPtr result);
    static void Log(string message) {try{File.AppendAllText(LogFile,DateTimeOffset.Now.ToString("o")+" "+message+Environment.NewLine);}catch{}}
    static IntPtr FindViewer() {
        IntPtr found=IntPtr.Zero;
        EnumWindows(delegate(IntPtr hwnd,IntPtr param){
            uint pid;GetWindowThreadProcessId(hwnd,out pid);
            try {
                using(var process=Process.GetProcessById((int)pid)) {
                    if(!String.Equals(process.ProcessName,"MusicPortrait",StringComparison.OrdinalIgnoreCase))return true;
                    if(!String.Equals(process.MainModule.FileName,Viewer,StringComparison.OrdinalIgnoreCase))return true;
                }
                var title=new StringBuilder(256);GetWindowText(hwnd,title,title.Capacity);
                if(title.ToString().StartsWith("竖屏音乐",StringComparison.Ordinal)){found=hwnd;return false;}
            }catch{}
            return true;
        },IntPtr.Zero);
        return found;
    }
    [STAThread] static int Main() {
        using(var mutex=new Mutex(false,@"Local\Codex.RemotePortraitToggle")) {
            bool locked=false;
            try {
                try{locked=mutex.WaitOne(1000);}catch(AbandonedMutexException){locked=true;}
                if(!locked){Log("busy");return 2;}
                var hwnd=FindViewer();
                if(hwnd!=IntPtr.Zero && IsWindowVisible(hwnd) && !IsIconic(hwnd)) {
                    // MusicPortrait Closing explicitly cancels close and calls WPF Hide().
                    IntPtr result;
                    if(SendMessageTimeout(hwnd,0x0010,IntPtr.Zero,IntPtr.Zero,2,2000,out result)==IntPtr.Zero)throw new Exception("hide_request_failed");
                    var until=DateTime.UtcNow.AddSeconds(2);
                    while(IsWindowVisible(hwnd)&&DateTime.UtcNow<until)Thread.Sleep(25);
                    if(IsWindowVisible(hwnd))throw new Exception("hide_not_observed");
                    Log("action=hide result=passed");return 0;
                }
                EventWaitHandle signal;
                if(EventWaitHandle.TryOpenExisting(ShowEvent,out signal)) {
                    if(hwnd!=IntPtr.Zero && IsIconic(hwnd))ShowWindow(hwnd,9);
                    using(signal)signal.Set();
                } else {
                    Process.Start(new ProcessStartInfo(Viewer){WorkingDirectory=Path.GetDirectoryName(Viewer),UseShellExecute=true,WindowStyle=ProcessWindowStyle.Hidden});
                }
                var deadline=DateTime.UtcNow.AddSeconds(5);
                do {
                    hwnd=FindViewer();
                    if(hwnd!=IntPtr.Zero&&IsWindowVisible(hwnd)&&!IsIconic(hwnd)){Log("action=show result=passed");return 0;}
                    Thread.Sleep(50);
                }while(DateTime.UtcNow<deadline);
                throw new Exception("show_not_observed");
            }catch(Exception ex){Log("result=failed reason="+ex.Message);return 1;}
            finally{if(locked)mutex.ReleaseMutex();}
        }
    }
}
