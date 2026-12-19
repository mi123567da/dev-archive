"""Browser-backed author listing and media downloads for Douyin.

The site signs its own requests in Chromium. This module observes those requests
and keeps only normalized work records in SQLite; it never stores page payloads.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sqlite3
import threading
import time
import urllib.error
import urllib.request
from collections.abc import Callable, Iterable
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from contextlib import closing
from dataclasses import asdict, dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import unquote, urlsplit

from PIL import Image
from playwright.sync_api import Error as PlaywrightError
from playwright.sync_api import TimeoutError as PlaywrightTimeoutError
from playwright.sync_api import sync_playwright

from linkscribe.browser_download import is_douyin_url

Log = Callable[[str], None]
Event = Callable[[str, object], None]
_BROWSER_LOCK = threading.RLock()
_MAX_WORKERS = 3
_MAX_PAGES = 200
_USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
)


@dataclass(frozen=True, slots=True)
class Work:
    aweme_id: str
    author_id: str
    author_name: str
    title: str
    created: int
    kind: str
    cover: str
    images: tuple[tuple[str, ...], ...]
    urls: tuple[str, ...]
    duration: float
    author_handle: str = ""


@dataclass(frozen=True, slots=True)
class FetchResult:
    author_id: str
    name: str
    count: int
    has_more: bool
    cursor: str
    warning: str = ""


@dataclass(frozen=True, slots=True)
class BatchSummary:
    total: int
    completed: int
    skipped: int
    failed: int
    cancelled: int


def _check_stop(stop: threading.Event) -> None:
    if stop.is_set():
        raise InterruptedError("任务已停止。")


def _text(value: object, max_length: int = 2000) -> str:
    return str(value or "").replace("\x00", "").strip()[:max_length]


def _safe_urls(values: object) -> tuple[str, ...]:
    if isinstance(values, dict):
        values = values.get("url_list") or values.get("src") or []
    if isinstance(values, str):
        values = [values]
    if not isinstance(values, (list, tuple)):
        return ()
    result = []
    for value in values:
        if isinstance(value, dict):
            value = value.get("src") or value.get("url")
        if isinstance(value, str) and urlsplit(value).scheme == "https" and value not in result:
            result.append(value)
    return tuple(result)


def _first_urls(*values: object) -> tuple[str, ...]:
    for value in values:
        urls = _safe_urls(value)
        if urls:
            return urls
    return ()


def _work_from_aweme(aweme: object, fallback_author: dict | None = None) -> Work | None:
    if not isinstance(aweme, dict):
        return None
    aweme_id = _text(aweme.get("aweme_id"), 80)
    if not aweme_id or not aweme_id.isdigit():
        return None
    author = aweme.get("author") if isinstance(aweme.get("author"), dict) else {}
    if not author:
        author = fallback_author or {}
    author_id = _text(author.get("sec_uid"), 300)
    author_name = _text(author.get("nickname") or author.get("unique_id"), 160)
    if not author_id or not author_name:
        return None
    desc = _text(aweme.get("desc"), 2000)
    image_rows: list[tuple[str, ...]] = []
    for item in aweme.get("images") or []:
        if not isinstance(item, dict):
            return None
        urls = _first_urls(item.get("url_list"), item.get("download_url_list"), item.get("display_image"))
        if not urls:
            # Missing detail must never turn a partial album into a complete one.
            return None
        image_rows.append(urls)
    if aweme.get("aweme_type") == 68 and not image_rows:
        return None
    video = aweme.get("video") if isinstance(aweme.get("video"), dict) else {}
    cover = _first_urls(video.get("cover"), video.get("origin_cover"), video.get("dynamic_cover"))
    if not cover and image_rows:
        cover = image_rows[0]
    ranked = []
    for rate in video.get("bit_rate") or []:
        if not isinstance(rate, dict):
            continue
        play = rate.get("play_addr")
        urls = _safe_urls(play)
        if urls:
            try:
                bitrate = int(rate.get("bit_rate", 0))
            except (TypeError, ValueError):
                bitrate = 0
            ranked.append((bitrate, urls))
    ranked.sort(key=lambda pair: pair[0], reverse=True)
    video_urls = ranked[0][1] if ranked else _first_urls(
        video.get("play_addr_h264"), video.get("play_addr"), video.get("play_addr_265")
    )
    kind = "image" if image_rows and (not video_urls or aweme.get("aweme_type") == 68) else "video"
    if kind == "image" and not image_rows:
        return None
    if kind == "video" and not video_urls:
        return None
    try:
        created = int(aweme.get("create_time", 0))
        duration = float(video.get("duration", 0) or 0) / 1000
    except (TypeError, ValueError):
        created, duration = 0, 0.0
    return Work(
        aweme_id=aweme_id,
        author_id=author_id,
        author_name=author_name,
        title=desc or "无标题",
        created=max(0, created),
        kind=kind,
        cover=cover[0] if cover else "",
        images=tuple(image_rows),
        urls=video_urls,
        duration=max(0.0, duration),
        author_handle=_text(author.get("unique_id"), 80),
    )


def _camel_to_aweme(value: dict) -> dict:
    """Translate the small set of SSR/RSC camelCase fields into API field names."""
    aliases = {
        "awemeId": "aweme_id", "createTime": "create_time", "secUid": "sec_uid",
        "uniqueId": "unique_id", "bitRate": "bit_rate", "playAddr": "play_addr",
        "urlList": "url_list", "downloadUrlList": "download_url_list",
        "displayImage": "display_image", "originCover": "origin_cover",
        "dynamicCover": "dynamic_cover", "playAddrH264": "play_addr_h264",
        "bitRateList": "bit_rate", "awemeType": "aweme_type", "authorInfo": "author",
        "originCoverUrlList": "origin_cover_url_list", "playAddrH265": "play_addr_265",
    }
    result = {aliases.get(key, key): item for key, item in value.items()}
    author = result.get("author")
    if isinstance(author, dict):
        result["author"] = {aliases.get(key, key): item for key, item in author.items()}
    video = result.get("video")
    if isinstance(video, dict):
        result["video"] = {aliases.get(key, key): item for key, item in video.items()}
        play = result["video"].get("play_addr")
        if isinstance(play, list):
            result["video"]["play_addr"] = {"url_list": _safe_urls(play)}
        for rate in result["video"].get("bit_rate", []) or []:
            if isinstance(rate, dict):
                for key in list(rate):
                    if key in aliases:
                        rate[aliases[key]] = rate.pop(key)
                if isinstance(rate.get("play_addr"), dict):
                    rate["play_addr"] = {aliases.get(k, k): v for k, v in rate["play_addr"].items()}
    images = result.get("images")
    if isinstance(images, list):
        result["images"] = [
            {aliases.get(key, key): item for key, item in image.items()} if isinstance(image, dict) else image
            for image in images
        ]
    return result


def _ssr_works(page, expected_id: str | None = None) -> tuple[list[Work], dict | None]:
    """Read bounded SSR hydration fragments, avoiding API signature recreation."""
    try:
        fragments = page.evaluate("""() => {
          const values = [];
          let bytes = 0;
          const add = text => {
            if (typeof text === 'string' && text.length <= 1000000 && bytes + text.length <= 6000000) {
              values.push(text); bytes += text.length;
            }
          };
          const render = document.querySelector('#RENDER_DATA');
          if (render?.textContent) add(render.textContent);
          try {
            for (const row of (window.__pace_f || []).slice(0, 300)) {
              const text = JSON.stringify(row);
              add(text);
            }
          } catch {}
          for (const script of Array.from(document.scripts).slice(0, 300)) {
            const text = script.textContent || '';
            if (text.includes('aweme:') || text.includes('aweme_id') || text.includes('awemeId')) add(text);
          }
          return values;
        }""")
    except PlaywrightError:
        return [], None
    works: dict[str, Work] = {}
    author_info = None
    nodes = 0

    def visit(node, depth=0):
        nonlocal nodes, author_info
        if depth > 30 or nodes > 30_000:
            return
        nodes += 1
        if isinstance(node, dict):
            wrapped = node.get("aweme_detail") or node.get("detail")
            if isinstance(wrapped, dict):
                node = wrapped
            normalized = _camel_to_aweme(node)
            if normalized.get("aweme_id") and isinstance(normalized.get("author"), dict):
                candidate = _work_from_aweme(normalized)
                if candidate and (expected_id is None or candidate.aweme_id == expected_id):
                    works[candidate.aweme_id] = candidate
                    author_info = {"sec_uid": candidate.author_id, "nickname": candidate.author_name}
            elif expected_id is None and isinstance(normalized.get("author"), dict):
                normalized_author = normalized["author"]
                sec_uid = _text(normalized_author.get("sec_uid"), 300)
                name = _text(normalized_author.get("nickname") or normalized_author.get("unique_id"), 160)
                if sec_uid and name:
                    author_info = {"sec_uid": sec_uid, "nickname": name}
            for item in node.values():
                if isinstance(item, (dict, list, str)):
                    visit(item, depth + 1)
        elif isinstance(node, list):
            for item in node[:5000]:
                if isinstance(item, (dict, list, str)):
                    visit(item, depth + 1)
        elif isinstance(node, str) and len(node) <= 1_000_000 and ("awemeId" in node or "aweme_id" in node):
            # React server-component chunks are strings inside __pace_f rows.
            # Their escaped JSON cannot be recovered by scanning the outer JSON.
            for line in node.splitlines():
                matched = re.match(r"^[0-9a-z]+:([\[{].*)$", line)
                if not matched:
                    continue
                try:
                    visit(json.loads(matched.group(1)), depth + 1)
                except (ValueError, TypeError):
                    continue

    for fragment in fragments or []:
        if not isinstance(fragment, str):
            continue
        candidates = [fragment]
        decoded = unquote(fragment)
        if decoded != fragment:
            candidates.append(decoded)
        for raw in candidates:
            try:
                visit(json.loads(raw))
                continue
            except (ValueError, TypeError):
                pass
            # RSC chunks may prefix valid JSON with a stream marker; recover embedded objects only.
            for match in re.finditer(r'\{"(?:aweme_id|awemeId|aweme|detail)"\s*:', raw):
                start = match.start()
                depth, quoted, escaped = 0, False, False
                for end in range(start, min(len(raw), start + 100_000)):
                    char = raw[end]
                    if quoted:
                        if escaped: escaped = False
                        elif char == "\\": escaped = True
                        elif char == '"': quoted = False
                    elif char == '"': quoted = True
                    elif char == "{": depth += 1
                    elif char == "}":
                        depth -= 1
                        if depth == 0:
                            try: visit(json.loads(raw[start:end + 1]))
                            except (ValueError, TypeError): pass
                            break
    return list(works.values()), author_info


def _wait_ssr_works(page, expected_id, stop, timeout=8, responses=None):
    """RSC hydration may arrive after domcontentloaded, especially on long pages."""
    deadline = time.monotonic() + timeout
    while True:
        _check_stop(stop)
        if responses is not None:
            for response in _drain(responses):
                try:
                    detail = response.json().get("aweme_detail")
                    candidate = _work_from_aweme(detail)
                    if candidate and (expected_id is None or candidate.aweme_id == expected_id):
                        return [candidate], {"sec_uid": candidate.author_id, "nickname": candidate.author_name}
                except (PlaywrightError, ValueError, TypeError, AttributeError):
                    continue
        works, info = _ssr_works(page, expected_id)
        if works or time.monotonic() >= deadline:
            return works, info
        page.wait_for_timeout(250)


class AuthorStore:
    """Small SQLite cache. Every operation owns and closes its connection."""

    def __init__(self, db_path: Path):
        self.db_path = Path(db_path)
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        with closing(self._connect()) as db, db:
            db.execute(
                "CREATE TABLE IF NOT EXISTS works ("
                "aweme_id TEXT PRIMARY KEY, author_id TEXT NOT NULL, author_name TEXT NOT NULL, "
                "kind TEXT NOT NULL, created INTEGER NOT NULL, record TEXT NOT NULL)"
            )
            db.execute("CREATE INDEX IF NOT EXISTS works_author_kind ON works(author_id,kind,created DESC)")
            db.execute(
                "CREATE TABLE IF NOT EXISTS authors (author_id TEXT PRIMARY KEY, name TEXT NOT NULL, "
                "cursor TEXT NOT NULL DEFAULT '', has_more INTEGER NOT NULL DEFAULT 0)"
            )
            db.execute(
                "CREATE TABLE IF NOT EXISTS media_downloads (aweme_id TEXT NOT NULL, output_root TEXT NOT NULL, "
                "files TEXT NOT NULL, verified INTEGER NOT NULL, PRIMARY KEY(aweme_id,output_root))"
            )
            db.execute(
                "CREATE TABLE IF NOT EXISTS transcripts (aweme_id TEXT NOT NULL, output_root TEXT NOT NULL, "
                "txt_path TEXT NOT NULL, srt_path TEXT NOT NULL, PRIMARY KEY(aweme_id,output_root))"
            )

    def _connect(self) -> sqlite3.Connection:
        db = sqlite3.connect(self.db_path, timeout=20)
        db.row_factory = sqlite3.Row
        return db

    def upsert(self, works: Iterable[Work]) -> None:
        rows = []
        authors = {}
        for work in works:
            authors[work.author_id] = work.author_name
            record = asdict(work)
            record["images"] = [list(urls) for urls in work.images]
            record["urls"] = list(work.urls)
            rows.append((work.aweme_id, work.author_id, work.author_name, work.kind, work.created,
                         json.dumps(record, ensure_ascii=False, separators=(",", ":"))))
        if not rows:
            return
        with closing(self._connect()) as db, db:
            db.executemany(
                "INSERT INTO works VALUES(?,?,?,?,?,?) ON CONFLICT(aweme_id) DO UPDATE SET "
                "author_id=excluded.author_id,author_name=excluded.author_name,kind=excluded.kind,"
                "created=excluded.created,record=excluded.record", rows,
            )
            db.executemany(
                "INSERT INTO authors(author_id,name) VALUES(?,?) ON CONFLICT(author_id) "
                "DO UPDATE SET name=excluded.name", authors.items(),
            )

    def set_page(self, author_id: str, name: str, cursor: str, has_more: bool) -> None:
        with closing(self._connect()) as db, db:
            db.execute(
                "INSERT INTO authors(author_id,name,cursor,has_more) VALUES(?,?,?,?) "
                "ON CONFLICT(author_id) DO UPDATE SET name=excluded.name,cursor=excluded.cursor,"
                "has_more=excluded.has_more", (author_id, name, cursor[:300], int(has_more)),
            )

    def works(self, author_id: str, kind: str, offset: int = 0, limit: int = 40) -> list[Work]:
        if kind not in {"all", "image", "video"}:
            raise ValueError("kind must be all, image, or video")
        where = "author_id=?" if kind == "all" else "author_id=? AND kind=?"
        args: tuple = (author_id,) if kind == "all" else (author_id, kind)
        with closing(self._connect()) as db, db:
            rows = db.execute(
                f"SELECT record FROM works WHERE {where} ORDER BY created DESC,aweme_id DESC LIMIT ? OFFSET ?",
                (*args, max(0, min(int(limit), 500)), max(0, int(offset))),
            ).fetchall()
        return [_from_record(row[0]) for row in rows]

    def count(self, author_id: str, kind: str) -> int:
        where = "author_id=?" if kind == "all" else "author_id=? AND kind=?"
        args = (author_id,) if kind == "all" else (author_id, kind)
        with closing(self._connect()) as db, db:
            return int(db.execute(f"SELECT count(*) FROM works WHERE {where}", args).fetchone()[0])

    def ids(self, author_id: str, kind: str) -> list[str]:
        where = "author_id=?" if kind == "all" else "author_id=? AND kind=?"
        args = (author_id,) if kind == "all" else (author_id, kind)
        with closing(self._connect()) as db, db:
            return [row[0] for row in db.execute(
                f"SELECT aweme_id FROM works WHERE {where} ORDER BY created DESC,aweme_id DESC", args
            )]

    def get(self, aweme_id: str) -> Work | None:
        with closing(self._connect()) as db:
            row = db.execute("SELECT record FROM works WHERE aweme_id=?", (str(aweme_id),)).fetchone()
        return _from_record(row[0]) if row else None

    def downloaded(self, aweme_id: str, output_root: Path) -> bool:
        return bool(self.downloaded_files(aweme_id, output_root))

    def downloaded_files(self, aweme_id: str, output_root: Path) -> tuple[Path, ...]:
        """Return verified existing files, independent of later title/name changes."""
        work = self.get(aweme_id)
        if not work:
            return ()
        root = Path(output_root).expanduser().resolve()
        with closing(self._connect()) as db:
            row = db.execute(
                "SELECT files,verified FROM media_downloads WHERE aweme_id=? AND output_root=?",
                (str(aweme_id), str(root)),
            ).fetchone()
        if not row or not row["verified"]:
            return ()
        try:
            files = json.loads(row["files"])
            expected = len(work.images) if work.kind == "image" else 1
            if len(files) != expected or expected == 0:
                return ()
            resolved_files = []
            for relative, size in files:
                path = (root / relative).resolve()
                if not path.is_relative_to(root) or not path.is_file() or path.stat().st_size != size:
                    return ()
                resolved_files.append(path)
            return tuple(resolved_files)
        except (OSError, TypeError, ValueError, json.JSONDecodeError):
            return ()

    def record_download(self, aweme_id: str, output_root: Path, files: Iterable[Path]) -> None:
        root = Path(output_root).expanduser().resolve()
        records = []
        for path in files:
            resolved = Path(path).resolve()
            if not resolved.is_relative_to(root) or not resolved.is_file() or not resolved.stat().st_size:
                raise ValueError("下载文件不完整或位于输出目录外。")
            records.append([str(resolved.relative_to(root)), int(resolved.stat().st_size)])
        with closing(self._connect()) as db, db:
            db.execute(
                "INSERT INTO media_downloads(aweme_id,output_root,files,verified) VALUES(?,?,?,1) "
                "ON CONFLICT(aweme_id,output_root) DO UPDATE SET files=excluded.files,verified=1",
                (str(aweme_id), str(root), json.dumps(records, separators=(",", ":"))),
            )

    def transcribed(self, aweme_id: str, output_root: Path) -> bool:
        root = Path(output_root).expanduser().resolve()
        with closing(self._connect()) as db:
            row = db.execute(
                "SELECT txt_path,srt_path FROM transcripts WHERE aweme_id=? AND output_root=?",
                (str(aweme_id), str(root)),
            ).fetchone()
        return bool(row and all(Path(path).is_file() and Path(path).stat().st_size for path in row))

    def record_transcript(self, aweme_id: str, output_root: Path, txt: Path, srt: Path) -> None:
        root = Path(output_root).expanduser().resolve()
        if not all(path.is_file() and path.stat().st_size for path in (txt, srt)):
            raise ValueError("文字稿或字幕文件未完整生成。")
        with closing(self._connect()) as db, db:
            db.execute(
                "INSERT INTO transcripts VALUES(?,?,?,?) ON CONFLICT(aweme_id,output_root) "
                "DO UPDATE SET txt_path=excluded.txt_path,srt_path=excluded.srt_path",
                (str(aweme_id), str(root), str(Path(txt).resolve()), str(Path(srt).resolve())),
            )


def _from_record(raw: str) -> Work:
    row = json.loads(raw)
    row["images"] = tuple(tuple(urls) for urls in row.get("images", []))
    row["urls"] = tuple(row.get("urls", []))
    row.setdefault("author_handle", "")
    return Work(**row)


def _safe_name(value: str, fallback: str, max_length: int = 70) -> str:
    value = re.sub(r'[<>:"/\\|?*\x00-\x1f]', " ", value)
    value = re.sub(r"\s+", " ", value).strip(" .")[:max_length].rstrip(" .")
    if not value or value.upper() in {"CON", "PRN", "AUX", "NUL", *(f"COM{i}" for i in range(1, 10)), *(f"LPT{i}" for i in range(1, 10))}:
        return fallback
    return value


def _date_title_id(work: Work) -> str:
    try:
        date = datetime.fromtimestamp(work.created, timezone(timedelta(hours=8))).strftime("%Y%m%d")
    except (OSError, OverflowError, ValueError):
        date = "未知日期"
    return f"{date}_{_safe_name(work.title, '无标题', 50)}_{work.aweme_id}"


def _work_folder(root: Path, work: Work) -> Path:
    # SSR can omit the public handle while API responses include it. The same
    # author must keep one directory when switching between these two sources.
    handle = hashlib.blake2s(work.author_id.encode(), digest_size=4).hexdigest()
    author = f"{_safe_name(work.author_name, '抖音用户')}_{_safe_name(handle, 'unknown', 40)}"
    folder = root.expanduser().resolve() / author
    if not folder.is_relative_to(root.expanduser().resolve()):
        raise ValueError("unsafe output path")
    return folder


def _valid_image(path: Path) -> bool:
    try:
        if not path.is_file() or not path.stat().st_size:
            return False
        with Image.open(path) as image:
            image.verify()
        return True
    except (OSError, ValueError, Image.DecompressionBombError):
        return False


def _valid_video(path: Path, expected_duration: float = 0.0) -> bool:
    try:
        if not path.is_file() or not path.stat().st_size:
            return False
        import av

        with av.open(str(path)) as container:
            if not container.streams.video:
                return False
            duration = (container.duration or 0) / 1_000_000
            return not expected_duration or not duration or abs(duration - expected_duration) <= 5
    except Exception:  # noqa: BLE001 - PyAV exposes several backend-specific decode failures.
        return False


def fetch_cover(url: str, timeout: float = 15) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": _USER_AGENT, "Referer": "https://www.douyin.com/"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read(5_000_001)[:5_000_000]


class BrowserAuthorSource:
    def __init__(self, state_dir: Path):
        self.state_dir = Path(state_dir).expanduser().resolve()
        self.state_dir.mkdir(parents=True, exist_ok=True)
        self.profile = self.state_dir / "douyin-chromium"

    def _context(self, playwright, headless: bool):
        options = {
            "user_data_dir": str(self.profile), "headless": headless, "locale": "zh-CN",
            "viewport": {"width": 1280, "height": 900}, "accept_downloads": False,
        }
        try:
            return playwright.chromium.launch_persistent_context(channel="msedge", **options)
        except PlaywrightError:
            return playwright.chromium.launch_persistent_context(**options)

    def login(self, stop: threading.Event, log: Log) -> None:
        """Open a visible Douyin login page; credentials stay in the browser UI."""
        _check_stop(stop)
        if os.name == "nt":
            from linkscribe.native_author import open_login
            with _BROWSER_LOCK:
                open_login(stop, log)
            return
        log("正在打开抖音登录页面；请在浏览器中自行完成登录。")
        with _BROWSER_LOCK, sync_playwright() as playwright:
            context = self._context(playwright, False)
            page = context.pages[0] if context.pages else context.new_page()
            page.goto("https://www.douyin.com/", wait_until="domcontentloaded", timeout=45000)
            log("浏览器已打开。请完成登录后关闭浏览器窗口；登录状态会保存在本机配置中。")
            while not stop.is_set():
                try:
                    page.wait_for_timeout(250)
                    if page.is_closed():
                        break
                except PlaywrightError:
                    break
            context.close()

    def fetch(self, url_or_share: str, limit: int | None, store: AuthorStore,
              stop: threading.Event, log: Log) -> FetchResult:
        url = _extract_url(url_or_share)
        if not is_douyin_url(url):
            raise ValueError("请提供抖音作品或用户主页链接。")
        _check_stop(stop)
        if os.name == "nt":
            return self._fetch_native(url, limit, store, stop, log)
        log("正在由浏览器读取抖音作者作品…")
        with _BROWSER_LOCK, sync_playwright() as playwright:
            context = self._context(playwright, False)
            try:
                page = context.pages[0] if context.pages else context.new_page()
                post_responses = []
                detail_responses = []

                def collect(response):
                    if urlsplit(response.url).path.rstrip("/") == "/aweme/v1/web/aweme/post":
                        post_responses.append(response)
                    elif "/aweme/v1/web/aweme/detail/" in response.url:
                        detail_responses.append(response)

                page.on("response", collect)
                page.goto(url, wait_until="domcontentloaded", timeout=45000)
                requested_work = re.search(r"/(?:note|video)/(\d+)", url)
                expected_work_id = requested_work.group(1) if requested_work else None
                ssr_works, author = _ssr_works(page, expected_work_id)
                direct_profile_id = _sec_uid_from_url(url)
                if direct_profile_id:
                    matching = [item for item in ssr_works if item.author_id == direct_profile_id]
                    ssr_works = matching
                    author = {
                        "sec_uid": direct_profile_id,
                        "nickname": matching[0].author_name if matching else _text(page.title(), 160) or "抖音用户",
                    }
                works_seen: dict[str, Work] = {}
                works_seen.update({work.aweme_id: work for work in ssr_works})
                if author:
                    store.upsert(ssr_works)
                cursor, has_more, warning = "", True, ""
                pages = 0
                # A shared-link page often supplies the author sec_uid through its detail response.
                deadline = time.monotonic() + 25
                while time.monotonic() < deadline and not author and not stop.is_set():
                    for response in _drain(detail_responses):
                        try:
                            detail = response.json().get("aweme_detail")
                        except (PlaywrightError, ValueError, TypeError, AttributeError):
                            continue
                        if isinstance(detail, dict):
                            candidate = _work_from_aweme(detail)
                            if candidate:
                                author = {"sec_uid": candidate.author_id, "nickname": candidate.author_name}
                                works_seen[candidate.aweme_id] = candidate
                    if author:
                        break
                    page.wait_for_timeout(250)
                target = _profile_url(author["sec_uid"]) if author else _profile_url_from_page(page.url)
                if target and target != page.url:
                    page.goto(target, wait_until="domcontentloaded", timeout=45000)
                    ssr_works, _ = _ssr_works(page)
                    ssr_works = [item for item in ssr_works if item.author_id == author["sec_uid"]]
                    works_seen.update({work.aweme_id: work for work in ssr_works})
                    if author:
                        store.upsert(work for work in ssr_works if work.author_id == author["sec_uid"])
                if not target:
                    target = page.url
                total_limit = max(1, int(limit)) if limit is not None else None
                no_progress_rounds = 0
                bad_responses = 0
                while pages < _MAX_PAGES and not stop.is_set():
                    _check_stop(stop)
                    progressed = False
                    batch = _drain(post_responses)
                    if batch:
                        progressed = True
                    for response in batch:
                        try:
                            payload = response.json()
                        except (PlaywrightError, ValueError, TypeError, AttributeError):
                            bad_responses += 1
                            continue
                        if not isinstance(payload, dict):
                            continue
                        for raw_work in payload.get("aweme_list") or []:
                            work = _work_from_aweme(raw_work, author)
                            if not work:
                                continue
                            if author and work.author_id != author["sec_uid"]:
                                continue
                            author = author or {"sec_uid": work.author_id, "nickname": work.author_name}
                            works_seen[work.aweme_id] = work
                        cursor = str(payload.get("max_cursor", cursor))[:300]
                        has_more = bool(payload.get("has_more", 0))
                        pages += 1
                        no_progress_rounds = 0
                    if author:
                        current = list(works_seen.values())
                        store.upsert(current)
                        store.set_page(author["sec_uid"], author.get("nickname", "抖音用户"), cursor, has_more)
                        if total_limit is not None and len(works_seen) >= total_limit:
                            break
                    if not has_more:
                        break
                    before = len(works_seen)
                    if not batch:
                        no_progress_rounds += 1
                    page.evaluate("window.scrollTo(0, document.body.scrollHeight)")
                    page.wait_for_timeout(900)
                    if not progressed and len(works_seen) == before:
                        page.wait_for_timeout(1000)
                        if not post_responses:
                            # The page may require one visible gesture for its signed list request.
                            page.mouse.wheel(0, 1600)
                    if no_progress_rounds >= 4:
                        warning = ("抖音作品列表接口返回空数据；分享作品仍可下载，完整作者列表可能需要登录。"
                                   if bad_responses else "网页没有继续返回作者作品。")
                        break
                    if pages and not has_more:
                        break
                if stop.is_set():
                    raise InterruptedError("任务已停止。")
                if not author:
                    # A direct profile URL does not need an initial detail response.
                    author_id = _sec_uid_from_url(target)
                    if author_id:
                        author = {"sec_uid": author_id, "nickname": _text(page.title(), 160) or "抖音用户"}
                if not author:
                    raise RuntimeError("没有识别到作者信息；请确认分享链接有效，或先在浏览器中登录。")
                result_name = _text(author.get("nickname"), 160) or "抖音用户"
                matching = [w for w in works_seen.values() if w.author_id == author["sec_uid"]]
                store.upsert(matching)
                store.set_page(author["sec_uid"], result_name, cursor, has_more)
                if not matching and pages == 0:
                    warning = "网页没有返回作品列表；账号可能为私密账号或需要登录。"
                return FetchResult(author["sec_uid"], result_name, store.count(author["sec_uid"], "all"), has_more, cursor, warning)
            except PlaywrightTimeoutError as exc:
                raise RuntimeError("抖音网页访问超时，请检查网络连接后重试。") from exc
            finally:
                context.close()

    def _fetch_native(self, url, limit, store, stop, log):
        from linkscribe.native_author import collect_author

        with _BROWSER_LOCK, sync_playwright() as playwright:
            context = self._context(playwright, True)
            try:
                page = context.new_page()
                responses = []
                page.on("response", lambda response: responses.append(response)
                        if "/aweme/v1/web/aweme/detail/" in response.url and len(responses) < 64 else None)
                author_id = _sec_uid_from_url(url)
                if not author_id:
                    page.goto(url, wait_until="domcontentloaded", timeout=45000)
                    matched = re.search(r"/(?:note|video)/(\d+)", page.url)
                    works, _author = _wait_ssr_works(page, matched.group(1) if matched else None, stop, responses=responses)
                    if not works:
                        raise RuntimeError("未从分享作品识别到作者，请使用作者主页链接。")
                    store.upsert(works)
                    author_id = works[0].author_id
                listing = collect_author(_profile_url(author_id), limit, stop, log)
                failures = []
                for index, work_url in enumerate(listing.urls, 1):
                    _check_stop(stop)
                    work_id = work_url.rsplit("/", 1)[-1]
                    cached = store.get(work_id)
                    if cached and cached.author_id == author_id:
                        continue
                    for attempt in range(2):
                        try:
                            responses.clear()
                            # The video route also returns ID-matched photo detail
                            # responses when the note page's SSR is unavailable.
                            retry_url = work_url.replace("/note/", "/video/") if attempt else work_url
                            page.goto(retry_url, wait_until="domcontentloaded", timeout=45000)
                            works, _author = _wait_ssr_works(page, work_id, stop, responses=responses)
                            matched = [work for work in works if work.aweme_id == work_id and work.author_id == author_id]
                            if not matched:
                                page.wait_for_timeout(500)
                                works, _author = _ssr_works(page, work_id)
                                matched = [work for work in works if work.aweme_id == work_id and work.author_id == author_id]
                            if matched:
                                store.upsert(matched)
                                break
                        except (PlaywrightError, ValueError, TypeError):
                            pass
                        if attempt == 1:
                            failures.append(work_id)
                            log(f"作品 {work_id} 详情暂时未返回，已保留其他结果。")
                    if index % 10 == 0 or index == len(listing.urls):
                        log(f"正在读取封面及下载地址 {index} / {len(listing.urls)}，已缓存 {store.count(author_id, 'all')} 个作品")
                warning = listing.warning
                if failures:
                    warning += f" {len(failures)} 个作品详情暂时不可读取，继续加载可重试。"
                has_more = not listing.complete or bool(failures)
                store.set_page(author_id, listing.name, "native-edge", has_more)
                return FetchResult(author_id, listing.name, store.count(author_id, "all"), has_more, "native-edge", warning.strip())
            finally:
                context.close()

    def refresh(self, work: Work, stop: threading.Event, log: Log) -> Work:
        _check_stop(stop)
        url = f"https://www.douyin.com/{'note' if work.kind == 'image' else 'video'}/{work.aweme_id}"
        with _BROWSER_LOCK, sync_playwright() as playwright:
            context = self._context(playwright, os.name == "nt")
            try:
                page = context.pages[0] if context.pages else context.new_page()
                responses = []
                page.on("response", lambda r: responses.append(r) if "/aweme/v1/web/aweme/detail/" in r.url else None)
                page.goto(url, wait_until="domcontentloaded", timeout=45000)
                ssr_works, _ = _wait_ssr_works(page, work.aweme_id, stop)
                if ssr_works:
                    refreshed = next((item for item in ssr_works if item.aweme_id == work.aweme_id), None)
                    if refreshed and refreshed.author_id == work.author_id and refreshed.kind == work.kind:
                        return refreshed
                deadline = time.monotonic() + 35
                while time.monotonic() < deadline:
                    _check_stop(stop)
                    for response in _drain(responses):
                        try:
                            detail = response.json().get("aweme_detail")
                        except (PlaywrightError, ValueError, TypeError, AttributeError):
                            continue
                        if not isinstance(detail, dict) or str(detail.get("aweme_id")) != work.aweme_id:
                            continue
                        refreshed = _work_from_aweme(detail)
                        if refreshed and refreshed.author_id == work.author_id and refreshed.kind == work.kind:
                            return refreshed
                    page.wait_for_timeout(250)
                raise RuntimeError(f"作品 {work.aweme_id} 的网页没有返回匹配的媒体地址。")
            finally:
                context.close()


def _drain(items: list) -> list:
    result, items[:] = items[:], []
    return result


def _extract_url(value: str) -> str:
    match = re.search(r"https?://[^\s\])}>，。！；]+", value.strip(), re.IGNORECASE)
    if not match:
        raise ValueError("没有找到有效的抖音链接。")
    return match.group(0)


def _profile_url(sec_uid: str) -> str:
    return f"https://www.douyin.com/user/{sec_uid}"


def _profile_url_from_page(url: str) -> str | None:
    parsed = urlsplit(url)
    matched = re.search(r"/user/([^/?#]+)", parsed.path)
    return _profile_url(matched.group(1)) if matched else None


def _sec_uid_from_url(url: str) -> str:
    parsed = urlsplit(url)
    matched = re.search(r"/user/([^/?#]+)", parsed.path)
    return matched.group(1) if matched else ""


def _download(url: str, target: Path, stop: threading.Event, progress: Callable[[float], None]) -> None:
    partial = target.with_name(target.name + ".part")
    headers = {"User-Agent": _USER_AGENT, "Referer": "https://www.douyin.com/"}
    last_error = None
    for attempt in range(3):
        _check_stop(stop)
        try:
            request = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(request, timeout=30) as response, partial.open("wb") as stream:
                length = int(response.headers.get("Content-Length", 0) or 0)
                received = 0
                while True:
                    _check_stop(stop)
                    chunk = response.read(256 * 1024)
                    if not chunk:
                        break
                    stream.write(chunk)
                    received += len(chunk)
                    progress(min(99.0, received / length * 100) if length else 0.0)
            _check_stop(stop)
            if length and received != length:
                raise OSError(f"下载内容不完整：预期 {length} 字节，实际 {received} 字节。")
            if not partial.stat().st_size:
                raise OSError("下载内容为空。")
            target.parent.mkdir(parents=True, exist_ok=True)
            os.replace(partial, target)
            progress(100.0)
            return
        except InterruptedError:
            partial.unlink(missing_ok=True)
            raise
        except (OSError, urllib.error.URLError, TimeoutError) as exc:
            last_error = exc
            partial.unlink(missing_ok=True)
            if attempt < 2:
                stop.wait(0.4 * (attempt + 1))
    raise RuntimeError(f"媒体下载失败：{last_error}") from last_error


def _download_verified(url: str, target: Path, stop: threading.Event,
                       progress: Callable[[float], None], validator: Callable[[Path], bool],
                       image: bool = False) -> Path:
    """Download and validate beside the destination before replacing a good file."""
    stage = target.with_name(f"{target.stem}.stage{target.suffix}")
    stage.unlink(missing_ok=True)
    try:
        _download(url, stage, stop, progress)
        _check_stop(stop)
        if not validator(stage):
            raise ValueError("下载文件校验失败。")
        final = target
        if image:
            with Image.open(stage) as opened:
                ext = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp", "GIF": ".gif"}.get(opened.format or "", ".img")
            final = target.with_suffix(ext)
        final.parent.mkdir(parents=True, exist_ok=True)
        _check_stop(stop)
        os.replace(stage, final)
        return final
    finally:
        stage.unlink(missing_ok=True)


class BatchDownloader:
    def __init__(self, store: AuthorStore, source: BrowserAuthorSource, output_root: Path,
                 stop: threading.Event, event: Event, auto_transcribe: bool = False,
                 force: bool = False, workers: int = 3):
        self.store, self.source = store, source
        self.output_root = Path(output_root)
        self.stop, self.event = stop, event
        self.auto_transcribe, self.force = auto_transcribe, force
        self.workers = max(1, min(_MAX_WORKERS, int(workers)))

    def _emit(self, name: str, payload: object) -> None:
        try:
            self.event(name, payload)
        except Exception:  # noqa: BLE001, S110 - event sinks must not stop batch work.
            pass

    def _transcribe(self, work: Work, video: Path) -> None:
        from linkscribe import core

        author_dir = _work_folder(self.output_root, work)
        text_dir = author_dir / "文字"
        text_dir.mkdir(parents=True, exist_ok=True)
        stem = _date_title_id(work)
        txt_target, srt_target = text_dir / f"{stem}.txt", text_dir / f"{stem}.srt"
        lock = core._TRANSCRIBE_LOCK
        while not lock.acquire(timeout=0.25):
            _check_stop(self.stop)
        try:
            _check_stop(self.stop)
            import tempfile
            with tempfile.TemporaryDirectory(prefix=".linkscribe-transcript-", dir=text_dir) as temporary:
                txt, srt = core.transcribe_video(
                    video, Path(temporary), lambda msg: self._emit("log", msg), stop=self.stop
                )
                _check_stop(self.stop)
                os.replace(txt, txt_target)
                os.replace(srt, srt_target)
            self.store.record_transcript(work.aweme_id, self.output_root, txt_target, srt_target)
        finally:
            lock.release()

    def run(self, ids: list[str]) -> BatchSummary:
        selected = list(dict.fromkeys(str(value) for value in ids))
        total = len(selected)
        done = completed = skipped = failed = cancelled = 0
        self._emit("overall", {"done": done, "total": total})

        def process(aweme_id: str) -> str:
            if self.stop.is_set():
                return "cancelled"
            work = self.store.get(aweme_id)
            if not work:
                self._emit("item", {"id": aweme_id, "status": "failed", "percent": 0.0})
                self._emit("log", f"作品 {aweme_id} 不在缓存中。")
                return "failed"
            existing_files = () if self.force else self.store.downloaded_files(aweme_id, self.output_root)
            if existing_files:
                if self.auto_transcribe and work.kind == "video" and not self.store.transcribed(aweme_id, self.output_root):
                    try:
                        self._transcribe(work, existing_files[0])
                        return "completed"
                    except InterruptedError:
                        return "cancelled"
                    except Exception as exc:  # noqa: BLE001 - isolate failure to this work item.
                        self._emit("log", f"作品 {aweme_id} 转写失败：{str(exc)[:300]}")
                        return "failed"
                self._emit("item", {"id": aweme_id, "status": "skipped", "percent": 100.0})
                return "skipped"
            self._emit("item", {"id": aweme_id, "status": "downloading", "percent": 0.0})
            try:
                fresh = work
                folder = _work_folder(self.output_root, fresh)
                date_title_id = _date_title_id(fresh)
                if fresh.kind == "image":
                    base = folder / "图片"
                    base.mkdir(parents=True, exist_ok=True)
                    final_files = []
                    for index, alternatives in enumerate(fresh.images, 1):
                        image_stem = f"{date_title_id}_{index:02}"
                        target = base / f"{image_stem}.jpg"
                        if not self.force and any(_valid_image(base / f"{image_stem}{ext}") for ext in (".jpg", ".png", ".webp", ".gif")):
                            existing = next(base / f"{image_stem}{ext}" for ext in (".jpg", ".png", ".webp", ".gif") if _valid_image(base / f"{image_stem}{ext}"))
                            final_files.append(existing)
                            continue
                        last_error = None
                        for attempt in range(2):
                            if attempt:
                                fresh = self.source.refresh(work, self.stop, lambda msg: self._emit("log", msg))
                                if fresh.author_id != work.author_id or fresh.aweme_id != work.aweme_id or fresh.kind != "image":
                                    raise RuntimeError("刷新返回的作品身份不匹配。")
                                self.store.upsert([fresh])
                            current_alternatives = fresh.images[index - 1] if index - 1 < len(fresh.images) else ()
                            for media_url in current_alternatives:
                                try:
                                    result = _download_verified(
                                        media_url, target, self.stop,
                                        lambda p: self._emit("item", {"id": aweme_id, "status": "downloading", "percent": p}),
                                        _valid_image, image=True,
                                    )
                                    final_files.append(result)
                                    last_error = None
                                    break
                                except InterruptedError:
                                    raise
                                except Exception as exc:  # noqa: BLE001 - try other media mirrors.
                                    last_error = exc
                            if last_error is None:
                                break
                        if last_error:
                            raise last_error
                    if len(final_files) != len(fresh.images) or not all(_valid_image(path) for path in final_files):
                        raise RuntimeError("图片数量与作者列表不一致，文件未标记为完成。")
                    self.store.record_download(aweme_id, self.output_root, final_files)
                    keep = {path.resolve() for path in final_files}
                    for stale in base.iterdir():
                        if stale.is_file() and re.fullmatch(re.escape(date_title_id) + r"_\d{2,}\.(?:jpg|png|webp|gif)", stale.name, re.IGNORECASE) and stale.resolve() not in keep:
                            stale.unlink(missing_ok=True)
                else:
                    target = folder / "视频" / f"{date_title_id}.mp4"
                    target.parent.mkdir(parents=True, exist_ok=True)
                    last_error = None
                    for attempt in range(2):
                        if attempt:
                            fresh = self.source.refresh(work, self.stop, lambda msg: self._emit("log", msg))
                            if fresh.author_id != work.author_id or fresh.aweme_id != work.aweme_id or fresh.kind != "video":
                                raise RuntimeError("刷新返回的作品身份不匹配。")
                            self.store.upsert([fresh])
                        for url in fresh.urls:
                            try:
                                downloaded = _download_verified(
                                    url, target, self.stop,
                                    lambda p: self._emit("item", {"id": aweme_id, "status": "downloading", "percent": p}),
                                    lambda path, duration=fresh.duration: _valid_video(path, duration),
                                )
                                last_error = None
                                break
                            except InterruptedError:
                                raise
                            except Exception as exc:  # noqa: BLE001 - try other media mirrors.
                                last_error = exc
                        if last_error is None:
                            break
                    if last_error:
                        raise last_error
                    self.store.record_download(aweme_id, self.output_root, [downloaded])
                    if self.auto_transcribe:
                        self._transcribe(fresh, downloaded)
                self._emit("item", {"id": aweme_id, "status": "completed", "percent": 100.0})
                return "completed"
            except InterruptedError:
                return "cancelled"
            except Exception as exc:  # noqa: BLE001 - isolate failure to this work item.
                self._emit("item", {"id": aweme_id, "status": "failed", "percent": 0.0})
                self._emit("log", f"作品 {aweme_id} 处理失败：{str(exc)[:300]}")
                return "failed"

        # Keep browser refreshes serialized through BrowserAuthorSource's lock,
        # while independent media streams run concurrently.
        with ThreadPoolExecutor(max_workers=self.workers, thread_name_prefix="douyin-author") as pool:
            futures = {}
            next_index = 0
            while next_index < total and len(futures) < self.workers and not self.stop.is_set():
                aweme_id = selected[next_index]
                futures[pool.submit(process, aweme_id)] = aweme_id
                next_index += 1
            while futures:
                finished, _ = wait(futures, return_when=FIRST_COMPLETED)
                for future in finished:
                    status = future.result()
                    aweme_id = futures.pop(future)
                    self._emit("item", {"id": aweme_id, "status": status,
                                        "percent": 100.0 if status in ("completed", "skipped") else 0.0})
                    done += 1
                    if status == "completed": completed += 1
                    elif status == "skipped": skipped += 1
                    elif status == "cancelled": cancelled += 1
                    else: failed += 1
                    self._emit("overall", {"done": done, "total": total})
                while next_index < total and len(futures) < self.workers and not self.stop.is_set():
                    aweme_id = selected[next_index]
                    futures[pool.submit(process, aweme_id)] = aweme_id
                    next_index += 1
            while next_index < total:
                aweme_id = selected[next_index]
                next_index += 1
                cancelled += 1
                done += 1
                self._emit("item", {"id": aweme_id, "status": "cancelled", "percent": 0.0})
                self._emit("overall", {"done": done, "total": total})
        return BatchSummary(total, completed, skipped, failed, cancelled)
