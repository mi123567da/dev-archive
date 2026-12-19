using System;
using System.IO;
using System.Windows.Forms;
using System.Drawing;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Web.WebView2.Core;

internal sealed class Home : Form {
    const string Local = "http://127.0.0.1:18747/";
    readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"XiaoqiFamily");
    readonly WebView2 view = new WebView2 { Dock=DockStyle.Fill };
    readonly TextBox address = new TextBox { Width=340, PlaceholderText="https://家庭站网址" };
    readonly Label msg = new Label { AutoSize=true, Text="小栖", Padding=new Padding(8,6,10,0) };
    Uri origin;
    string Saved => Path.Combine(folder,"address.txt");
    static Button Btn(string label, EventHandler handler) {
        var b = new Button {Text=label, AutoSize=true, FlatStyle=FlatStyle.Flat, ForeColor=Color.FromArgb(20,94,75), Cursor=Cursors.Hand};
        b.FlatAppearance.BorderSize=0;
        b.Click+=handler;
        return b;
    }
    Home(){
        Text="小栖 · 家庭对话";MinimumSize=new Size(710,520);StartPosition=FormStartPosition.CenterScreen;
        var area=Screen.FromPoint(Cursor.Position).WorkingArea;
        Width=Math.Min(area.Width-30,1170*DeviceDpi/96);
        Height=Math.Min(area.Height-42,846*DeviceDpi/96);
        if(Height<720*DeviceDpi/96) WindowState=FormWindowState.Maximized;
        Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font=new Font("Microsoft YaHei UI",9.5f);
        var strip=new FlowLayoutPanel {Dock=DockStyle.Top,AutoSize=true,Padding=new Padding(4),BackColor=Color.FromArgb(246,248,246)};
        strip.Controls.AddRange(new Control[]{msg,address,Btn("连接",(s,e)=>Open(address.Text)),Btn("本机验收",(s,e)=>Open(Local)),Btn("刷新",(s,e)=>view.Reload())});
        address.KeyDown+=(s,e)=>{if(e.KeyCode==Keys.Enter){Open(address.Text);e.SuppressKeyPress=true;}};
        Controls.Add(view);Controls.Add(strip);
        strip.Enabled=false;
        Shown+=async (s,e)=>{
            try{
                Directory.CreateDirectory(folder);
                var env=await CoreWebView2Environment.CreateAsync(null,Path.Combine(folder,"Browser"));
                await view.EnsureCoreWebView2Async(env);
                var c=view.CoreWebView2;
                c.Settings.AreDevToolsEnabled=false;
                c.Settings.AreHostObjectsAllowed=false;
                c.Settings.IsWebMessageEnabled=false;
                c.Settings.IsPasswordAutosaveEnabled=false;
                c.Settings.IsGeneralAutofillEnabled=false;
                c.Settings.AreDefaultContextMenusEnabled=false;
                c.NavigationStarting+=(o,a)=>{if(!Uri.TryCreate(a.Uri,UriKind.Absolute,out var uri)||origin==null||uri.GetLeftPart(UriPartial.Authority)!=origin.GetLeftPart(UriPartial.Authority))a.Cancel=true;};
                c.NewWindowRequested+=(o,a)=>a.Handled=true;
                c.DownloadStarting+=(o,a)=>a.Cancel=true;
                c.PermissionRequested+=(o,a)=>a.State=CoreWebView2PermissionState.Deny;
                c.NavigationCompleted+=(o,a)=>msg.Text=a.IsSuccess?"小栖":"未连接";
                strip.Enabled=true;
                Open(File.Exists(Saved)?File.ReadAllText(Saved):Local);
            }catch(Exception){MessageBox.Show("请检查 Microsoft Edge WebView2 运行时以及本机应用目录的写入权限。","小栖");Close();}
        };
    }
    void Open(string addressText){
        string raw=addressText.Trim();
        if(!Uri.TryCreate(raw,UriKind.Absolute,out var u)|| (u.AbsoluteUri!=Local && u.Scheme!="https")||
           !string.IsNullOrEmpty(u.UserInfo)||u.PathAndQuery!="/"||!string.IsNullOrEmpty(u.Fragment)){
            MessageBox.Show("请填写站长提供的 HTTPS 根网址。","小栖");return;
        }
        origin=u;address.Text=u.AbsoluteUri;
        File.WriteAllText(Saved,address.Text);
        view.CoreWebView2.Navigate(address.Text);
    }
    [STAThread] static void Main(){ApplicationConfiguration.Initialize();Application.Run(new Home());}
}
