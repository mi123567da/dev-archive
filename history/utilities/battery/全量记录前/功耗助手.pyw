import csv
import ctypes
from datetime import datetime
import os
from pathlib import Path
import queue
import struct
import subprocess
import threading
import time
import tkinter as tk
from tkinter import messagebox

import psutil
import pythoncom
import win32api
import win32clipboard
import win32con
import win32event
import win32gui

from power_sensors import FIELDS, Meters

TITLE = "功耗记录  ·  HWiNFO"
HOME = Path(__file__).resolve().parent
FOLDER = HOME / "功耗记录"
HWINFO = Path(os.environ["ProgramFiles"]) / "HWiNFO64" / "HWiNFO64.exe"
INK, MUTED, TEAL, PAPER = "#152e39", "#556e79", "#006d62", "#f3f7f7"


def launch_hwinfo(messages):
    try:
        if any(proc.info["name"].lower() == "hwinfo64.exe" for proc in psutil.process_iter(["name"], ad_value="") if proc.info["name"]):
            return
        os.startfile(str(HWINFO), cwd=str(HWINFO.parent))
    except OSError:
        messages.put(("hint", "HWiNFO 未启动，Windows 数据仍在记录。"))


def record(path, stop, messages):
    pythoncom.CoInitialize()
    meters = None
    try:
        with path.open("x", newline="", encoding="utf-8-sig") as output:
            writer = csv.DictWriter(output, fieldnames=FIELDS)
            writer.writeheader()
            meters = Meters()
            due = time.monotonic() + 0.3
            count = 0
            while not stop.wait(max(0, due - time.monotonic())):
                stamp = datetime.now().isoformat(sep=" ", timespec="milliseconds")
                row = meters.sample()
                row["时间"] = stamp
                writer.writerow(row)
                output.flush()
                os.fsync(output.fileno())
                count += 1
                messages.put(("row", (count, row)))
                due = max(due + 1, time.monotonic() + 0.05)
    except Exception as error:
        messages.put(("error", str(error)))
    finally:
        try:
            if meters:
                meters.close()
        finally:
            pythoncom.CoUninitialize()
            messages.put(("done", None))


def file_drop(path):
    return struct.pack("<IiiII", 20, 0, 0, 0, 1) + (str(path) + "\0\0").encode("utf-16le")


def reveal(path):
    subprocess.Popen([str(Path(os.environ["WINDIR"]) / "explorer.exe"), "/select,", str(path)])


