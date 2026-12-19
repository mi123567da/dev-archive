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
 bool dark=true;
 [DllImport("user32")] static extern bool ClientToScreen(IntPtr h,ref Point p);
 AutomationElement divider;
 protected override void OnPaint(PaintEventArgs a){
 var g=a.Graphics;float s=Height/120f; int w=Width;
 Color fg=dark?Color.WhiteSmoke:Color.FromArgb(31,35,40), sub=dark?Color.FromArgb(182,184,191):Color.DimGray;
 Color line=dark?Color.FromArgb(63,64,68):Color.FromArgb(215,217,222);
 g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
 using(var path=new System.Drawing.Drawing2D.GraphicsPath())using(var pen=new Pen(line,1.4f*s))using(var fill=new SolidBrush(dark?Color.FromArgb(35,35,37):Color.White))
 using(var percent=new Font("Segoe UI",25*s,FontStyle.Bold,GraphicsUnit.Pixel))
 using(var main=new Font("Segoe UI Semibold",23*s,FontStyle.Regular,GraphicsUnit.Pixel))using(var label=new Font("Microsoft YaHei UI",19*s,FontStyle.Regular,GraphicsUnit.Pixel)){
 float d=26*s;path.AddArc(1,1,d,d,180,90);path.AddArc(w-d-2,1,d,d,270,90);path.AddArc(w-d-2,Height-d-2,d,d,0,90);path.AddArc(1,Height-d-2,d,d,90,90);path.CloseFigure();g.FillPath(fill,path);g.DrawPath(pen,path);g.DrawLine(pen,18*s,Height/2,w-18*s,Height/2);
 for(int i=0;i<2;i++){
 int cy=(int)((31+58*i)*s);using(var brush=new SolidBrush(i==0?Color.FromArgb(64,196,161):Color.FromArgb(128,156,255))){if(i==0)g.FillEllipse(brush,18*s,cy-7*s,14*s,14*s);else g.FillPolygon(brush,new[]{new PointF(25*s,cy-11*s),new PointF(29*s,cy-4*s),new PointF(36*s,cy),new PointF(29*s,cy+4*s),new PointF(25*s,cy+11*s),new PointF(21*s,cy+4*s),new PointF(14*s,cy),new PointF(21*s,cy-4*s)});}
 string[] row={i==0?"Codex":"Gemini","5 小时",cells[i*2],"本周",cells[i*2+1]};int[] pos={42,150,213,316,361};int[] widths={105,64,75,46,75};
 for(int j=0;j<5;j++){bool value=j==2||j==4;Color color=row[j]=="0%"?(dark?Color.Salmon:Color.Firebrick):row[j]=="—"||j%2==1?sub:fg;
 if(value&&row[j]=="—"){
 float center=(pos[j]+widths[j]-25)*s;
 using(var dash=new Pen(Color.FromArgb(175,sub),3*s)){
 dash.StartCap=dash.EndCap=System.Drawing.Drawing2D.LineCap.Round;
 g.DrawLine(dash,center-7*s,cy,center+7*s,cy);}continue;}
 TextRenderer.DrawText(g,row[j],value?percent:j%2==1?label:main,new Rectangle((int)(pos[j]*s),cy-(int)(22*s),(int)(widths[j]*s),(int)(44*s)),color,TextFormatFlags.NoPadding|TextFormatFlags.SingleLine|TextFormatFlags.VerticalCenter|(value?TextFormatFlags.Right:TextFormatFlags.Left));}}}}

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
 Point origin=new Point();ClientToScreen(host,ref origin);
 if(divider==null){var root=AutomationElement.FromHandle(host);divider=root.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Thumb)).Cast<AutomationElement>().FirstOrDefault(t=>{var z=t.Current.BoundingRectangle;return !z.IsEmpty&&z.Height>250&&z.Width<16&&Math.Abs(z.Bottom-r.Top)<24&&z.Left>origin.X+180;});}
 if(divider==null){Hide();timer.Interval=2500;return;}var bar=divider.Current.BoundingRectangle;
 if(bar.IsEmpty||bar.Left<=origin.X+180||Math.Abs(bar.Bottom-r.Top)>24){divider=null;Hide();return;}
 int margin=(int)Math.Round(r.Height*.30);int width=Math.Min((int)(r.Height*13),(int)bar.Left-origin.X-2*margin);int height=(int)Math.Round(width*120.0/458);
 Bounds=new Rectangle(origin.X+margin,(int)bar.Bottom-margin-height,width,height);
 using(var bmp=new Bitmap(1,1)){using(var gr=Graphics.FromImage(bmp))gr.CopyFromScreen(Left+5,Bottom+3,0,0,bmp.Size);var bg=bmp.GetPixel(0,0);dark=bg.GetBrightness()<.5;BackColor=bg;}}

 if(DateTime.Now>=read){ReadQuota();read=DateTime.Now.AddSeconds(15);}if(!Visible)Show();if(GetForegroundWindow()==host)SetWindowPos(Handle,IntPtr.Zero,0,0,0,0,19);
 }catch{Hide();anchor=null;divider=null;timer.Interval=2000;}}
 Meter(){ShowInTaskbar=false;FormBorderStyle=FormBorderStyle.None;AutoScaleMode=AutoScaleMode.None;BackColor=Color.FromArgb(245,245,245);DoubleBuffered=true;Text="Codeg Magpie";timer.Interval=250;timer.Tick+=(s,e)=>UpdateMeter();timer.Start();}
 [STAThread] static void Main(){bool fresh;using(var mutex=new System.Threading.Mutex(true,"Local\\CodegMagpieMeter",out fresh)){if(!fresh)return;SetProcessDpiAwarenessContext(new IntPtr(-4));using(var m=new Meter()){Application.Run();}}}
}
