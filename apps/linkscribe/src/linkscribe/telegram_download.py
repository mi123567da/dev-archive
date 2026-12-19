"""Telegram media downloads through the user's existing tdl executable."""

from __future__ import annotations

import codecs
import ctypes
import errno
import json
import os
import re
import subprocess
import tempfile
import threading
import uuid
from collections import deque
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path, PureWindowsPath
from urllib.parse import urlsplit

DEFAULT_TDL = Path(r"./bin/tdl.exe")
DEFAULT_PROXY = "http://127.0.0.1:7892"
EXTENSIONS = {
    "image": "jpg,jpeg,png,webp,gif,bmp,heic,avif",
    "video": "mp4,mkv,mov,webm,avi,m4v,flv,ts",
}
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")


class TelegramError(RuntimeError):
    pass


class TelegramCancelled(TelegramError):
    pass


class TelegramBusy(TelegramError):
    """An external tdl command currently owns the account database."""


def normalize_output(value: str | Path) -> Path:
    text = str(value).strip()
    if not text:
        return downloads_folder()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        text = text[1:-1].strip()
    if not text:
        raise TelegramError("保存位置只有引号，请选择文件夹；留空可使用下载文件夹。")
    if any(ord(c) < 32 for c in text):
        raise TelegramError("保存位置不能包含换行或控制字符。")
    output = Path(text).expanduser()
    if not output.is_absolute():
        raise TelegramError("保存位置必须是完整路径，请使用浏览按钮选择文件夹。")
    if os.name == "nt":
        for part in output.parts[1:]:
            if (any(c in part for c in '<>:"|?*') or part.endswith((" ", "."))
                    or PureWindowsPath(part).is_reserved()):
                raise TelegramError("保存位置含 Windows 不允许的字符或保留名称。")
    if output.exists() and not output.is_dir():
        raise TelegramError("保存位置指向一个文件，请选择文件夹。")
    return output


def downloads_folder() -> Path:
    """Ask Windows for Downloads, including redirected user folders."""
    if os.name == "nt":
        class GUID(ctypes.Structure):
            _fields_ = [("a", ctypes.c_ulong), ("b", ctypes.c_ushort),
                        ("c", ctypes.c_ushort), ("d", ctypes.c_ubyte * 8)]

        folder_id = GUID.from_buffer_copy(uuid.UUID(
            "374DE290-123F-4565-9164-39C4925E467B"
        ).bytes_le)
        pointer = ctypes.c_void_p()
        result = ctypes.windll.shell32.SHGetKnownFolderPath(
            ctypes.byref(folder_id), 0, None, ctypes.byref(pointer)
        )
        if result == 0 and pointer.value:
            try:
                return Path(ctypes.wstring_at(pointer))
            finally:
                ctypes.windll.ole32.CoTaskMemFree(pointer)
    return Path.home() / "Downloads"


def normalize_channel(value: str) -> str:
    value = value.strip()
    if not value:
        raise TelegramError("请输入 Telegram 频道。")
    if value.lower().startswith(("t.me/", "telegram.me/", "www.t.me/")):
        value = "https://" + value
    if "://" in value:
        parsed = urlsplit(value)
        if parsed.scheme not in ("http", "https") or parsed.hostname not in (
            "t.me", "www.t.me", "telegram.me", "www.telegram.me"
        ):
            raise TelegramError("频道链接应来自 t.me，或直接填写 @频道名 / 频道 ID。")
        parts = parsed.path.strip("/").split("/")
        if parts[0] == "s":
            parts = parts[1:]
        if parts and parts[0] == "c" and len(parts) >= 2 and parts[1].isdigit():
            return parts[1]
        value = parts[0] if parts else ""
    value = value.lstrip("@")
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*|-?\d+", value):
        raise TelegramError("频道格式无效。请填写公开频道链接、@频道名或已加入的频道 ID。")
    return value


def normalize_tag(value: str) -> str:
    value = value.strip().lstrip("#").strip()
    if not value or any(char.isspace() for char in value):
        raise TelegramError("请输入一个非空 Tag；Tag 内不能有空格或换行。")
    return "#" + value