class Recorder:
    def __init__(self, window, folder=FOLDER):
        self.window = window
        self.stop = threading.Event()
        self.messages = queue.Queue()
        self.count = 0
        self.failure = ""
        self.hint = "可选：在 HWiNFO 勾选「共享内存支持」以补充温度和显卡数据。"
        self.finished = False
        self.closing = False
        self.copy_on_stop = False
        folder.mkdir(exist_ok=True, parents=True)
        self.path = folder / datetime.now().strftime("功耗_%Y%m%d_%H%M%S_%f.csv")
        window.title(TITLE)
        window.resizable(False, False)
        window.configure(bg=PAPER)
        window.protocol("WM_DELETE_WINDOW", self.close)
        panel = tk.Frame(window, bg=PAPER, padx=22, pady=18)
        panel.pack(fill="both", expand=True)

        def label(parent, title, size=10, color=INK, bold=False):
            return tk.Label(parent, text=title, bg=parent["bg"], fg=color, anchor="w", justify="left",
                            font=("Microsoft YaHei UI", size, "bold" if bold else "normal"))

        self.state = label(panel, "●  正在连接传感器", 14, TEAL, True)
        self.state.pack(anchor="w")
        self.status = label(panel, "约每秒保存一行  ·  本机 CSV", 10, MUTED)
        self.status.pack(anchor="w", pady=(3, 12))
        strip = tk.Frame(panel, bg="white", pady=12)
        strip.pack(fill="x")
        self.metrics = []
        for column, name in enumerate(("电量", "电池放电", "CPU 封装")):
            strip.columnconfigure(column, weight=1, uniform="value")
            label(strip, name, 9, MUTED).grid(row=0, column=column, sticky="w", padx=12)
            metric = label(strip, "—", 13, INK, True)
            metric.grid(row=1, column=column, sticky="w", padx=12)
            self.metrics.append(metric)
        self.source = label(panel, "Windows  ·  等待 HWiNFO 共享数据", 9, MUTED)
        self.source.pack(anchor="w", pady=(12, 2))
        self.note = label(panel, self.hint, 9, MUTED)
        self.note.pack(anchor="w")
        label(panel, self.path.name, 9, MUTED).pack(anchor="w", pady=(2, 14))
        actions = tk.Frame(panel, bg=PAPER)
        actions.pack(fill="x")

        def button(title, callback, primary):
            return tk.Button(actions, text=title, command=callback, relief="flat", padx=14, pady=7,
                             cursor="hand2", font=("Microsoft YaHei UI", 10, "bold"), bd=0,
                             bg=TEAL if primary else "#dce9e9", fg="white" if primary else INK,
                             activebackground="#09594e", activeforeground="white")

        self.main = button("停止并复制文件", lambda: self.finish(copy=True), True)
        self.main.pack(side="left", fill="x", expand=True)
        self.main.configure(state="disabled")
        self.extra = button("停止并定位文件", self.finish, False)
        self.extra.configure(state="disabled")
        self.extra.pack(side="right", padx=(10, 0))
        window.update_idletasks()
        width = max(window.winfo_reqwidth(), int(window.winfo_fpixels("1i") * 4.65))
        self.note.configure(wraplength=width - 52)
        window.update_idletasks()
        window.geometry(f"{width}x{window.winfo_reqheight()}")
        self.worker = threading.Thread(target=record, args=(self.path, self.stop, self.messages), daemon=True)
        self.worker.start()
        self.window.after(100, self.refresh)

    def update_row(self, count, row):
        self.count = count
        if count == 1 and not self.stop.is_set():
            self.main.configure(state="normal")
            self.extra.configure(state="normal")
            threading.Thread(target=launch_hwinfo, args=(self.messages,), daemon=True).start()
        if self.stop.is_set():
            return
        self.state.configure(text="●  记录中  ·  " + row.get("供电", "未知供电"))
        self.status.configure(text=f"{row['时间'][11:19]}   /   {count} 条已写入磁盘   /   {row.get('电源模式', '')}")
        for widget, key, unit in zip(self.metrics, ("电量(%)", "电池放电(W)", "CPU封装(W)"), ("%", " W", " W")):
            value = row.get(key)
            widget.configure(text="—" if value is None else f"{round(value, 1):g}{unit}")
        shared = row["共享数据"]
        self.source.configure(text="Windows  ·  HWiNFO " + shared)
        note = "记录仅保存在本机，停止后可复制 CSV。" if shared == "已连接" else self.hint
        self.note.configure(text=note if row["采样状态"] == "正常" else row["采样状态"])

    def refresh(self):
        while not self.messages.empty():
            kind, payload = self.messages.get_nowait()
            if kind == "row":
                self.update_row(*payload)
            elif kind == "hint":
                self.hint = payload
            elif kind == "error":
                self.failure = payload
            elif kind == "done":
                self.finished = True
                self.saved()
                return
        self.window.after(100, self.refresh)

    def finish(self, copy=False):
        self.copy_on_stop = copy
        self.stop.set()
        self.main.configure(state="disabled")
        self.extra.configure(state="disabled")
        self.state.configure(text="正在保存最后一条…")

    def saved(self):
        self.window.event_generate("<<RecordingStopped>>")
        if self.failure:
            messagebox.showerror("记录已中止", f"已写入 {self.count} 条。请检查存储空间或传感器。\n{self.failure}", parent=self.window)
        if self.closing or not self.count:
            self.window.destroy()
            return
        self.state.configure(text="已停止  ·  " + str(self.count) + " 条已保存")
        self.status.configure(text="直接拖入聊天，或复制文件后粘贴。")
        self.source.configure(text="CSV 已关闭，不再追加数据。")
        self.note.configure(text="没有自动上传。独立的 HWiNFO 可自行退出。")
        self.main.configure(text="复制文件", command=self.copy, state="normal")
        self.extra.configure(text="定位文件", state="normal", command=lambda: reveal(self.path))
        if self.copy_on_stop:
            self.copy()
        else:
            reveal(self.path)

    def copy(self):
        try:
            if not self.path.is_file():
                raise FileNotFoundError()
            win32clipboard.OpenClipboard(self.window.winfo_id())
            try:
                win32clipboard.EmptyClipboard()
                win32clipboard.SetClipboardData(win32con.CF_HDROP, file_drop(self.path))
            finally:
                win32clipboard.CloseClipboard()
            self.note.configure(text="已复制文件，在聊天输入框按 Ctrl + V。")
        except (OSError, win32api.error):
            self.note.configure(text="复制失败，请点「定位文件」后拖入 CSV。")

    def close(self):
        if self.finished:
            self.window.destroy()
        else:
            self.closing = True
            self.finish()


def run():
    ctypes.windll.user32.SetProcessDPIAware()
    mutex = win32event.CreateMutex(None, False, r"Local\PowerLog-HWiNFO-20261216")
    if win32api.GetLastError() == 183:
        existing = win32gui.FindWindow(None, TITLE)
        if existing:
            win32gui.ShowWindow(existing, win32con.SW_RESTORE)
            try:
                win32gui.SetForegroundWindow(existing)
            except win32gui.error:
                win32gui.FlashWindow(existing, True)
        return
    window = tk.Tk()
    try:
        recorder = Recorder(window)

        def release_on_stop(event):
            window.title("已保存  ·  " + recorder.path.name)
            mutex.Close()

        window.bind("<<RecordingStopped>>", release_on_stop)
        window.mainloop()
    except Exception as error:
        messagebox.showerror("无法启动记录", str(error), parent=window)
    finally:
        if int(mutex):
            mutex.Close()


if __name__ == "__main__":
    run()
