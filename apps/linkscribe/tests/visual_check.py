"""Opt-in desktop visual checks at default and minimum window sizes."""

import os
import subprocess
import tempfile
import tkinter as tk
from pathlib import Path

from linkscribe.app import LinkScribeApp, enable_high_dpi


class PreviewApp(LinkScribeApp):
    @property
    def settings_path(self):
        return Path(tempfile.gettempdir()) / "linkscribe-preview-settings.json"


enable_high_dpi()
root = tk.Tk()
app = PreviewApp(root)
app.input_box.insert(
    "1.0", "干货中的干货！记住15句高情商沟通话术！\nhttps://v.douyin.com/r-XIK3XaFBA/"
)
existing = Path(r"./output")
for kind, filename in (
    ("video", "视频.mp4"),
    ("transcript", "文字稿.txt"),
    ("subtitles", "字幕.srt"),
):
    setattr(app, "last_" + kind, existing / filename)
app.last_folder = existing
app._refresh_result()
app._append_log("处理完成。")
app.status_var.set("已完成，三个文件已保存。")
app.result_var.set(str(existing) + "_《人民的名义》深度解析：第一集（长标题布局检查）")
root.geometry(f"{app.s(1080)}x{app.s(790)}+40+40")
root.attributes("-topmost", True)
helper = Path(os.environ["USERPROFILE"]) / ".codex/skills/screenshot/scripts/take_screenshot.ps1"


def capture(name):
    root.update()
    handle = root.wm_frame()
    output = Path(tempfile.gettempdir()) / f"linkscribe-{name}.png"
    script = (
        "Add-Type 'using System.Runtime.InteropServices; public class CaptureDpi { "
        '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }\'; '
        "[CaptureDpi]::SetProcessDPIAware() | Out-Null; "
        f"& '{helper}' -Path '{output}' -WindowHandle {int(handle, 16)}"
    )
    subprocess.run(
        ["powershell", "-NoProfile", "-Command", script],
        check=True,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    for widget in (app.input_box, app.start_button, app.output_entry, *app.file_buttons.values()):
        assert widget.winfo_viewable()
        assert widget.winfo_height() > 10, (str(widget), widget.winfo_height())
        assert (
            widget.winfo_rooty() + widget.winfo_height() <= root.winfo_rooty() + root.winfo_height()
        )
    print(name, "layout passed", root.winfo_width(), root.winfo_height(), app.FONT, flush=True)


def run():
    capture("default")
    root.geometry(f"{app.s(940)}x{app.s(750)}+40+40")
    root.after(500, finish)


def finish():
    try:
        capture("minimum")
    finally:
        root.destroy()


root.after(800, run)
root.mainloop()
