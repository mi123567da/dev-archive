from __future__ import annotations

import argparse
import ctypes
import json
import os
import queue
import re
import subprocess
import threading
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
from tkinter.font import families

from linkscribe import __version__
from linkscribe.author_panel import AuthorPanel
from linkscribe.bilibili_download import (
    QUALITY_LABELS,
    BilibiliPart,
    BilibiliSelection,
    is_bilibili_url,
)
from linkscribe.core import (
    DEFAULT_OUTPUT,
    BilibiliBatchResult,
    PipelineError,
    PipelineResult,
    discover_latest_result,
    extract_url,
    inspect_bilibili_parts,
    prepare_model_source,
    run_bilibili_batch,
    run_pipeline,
)
from linkscribe.telegram_panel import TelegramPanel


def enable_high_dpi():
    """Set DPI awareness before Tk so Windows does not enlarge a bitmap."""
    if os.name == "nt":
        try:
            ctypes.windll.shcore.SetProcessDpiAwareness(1)
        except (AttributeError, OSError):
            ctypes.windll.user32.SetProcessDPIAware()
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("LinkScribe.Desktop.04")


class BilibiliSelectorDialog(tk.Toplevel):
    """Modern scrollable selector with per-part and batch quality controls."""

    BG = "#F4F3EF"
    PANEL = "#FFFFFF"
    TEXT = "#20211F"
    MUTED = "#73766F"
    LINE = "#DDDCD5"
    BUTTON = "#ECEDE7"
    ACCENT = "#C94625"
    ACCENT_DARK = "#A9361B"
    ACCENT_SOFT = "#F8DDD4"
    FOOTER = "#20211F"
    QUALITIES = ("audio", "360p", "720p", "1080p")

    def __init__(self, parent, parts: tuple[BilibiliPart, ...], on_submit):
        super().__init__(parent)
        self.parts = parts
        self.on_submit = on_submit
        self.variables = [tk.StringVar(value="") for _ in parts]
        self.part_rows = []
        self.part_status = []
        self.quality_buttons = []
        self.batch_buttons = {}
        self.font = "Noto Sans SC" if "Noto Sans SC" in families(self) else "Microsoft YaHei UI"
        self.title(f"选择分P和下载规格 · 共 {len(parts)} P")
        width = min(1100, max(900, self.winfo_screenwidth() - 120))
        height = min(760, max(580, self.winfo_screenheight() - 140))
        self.geometry(f"{width}x{height}")
        self.minsize(880, 560)
        self.configure(bg=self.BG)
        self.transient(parent)
        self.grab_set()

        header = tk.Frame(self, bg=self.BG, padx=26, pady=20)
        header.pack(fill="x")
        title_row = tk.Frame(header, bg=self.BG)
        title_row.pack(fill="x")
        tk.Label(
            title_row,
            text="选择分P与下载规格",
            font=(self.font, 18, "bold"),
            fg=self.TEXT,
            bg=self.BG,
        ).pack(side="left")
        self.count_label = tk.Label(
            title_row,
            text=f"已选择 0 / {len(parts)}",
            font=(self.font, 10, "bold"),
            fg=self.ACCENT,
            bg=self.BG,
        )
        self.count_label.pack(side="right")
        tk.Label(
            header,
            text="每个分P可单独选择规格；未选择的分P会自动跳过。",
            font=(self.font, 10),
            fg=self.MUTED,
            bg=self.BG,
        ).pack(anchor="w", pady=(5, 0))

        self.footer = tk.Frame(self, bg=self.FOOTER, padx=26, pady=14)
        self.footer.pack(fill="x", side="bottom")
        self.footer.columnconfigure(1, weight=1)
        self.footer_status = tk.Label(
            self.footer,
            text="尚未选择任何分P",
            font=(self.font, 10),
            fg="#D4D5CF",
            bg=self.FOOTER,
        )
        self.footer_status.grid(row=0, column=0, sticky="w")
        self._button(self.footer, "清空选择", self._clear).grid(
            row=0, column=2, padx=(12, 10), sticky="e"
        )
        self._button(self.footer, "开始下载所选分P", self._submit, primary=True).grid(
            row=0, column=3, sticky="e"
        )

        list_area = tk.Frame(self, bg=self.BG)
        list_area.pack(fill="both", expand=True, padx=26, pady=(0, 18))
        canvas = tk.Canvas(list_area, bg=self.BG, highlightthickness=0)
        self.canvas = canvas
        scrollbar = ttk.Scrollbar(list_area, orient="vertical", command=canvas.yview)
        rows = tk.Frame(canvas, bg=self.BG)
        rows.bind("<Configure>", lambda _event: canvas.configure(scrollregion=canvas.bbox("all")))
        window = canvas.create_window((0, 0), window=rows, anchor="nw")
        canvas.bind("<Configure>", lambda event: canvas.itemconfigure(window, width=event.width))
        canvas.configure(yscrollcommand=scrollbar.set)
        self.bind("<MouseWheel>", self._on_mousewheel, add="+")
        self.bind("<Button-4>", self._on_mousewheel, add="+")
        self.bind("<Button-5>", self._on_mousewheel, add="+")
        canvas.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")

        all_bar = tk.Frame(
            rows,
            bg="#E8E9E2",
            padx=14,
            pady=12,
            highlightbackground="#D3D5CB",
            highlightthickness=1,
        )
        all_bar.grid(row=0, column=0, sticky="ew", pady=(0, 10))
        all_bar.columnconfigure(1, weight=1)
        tk.Label(
            all_bar,
            text="ALL",
            font=(self.font, 9, "bold"),
            fg=self.ACCENT,
            bg="#E8E9E2",
            width=6,
            anchor="w",
        ).grid(row=0, column=0, sticky="w")
        tk.Label(
            all_bar,
            text="全部分P",
            font=(self.font, 11, "bold"),
            fg=self.TEXT,
            bg="#E8E9E2",
            anchor="w",
        ).grid(row=0, column=1, sticky="w")
        batch_group = tk.Frame(all_bar, bg="#E8E9E2")
        batch_group.grid(row=0, column=2, sticky="e")
        for quality in self.QUALITIES:
            text = "全部音频" if quality == "audio" else f"全部{QUALITY_LABELS[quality]}"
            button = self._button(
                batch_group,
                text,
                lambda value=quality: self._set_all_quality(value),
                compact=True,
            )
            button.pack(side="left", padx=(6, 0))
            self.batch_buttons[quality] = button

        for row_index, (part, variable) in enumerate(zip(parts, self.variables, strict=True)):
            row = tk.Frame(
                rows,
                bg=self.PANEL,
                padx=14,
                pady=11,
                highlightbackground=self.LINE,
                highlightthickness=1,
            )
            row.grid(row=row_index + 1, column=0, sticky="ew", pady=(0, 8))
            row.columnconfigure(1, weight=1)
            rows.columnconfigure(0, weight=1)
            tk.Label(
                row,
                text=f"P{part.index}",
                font=(self.font, 10, "bold"),
                fg=self.ACCENT,
                bg=self.PANEL,
                width=6,
                anchor="w",
            ).grid(row=0, column=0, sticky="w")
            title = part.title
            if part.duration:
                minutes, seconds = divmod(round(part.duration), 60)
                title += f"  ·  {minutes}:{seconds:02d}"
            label = tk.Label(
                row,
                text=title,
                font=(self.font, 10),
                fg=self.TEXT,
                bg=self.PANEL,
                anchor="w",
                justify="left",
            )
            label.grid(row=0, column=1, sticky="ew", padx=(0, 14))
            choices = tk.Frame(row, bg=self.PANEL)
            choices.grid(row=0, column=2, sticky="e")
            buttons = {}
            for quality in self.QUALITIES:
                button = self._button(
                    choices,
                    QUALITY_LABELS[quality],
                    lambda index=row_index, value=quality: self._set_quality(index, value),
                    compact=True,
                )
                button.pack(side="left", padx=(6, 0))
                buttons[quality] = button
            self.part_rows.append(row)
            self.quality_buttons.append(buttons)
            variable.trace_add("write", self._update_count)
        self._update_count()

    def _button(self, parent, text, command, primary=False, compact=False):
        return tk.Button(
            parent,
            text=text,
            command=command,
            font=(self.font, 9, "bold"),
            fg="white" if primary else self.TEXT,
            bg=self.ACCENT if primary else self.BUTTON,
            activeforeground="white" if primary else self.TEXT,
            activebackground=self.ACCENT_DARK if primary else "#DEDFD7",
            relief="flat",
            bd=0,
            cursor="hand2",
            padx=12 if compact else 17,
            pady=7 if compact else 9,
        )

    def _on_mousewheel(self, event):
        if getattr(event, "num", None) == 4:
            units = -1
        elif getattr(event, "num", None) == 5:
            units = 1
        else:
            delta = getattr(event, "delta", 0)
            units = -int(delta / 120) if delta else 0
        if units:
            self.canvas.yview_scroll(units, "units")
        return "break"

    def _update_count(self, *_):
        count = sum(bool(variable.get()) for variable in self.variables)
        self.count_label.configure(text=f"已选择 {count} / {len(self.parts)}")
        self.footer_status.configure(
            text="尚未选择任何分P" if not count else f"已准备 {count} 个分P，点击右侧按钮开始下载"
        )
        for variable, buttons in zip(self.variables, self.quality_buttons, strict=True):
            quality = variable.get()
            for value, button in buttons.items():
                selected = quality == value
                button.configure(
                    bg=self.ACCENT if selected else self.BUTTON,
                    fg="white" if selected else self.TEXT,
                    activebackground=self.ACCENT_DARK if selected else "#DEDFD7",
                    activeforeground="white" if selected else self.TEXT,
                )

    def _set_quality(self, index, quality):
        self.variables[index].set(quality)

    def _set_all_quality(self, quality):
        for variable in self.variables:
            variable.set(quality)

    def _clear(self):
        for variable in self.variables:
            variable.set("")

    def _submit(self):
        selections = tuple(
            BilibiliSelection(part, variable.get())
            for part, variable in zip(self.parts, self.variables, strict=True)
            if variable.get()
        )
        if not selections:
            messagebox.showwarning("尚未选择", "请至少为一个分P选择下载规格。", parent=self)
            return
        self.grab_release()
        self.destroy()
        self.on_submit(selections)


