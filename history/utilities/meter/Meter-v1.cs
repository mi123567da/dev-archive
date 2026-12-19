using System;
using System.Drawing;
using System.Diagnostics;
using System.Windows.Forms;
using System.Windows.Automation;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;
using System.Collections.Generic;
using System.Linq;
using System.IO;
class Meter:Form {
 [DllImport("user32")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
 [DllImport("user32")] static extern bool IsIconic(IntPtr h);
 [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32")] static extern IntPtr SetWindowLongPtr(IntPtr h,int i,IntPtr v);
 [DllImport("user32")] static extern bool GetWindowRect(IntPtr h,out Box b);
 struct Box {public int x,y,r,b;}
 protected override bool ShowWithoutActivation {get{return true;}}
 protected override CreateParams CreateParams {get{var p=base.CreateParams;p.ExStyle|=0x08000080;return p;}}
 class Entry {public DateTimeOffset at{get;set;} public Quota quota{get;set;}}
 class Quota {public string provider{get;set;} public Win[] windows{get;set;}}
 class Win {public string name{get;set;} public double? used{get;set;} public DateTimeOffset? resetsAt{get;set;}}
 string[] cells={"—","—","—","—"};
 static string Value(Entry e,string name){if(e==null||DateTimeOffset.Now-e.at>TimeSpan.FromHours(1))return "—";
 var w=e.quota.windows.FirstOrDefault(x=>x.name==name);if(w==null||!w.used.HasValue||w.resetsAt<=DateTimeOffset.Now)return "—";
 double n=Math.Max(0,Math.Min(100,100-w.used.Value));return n>0&&n<1?"<1%":n.ToString("0")+"%";}
 void ReadQuota(){try{var all=new JavaScriptSerializer().Deserialize<Dictionary<string,Entry>>(File.ReadAllText(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),@".config\magpie\quotas.json"))).Values.Where(x=>x!=null&&x.quota!=null&&x.quota.windows!=null).OrderByDescending(x=>x.at);
 var c=all.FirstOrDefault(x=>x.quota.provider=="codex");var g=all.FirstOrDefault(x=>x.quota.provider=="antigravity-bridge");
 cells=new[]{Value(c,"5 hours"),Value(c,"7 days"),Value(g,"Gemini · 5 hours"),Value(g,"Gemini · 7 days")};}catch{cells=new[]{"—","—","—","—"};}Invalidate();}
 protected override void OnPaint(PaintEventArgs a){float s=Height/46f;using(var font=new Font("Microsoft YaHei UI",13*s,FontStyle.Regular,GraphicsUnit.Pixel)){
 for(int i=0;i<2;i++){string[] row={i==0?"Codex":"Gemini","5h",cells[i*2],"周",cells[i*2+1]};int[] pos={1,54,76,124,143};for(int j=0;j<5;j++)TextRenderer.DrawText(a.Graphics,row[j],font,new Point((int)(pos[j]*s),(int)((i*22+1)*s)),row[j]=="0%"?Color.Firebrick:j==2||j==4?Color.Teal:Color.FromArgb(65,70,80),TextFormatFlags.NoPadding|TextFormatFlags.NoPrefix);}}}
 [DllImport("user32")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int cx,int cy,uint flags);
 IntPtr host; AutomationElement anchor; Box last; DateTime check,read; Timer timer=new Timer();
 void UpdateMeter(){try{
 if(host==IntPtr.Zero||!IsWindowVisible(host)){Hide();host=Process.GetProcessesByName("codeg").Select(p=>p.MainWindowHandle).FirstOrDefault(h=>h!=IntPtr.Zero);anchor=null;if(host==IntPtr.Zero)return;SetWindowLongPtr(Handle,-8,host);}
 if(IsIconic(host)||GetForegroundWindow()!=host){Hide();return;}
 Box b;if(!GetWindowRect(host,out b))return;
 if(!last.Equals(b)||DateTime.Now>=check||!Visible){last=b;check=DateTime.Now.AddSeconds(2);
 if(anchor==null){var root=AutomationElement.FromHandle(host);anchor=root.FindFirst(TreeScope.Descendants,new PropertyCondition(AutomationElement.NameProperty,"订阅额度"));}
 if(anchor==null){Hide();timer.Interval=2500;return;}timer.Interval=250;
 var r=anchor.Current.BoundingRectangle;if(r.IsEmpty||r.Bottom<b.b-100||r.Left>b.x+550){Hide();anchor=null;return;}
 int height=(int)Math.Round(r.Height*1.24);Bounds=new Rectangle((int)r.Right+4,(int)(r.Top+(r.Height-height)/2),(int)(height*4.12),height);}
 if(DateTime.Now>=read){ReadQuota();read=DateTime.Now.AddSeconds(15);}if(!Visible)Show();if(GetForegroundWindow()==host)SetWindowPos(Handle,IntPtr.Zero,0,0,0,0,19);
 }catch{Hide();anchor=null;timer.Interval=2000;}}
 Meter(){ShowInTaskbar=false;FormBorderStyle=FormBorderStyle.None;AutoScaleMode=AutoScaleMode.None;BackColor=Color.FromArgb(245,245,245);DoubleBuffered=true;Text="Codeg Magpie";timer.Interval=250;timer.Tick+=(s,e)=>UpdateMeter();timer.Start();}
 [STAThread] static void Main(){bool fresh;using(var mutex=new System.Threading.Mutex(true,"Local\\CodegMagpieMeter",out fresh)){if(!fresh)return;SetProcessDpiAwarenessContext(new IntPtr(-4));using(var m=new Meter()){Application.Run();}}}
}
