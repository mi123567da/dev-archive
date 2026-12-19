"""Authenticated Bilibili downloads with a local QR-code login."""

from __future__ import annotations

import json
import os
import re
import tempfile
import time
import webbrowser
from collections.abc import Callable
from dataclasses import dataclass
from http.cookiejar import MozillaCookieJar
from pathlib import Path
from typing import Any
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPCookieProcessor, OpenerDirector, Request, build_opener

GENERATE_URL = "https://passport.bilibili.com/x/passport-login/web/qrcode/generate"
POLL_URL = "https://passport.bilibili.com/x/passport-login/web/qrcode/poll"
NAV_URL = "https://api.bilibili.com/x/web-interface/nav"
PAGELIST_URL = "https://api.bilibili.com/x/player/pagelist"
BVID_PATTERN = re.compile(r"\b(BV[0-9A-Za-z]+)\b", re.IGNORECASE)
USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36"
)

Log = Callable[[str], None]
DownloadRunner = Callable[[list[str], Log], tuple[int, list[str]]]
QUALITY_LABELS = {"audio": "仅音频", "360p": "360P", "720p": "720P", "1080p": "1080P"}
QUALITY_HEIGHTS = {"360p": 360, "720p": 720, "1080p": 1080}


class BilibiliDownloadError(RuntimeError):
    """A Bilibili-specific error safe to show in the desktop application."""


@dataclass(frozen=True, slots=True)
class BilibiliPart:
    index: int
    title: str
    url: str
    duration: float


@dataclass(frozen=True, slots=True)
class BilibiliSelection:
    part: BilibiliPart
    quality: str


def is_bilibili_url(url: str) -> bool:
    host = (urlsplit(url).hostname or "").lower()
    return host in {"bilibili.com", "www.bilibili.com", "m.bilibili.com", "b23.tv"}


def _part_number(url: str, fallback: int = 1) -> int:
    match = re.search(r"(?:[?&]p=|_p)(\d+)", url)
    return int(match.group(1)) if match else fallback


def _clean_part_title(title: str, index: int) -> str:
    cleaned = re.sub(rf"^.*?\bp0*{index}\b\s*", "", title, flags=re.IGNORECASE).strip()
    return cleaned or title.strip() or f"第{index}P"


def parse_parts(payload: dict[str, Any], original_url: str) -> tuple[BilibiliPart, ...]:
    entries = payload.get("entries")
    if isinstance(entries, list) and entries:
        parts = []
        for position, entry in enumerate(entries, 1):
            if not isinstance(entry, dict):
                continue
            url = str(entry.get("url") or entry.get("webpage_url") or "")
            index = _part_number(url, position)
            title = _clean_part_title(str(entry.get("title") or ""), index)
            parts.append(BilibiliPart(index, title, url or original_url, float(entry.get("duration") or 0)))
        if parts:
            return tuple(parts)
    index = _part_number(original_url)
    return (
        BilibiliPart(
            index,
            str(payload.get("title") or "B站视频"),
            str(payload.get("webpage_url") or original_url),
            float(payload.get("duration") or 0),
        ),
    )


def parse_pagelist(payload: dict[str, Any], bvid: str) -> tuple[BilibiliPart, ...]:
    rows = payload.get("data")
    if not isinstance(rows, list) or not rows:
        raise BilibiliDownloadError("B站没有返回可用的分P列表。")
    parts = []
    for position, row in enumerate(rows, 1):
        if not isinstance(row, dict):
            continue
        index = int(row.get("page") or position)
        parts.append(
            BilibiliPart(
                index,
                str(row.get("part") or f"第{index}P"),
                f"https://www.bilibili.com/video/{bvid}?p={index}",
                float(row.get("duration") or 0),
            )
        )
    if not parts:
        raise BilibiliDownloadError("B站没有返回可用的分P列表。")
    return tuple(parts)


def cookie_file_path() -> Path:
    root = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "LinkScribe"
    return root / "bilibili.cookies.txt"


def save_cookie_jar(jar: MozillaCookieJar, target: Path) -> None:
    """Atomically save only Bilibili's QR-login cookies in Netscape format."""
    target.parent.mkdir(parents=True, exist_ok=True)
    temporary = target.with_suffix(".tmp")
    jar.save(str(temporary), ignore_discard=True, ignore_expires=True)
    os.chmod(temporary, 0o600)
    temporary.replace(target)


def _request_json(opener: OpenerDirector, url: str) -> dict[str, Any]:
    request = Request(
        url,
        headers={
            "User-Agent": USER_AGENT,
            "Accept": "application/json, text/plain, */*",
            "Referer": "https://www.bilibili.com/",
        },
    )
    with opener.open(request, timeout=20) as response:
        payload = json.load(response)
    if not isinstance(payload, dict):
        raise BilibiliDownloadError("B站返回了无法识别的登录结果。")
    return payload