@dataclass(frozen=True)
class TelegramTask:
    channel: str
    tag: str
    output: Path | str
    media_type: str = "video"
    executable: Path = DEFAULT_TDL
    proxy: str = DEFAULT_PROXY

    def validated(self) -> TelegramTask:
        channel, tag = normalize_channel(self.channel), normalize_tag(self.tag)
        if self.media_type not in EXTENSIONS:
            raise TelegramError("请选择图片或视频。")
        executable = Path(self.executable).expanduser()
        if not executable.is_file():
            raise TelegramError("未找到 tdl.exe，请在高级设置中选择现有的 tdl.exe。")
        proxy = self.proxy.strip()
        if proxy:
            try:
                parsed = urlsplit(proxy)
                valid = parsed.scheme in ("http", "https", "socks5") and parsed.hostname
                _ = parsed.port
            except ValueError:
                valid = False
            if not valid:
                raise TelegramError("代理地址无效，请填写 http://127.0.0.1:7892 等地址。")
        output = normalize_output(self.output)
        return TelegramTask(channel, tag, output, self.media_type, executable, proxy)

    def common_args(self) -> list[str]:
        args = [str(self.executable)]
        if self.proxy:
            args += ["--proxy", self.proxy]
        return args + ["--reconnect-timeout", "30s"]

    def scan_args(self, manifest: Path) -> list[str]:
        # JSON string literals also escape quotes/backslashes in Expr syntax.
        expression = f"Message contains {json.dumps(self.tag, ensure_ascii=False)}"
        expression += " && Media.Size <= 500*1024*1024"
        return self.common_args() + [
            "chat", "export", "-c", self.channel, "-f", expression,
            "--with-content", "-o", str(manifest),
        ]

    def download_args(self, manifest: Path) -> list[str]:
        return self.common_args() + [
            "dl", "-f", str(manifest), "-d", str(self.output),
            "-i", EXTENSIONS[self.media_type], "-t", "6", "-l", "3",
            "--delay", "0s", "--skip-same", "--continue",
        ]


@dataclass(frozen=True)
class TelegramResult:
    output: Path
    matched: int


