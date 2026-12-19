using System.IO;
using System.Windows.Threading;

namespace MusicPortrait;

sealed class MusicTray : IDisposable
{
    readonly System.Windows.Forms.NotifyIcon _icon;
    readonly System.Drawing.Icon _image;
    internal MusicTray(Dispatcher dispatcher, Action listen, Action show, Action openMusic, Action parkMusic, Action quitMusic, Action quit)
    {
        void Dispatch(Action action) => dispatcher.BeginInvoke(action);
        string iconPath = Path.Combine(AppContext.BaseDirectory, "apple-music.ico");
        _image = File.Exists(iconPath) ? new System.Drawing.Icon(iconPath) : (System.Drawing.Icon)System.Drawing.SystemIcons.Application.Clone();
        var menu = new System.Windows.Forms.ContextMenuStrip();
        menu.Items.Add("一键听音乐", null, (_, _) => Dispatch(listen));
        menu.Items.Add("显示竖屏播放器", null, (_, _) => Dispatch(show));
        menu.Items.Add("打开 Apple Music 选歌", null, (_, _) => Dispatch(openMusic));
        menu.Items.Add("收起 Apple Music 到托盘", null, (_, _) => Dispatch(parkMusic));
        menu.Items.Add(new System.Windows.Forms.ToolStripSeparator());
        menu.Items.Add("退出 Apple Music（停止播放）", null, (_, _) => Dispatch(quitMusic));
        menu.Items.Add("完全退出后台", null, (_, _) => Dispatch(quit));
        _icon = new System.Windows.Forms.NotifyIcon { Icon = _image, Text = "Apple Music · 单击打开，右键管理", ContextMenuStrip = menu, Visible = true };
        _icon.MouseClick += (_, e) => { if (e.Button == System.Windows.Forms.MouseButtons.Left) Dispatch(openMusic); };
    }
    public void Dispose() { _icon.Visible = false; _icon.ContextMenuStrip?.Dispose(); _icon.Dispose(); _image.Dispose(); }
}
