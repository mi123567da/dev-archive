"""Author library UI. Network, media and transcription never run on Tk's thread."""

from __future__ import annotations

import io
import json
import os
import queue
import threading
import tkinter as tk
from collections import OrderedDict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path
from tkinter import filedialog, messagebox, ttk
from typing import ClassVar
from urllib.request import Request, urlopen

from PIL import Image, ImageTk

from linkscribe.douyin_author import AuthorStore, BatchDownloader, BrowserAuthorSource


class AuthorPanel:
    PAGE_SIZE = 30
    LIMITS: ClassVar[dict[str, int | None]] = {
        "最近 20 条": 20, "最近 50 条": 50, "最近 100 条": 100, "全部可获取": None
    }
    STATUS: ClassVar[dict[str, str]] = {
        "downloading": "正在下载", "completed": "已下载", "skipped": "已跳过",
        "failed": "失败", "transcribing": "转写中", "cancelled": "已停止",
    }

    def __init__(self, app, parent):
        self.app, self.root = app, app.root
        self.frame = tk.Frame(parent, bg=app.BG, padx=app.s(24), pady=app.s(10))
        self.settings_path = app.settings_path.with_name("author-settings.json")
        self.state_dir = app.settings_path.parent / "douyin-author"
        self.state_dir.mkdir(parents=True, exist_ok=True)
        self.store = AuthorStore(self.state_dir / "author.db")
        self.source = BrowserAuthorSource(self.state_dir)
        try:
            settings = json.loads(self.settings_path.read_text(encoding="utf-8"))
            if not isinstance(settings, dict):
                settings = {}
        except (OSError, ValueError):
            settings = {}
        self.url_var = tk.StringVar(value=settings.get("url", ""))
        self.output_var = tk.StringVar(
            value=settings.get("output", str(Path(app.output_var.get()) / "downloads"))
        )
        self.limit_var = tk.StringVar(value=settings.get("limit", "最近 20 条"))
        if self.limit_var.get() not in self.LIMITS:
            self.limit_var.set("最近 20 条")
        self.auto_var = tk.BooleanVar(value=bool(settings.get("auto_transcribe", False)))
        self.force_var = tk.BooleanVar(value=False)
        self.status_var = tk.StringVar(value="粘贴作者主页或作品分享链接，获取作者作品。")
        self.count_var = tk.StringVar(value="已选择 0 个图文作品 · 0 个视频作品")
        self.author_id = settings.get("author_id", "")
        self.author_name = settings.get("author_name", "")
        self.selected = {}  # ID -> kind, including works on other display pages
        self.offsets = {"image": 0, "video": 0}
        self.cards = {}
        self.photos = {}
        self.cover_cache = OrderedDict()
        self.cover_pool = ThreadPoolExecutor(max_workers=2, thread_name_prefix="cover")
        self.cover_futures = []
        self.render_token = 0
        self.events = queue.Queue()
        self.stop_event = threading.Event()
        self.running = False
        self.closed = False
        self.has_more = True
        self.worker = None
        self.controls = []
        self._build()
        self.frame.bind("<Destroy>", self._destroyed, add="+")
        if self.author_id:
            self._render()
        self.poll_timer = self.root.after(100, self._poll)

    def _build(self):
        a = self.app
        a._label(self.frame, "作者批量下载", 21, bold=True).pack(anchor="w")
        row = tk.Frame(self.frame, bg=a.BG)
        row.pack(fill="x", pady=(a.s(8), a.s(6)))
        self.url_entry = tk.Entry(row, textvariable=self.url_var, font=(a.FONT, 10))
        self.url_entry.pack(side="left", fill="x", expand=True, ipady=a.s(7))
        self.url_entry.bind("<Return>", lambda _e: self.fetch())
        self.limit_box = ttk.Combobox(
            row, textvariable=self.limit_var, values=list(self.LIMITS), width=12, state="readonly"
        )
        self.limit_box.pack(side="left", padx=a.s(8))
        self.fetch_button = a._button(row, "获取作品", self.fetch, primary=True)
        self.fetch_button.pack(side="left")
        self.more_button = a._button(row, "继续加载", lambda: self.fetch(more=True))
        self.more_button.pack(side="left", padx=(a.s(8), 0))
        self.login_button = a._button(row, "抖音登录", self.login)
        self.login_button.pack(side="left", padx=(a.s(8), 0))
        self.controls.extend(
            [self.url_entry, self.limit_box, self.fetch_button, self.more_button, self.login_button]
        )
        row = tk.Frame(self.frame, bg=a.BG)
        row.pack(fill="x", pady=(0, a.s(8)))
        a._label(row, "保存位置", 10).pack(side="left", padx=(0, a.s(8)))
        self.output_entry = tk.Entry(row, textvariable=self.output_var, font=(a.FONT, 10))
        self.output_entry.pack(side="left", fill="x", expand=True, ipady=a.s(5))
        choose = a._button(row, "选择文件夹", self._choose_folder)
        choose.pack(side="left", padx=a.s(8))
        a._button(row, "打开下载目录", self.open_folder).pack(side="left")
        self.controls.extend([self.output_entry, choose])
        body = tk.Frame(self.frame, bg=a.BG)
        body.pack(fill="both", expand=True)
        body.rowconfigure(0, weight=1)
        self.columns = {}
        for index, (kind, title) in enumerate((("image", "图文 / 图片"), ("video", "视频"))):
            body.columnconfigure(index, weight=1, uniform="author")
            column = tk.Frame(body, bg=a.PANEL)
            column.grid(row=0, column=index, sticky="nsew", padx=(0, a.s(10)) if not index else 0)
            head = tk.Frame(column, bg=a.PANEL, padx=a.s(10), pady=a.s(8))
            head.pack(fill="x")
            label = a._label(head, title, 12, bold=True)
            label.pack(side="left")
            for text, action in (("全选", "all"), ("取消全选", "none"), ("反选", "invert")):
                button = tk.Button(
                    head, text=text, command=lambda k=kind, v=action: self.select_column(k, v),
                    font=(a.FONT, 9), relief="flat", bg="#ECEDE7", padx=a.s(6), pady=a.s(5),
                )
                button.pack(side="right", padx=(a.s(4), 0))
                self.controls.append(button)
            canvas = tk.Canvas(column, bg=a.PANEL, highlightthickness=0)
            scroll = ttk.Scrollbar(column, orient="vertical", command=canvas.yview)
            scroll.pack(side="right", fill="y")
            canvas.pack(fill="both", expand=True)
            canvas.configure(yscrollcommand=scroll.set)
            interior = tk.Frame(canvas, bg=a.PANEL)
            window = canvas.create_window((0, 0), window=interior, anchor="nw")
            interior.bind(
                "<Configure>", lambda _e, c=canvas: c.configure(scrollregion=c.bbox("all"))
            )
            canvas.bind("<Configure>", lambda e, c=canvas, w=window: c.itemconfigure(w, width=e.width))
            footer = tk.Frame(column, bg=a.PANEL, pady=a.s(5))
            footer.pack(side="bottom", fill="x", before=canvas)
            page_label = a._label(footer, "暂无作品", 9, a.MUTED)
            page_label.pack(side="left", padx=a.s(10))
            for text, step in (("上一页", -1), ("下一页", 1)):
                button = tk.Button(
                    footer, text=text, command=lambda k=kind, s=step: self.turn_page(k, s),
                    font=(a.FONT, 9), relief="flat", bg="#ECEDE7",
                )
                button.pack(side="right", padx=a.s(4))
            self.columns[kind] = (interior, canvas, page_label, label)
        options = tk.Frame(self.frame, bg=a.BG)
        options.pack(fill="x", pady=(a.s(8), 0))
        for text, variable in (
            ("视频下载完成后自动转文字", self.auto_var),
            ("重新下载已完成作品（覆盖）", self.force_var),
        ):
            check = tk.Checkbutton(
                options, text=text, variable=variable, font=(a.FONT, 10), bg=a.BG,
                activebackground=a.BG,
            )
            check.pack(side="left", padx=(0, a.s(12)))
            self.controls.append(check)
        a._label(options, "最多同时下载 3 个作品 · 转写依次进行", 9, a.MUTED).pack(side="right")
        row = tk.Frame(self.frame, bg=a.BG)
        row.pack(fill="x", pady=(a.s(6), 0))
        tk.Label(row, textvariable=self.count_var, font=(a.FONT, 10), bg=a.BG).pack(side="left")
        self.download_button = a._button(row, "下载选中作品", self.download, primary=True)
        self.download_button.pack(side="right")
        self.stop_button = a._button(row, "停止任务", self.stop, state="disabled")
        self.stop_button.pack(side="right", padx=a.s(10))
        self.controls.append(self.download_button)
        self.progress = ttk.Progressbar(self.frame, maximum=100, style="Link.Horizontal.TProgressbar")
        self.progress.pack(fill="x", pady=a.s(6))
        tk.Label(
            self.frame, textvariable=self.status_var, bg=a.BG, fg=a.ACCENT,
            font=(a.FONT, 10), anchor="w", wraplength=a.s(950), justify="left",
        ).pack(fill="x")
        self.log_box = tk.Text(
            self.frame, height=3, state="disabled", font=(a.FONT, 9), bg=a.BG,
            fg=a.MUTED, relief="flat", wrap="word",
        )
        self.log_box.pack(fill="x", pady=(a.s(4), 0))

    def _choose_folder(self):
        value = filedialog.askdirectory(parent=self.root, initialdir=self.output_var.get())
        if value:
            self.output_var.set(value)
            self.save_settings()
            self._render()

    def save_settings(self):
        settings = {
            "url": self.url_var.get(), "output": self.output_var.get(),
            "limit": self.limit_var.get(), "auto_transcribe": self.auto_var.get(),
            "author_id": self.author_id, "author_name": self.author_name,
        }
        try:
            temp = self.settings_path.with_suffix(".tmp")
            temp.write_text(json.dumps(settings, ensure_ascii=False, indent=2), encoding="utf-8")
            temp.replace(self.settings_path)
        except OSError as exc:
            self.append_log(f"设置未保存：{exc}")

    def append_log(self, text):
        self.log_box.configure(state="normal")
        self.log_box.insert("end", str(text) + "\n")
        lines = int(self.log_box.index("end-1c").split(".")[0])
        if lines > 250:
            self.log_box.delete("1.0", f"{lines - 220}.0")
        self.log_box.see("end")
        self.log_box.configure(state="disabled")

    def _busy(self, running):
        self.running = running
        for control in self.controls:
            state = "disabled" if running else "normal"
            if control is self.limit_box and not running:
                state = "readonly"
            control.configure(state=state)
        for _label, _status, check in self.cards.values():
            check.configure(state="disabled" if running else "normal")
        self.stop_button.configure(state="normal" if running else "disabled", text="停止任务")
        if not running and not self.has_more:
            self.more_button.configure(state="disabled")

    def _available(self):
        if self.running:
            return False
        if self.app.running:
            self.status_var.set("单链接任务正在处理，完成后可以开始作者任务。")
            return False
        return True

    def _start_worker(self, function, status):
        self.stop_event = threading.Event()
        self._busy(True)
        self.status_var.set(status)
        self.progress["value"] = 0
        self.save_settings()

        def run():
            try:
                function()
            except Exception as exc:  # noqa: BLE001 - preserve UI and partial work
                self.events.put(("error", str(exc)))
        self.worker = threading.Thread(target=run, daemon=True, name="author-task")
        self.worker.start()

    def fetch(self, more=False):
        if not self._available():
            return
        url = self.url_var.get().strip()
        if not url:
            self.status_var.set("请粘贴作者主页或作品分享链接。")
            return
        limit = self.LIMITS[self.limit_var.get()]
        if more and limit is not None:
            limit += sum(self.store.count(self.author_id, k) for k in ("image", "video"))
        # The native page signs each pagination request. A continued fetch replays
        # earlier pages, merging IDs in SQLite instead of retaining raw responses.
        def run():
            result = self.source.fetch(
                url, limit, self.store, self.stop_event,
                lambda text: self.events.put(("log", text)),
            )
            self.events.put(("fetched", result))
        self._start_worker(run, "正在获取作品…")

    def login(self):
        if not self._available():
            return
        def run():
            self.source.login(self.stop_event, lambda text: self.events.put(("log", text)))
            self.events.put(("logged_in", None))
        self._start_worker(run, "已打开官方登录页面，登录后直接获取作品，无须关闭浏览器。")

    def _selection_changed(self, work, variable):
        if variable.get():
            self.selected[work.aweme_id] = work.kind
        else:
            self.selected.pop(work.aweme_id, None)
        self._update_count()

    def _update_count(self):
        images = sum(k == "image" for k in self.selected.values())
        videos = sum(k == "video" for k in self.selected.values())
        self.count_var.set(f"已选择 {images} 个图文作品 · {videos} 个视频作品")

    def select_column(self, kind, action):
        if self.running or not self.author_id:
            return
        for work_id in self.store.ids(self.author_id, kind):
            if action == "none" or (action == "invert" and work_id in self.selected):
                self.selected.pop(work_id, None)
            else:
                self.selected[work_id] = kind
        self._render()

    def turn_page(self, kind, step):
        count = self.store.count(self.author_id, kind) if self.author_id else 0
        target = self.offsets[kind] + step * self.PAGE_SIZE
        if 0 <= target < count:
            self.offsets[kind] = target
            self._render()

    def _wheel(self, event, canvas):
        canvas.yview_scroll(-int(event.delta / 120) or (-1 if event.delta > 0 else 1), "units")
        return "break"

    def _bind_wheel(self, widget, canvas):
        widget.bind("<MouseWheel>", lambda e: self._wheel(e, canvas))
        for child in widget.winfo_children():
            self._bind_wheel(child, canvas)

    def _render(self):
        self.render_token += 1
        token = self.render_token
        for future in self.cover_futures:
            future.cancel()
        self.cover_futures.clear()
        self.cards.clear()
        self.photos.clear()
        a = self.app
        for kind, (interior, canvas, page_label, label) in self.columns.items():
            for child in interior.winfo_children():
                child.destroy()
            count = self.store.count(self.author_id, kind) if self.author_id else 0
            if self.offsets[kind] >= count:
                self.offsets[kind] = 0
            label.configure(text=("图文 / 图片" if kind == "image" else "视频") + f" ({count})")
            offset = self.offsets[kind]
            works = self.store.works(self.author_id, kind, offset, self.PAGE_SIZE) if count else []
            page_label.configure(text=f"{offset + 1}–{offset + len(works)} / {count}" if count else "暂无作品")
            if not works:
                a._label(interior, "尚未获取此类型作品", 10, a.MUTED).pack(pady=a.s(30))
            for work in works:
                card = tk.Frame(interior, bg="#F7F8F4", padx=a.s(8), pady=a.s(8))
                card.pack(fill="x", padx=a.s(8), pady=(0, a.s(8)))
                card.columnconfigure(1, weight=1)
                cover_label = tk.Label(card, text="封面加载中", width=12, height=5, bg="#E7E9E1")
                cover_label.grid(row=0, column=0, rowspan=4, sticky="nw", padx=(0, a.s(10)))
                variable = tk.BooleanVar(value=work.aweme_id in self.selected)
                check = tk.Checkbutton(
                    card, text=work.title or "无标题", variable=variable,
                    command=lambda w=work, v=variable: self._selection_changed(w, v),
                    bg="#F7F8F4", font=(a.FONT, 10), anchor="w", justify="left",
                    wraplength=a.s(255), activebackground="#F7F8F4",
                    state="disabled" if self.running else "normal",
                )
                check.grid(row=0, column=1, sticky="ew")
                try:
                    published = datetime.fromtimestamp(
                        work.created, tz=timezone(timedelta(hours=8))
                    ).strftime("%Y-%m-%d %H:%M") if work.created else "发布时间未知"
                except (OverflowError, OSError, ValueError):
                    published = "发布时间未知"
                detail = f"{len(work.images)} 张图片" if kind == "image" else f"时长 {work.duration:.0f} 秒"
                a._label(card, published + " · " + detail, 9, a.MUTED).grid(row=1, column=1, sticky="w")
                a._label(card, "ID " + work.aweme_id, 8, a.MUTED).grid(row=2, column=1, sticky="w")
                done = self.store.downloaded(work.aweme_id, Path(self.output_var.get()))
                status = a._label(card, "已下载" if done else "未下载", 9, a.ACCENT)
                status.grid(row=3, column=1, sticky="w")
                self.cards[work.aweme_id] = (cover_label, status, check)
                self._bind_wheel(card, canvas)
                if work.cover:
                    cached = self.cover_cache.get(work.cover)
                    if cached:
                        self._show_cover(token, work.aweme_id, cached)
                    else:
                        future = self.cover_pool.submit(self._load_cover, token, work.aweme_id, work.cover)
                        self.cover_futures.append(future)
                else:
                    cover_label.configure(text="暂无封面")
            self._bind_wheel(canvas, canvas)
            canvas.yview_moveto(0)
        self._update_count()

    def _load_cover(self, token, work_id, url):
        if self.closed or token != self.render_token:
            return
        try:
            request = Request(url, headers={"Referer": "https://www.douyin.com/", "User-Agent": "Mozilla/5.0"})
            with urlopen(request, timeout=12) as response:
                data = response.read(5 * 1024 * 1024 + 1)
            if len(data) > 5 * 1024 * 1024:
                raise ValueError("封面过大")
            with Image.open(io.BytesIO(data)) as image:
                image.thumbnail((112, 100))
                preview = image.convert("RGB")
                output = io.BytesIO()
                preview.save(output, format="PNG")
            self.events.put(("cover", (token, work_id, url, output.getvalue())))
        except Exception:  # noqa: BLE001 - a missing cover must not hide the work
            self.events.put(("cover_error", (token, work_id)))

    def _show_cover(self, token, work_id, data):
        if token != self.render_token or work_id not in self.cards:
            return
        with Image.open(io.BytesIO(data)) as image:
            photo = ImageTk.PhotoImage(image, master=self.root)
        self.photos[work_id] = photo
        self.cards[work_id][0].configure(image=photo, text="", width=112, height=100)

    def download(self):
        if not self._available():
            return
        if not self.selected:
            self.status_var.set("请先勾选作品；两栏全选也会选择其他显示页的作品。")
            return
        if not self.output_var.get().strip():
            self.status_var.set("请选择保存位置。")
            return
        ids = list(self.selected)
        output = Path(self.output_var.get()).expanduser()
        auto, force = self.auto_var.get(), self.force_var.get()
        def run():
            downloader = BatchDownloader(
                self.store, self.source, output, self.stop_event,
                lambda kind, data: self.events.put((kind, data)),
                auto_transcribe=auto, force=force, workers=3,
            )
            self.events.put(("done", downloader.run(ids)))
        self._start_worker(run, f"正在下载 {len(ids)} 个作品…")

    def stop(self):
        if self.running:
            self.stop_event.set()
            self.status_var.set("正在停止；网络请求结束或当前识别片段完成后退出。")
            self.stop_button.configure(state="disabled", text="正在停止…")

    def _poll(self):
        if self.closed:
            return
        for _ in range(100):
            try:
                kind, payload = self.events.get_nowait()
            except queue.Empty:
                break
            if kind == "log":
                self.append_log(payload)
            elif kind == "cover":
                token, work_id, url, data = payload
                if token == self.render_token:
                    self.cover_cache[url] = data
                    self.cover_cache.move_to_end(url)
                    while len(self.cover_cache) > 90:
                        self.cover_cache.popitem(last=False)
                    self._show_cover(token, work_id, data)
            elif kind == "cover_error":
                token, work_id = payload
                if token == self.render_token and work_id in self.cards:
                    self.cards[work_id][0].configure(text="封面暂不可用")
            elif kind == "fetched":
                if self.author_id != payload.author_id:
                    self.selected.clear()
                    self.offsets = {"image": 0, "video": 0}
                self.author_id, self.author_name = payload.author_id, payload.name
                self.has_more = payload.has_more
                self._busy(False)
                self._render()
                self.save_settings()
                text = f"{payload.name} · 已获取 {payload.count} 个作品"
                text += " · 可以继续加载" if payload.has_more else " · 已加载全部可获取作品"
                self.status_var.set(text + (" · " + payload.warning if payload.warning else ""))
                self.append_log(self.status_var.get())
            elif kind == "item":
                work_id = payload.get("id", "")
                raw_status = payload.get("status", "")
                text = self.STATUS.get(raw_status, raw_status)
                percent = payload.get("percent")
                if percent is not None and text not in ("已下载", "已跳过", "失败", "转写中"):
                    text += f" {percent:.0f}%"
                if work_id in self.cards:
                    self.cards[work_id][1].configure(text=text)
                self.status_var.set(f"作品 {work_id} · {text}")
            elif kind == "overall":
                done, total = payload["done"], payload["total"]
                self.progress["value"] = 100 * done / max(total, 1)
            elif kind == "done":
                self._busy(False)
                self._render()
                self.status_var.set(
                    f"{'已停止' if payload.cancelled else '任务结束'} · 下载完成 {payload.completed}"
                    f" · 跳过 {payload.skipped} · 失败 {payload.failed} · 总计 {payload.total}"
                )
                self.append_log(self.status_var.get())
            elif kind == "logged_in":
                self._busy(False)
                self.status_var.set("已打开普通 Edge，登录后点击获取作品；登录状态由 Edge 保存。")
            elif kind == "error":
                self._busy(False)
                self.status_var.set("已停止" if self.stop_event.is_set() else str(payload))
                self.append_log(str(payload))
                # Cached works survive interrupted fetches, without treating a
                # partial result as a complete author archive.
                self._render()
        self.poll_timer = self.root.after(100, self._poll)

    def open_folder(self):
        folder = Path(self.output_var.get()).expanduser()
        if folder.is_dir():
            os.startfile(folder)
        else:
            messagebox.showinfo("文件夹尚未创建", "下载后会自动创建作者文件夹。", parent=self.root)

    def close(self):
        if self.closed:
            return
        self.stop_event.set()
        self.closed = True
        self.save_settings()
        try:
            self.root.after_cancel(self.poll_timer)
        except tk.TclError:
            pass
        self.cover_pool.shutdown(wait=False, cancel_futures=True)

    def _destroyed(self, event):
        if event.widget is self.frame and not self.closed:
            self.stop_event.set()
            self.closed = True
            try:
                self.root.after_cancel(self.poll_timer)
            except tk.TclError:
                pass
            self.cover_pool.shutdown(wait=False, cancel_futures=True)
