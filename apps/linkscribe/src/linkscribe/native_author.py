"""Read public works through the user's signed-in Edge using Windows UIA.

Authentication remains in Edge. No cookie decryption, export or browser closing.
"""
from __future__ import annotations

import os
import re
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import urlsplit


@dataclass(frozen=True)
class NativeListing:
    name: str
    urls: tuple[str, ...]
    expected: int
    complete: bool
    warning: str = ""


def _check(stop):
    if stop.is_set():
        raise InterruptedError("任务已停止。浏览器保持打开。")


def _address(window):
    control = window.EditControl(searchDepth=12, Compare=lambda c, _d: c.Name in ("地址和搜索栏", "Address and search bar"))
    if not control.Exists(0):
        return ""
    pattern = control.GetValuePattern()
    return pattern.Value if pattern else ""


def _edge_executable():
    candidates = [Path(os.environ.get("PROGRAMFILES(X86)", os.environ.get("PROGRAMFILES", "."))),
                  Path(os.environ.get("PROGRAMFILES", os.environ.get("PROGRAMFILES", ".")))]
    for parent in candidates:
        executable = parent / "Microsoft/Edge/Application/msedge.exe"
        if executable.is_file():
            return executable
    raise RuntimeError("未找到 Microsoft Edge，请安装 Edge 后重试。")


def _open(url, stop, auto):
    target = urlsplit(url).path

    def find():
        for window in auto.GetRootControl().GetChildren():
            try:
                if window.ClassName != "Chrome_WidgetWin_1" or "Microsoft" not in window.Name or "Edge" not in window.Name:
                    continue
                address = _address(window)
                parsed = urlsplit(address if "://" in address else "https://" + address)
                if parsed.hostname == "www.douyin.com" and parsed.path == target:
                    return window
            except auto.comtypes.COMError:
                continue
        return None

    window = find()
    if window:
        return window
    # Ordinary Edge uses its own persistent signed-in profile. This is an
    # interactive browser, never a hidden helper or an automation profile.
    subprocess.Popen([str(_edge_executable()), "--new-window", url],
                     creationflags=subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP)
    deadline = time.monotonic() + 55
    while time.monotonic() < deadline:
        _check(stop)
        window = find()
        if window:
            return window
        stop.wait(0.2)
    raise RuntimeError("Edge 页面未打开；请检查网络或浏览器启动状态。")


def _document(window):
    return window.DocumentControl(searchDepth=15, Compare=lambda c, _d: "抖音" in c.Name)


def _belongs_to_author(label, name):
    # Untitled cards use a publication-date accessible name instead of "作者：标题".
    return bool(name and (label.startswith(name + "：") or
                         re.match(re.escape(name) + r"于\d{8}发布的作品(?:\s|$)", label)))


def _automation():
    try:
        import uiautomation
    except ImportError as exc:
        raise RuntimeError(
            "作者列表需要 uiautomation 组件。请在网络可用时运行项目的“安装并启动.cmd”恢复依赖；"
            "现有作品缓存和下载记录会保留。"
        ) from exc
    return uiautomation


def collect_author(url, limit, stop, log):
    auto = _automation()

    with auto.UIAutomationInitializerInThread():
        window = _open(url, stop, auto)
        deadline = time.monotonic() + 55
        while time.monotonic() < deadline:
            _check(stop)
            document = _document(window)
            if document.Exists(0):
                break
            stop.wait(0.2)
        else:
            raise RuntimeError("作者页面加载超时，请检查网络后重试。")
        name = document.Name.split("的抖音", 1)[0].strip()
        # An existing author tab may be scrolled to its oldest works.
        try:
            candidates = []
            for control, _depth in auto.WalkControl(document, maxDepth=12):
                pattern = control.GetPattern(auto.PatternId.ScrollPattern)
                rectangle = control.BoundingRectangle
                if pattern and pattern.VerticallyScrollable and rectangle.width() > 800 and rectangle.height() > 500:
                    candidates.append((rectangle.width() * rectangle.height(), pattern))
            if candidates:
                max(candidates, key=lambda item: item[0])[1].SetScrollPercent(-1, 0, waitTime=0)
        except auto.comtypes.COMError:
            pass
        records = {}
        expected = idle = errors = 0
        warning = ""
        for _iteration in range(500):
            _check(stop)
            before = len(records)
            try:
                document = _document(window)
                text = document.GetTextPattern().DocumentRange.GetText(-1)
                count = re.search(r"作品\s*(\d+)", text)
                if count:
                    expected = int(count.group(1))
                for control, _depth in auto.WalkControl(document, maxDepth=25):
                    if control.ControlTypeName != "HyperlinkControl":
                        continue
                    pattern = control.GetValuePattern()
                    href = pattern.Value if pattern else ""
                    if re.fullmatch(r"https://www\.douyin\.com/(?:note|video)/\d+", href or ""):
                        # Profile recommendations must not become this author's works.
                        if not _belongs_to_author(control.Name, name):
                            continue
                        records[href.rsplit("/", 1)[-1]] = href
                errors = 0
            except (auto.comtypes.COMError, LookupError):
                errors += 1
                if errors >= 20:
                    warning = "浏览器页面已关闭或不可读取，已保留获取结果。"
                    break
                stop.wait(0.25)
                continue
            if len(records) > before:
                idle = 0
                log(f"已读取作者作品链接 {len(records)} 个" + (f" / {expected}" if expected else ""))
            else:
                idle += 1
            if "登录后查看更多作品" in text:
                warning = "请在这个普通 Edge 窗口完成登录，再点击获取作品；程序会复用同一浏览器，不要求关闭它。"
                break
            if (limit is not None and len(records) >= limit) or (expected and len(records) >= expected):
                break
            if idle >= 12:
                warning = "网页暂未返回更多作品，点击继续加载可重试。"
                break
            scrolls = []
            try:
                for control, _depth in auto.WalkControl(document, maxDepth=12):
                    try:
                        pattern = control.GetPattern(auto.PatternId.ScrollPattern)
                        rectangle = control.BoundingRectangle
                        if pattern and pattern.VerticallyScrollable and rectangle.width() > 800 and rectangle.height() > 500:
                            scrolls.append((rectangle.width() * rectangle.height(), pattern))
                    except auto.comtypes.COMError:
                        continue
                if scrolls:
                    max(scrolls, key=lambda item: item[0])[1].Scroll(auto.ScrollAmount.NoAmount, auto.ScrollAmount.LargeIncrement, waitTime=0)
                else:
                    # UIA supplies the control's real DPI-aware bounds.
                    document.WheelDown(wheelTimes=10, waitTime=0)
            except auto.comtypes.COMError:
                pass
            stop.wait(0.4)
        urls = tuple(records.values())
        if limit is not None:
            urls = urls[:limit]
        complete = bool(expected and len(urls) >= expected)
        return NativeListing(name, urls, expected, complete, warning)


def open_login(stop, log):
    auto = _automation()

    with auto.UIAutomationInitializerInThread():
        _open("https://www.douyin.com/", stop, auto)
        log("已打开普通 Edge。登录由 Edge 保存；登录后直接获取作品即可，无须关闭浏览器。")
