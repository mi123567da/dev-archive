"""Opt-in real clipboard/GUI download and transcription smoke test."""

import argparse
import sys
import time
import tkinter as tk
from pathlib import Path

from linkscribe.app import LinkScribeApp, enable_high_dpi, messagebox


class SmokeApp(LinkScribeApp):
    completed = False

    @property
    def settings_path(self):
        return Path(__file__).with_name("live-settings.json")

    def _append_log(self, message):
        print(message, flush=True)
        super()._append_log(message)

    def _finish(self, result):
        super()._finish(result)
        self.completed = True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="https://v.douyin.com/MhTyiJG6jUI/")
    parser.add_argument("--separate-files", action="store_true")
    args = parser.parse_args()
    messagebox.showinfo = lambda title, message, **kw: print(title, message, flush=True)
    messagebox.showerror = lambda title, message, **kw: print(title, message, flush=True)
    enable_high_dpi()
    root = tk.Tk()
    root.withdraw()
    app = SmokeApp(root)
    app.output_var.set(r"./output")
    app.separate_var.set(args.separate_files)
    previous = None
    try:
        previous = root.clipboard_get()
    except tk.TclError:
        pass
    root.clipboard_clear()
    root.clipboard_append(f"分享文案 {args.url} 复制此链接")
    app.paste_button.invoke()
    if previous is not None:
        root.clipboard_clear()
        root.clipboard_append(previous)
    app.start_button.invoke()
    deadline = time.monotonic() + 7200
    while app.running and time.monotonic() < deadline:
        root.update()
        time.sleep(0.05)
    success = app.completed and all(
        path and path.is_file() and path.stat().st_size > 0
        for path in (app.last_video, app.last_transcript, app.last_subtitles)
    )
    print("GUI_SUCCESS" if success else "GUI_FAILED", app.last_folder, flush=True)
    root.destroy()
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
