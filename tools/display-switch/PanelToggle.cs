using System;
using System.IO;
using System.Text;
using System.Threading;

using System.Runtime.InteropServices;

static class PanelToggle {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct Device {
        public int cb;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string label;
        public int flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string id;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string key;
    }
    [StructLayout(LayoutKind.Explicit, Size=220)]
    struct Mode {
        [FieldOffset(68)] public short size;
        [FieldOffset(70)] public short extra;
        [FieldOffset(72)] public int fields;
        [FieldOffset(76)] public int x;
        [FieldOffset(80)] public int y;
        [FieldOffset(84)] public int angle;
        [FieldOffset(172)] public int w;
        [FieldOffset(176)] public int h;
        [FieldOffset(184)] public int hz;
        public override string ToString() {
            return String.Format("{0}x{1} @{2}Hz rotation={3} x={4} y={5}",w,h,hz,angle,x,y);
        }
    }
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern bool EnumDisplayDevices(string name,int index,ref Device d,int flags);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern bool EnumDisplaySettings(string name,int index,ref Mode m);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string name,ref Mode m,IntPtr owner,int flags,IntPtr data);
    [DllImport("user32")] static extern bool SetProcessDPIAware();
    static Device Blank() {return new Device{cb=Marshal.SizeOf(typeof(Device))};}
    static Mode Read(string name) {
        Mode m=new Mode{size=220};
        if (!EnumDisplaySettings(name,-1,ref m)) throw new Exception("Cannot read current mode");
        return m;
    }
    // The panel ID was matched against the internal connector on this laptop.
    // No fallback to primary monitor or a particular DISPLAY number.
    static string FindPanel(bool report) {
        string panel=null;
        for(int i=0;;i++){
            Device a=Blank();
            if(!EnumDisplayDevices(null,i,ref a,0)) break;
            if((a.flags&1)==0) continue;
            int active=0;
            bool match=false;
            for(int j=0;;j++){
                Device child=Blank();
                if(!EnumDisplayDevices(a.name,j,ref child,0)) break;
                if((child.flags&1)==0) continue;
                active++;
                if(child.id.StartsWith(@"MONITOR\BOE0D55\",StringComparison.OrdinalIgnoreCase)) match=true;
                if(report) Console.WriteLine(a.name+" "+child.id.Split('\\')[1]+" "+Read(a.name));
            }
            if(match) {
                if(active!=1 || panel!=null) throw new Exception("Cloned or ambiguous display");
                panel=a.name;
            }
        }
        if(panel==null) throw new Exception("Internal panel inactive");
        return panel;
    }
    static Mode Plan(Mode m,int angle) {
        if((m.angle&1)!=(angle&1)) {
            // Keep the edge touching the main desktop fixed for left/top layouts.
            if(m.x+m.w==0) m.x=-m.h;
            if(m.y+m.h==0) m.y=-m.w;
            int tmp=m.w; m.w=m.h; m.h=tmp;
        }
        m.angle=angle;
        m.extra=0;
        m.fields=0x1800A0; // width, height, orientation, position
        return m;
    }
    static void Apply(string name,Mode m,bool dry) {
        int status=ChangeDisplaySettingsEx(name,ref m,IntPtr.Zero,2,IntPtr.Zero);
        if(status!=0) throw new Exception("CDS_TEST="+status);
        if(dry) return;
        if(FindPanel(false)!=name) throw new Exception("Display topology changed");
        status=ChangeDisplaySettingsEx(name,ref m,IntPtr.Zero,0,IntPtr.Zero);
        if(status!=0) throw new Exception("Apply="+status);
    }
    static void Rotate(int angle,bool dry) {
        string name=FindPanel(dry);
        Mode old=Read(name);
        if(angle<0) angle=old.w>old.h?3:0;
        Mode next=Plan(old,angle);
        if(dry) Console.WriteLine("Target "+next);
        if(old.angle==angle) return;
        Apply(name,next,dry);
        if(dry){Console.WriteLine("CDS_TEST OK");return;}
        Mode now=Read(name);
        if(now.angle!=angle || now.w!=next.w || now.h!=next.h) {
            Apply(name,Plan(old,old.angle),false);
            throw new Exception("Mode mismatch, restored previous mode");
        }
        Log("OK "+now);
    }
    static void Log(string message) {
        try {
            string file=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"PanelToggle.log");
            if(File.Exists(file) && new FileInfo(file).Length>65536) File.WriteAllText(file,"");
            File.AppendAllText(file,DateTime.Now.ToString("s")+" "+message+Environment.NewLine);
        } catch(IOException) {} catch(UnauthorizedAccessException) {}
    }
    [DllImport("PanelKey.dll")] static extern int WaitShortcut();
    [DllImport("PanelKey.dll")] static extern int SetupShortcut();
    [DllImport("PanelKey.dll")] static extern int RunShortcut();
    static void Worker() {
        int source;
        while((source=WaitShortcut())!=0) {
            try {
                Thread.Sleep(125);
                Log(source==1 ? "PANEL KEY hardware" : "PANEL KEY simulated");
                Rotate(-1,false);
            } catch(Exception e) {Log("ERROR "+e.Message);}
        }
    }
    [STAThread] static int Main(string[] args) {
        SetProcessDPIAware();
        try {
            if(args.Length>0) {
                switch(args[0]) {
                    case "state": FindPanel(true);break;
                    case "test": Rotate(-1,true);break;
                    case "portrait": Rotate(3,false);break;
                    case "landscape": Rotate(0,false);break;
                    case "toggle": Rotate(-1,false);break;
                    default:return 2;
                }
                return 0;
            }
            bool fresh;
            using(var only=new Mutex(true,@"Local\CopilotPanelToggle_BOE0D55",out fresh)) {
                if(!fresh) return 0;
                if(SetupShortcut()==0) throw new Exception("Shortcut event failed");
                Thread worker=new Thread(Worker);
                worker.IsBackground=true;
                worker.Start();
                Log("START native v2");
                if(RunShortcut()==0) throw new Exception("Shortcut registration failed");
            }
            return 0;
        } catch(Exception e){Console.Error.WriteLine(e.Message);Log("ERROR "+e.Message);return 1;}
    }
}