class TelegramDownloader:
    def __init__(self, log, stage):
        self.log, self.stage = log, stage
        self.cancelled = threading.Event()
        self.process = None
        self.lock_path = Path(os.environ.get("LOCALAPPDATA", tempfile.gettempdir())) / (
            "LinkScribe/tdl-coordination.lock"
        )
        self.retry_delays = (1, 2, 4)

    def cancel(self):
        # Never terminate a download. Stop before the next command once this one exits.
        self.cancelled.set()

    def _check_cancel(self):
        if self.cancelled.is_set():
            raise TelegramCancelled("任务已取消。")

    @contextmanager
    def _slot(self):
        """Coordinate every updated GUI instance without opening the tdl database.

        OS byte locks release on process exit; the stable lock file is never deleted.
        All tdl executables share one slot because their default database is shared.
        """
        self._check_cancel()
        try:
            self.lock_path.parent.mkdir(parents=True, exist_ok=True)
            handle = self.lock_path.open("a+b")
        except OSError as exc:
            raise TelegramError(f"无法创建下载协调锁：{exc}") from exc
        acquired = False
        try:
            handle.seek(0, os.SEEK_END)
            if not handle.tell():
                handle.write(b"0")
                handle.flush()
            announced = False
            while not acquired:
                self._check_cancel()
                handle.seek(0)
                try:
                    if os.name == "nt":
                        import msvcrt
                        msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    else:
                        import fcntl
                        fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                    acquired = True
                except OSError as exc:
                    if exc.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                        raise TelegramError(f"下载协调锁不可用：{exc}") from exc
                    if not announced:
                        self.stage("正在排队：等待其他 TG 批次释放数据库")
                        announced = True
                    self.cancelled.wait(0.1)
            self._check_cancel()
            yield
        finally:
            if acquired:
                handle.seek(0)
                if os.name == "nt":
                    import msvcrt
                    msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
                else:
                    import fcntl
                    fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
            handle.close()

    def _execute_with_retry(self, args, phase):
        for attempt in range(len(self.retry_delays) + 1):
            self._check_cancel()
            try:
                return self._execute(args, phase)
            except TelegramBusy:
                if attempt == len(self.retry_delays):
                    raise
                self.stage("数据库仍被其他 tdl 占用，等待后重试…")
                self.cancelled.wait(self.retry_delays[attempt])
                self._check_cancel()

    def _execute(self, args, phase):
        self._check_cancel()
        tail = deque(maxlen=8)
        try:
            process = subprocess.Popen(
                args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, shell=False,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
        except OSError as exc:
            raise TelegramError(f"无法启动 tdl.exe：{exc}") from exc
        self.process = process
        decoder = codecs.getincrementaldecoder("utf-8")("replace")
        pending = ""

        def emit(line):
            line = ANSI.sub("", line).strip()
            line = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", line)
            if line:
                # Do not show credentials embedded in a proxy URL.
                line = re.sub(r"(https?://|socks5://)[^\s/@]+:[^\s/@]+@", r"\1***@", line)
                tail.append(line[:1000])
                self.log(line[:2000])

        try:
            while chunk := process.stdout.read1(4096):
                pending += decoder.decode(chunk)
                lines = re.split(r"[\r\n]", pending)
                pending = lines.pop()
                for line in lines:
                    emit(line)
                if len(pending) > 2000:
                    emit(pending)
                    pending = ""
            emit(pending + decoder.decode(b"", final=True))
            code = process.wait()
            self._check_cancel()
            if code:
                detail = "\n".join(tail)
                lowered = detail.lower()
                if (any(token in lowered for token in (
                        "database is locked", "database locked", "database is in use",
                        "database is occupied", "数据库被占用", "数据库已被占用"))
                        or ("timeout" in lowered and any(token in lowered for token in (
                            "bolt", "storage", "database")))):
                    raise TelegramBusy(
                        f"{phase}失败：tdl 数据库被占用。请等待其他 tdl 任务结束后重试；"
                        f"不要删除数据库或锁文件。\n{detail}"
                    )
                hint = "请检查代理连接、tdl 登录状态及账号是否能访问该频道。"
                raise TelegramError(f"{phase}失败（退出码 {code}）。{hint}\n{detail}")
        finally:
            if process.poll() is None:
                # Retain the coordination slot until the owned child has exited.
                process.wait()
            process.stdout.close()
            self.process = None

    def run(self, task: TelegramTask, cache: Path | None = None) -> TelegramResult:
        task = task.validated()
        with self._slot():
            return self._run_locked(task, cache)

    def _run_locked(self, task: TelegramTask, cache: Path | None) -> TelegramResult:
        self._check_cancel()
        try:
            task.output.mkdir(parents=True, exist_ok=True)
            # Probe write permission without touching existing media.
            with tempfile.TemporaryFile(dir=task.output):
                pass
        except OSError as exc:
            raise TelegramError(f"无法创建或写入保存目录：{exc}") from exc
        cache = cache or Path(os.environ.get("LOCALAPPDATA", tempfile.gettempdir())) / (
            "LinkScribe/telegram-tasks"
        )
        try:
            cache.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix="task-", dir=cache) as work:
                manifest = Path(work) / "messages.json"
                self.stage("[1/2] 正在扫描频道消息")
                self._execute_with_retry(task.scan_args(manifest), "扫描频道")
                self._check_cancel()
                if not manifest.is_file():
                    raise TelegramError("扫描结束，但消息列表没有生成。")
                try:
                    value = json.loads(manifest.read_text(encoding="utf-8-sig"))
                    messages = value.get("messages") if isinstance(value, dict) else None
                    if not isinstance(messages, list):
                        raise TypeError("缺少 messages 列表")
                except (OSError, ValueError, TypeError) as exc:
                    raise TelegramError(f"消息列表无法读取：{exc}") from exc
                self.log(f"扫描完成：找到 {len(messages)} 条符合 Tag 和大小限制的媒体消息。")
                if not messages:
                    return TelegramResult(task.output, 0)
                # Mirror tdl's filename extension filter, so an empty type is not reported as success.
                allowed = set(EXTENSIONS[task.media_type].split(","))
                messages = [m for m in messages if isinstance(m, dict) and
                            Path(str(m.get("file", ""))).suffix.lower().lstrip(".") in allowed]
                if not messages:
                    self.log("没有找到所选类型的媒体；类型筛选使用文件扩展名。")
                    return TelegramResult(task.output, 0)
                value["messages"] = messages
                manifest.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")
                name = "图片" if task.media_type == "image" else "视频"
                self.stage(f"[2/2] 正在下载{name} · {len(messages)} 条消息")
                self._execute_with_retry(task.download_args(manifest), "下载媒体")
                self._check_cancel()
                return TelegramResult(task.output, len(messages))
        except OSError as exc:
            raise TelegramError(f"任务文件无法读写：{exc}") from exc