class LinkScribeApp:
    BG, PANEL, TEXT = "#F3F2EE", "#FFFFFF", "#20211F"
    MUTED, ACCENT, LINE = "#686B65", "#C94625", "#DDDED7"
    FONT = "Microsoft YaHei UI"

    def __init__(self, root):
        self.root = root
        if "Noto Sans SC" in families(root):
            self.FONT = "Noto Sans SC"
        self.scale = root.winfo_fpixels("1i") / 96
        root.title(f"LinkScribe {__version__} · 视频下载与转写")
        root.geometry(f"{self.s(1080)}x{self.s(850)}")
        root.minsize(self.s(940), self.s(810))
        root.configure(background=self.BG)
        icon = Path(__file__).with_name("assets") / "linkscribe.ico"
        if icon.is_file():
            root.iconbitmap(str(icon))
        self.events = queue.Queue()
        self.running = False
        self._save_timer = None
        self.stage_labels = []
        settings = self._load_settings()
        self.output_var = tk.StringVar(value=settings.get("output", str(DEFAULT_OUTPUT)))
        self.separate_var = tk.BooleanVar(value=bool(settings.get("separate_files", False)))
        self.status_var = tk.StringVar(value="准备就绪")
        self.result_var = tk.StringVar(value="完成后，视频、文字稿与字幕会出现在这里。")
        for key in ("folder", "transcript", "video", "subtitles"):
            value = settings.get("last_" + key)
            setattr(self, "last_" + key, Path(value) if isinstance(value, str) and value else None)
        self._recover_latest_result()
        self._build_ui()
        self._refresh_result()
        self.output_var.trace_add("write", self._schedule_save)
        self.separate_var.trace_add("write", self._schedule_save)
        root.protocol("WM_DELETE_WINDOW", self._close)
        root.after(100, self._poll_events)

    def s(self, pixels):
        return round(pixels * self.scale)

    @property
    def settings_path(self):
        base = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "LinkScribe"
        base.mkdir(parents=True, exist_ok=True)
        return base / "settings.json"

    def _load_settings(self):
        try:
            value = json.loads(self.settings_path.read_text(encoding="utf-8"))
            return value if isinstance(value, dict) else {}
        except (OSError, ValueError):
            return {}

    def _save_settings(self):
        settings = {"output": self.output_var.get(), "separate_files": self.separate_var.get()}
        for key in ("folder", "transcript", "video", "subtitles"):
            value = getattr(self, "last_" + key)
            settings["last_" + key] = str(value) if value else None
        try:
            temp = self.settings_path.with_suffix(".tmp")
            temp.write_text(json.dumps(settings, ensure_ascii=False, indent=2), encoding="utf-8")
            temp.replace(self.settings_path)
        except OSError as exc:
            self.status_var.set(f"设置未保存：{exc}")

    def _recover_latest_result(self):
        recovered = discover_latest_result(Path(self.output_var.get()).expanduser())
        saved_time = 0.0
        if self.last_folder and self.last_folder.is_dir():
            try:
                saved_time = max(
                    path.stat().st_mtime
                    for path in (self.last_video, self.last_transcript, self.last_subtitles)
                    if path and path.is_file()
                )
            except (OSError, ValueError):
                saved_time = 0.0
        if recovered:
            recovered_time = max(
                path.stat().st_mtime
                for path in (recovered.video, recovered.transcript, recovered.subtitles)
            )
            if recovered_time > saved_time:
                for key in ("folder", "video", "transcript", "subtitles"):
                    setattr(self, "last_" + key, getattr(recovered, key))

    def _schedule_save(self, *_):
        if self._save_timer:
            self.root.after_cancel(self._save_timer)
        self._save_timer = self.root.after(350, self._save_settings)

    def _label(self, parent, text, size=10, color=None, bold=False, **kwargs):
        return tk.Label(
            parent,
            text=text,
            font=(self.FONT, size, "bold" if bold else "normal"),
            fg=color or self.TEXT,
            bg=parent.cget("bg"),
            anchor="w",
            **kwargs,
        )

    def _button(self, parent, text, command, primary=False, **kwargs):
        return tk.Button(
            parent,
            text=text,
            command=command,
            font=(self.FONT, 10, "bold"),
            fg="white" if primary else self.TEXT,
            bg=self.ACCENT if primary else "#ECEDE7",
            activeforeground="white" if primary else self.TEXT,
            activebackground="#AB381C" if primary else "#DEDFD7",
            relief="flat",
            bd=0,
            cursor="hand2",
            padx=self.s(14),
            pady=self.s(9),
            disabledforeground="#8C8F86",
            **kwargs,
        )

    def _build_ui(self):
        style = ttk.Style()
        style.theme_use("clam")
        style.configure(
            "Link.Horizontal.TProgressbar",
            troughcolor="#D6D9CD",
            background=self.ACCENT,
            borderwidth=0,
            thickness=self.s(5),
        )
        header = tk.Frame(self.root, bg=self.TEXT, padx=self.s(30), pady=self.s(14))
        header.pack(fill="x")
        self._label(header, "LS / 留声稿", 16, "white", True).pack(side="left")
        self._label(header, "抖音 / B站 / TG 下载", 10, "#CFD1C8").pack(
            side="left", padx=self.s(24)
        )
        self._label(header, f"RTX GPU 加速 / 无 API 费用     v{__version__}", 9, "#CFD1C8").pack(
            side="right"
        )
        tabs = tk.Frame(self.root, bg=self.BG, padx=self.s(30), pady=self.s(10))
        tabs.pack(fill="x")
        self.platform_buttons = {}
        self.active_platform = "douyin"
        for key, title in (
            ("douyin", "抖音"), ("author", "作者批量下载"), ("telegram", "TG电报")
        ):
            button = self._button(tabs, title, lambda value=key: self._switch_platform(value),
                                  primary=key == "douyin", width=12)
            button.pack(side="left", padx=(0, self.s(8)))
            self.platform_buttons[key] = button
        self.page_host = tk.Frame(self.root, bg=self.BG)
        self.page_host.pack(fill="both", expand=True)
        self.douyin_page = shell = tk.Frame(
            self.page_host, bg=self.BG, padx=self.s(30), pady=self.s(16)
        )
        shell.pack(fill="both", expand=True)
        hero = tk.Frame(shell, bg=self.BG)
        hero.pack(fill="x", pady=(0, self.s(20)))
        self._label(hero, "把视频，留成文字。", 25, bold=True).pack(anchor="w")
        self._label(
            hero,
            "粘贴抖音或 B站链接，自动保存视频、文字稿和字幕。",
            10,
            self.MUTED,
        ).pack(anchor="w", pady=(self.s(5), 0))
        workspace = tk.Frame(shell, bg=self.BG)
        workspace.pack(fill="both", expand=True)
        workspace.columnconfigure(0, weight=3, uniform="body")
        workspace.columnconfigure(1, weight=2, uniform="body")
        workspace.rowconfigure(0, weight=1)
        main = tk.Frame(workspace, bg=self.PANEL, padx=self.s(20), pady=self.s(18))
        main.grid(row=0, column=0, sticky="nsew", padx=(0, self.s(16)))
        main.columnconfigure(0, weight=1)
        main.rowconfigure(1, weight=1, minsize=self.s(50))
        row = tk.Frame(main, bg=self.PANEL)
        row.grid(row=0, column=0, sticky="ew")
        self._label(row, "01 / 放入抖音或 B站链接", 12, bold=True).pack(side="left")
        self.paste_button = self._button(row, "粘贴剪贴板", self._paste_clipboard)
        self.paste_button.pack(side="right")
        self.input_box = tk.Text(
            main,
            height=3,
            wrap="word",
            font=(self.FONT, 11),
            bg="#F7F8F4",
            fg=self.TEXT,
            insertbackground=self.ACCENT,
            relief="flat",
            highlightthickness=1,
            highlightbackground=self.LINE,
            highlightcolor=self.ACCENT,
            padx=self.s(12),
            pady=self.s(5),
            selectbackground="#F6D6C8",
            selectforeground=self.TEXT,
        )
        self.input_box.grid(row=1, column=0, sticky="nsew", pady=(self.s(8), self.s(10)))
        self._label(main, "02 / 保存到哪里", 12, bold=True).grid(row=2, column=0, sticky="w")
        row = tk.Frame(main, bg=self.PANEL)
        row.grid(row=3, column=0, sticky="ew", pady=(self.s(6), self.s(5)))
        self.output_entry = tk.Entry(
            row,
            textvariable=self.output_var,
            font=(self.FONT, 10),
            bg="#F7F8F4",
            fg=self.TEXT,
            relief="flat",
            highlightthickness=1,
            highlightbackground=self.LINE,
            highlightcolor=self.ACCENT,
        )
        self.output_entry.pack(side="left", fill="both", expand=True, padx=(0, self.s(8)))
        self._button(row, "选择文件夹", self._choose_folder).pack(side="right")
        self._label(main, "自动记住路径 · 按「时间＋视频标题」建立任务文件夹", 9, self.MUTED).grid(
            row=4, column=0, sticky="w"
        )
        tk.Checkbutton(
            main,
            text="在任务内按类型分开放（视频 / 文字稿 / 字幕）",
            variable=self.separate_var,
            font=(self.FONT, 9),
            bg=self.PANEL,
            fg=self.TEXT,
            activebackground=self.PANEL,
            selectcolor=self.PANEL,
            anchor="w",
            bd=0,
        ).grid(row=5, column=0, sticky="ew", pady=(self.s(6), self.s(6)))
        self.start_button = self._button(main, "解析链接并开始 →", self._start, primary=True)
        self.start_button.grid(row=6, column=0, sticky="ew")
        side = tk.Frame(workspace, bg="#E7E9E1", padx=self.s(20), pady=self.s(20))
        side.grid(row=0, column=1, sticky="nsew")
        self._label(side, "处理进度", 13, bold=True).pack(anchor="w")
        self._label(side, "语音识别由本机 RTX 显卡完成，不上传视频。", 9, self.MUTED).pack(
            anchor="w", pady=(self.s(5), self.s(16))
        )
        stages = tk.Frame(side, bg=side.cget("bg"))
        stages.pack(fill="x")
        for index, title in enumerate(("解析", "下载", "识别", "保存")):
            label = self._label(stages, f"{index + 1:02} {title}", 9, self.MUTED)
            label.pack(side="left", expand=True, anchor="w")
            self.stage_labels.append(label)
        self.progress = ttk.Progressbar(side, maximum=100, style="Link.Horizontal.TProgressbar")
        self.progress.pack(fill="x", pady=(self.s(12), self.s(10)))
        tk.Label(
            side,
            textvariable=self.status_var,
            font=(self.FONT, 10, "bold"),
            bg=side.cget("bg"),
            fg=self.ACCENT,
            anchor="w",
            justify="left",
            wraplength=self.s(290),
        ).pack(fill="x")
        self.log_box = tk.Text(
            side,
            height=4,
            wrap="word",
            state="disabled",
            font=(self.FONT, 9),
            fg=self.MUTED,
            bg=side.cget("bg"),
            relief="flat",
            bd=0,
            spacing1=self.s(4),
        )
        self.log_box.pack(fill="both", expand=True, pady=(self.s(12), 0))
        results = tk.Frame(shell, bg=self.PANEL, padx=self.s(20), pady=self.s(15))
        results.pack(side="bottom", before=workspace, fill="x", pady=(self.s(18), 0))
        row = tk.Frame(results, bg=self.PANEL)
        row.pack(fill="x")
        self._label(row, "我的文件", 12, bold=True).pack(side="left")
        self._label(row, "保留最近一次结果，重启后仍可打开", 9, self.MUTED).pack(side="right")
        self.result_label = tk.Label(
            results,
            textvariable=self.result_var,
            font=(self.FONT, 9),
            bg=self.PANEL,
            fg=self.MUTED,
            anchor="w",
            justify="left",
        )
        self.result_label.pack(fill="x", pady=(self.s(6), self.s(10)))
        self.result_label.bind(
            "<Configure>", lambda e: self.result_label.configure(wraplength=e.width)
        )
        row = tk.Frame(results, bg=self.PANEL)
        row.pack(fill="x")
        self.file_buttons = {}
        for index, (kind, title) in enumerate(
            (
                ("transcript", "打开文字稿位置"),
                ("video", "打开视频位置"),
                ("subtitles", "打开字幕位置"),
            )
        ):
            row.columnconfigure(index, weight=1, uniform="actions")
            button = self._button(row, title, lambda k=kind: self._open_file(k), state="disabled")
            button.grid(row=0, column=index, sticky="ew", padx=(0, self.s(8)))
            self.file_buttons[kind] = button
        row.columnconfigure(3, weight=1, uniform="actions")
        self._button(row, "打开任务文件夹", self._open_task_folder).grid(
            row=0, column=3, sticky="ew"
        )
        self.open_button = self.file_buttons["transcript"]
        self._label(
            shell,
            "B站：M4A/MP4 分P下载     ·     抖音：MP4/TXT/SRT 本机转写。",
            9,
            self.MUTED,
        ).pack(side="bottom", before=results, anchor="w", pady=(self.s(12), 0))
        self.telegram_panel = TelegramPanel(self, self.page_host)
        self.author_panel = AuthorPanel(self, self.page_host)

    def _switch_platform(self, platform):
        self.active_platform = platform
        self.douyin_page.pack_forget()
        self.telegram_panel.frame.pack_forget()
        self.author_panel.frame.pack_forget()
        page = {
            "douyin": self.douyin_page,
            "author": self.author_panel.frame,
            "telegram": self.telegram_panel.frame,
        }[platform]
        page.pack(fill="both", expand=True)
        for key, button in self.platform_buttons.items():
            selected = key == platform
            button.configure(bg=self.ACCENT if selected else "#ECEDE7",
                             fg="white" if selected else self.TEXT,
                             activebackground="#AB381C" if selected else "#DEDFD7",
                             activeforeground="white" if selected else self.TEXT)

    def _paste_clipboard(self):
        try:
            text = self.root.clipboard_get()
        except tk.TclError:
            messagebox.showinfo("剪贴板为空", "剪贴板中没有可粘贴的文字。", parent=self.root)
            return
        self.input_box.delete("1.0", "end")
        self.input_box.insert("1.0", text)

    def _choose_folder(self):
        current = Path(self.output_var.get())
        selected = filedialog.askdirectory(
            title="选择默认导出文件夹",
            parent=self.root,
            initialdir=str(current) if current.is_dir() else str(DEFAULT_OUTPUT.parent),
        )
        if selected:
            self.output_var.set(selected)
            self._save_settings()

    def _append_log(self, message):
        self.status_var.set(message)
        if "识别" in message or "模型" in message:
            stage, base, span = 2, 50, 45
        elif "下载" in message:
            stage, base, span = 1, 10, 35
        elif "写入" in message or message == "处理完成。":
            stage, base, span = 3, 100 if message == "处理完成。" else 96, 0
        else:
            stage, base, span = 0, 3, 0
        if not message.startswith(("任务文件夹：", "完成：")):
            self._set_stage(stage)
            match = re.search(r"(\d{1,3}(?:\.\d+)?)%", message)
            self.progress["value"] = base + (float(match.group(1)) * span / 100 if match else 0)
        self.log_box.configure(state="normal")
        self.log_box.insert("end", message + "\n")
        self.log_box.see("end")
        self.log_box.configure(state="disabled")

    def _set_stage(self, active):
        for index, label in enumerate(self.stage_labels):
            label.configure(
                fg=self.ACCENT if index == active else self.TEXT if index < active else self.MUTED
            )

    def _start(self):
        if self.running:
            return
        if self.author_panel.running:
            self.status_var.set("作者批量任务仍在运行，请完成或停止后再开始。")
            return
        if self.telegram_panel.running:
            self.status_var.set("TG 任务仍在运行，请完成或停止后再开始。")
            return
        share_text = self.input_box.get("1.0", "end").strip()
        if not share_text:
            messagebox.showwarning("缺少链接", "请先粘贴分享链接。", parent=self.root)
            return
        try:
            url = extract_url(share_text)
        except PipelineError as exc:
            messagebox.showwarning("链接无效", str(exc), parent=self.root)
            return
        output = Path(self.output_var.get().strip() or DEFAULT_OUTPUT)
        self.output_var.set(str(output))
        self._save_settings()
        self.running = True
        self.start_button.configure(state="disabled", text="正在处理，请稍候…")
        self.log_box.configure(state="normal")
        self.log_box.delete("1.0", "end")
        self.log_box.configure(state="disabled")
        self._append_log("任务开始。")
        if is_bilibili_url(url):
            threading.Thread(
                target=self._bilibili_inspect_worker, args=(url, output), daemon=True
            ).start()
        else:
            threading.Thread(
                target=self._worker,
                args=(share_text, output, self.separate_var.get()),
                daemon=True,
            ).start()

    def _bilibili_inspect_worker(self, url, output):
        try:
            parts = inspect_bilibili_parts(url, log=lambda m: self.events.put(("log", m)))
            self.events.put(("bilibili_parts", (parts, output)))
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", exc))

    def _show_bilibili_parts(self, parts, output):
        self.running = False
        self.start_button.configure(state="normal", text="解析链接并开始 →")
        self.status_var.set(f"已找到 {len(parts)} 个分P，请选择下载规格。")
        BilibiliSelectorDialog(
            self.root,
            parts,
            lambda selections: self._start_bilibili_batch(selections, output),
        )

    def _start_bilibili_batch(self, selections, output):
        if self.running or self.telegram_panel.running:
            return
        self.running = True
        self.start_button.configure(state="disabled", text="正在下载所选分P…")
        threading.Thread(
            target=self._bilibili_batch_worker,
            args=(selections, output),
            daemon=True,
        ).start()

    def _bilibili_batch_worker(self, selections, output):
        try:
            result = run_bilibili_batch(
                selections, output, log=lambda m: self.events.put(("log", m))
            )
            self.events.put(("bilibili_done", result))
        except Exception as exc:  # noqa: BLE001
            self.events.put(("error", exc))

    def _worker(self, share_text, output, separate_files=False):
        try:
            result = run_pipeline(
                share_text,
                output,
                log=lambda m: self.events.put(("log", m)),
                separate_files=separate_files,
            )
            self.events.put(("done", result))
        except Exception as exc:  # noqa: BLE001 - report worker failures without losing the UI
            self.events.put(("error", exc))

    def _poll_events(self):
        try:
            while True:
                kind, payload = self.events.get_nowait()
                if kind == "log":
                    self._append_log(str(payload))
                elif kind == "done":
                    self._finish(payload)
                elif kind == "bilibili_parts":
                    self._show_bilibili_parts(*payload)
                elif kind == "bilibili_done":
                    self._finish_bilibili(payload)
                elif kind == "error":
                    self._fail(payload)
        except queue.Empty:
            pass
        self.root.after(100, self._poll_events)

    def _refresh_result(self):
        for key, button in self.file_buttons.items():
            path = getattr(self, "last_" + key)
            button.configure(state="normal" if path and path.is_file() else "disabled")
        if self.last_folder:
            self.result_var.set(str(self.last_folder))

    def _finish(self, result):
        assert isinstance(result, PipelineResult)
        self.running = False
        for key in ("folder", "video", "transcript", "subtitles"):
            setattr(self, "last_" + key, getattr(result, key))
        self._refresh_result()
        self._save_settings()
        self.progress["value"] = 100
        self._set_stage(3)
        self.start_button.configure(state="normal", text="解析链接并开始 →")
        self._append_log(f"完成：{result.folder}")
        self.status_var.set("已完成，三个文件已保存。")

    def _finish_bilibili(self, result):
        assert isinstance(result, BilibiliBatchResult)
        self.running = False
        self.last_folder = result.folder
        self.last_video = result.media[0] if result.media else None
        self.last_transcript = None
        self.last_subtitles = None
        self._refresh_result()
        self._save_settings()
        self.progress["value"] = 100
        self._set_stage(3)
        self.start_button.configure(state="normal", text="解析链接并开始 →")
        self._append_log(f"完成：{result.folder}")
        self.status_var.set(f"已完成，共保存 {len(result.media)} 个分P文件。")

    def _fail(self, payload):
        self.running = False
        self.start_button.configure(state="normal", text="解析链接并开始 →")
        message = str(payload) if isinstance(payload, PipelineError) else f"处理失败：{payload}"
        self._append_log(message)
        self.progress["value"] = 0
        messagebox.showerror("处理失败", message, parent=self.root)

    def _open_file(self, kind):
        path = getattr(self, "last_" + kind)
        if not path or not path.is_file():
            self._refresh_result()
            messagebox.showinfo("文件不可用", "文件尚未生成，或已被移动。", parent=self.root)
            return
        subprocess.Popen(
            ["explorer.exe", f"/select,{path}"],
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )

    def _open_folder(self):
        self._open_file("transcript")

    def _open_task_folder(self):
        folder = self.last_folder or Path(self.output_var.get().strip() or DEFAULT_OUTPUT)
        if not folder.is_dir():
            messagebox.showinfo("文件夹不可用", "该文件夹尚未生成，或已被移动。", parent=self.root)
            return
        os.startfile(folder)

    def _close(self):
        if self.running:
            messagebox.showinfo(
                "正在处理", "任务仍在下载或识别，请完成后再关闭。", parent=self.root
            )
            return
        if self.telegram_panel.running:
            self.telegram_panel.stop()
            self.root.after(100, self._close)
            return
        if self.author_panel.running:
            self.author_panel.stop()
            self.root.after(100, self._close)
            return
        self.author_panel.close()
        self.telegram_panel.save_settings()
        self._save_settings()
        self.root.destroy()


def _build_parser():
    parser = argparse.ArgumentParser(description="下载抖音或 B站视频并在本地导出文字稿和字幕")
    parser.add_argument("--url", help="视频链接或分享文案")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT, help="导出根目录")
    parser.add_argument("--separate-files", action="store_true", help="在任务内按文件类型分类")
    return parser


def main():
    args = _build_parser().parse_args()
    if args.url:
        try:
            result = run_pipeline(args.url, args.output, separate_files=args.separate_files)
        except PipelineError as exc:
            raise SystemExit(f"错误：{exc}") from exc
        print(result.folder)
        return
    enable_high_dpi()
    prepare_model_source()
    root = tk.Tk()
    LinkScribeApp(root)
    root.mainloop()