def _load_cookie_jar(path: Path) -> MozillaCookieJar:
    jar = MozillaCookieJar(str(path))
    if path.is_file():
        try:
            jar.load(ignore_discard=True, ignore_expires=True)
        except (OSError, ValueError):
            pass
    return jar


def _is_logged_in(path: Path) -> bool:
    if not path.is_file() or path.stat().st_size == 0:
        return False
    try:
        jar = _load_cookie_jar(path)
        payload = _request_json(build_opener(HTTPCookieProcessor(jar)), NAV_URL)
        return bool((payload.get("data") or {}).get("isLogin"))
    except (OSError, ValueError, BilibiliDownloadError):
        return False


def _show_qr_code(url: str) -> Path:
    import qrcode

    folder = Path(tempfile.gettempdir()) / "LinkScribe"
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / "bilibili-login.png"
    qrcode.make(url).save(target)
    try:
        os.startfile(target)  # type: ignore[attr-defined]
    except (AttributeError, OSError):
        webbrowser.open(target.as_uri())
    return target


def ensure_bilibili_login(log: Log, *, force: bool = False) -> Path:
    """Return a verified local cookie file, prompting for QR login when needed."""
    target = cookie_file_path()
    if not force and _is_logged_in(target):
        log("正在使用本机保存的 B站登录状态…")
        return target

    jar = MozillaCookieJar()
    opener = build_opener(HTTPCookieProcessor(jar))
    try:
        generated = _request_json(opener, GENERATE_URL)
        data = generated.get("data") or {}
        qr_url = str(data["url"])
        key = str(data["qrcode_key"])
    except (KeyError, OSError, ValueError) as exc:
        raise BilibiliDownloadError("无法生成 B站登录二维码，请检查网络后重试。") from exc

    qr_path = _show_qr_code(qr_url)
    log("已打开 B站登录二维码，请用手机 B站 App 扫码并确认（3分钟内有效）。")
    deadline = time.monotonic() + 180
    confirmed_message_shown = False
    try:
        while time.monotonic() < deadline:
            try:
                status = _request_json(opener, f"{POLL_URL}?{urlencode({'qrcode_key': key})}")
                state = int((status.get("data") or {}).get("code", -1))
            except (OSError, ValueError, BilibiliDownloadError):
                time.sleep(2)
                continue
            if state == 0:
                save_cookie_jar(jar, target)
                if not _is_logged_in(target):
                    raise BilibiliDownloadError("B站扫码已确认，但登录状态校验失败，请重试。")
                log("B站登录成功；后续下载会自动复用该登录状态。")
                return target
            if state == 86038:
                raise BilibiliDownloadError("B站登录二维码已过期，请重新开始任务。")
            if state == 86090 and not confirmed_message_shown:
                log("二维码已扫描，请在手机 B站 App 中点击确认。")
                confirmed_message_shown = True
            time.sleep(2)
    finally:
        try:
            qr_path.unlink(missing_ok=True)
        except OSError:
            pass
    raise BilibiliDownloadError("等待 B站扫码登录超时，请重新开始任务。")


def build_download_command(
    executable: str, url: str, job_folder: Path, cookie_file: Path
) -> list[str]:
    return [
        executable,
        "--ignore-config",
        "--cookies",
        str(cookie_file),
        "--no-playlist",
        "--newline",
        "--windows-filenames",
        "--merge-output-format",
        "mp4",
        "--format",
        "bv*+ba/b",
        "--write-info-json",
        "--output",
        str(job_folder / "视频.%(ext)s"),
        url,
    ]


def probe_bilibili_parts(url: str, log: Log, *, executable: str) -> tuple[BilibiliPart, ...]:
    cookie_file = ensure_bilibili_login(log)
    log("正在读取 B站分P列表…")
    del executable  # Kept in the signature so the caller can share one dependency boundary.
    jar = _load_cookie_jar(cookie_file)
    opener = build_opener(HTTPCookieProcessor(jar))
    try:
        resolved_url = url
        if (urlsplit(url).hostname or "").lower() == "b23.tv":
            request = Request(url, headers={"User-Agent": USER_AGENT})
            with opener.open(request, timeout=20) as response:
                resolved_url = response.geturl()
        match = BVID_PATTERN.search(resolved_url)
        if not match:
            raise BilibiliDownloadError("没有从链接中识别到 B站 BV 号。")
        bvid = match.group(1)
        payload = _request_json(opener, f"{PAGELIST_URL}?{urlencode({'bvid': bvid})}")
        parts = parse_pagelist(payload, bvid)
    except OSError as exc:
        raise BilibiliDownloadError("读取 B站分P列表失败，请检查网络后重试。") from exc
    log(f"已找到 {len(parts)} 个分P。")
    return parts


def _safe_filename(text: str) -> str:
    value = re.sub(r'[<>:"/\\|?*\x00-\x1f]', " ", text)
    return re.sub(r"\s+", " ", value).strip(" .")[:55].rstrip(" .") or "视频"


