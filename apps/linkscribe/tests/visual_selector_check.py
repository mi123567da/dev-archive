"""Opt-in visual check for the 11-part Bilibili selector."""

import os
import subprocess
import tempfile
import tkinter as tk
from pathlib import Path

from linkscribe.app import BilibiliSelectorDialog, enable_high_dpi
from linkscribe.bilibili_download import BilibiliPart

enable_high_dpi()
root = tk.Tk()
root.geometry("1x1+0+0")
titles = (
    "Lecture 0: 课程简介 4K 高质量配音",
    "Lecture 0: 函数、变量 4K 高质量配音",
    "Lecture 1: 条件语句 4K 高质量配音",
    "Lecture 2: 循环语句 高质量配音",
    "Lecture 3: 异常处理 4K 高质量配音",
    "Lecture 4: 函数库 4K 高质量配音",
    "Lecture 5: 单元测试 高质量配音",
    "Lecture 6: 文件 I/O 4K 高质量配音",
    "Lecture 7: 正则表达式 4K 高质量配音",
    "Lecture 8: 面向对象编程 4K 高质量配音",
    "Lecture 9: 其它内容 4K 高质量配音",
)
durations = (257, 6338, 3368, 4847, 2676, 4649, 3054, 5545, 7500, 10061, 8944)
parts = tuple(
    BilibiliPart(index, title, f"https://www.bilibili.com/video/BV1?p={index}", duration)
    for index, (title, duration) in enumerate(zip(titles, durations, strict=True), start=1)
)
dialog = BilibiliSelectorDialog(root, parts, lambda _items: None)
dialog.geometry("1100x760+30+30")
dialog.attributes("-topmost", True)
dialog._set_quality(0, "audio")
dialog._set_quality(1, "1080p")
helper = Path(os.environ["USERPROFILE"]) / ".codex/skills/screenshot/scripts/take_screenshot.ps1"


def capture():
    try:
        dialog.update_idletasks()
        output = Path(tempfile.gettempdir()) / "linkscribe-selector-0.7.1.png"
        x, y = dialog.winfo_rootx(), dialog.winfo_rooty()
        width, height = dialog.winfo_width(), dialog.winfo_height()
        subprocess.run(
            [
                "powershell",
                "-NoProfile",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                str(helper),
                "-Path",
                str(output),
                "-Region",
                f"{x},{y},{width},{height}",
            ],
            check=True,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        assert dialog.footer.winfo_width() == dialog.winfo_width()
        assert all(button.winfo_viewable() for button in dialog.quality_buttons[0].values())
        print(output, flush=True)
    finally:
        dialog.destroy()
        root.destroy()


dialog.after(900, capture)
root.mainloop()
