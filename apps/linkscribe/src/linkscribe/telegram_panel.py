"""Telegram page using LinkScribe's existing desktop controls and theme."""

from __future__ import annotations

import json
import os
import queue
import threading
import tkinter as tk
from collections import deque
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

from linkscribe.telegram_download import (
    DEFAULT_PROXY,
    DEFAULT_TDL,
    TelegramCancelled,
    TelegramDownloader,
    TelegramError,
    TelegramTask,
    downloads_folder,
    normalize_output,
)


class TelegramPanel:
    def __init__(self, app, parent):
        self.app = app
        self.root = app.root
        self.frame = tk.Frame(parent, bg=app.BG, padx=app.s(30), pady=app.s(16))
        self.settings_path = app.settings_path.with_name("telegram-settings.json")
        try:
            settings = json.loads(self.settings_path.read_text(encoding="utf-8"))
            if not isinstance(settings, dict):
                settings = {}
        except (OSError, ValueError):
            settings = {}
        self.channel_var = tk.StringVar(value=settings.get("channel", ""))
        self.tag_var = tk.StringVar()
        self.output_var = tk.StringVar(value=settings.get("output", str(downloads_folder())))
        self.media_var = tk.StringVar(value=settings.get("media", "video"))
        self.tdl_var = tk.StringVar(value=settings.get("tdl", str(DEFAULT_TDL)))
        self.proxy_var = tk.StringVar(value=settings.get("proxy", DEFAULT_PROXY))
        self.status_var = tk.StringVar(value="准备就绪")
        self.tool_var = tk.StringVar()
        self.running = False
        self.runner = None
        self.worker = None
        self.events = queue.Queue()
        self.last_output = None
        self.current_task = None
        self.pending_tasks = deque()
        self.failed_tasks = deque(maxlen=20)
        self.stop_requested = False
        self.queue_var = tk.StringVar(value="等待 0 个批次 · 每批 3 个文件 × 6 线程")
        self.controls = []
        self._build()
        self._check_tool()

    def _entry(self, parent, variable):
        app = self.app
        entry = tk.Entry(
            parent, textvariable=variable, font=(app.FONT, 11), bg="#F7F8F4",
            fg=app.TEXT, insertbackground=app.ACCENT, relief="flat",
            highlightthickness=1, highlightbackground=app.LINE, highlightcolor=app.ACCENT,
        )
        self.controls.append(entry)
        entry.bind("<Return>", lambda _e: self.add_task())
        return entry

    def _build(self):
        app = self.app
        app._label(self.frame, "按 Tag 批量下载频道内容", 23, bold=True).pack(anchor="w")
        app._label(
            self.frame, "填写频道和消息中的 Tag，自动扫描并保存图片或视频。", 10, app.MUTED
        ).pack(anchor="w", pady=(app.s(4), app.s(16)))
        card = tk.Frame(self.frame, bg=app.PANEL, padx=app.s(20), pady=app.s(16))
        card.pack(fill="x")
        card.columnconfigure(0, weight=3, uniform="fields")
        card.columnconfigure(1, weight=2, uniform="fields")
        app._label(card, "Telegram 频道", 11, bold=True).grid(row=0, column=0, sticky="w")
        app._label(card, "消息 Tag", 11, bold=True).grid(row=0, column=1, sticky="w")
        self.channel_entry = self._entry(card, self.channel_var)
        self.channel_entry.grid(row=1, column=0, sticky="ew", ipady=app.s(7),
                                padx=(0, app.s(16)), pady=(app.s(7), app.s(4)))
        self.tag_entry = self._entry(card, self.tag_var)
        self.tag_entry.grid(row=1, column=1, sticky="ew", ipady=app.s(7),
                            pady=(app.s(7), app.s(4)))
        app._label(card, "t.me/频道、@频道名或频道 ID", 9, app.MUTED).grid(
            row=2, column=0, sticky="w"
        )
        app._label(card, "自动补上 #，例如：#旅行", 9, app.MUTED).grid(
            row=2, column=1, sticky="w"
        )
        row = tk.Frame(card, bg=app.PANEL)
        row.grid(row=3, column=0, columnspan=2, sticky="ew", pady=(app.s(12), app.s(10)))
        app._label(row, "下载类型", 11, bold=True).pack(side="left", padx=(0, app.s(16)))
        for value, label in (("image", "图片"), ("video", "视频")):
            control = tk.Radiobutton(
                row, text=label, value=value, variable=self.media_var,
                font=(app.FONT, 11), fg=app.TEXT, bg=app.PANEL,
                activebackground=app.PANEL, selectcolor="#F8DDD4", bd=0,
            )
            control.pack(side="left", padx=(0, app.s(18)))
            self.controls.append(control)
        app._label(row, "单文件最大：500 MiB · 自动跳过相同文件", 9, app.MUTED).pack(side="right")
        app._label(card, "保存位置", 11, bold=True).grid(row=4, column=0, sticky="w")
        row = tk.Frame(card, bg=app.PANEL)
        row.grid(row=5, column=0, columnspan=2, sticky="ew", pady=(app.s(7), 0))
        self.output_entry = self._entry(row, self.output_var)
        self.output_entry.pack(side="left", fill="both", expand=True, padx=(0, app.s(8)))
        browse = app._button(row, "浏览…", self.choose_folder)
        browse.pack(side="right")
        self.controls.append(browse)
        toolbar = tk.Frame(self.frame, bg=app.BG)
        toolbar.pack(fill="x", pady=(app.s(12), app.s(10)))
        self.start_button = app._button(toolbar, "开始下载 →", self.start, primary=True)
        self.start_button.pack(side="left")
        self.add_button = app._button(toolbar, "加入队列", self.add_task)
        self.add_button.pack(side="left", padx=(app.s(8), 0))
        self.stop_button = app._button(toolbar, "停止任务", self.stop, state="disabled")
        self.stop_button.pack(side="left", padx=app.s(10))
        self.open_button = app._button(toolbar, "打开下载文件夹", self.open_folder)
        self.open_button.pack(side="left")
        self.settings_button = app._button(toolbar, "高级设置", self.settings_dialog)
        self.settings_button.pack(side="right")
        self.controls.append(self.settings_button)
        queue_row = tk.Frame(self.frame, bg=app.BG)
        queue_row.pack(fill="x")
        app._label(queue_row, "", 9, app.MUTED, textvariable=self.queue_var).pack(side="left")
        self.retry_button = app._button(queue_row, "重试失败 (0)", self.retry_failed,
                                       state="disabled")
        self.retry_button.pack(side="right")
        app._button(queue_row, "清空待下载", self.clear_pending).pack(side="right", padx=app.s(8))
        app._label(self.frame, "", 9, app.MUTED, textvariable=self.tool_var).pack(anchor="w")
        progress_card = tk.Frame(
            self.frame, bg="#E7E9E1", padx=app.s(20), pady=app.s(14)
        )
        progress_card.pack(fill="both", expand=True, pady=(app.s(8), 0))
        app._label(progress_card, "", 11, app.ACCENT, True,
                   textvariable=self.status_var).pack(anchor="w")
        self.progress = ttk.Progressbar(progress_card, mode="indeterminate",
                                        style="Link.Horizontal.TProgressbar")
        self.progress.pack(fill="x", pady=app.s(10))
        log_area = tk.Frame(progress_card, bg="#E7E9E1")
        log_area.pack(fill="both", expand=True)
        self.log_box = tk.Text(
            log_area, height=5, wrap="word", state="disabled", font=(app.FONT, 9),
            fg=app.MUTED, bg="#E7E9E1", relief="flat", bd=0, spacing1=app.s(3),
        )
        scrollbar = ttk.Scrollbar(log_area, command=self.log_box.yview)
        self.log_box.configure(yscrollcommand=scrollbar.set)
        scrollbar.pack(side="right", fill="y")
        self.log_box.pack(side="left", fill="both", expand=True)
        for level, color in (("info", app.MUTED), ("action", app.ACCENT),
                             ("warning", "#9B660D"), ("error", "#B02B22"),
                             ("success", "#397A3D")):
            self.log_box.tag_configure(level, foreground=color)
        app._label(
            self.frame, "自动记住频道与保存位置；使用 tdl 本机登录状态。",
            9, app.MUTED,
        ).pack(anchor="w", pady=(app.s(10), 0))

    def _check_tool(self):
        self.tool_var.set("tdl 已找到 · 代理可在高级设置中修改" if
                          Path(self.tdl_var.get()).is_file() else
                          "未找到 tdl.exe，请打开高级设置选择文件")

    def save_settings(self):
        settings = {"channel": self.channel_var.get(),
                    "output": self.output_var.get(), "media": self.media_var.get(),
                    "tdl": self.tdl_var.get(), "proxy": self.proxy_var.get()}
        try:
            self.settings_path.parent.mkdir(parents=True, exist_ok=True)
            temp = self.settings_path.with_suffix(".tmp")
            temp.write_text(json.dumps(settings, ensure_ascii=False, indent=2), encoding="utf-8")
            temp.replace(self.settings_path)
        except OSError as exc:
            self.append_log(f"设置未保存：{exc}", "warning")

    def choose_folder(self):
        current = Path(self.output_var.get())
        selected = filedialog.askdirectory(parent=self.root, title="选择 TG 下载位置",
                                           initialdir=str(current if current.is_dir()
                                                          else downloads_folder()))
        if selected:
            self.output_var.set(selected)
            self.save_settings()

    def settings_dialog(self):
        if self.running:
            return
        app = self.app
        dialog = tk.Toplevel(self.root)
        dialog.title("TG电报 · 高级设置")
        dialog.configure(bg=app.BG, padx=app.s(24), pady=app.s(20))
        dialog.transient(self.root)
        dialog.grab_set()
        tool = tk.StringVar(value=self.tdl_var.get())
        proxy = tk.StringVar(value=self.proxy_var.get())
        app._label(dialog, "tdl.exe 位置", 11, bold=True).pack(anchor="w")
        row = tk.Frame(dialog, bg=app.BG)
        row.pack(fill="x", pady=(app.s(8), app.s(16)))
        tk.Entry(row, textvariable=tool, width=65, font=(app.FONT, 10)).pack(
            side="left", fill="x", expand=True
        )

        def select_tool():
            selected = filedialog.askopenfilename(parent=dialog, title="选择现有 tdl.exe",
                                                   filetypes=[("tdl 程序", "*.exe")])
            if selected:
                tool.set(selected)

        app._button(row, "浏览…", select_tool).pack(side="right", padx=(app.s(8), 0))
        app._label(dialog, "代理地址（留空则直连）", 11, bold=True).pack(anchor="w")
        tk.Entry(dialog, textvariable=proxy, font=(app.FONT, 10)).pack(
            fill="x", ipady=app.s(6), pady=(app.s(8), app.s(16))
        )
        app._label(dialog, "使用 tdl 已有登录状态；登录过期时请先登录 tdl。", 9, app.MUTED).pack(
            anchor="w"
        )

        def save():
            self.tdl_var.set(tool.get().strip())
            self.proxy_var.set(proxy.get().strip())
            self.save_settings()
            self._check_tool()
            dialog.destroy()

        app._button(dialog, "保存设置", save, primary=True).pack(anchor="e", pady=(app.s(16), 0))

    def append_log(self, text, level=None):
        if level is None:
            lowered = text.lower()
            level = "error" if any(s in lowered for s in ("error", "failed", "失败")) else (
                "warning" if any(s in lowered for s in ("warn", "flood", "rate limit")) else "info"
            )
        follow = self.log_box.yview()[1] >= 0.98
        self.log_box.configure(state="normal")
        self.log_box.insert("end", text + "\n", level)
        if int(self.log_box.index("end-1c").split(".")[0]) > 3000:
            self.log_box.delete("1.0", "201.0")
        if follow:
            self.log_box.see("end")
        self.log_box.configure(state="disabled")

    def _set_running(self, running):
        self.running = running
        self.start_button.configure(state="disabled" if running else "normal",
                                    text="继续队列 →" if self.pending_tasks else "开始下载 →")
        self.stop_button.configure(state="normal" if running else "disabled", text="停止任务")
        # Inputs remain editable; every queued task holds an immutable settings snapshot.
        self.settings_button.configure(state="disabled" if running else "normal")
        if running:
            self.progress.start(14)
        else:
            self.progress.stop()
            self.progress["value"] = 0

    def _read_task(self):
        if self.app.running:
            self.status_var.set("抖音 / B站任务仍在运行，请完成后再开始 TG 下载。")
            return
        try:
            task = TelegramTask(
                self.channel_var.get(), self.tag_var.get(), self.output_var.get(),
                self.media_var.get(), Path(self.tdl_var.get().strip()), self.proxy_var.get().strip(),
            ).validated()
        except (TelegramError, ValueError) as exc:
            self.status_var.set(str(exc))
            messagebox.showwarning("请检查下载设置", str(exc), parent=self.root)
            return
        self.channel_var.set(task.channel)
        self.tag_var.set(task.tag)
        self.output_var.set(str(task.output))
        self.save_settings()
        return task

    def _refresh_queue(self):
        self.queue_var.set(f"等待 {len(self.pending_tasks)} 个批次 · 每批 3 个文件 × 6 线程")
        self.retry_button.configure(text=f"重试失败 ({len(self.failed_tasks)})",
                                    state="normal" if self.failed_tasks else "disabled")
        if not self.running:
            self.start_button.configure(text="继续队列 →" if self.pending_tasks else "开始下载 →")

    def start(self):
        if self.running:
            return
        if self.app.running:
            self.status_var.set("抖音 / B站任务仍在运行，请完成后再开始 TG 下载。")
            return
        task = self.pending_tasks.popleft() if self.pending_tasks else self._read_task()
        if task is not None:
            self.stop_requested = False
            self._launch(task)

    def add_task(self):
        task = self._read_task()
        if task is None:
            return
        if task == self.current_task or task in self.pending_tasks:
            self.append_log("此批次已在下载或队列中，未重复添加。", "warning")
            return
        if len(self.pending_tasks) >= 20:
            self.append_log("待下载队列已满（20 个批次），请等待完成后再添加。", "warning")
            return
        self.pending_tasks.append(task)
        self.append_log(f"已加入队列：{task.channel} · {task.tag}", "action")
        self._refresh_queue()
        if not self.running and not self.stop_requested:
            self.start()

    def clear_pending(self):
        self.pending_tasks.clear()
        self._refresh_queue()

    def retry_failed(self):
        for _ in range(len(self.failed_tasks)):
            if len(self.pending_tasks) >= 20:
                break
            task = self.failed_tasks.popleft()
            if task != self.current_task and task not in self.pending_tasks:
                self.pending_tasks.append(task)
        self._refresh_queue()
        if not self.running:
            self.start()

    def _launch(self, task, poll=True):
        self.current_task = task
        self.status_var.set("正在准备下载…")
        self._set_running(True)
        self._refresh_queue()
        self.runner = TelegramDownloader(
            lambda text: self.events.put(("log", text)),
            lambda text: self.events.put(("stage", text)),
        )
        self.worker = threading.Thread(target=self._run, args=(task,), daemon=True)
        self.worker.start()
        if poll:
            self.root.after(80, self._poll)

    def _finish(self, failed=False):
        if failed and self.current_task is not None and self.current_task not in self.failed_tasks:
            self.failed_tasks.append(self.current_task)
        self.current_task = None
        self._set_running(False)
        self._refresh_queue()
        if self.pending_tasks and not self.stop_requested:
            self._launch(self.pending_tasks.popleft(), poll=False)

    def _run(self, task):
        try:
            result = self.runner.run(task)
            self.events.put(("done", result))
        except TelegramCancelled as exc:
            self.events.put(("cancelled", str(exc)))
        except Exception as exc:  # noqa: BLE001 - keep failures in the desktop UI
            self.events.put(("error", str(exc)))

    def _poll(self):
        for _ in range(150):
            try:
                kind, payload = self.events.get_nowait()
            except queue.Empty:
                break
            if kind == "log":
                self.append_log(payload)
            elif kind == "stage":
                self.status_var.set(payload)
                self.append_log(payload, "action")
            elif kind == "done":
                self.last_output = payload.output
                text = "下载完成（已跳过相同文件）" if payload.matched else "未找到符合条件的媒体"
                self.status_var.set(text)
                self.append_log(text, "success" if payload.matched else "warning")
                self._finish()
            elif kind in ("error", "cancelled"):
                self.status_var.set("任务已取消" if kind == "cancelled" else "下载失败，请查看日志")
                self.append_log(payload, "warning" if kind == "cancelled" else "error")
                self._finish(failed=True)
        if self.running:
            self.root.after(80, self._poll)

    def stop(self):
        self.stop_requested = True
        if self.running and self.runner:
            self.runner.cancel()
            self.status_var.set("已暂停队列，等待当前 tdl 命令完成；不会强制结束下载。")
            self.stop_button.configure(state="disabled", text="等待安全停止…")

    def open_folder(self):
        try:
            folder = self.last_output or normalize_output(self.output_var.get())
        except TelegramError as exc:
            messagebox.showwarning("请检查保存位置", str(exc), parent=self.root)
            return
        if folder.is_dir():
            os.startfile(folder)
        else:
            messagebox.showinfo("文件夹尚未创建", "开始下载后会自动创建保存目录。", parent=self.root)