def build_part_download_command(
    executable: str,
    part: BilibiliPart,
    quality: str,
    job_folder: Path,
    cookie_file: Path,
) -> list[str]:
    if quality not in QUALITY_LABELS:
        raise ValueError(f"Unsupported quality: {quality}")
    label = QUALITY_LABELS[quality]
    output = job_folder / f"P{part.index:02d}_{_safe_filename(part.title)}_{label}.%(ext)s"
    command = [
        executable,
        "--ignore-config",
        "--cookies",
        str(cookie_file),
        "--no-playlist",
        "--newline",
        "--windows-filenames",
        "--write-info-json",
        "--output",
        str(output),
    ]
    if quality == "audio":
        command.extend(
            ["--format", "ba/bestaudio", "--extract-audio", "--audio-format", "m4a"]
        )
    else:
        height = QUALITY_HEIGHTS[quality]
        command.extend(
            [
                "--format",
                f"bv*[height<={height}]+ba/b[height<={height}]",
                "--merge-output-format",
                "mp4",
            ]
        )
    command.append(part.url)
    return command


def download_bilibili_part(
    selection: BilibiliSelection,
    job_folder: Path,
    log: Log,
    *,
    executable: str,
    runner: DownloadRunner,
) -> Path:
    cookie_file = ensure_bilibili_login(log)
    part, quality = selection.part, selection.quality
    label = QUALITY_LABELS[quality]
    log(f"正在下载 P{part.index} · {label} · {part.title}")
    before = {path.resolve() for path in job_folder.iterdir() if path.is_file()}
    command = build_part_download_command(executable, part, quality, job_folder, cookie_file)
    return_code, tail = runner(command, log)
    details = "\n".join(tail)
    with (job_folder / "download.log").open("a", encoding="utf-8") as stream:
        stream.write(f"P{part.index} {quality}; exit={return_code}\n{details}\n\n")
    if return_code:
        raise BilibiliDownloadError(f"P{part.index} 下载失败。\n{details}")
    candidates = [
        path
        for path in job_folder.iterdir()
        if path.is_file()
        and path.resolve() not in before
        and path.suffix.lower() not in {".json", ".part", ".ytdl", ".log"}
    ]
    if not candidates:
        raise BilibiliDownloadError(f"P{part.index} 下载结束，但没有找到媒体文件。")
    result = max(candidates, key=lambda path: path.stat().st_size)

    import av

    with av.open(str(result)) as container:
        if not container.streams.audio:
            raise BilibiliDownloadError(f"P{part.index} 文件缺少音轨。")
        if quality != "audio" and not container.streams.video:
            raise BilibiliDownloadError(f"P{part.index} 文件缺少画面。")
    log(f"P{part.index} 下载并校验完成。")
    return result


def _write_video_info(job_folder: Path) -> None:
    info_files = list(job_folder.glob("视频*.info.json"))
    if not info_files:
        return
    try:
        source = json.loads(info_files[0].read_text(encoding="utf-8"))
        summary = {
            "id": source.get("id"),
            "title": source.get("title") or source.get("fulltitle") or "B站视频",
            "duration": source.get("duration"),
            "source": source.get("webpage_url"),
            "platform": "bilibili",
        }
        (job_folder / "video-info.json").write_text(
            json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    except (OSError, ValueError, AttributeError):
        return


def download_bilibili_video(
    url: str,
    job_folder: Path,
    log: Log,
    *,
    executable: str,
    runner: DownloadRunner,
) -> Path:
    cookie_file = ensure_bilibili_login(log)
    diagnostic = job_folder / "download.log"
    log("正在下载 B站视频的最佳可用清晰度…")
    command = build_download_command(executable, url, job_folder, cookie_file)
    return_code, tail = runner(command, log)
    details = "\n".join(tail)
    diagnostic.write_text(f"Bilibili download; exit={return_code}\n{details}\n", encoding="utf-8")
    if return_code:
        raise BilibiliDownloadError(f"B站视频下载失败。\n{details}\n下载日志：{diagnostic}")

    videos = [
        path
        for path in job_folder.glob("视频.*")
        if path.suffix.lower() not in {".part", ".ytdl", ".json"} and path.is_file()
    ]
    if not videos:
        raise BilibiliDownloadError("下载器已结束，但没有找到 B站视频文件。")
    video = max(videos, key=lambda path: path.stat().st_size)
    _write_video_info(job_folder)

    import av

    try:
        with av.open(str(video)) as container:
            if not container.streams.video or not container.streams.audio:
                raise BilibiliDownloadError("下载文件缺少画面或音轨，未进入转写。")
            duration = (container.duration or 0) / 1_000_000
    except (OSError, ValueError) as exc:
        raise BilibiliDownloadError("B站视频下载完成，但文件校验失败。") from exc
    log(f"B站视频下载完成，已检查画面、音轨与时长（{duration:.0f} 秒）")
    return video
