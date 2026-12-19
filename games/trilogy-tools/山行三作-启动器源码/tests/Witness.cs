using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
static class Witness
{
    [DllImport("kernel32.dll")]static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")]static extern IntPtr GetThreadDesktop(uint id);
    [DllImport("kernel32.dll")]static extern uint GetCurrentThreadId();
    [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern bool GetUserObjectInformation(IntPtr obj,int field,System.Text.StringBuilder name,int length,out int needed);
    static int Main(string[] args)
    {
        string name=args.Length==0?"peak":args[0];
        var desk=new System.Text.StringBuilder(150);int n;
        GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),2,desk,300,out n);
        if(!desk.ToString().StartsWith("ShanTest_"))return 99;
        Thread.Sleep(200);
        File.WriteAllLines(name+".part",new[]{Directory.GetCurrentDirectory(),(GetConsoleWindow()!=IntPtr.Zero).ToString(),desk.ToString()});
        File.Move(name+".part",name+".txt");
        return 0;
    }
}