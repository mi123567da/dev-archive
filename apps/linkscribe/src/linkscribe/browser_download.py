"""Resolve Douyin media from the public page's own browser responses."""

from __future__ import annotations

import re
import time
from dataclasses import dataclass
from urllib.parse import urlsplit

from playwright.sync_api import Error, TimeoutError, sync_playwright

VIDEO_ID = re.compile(r"/(?:share/)?video/(\d+)")


@dataclass(frozen=True)
class BrowserVideo:
    video_id: str
    title: str
    duration: float
    urls: tuple[str, ...]
    user_agent: str
    page_url: str


def is_douyin_url(url: str) -> bool:
    return (urlsplit(url).hostname or "").lower() in {
        "v.douyin.com",
        "www.douyin.com",
        "douyin.com",
        "www.iesdouyin.com",
    }


def select_video(payload: dict, expected_id: str, user_agent: str) -> BrowserVideo | None:
    detail = payload.get("aweme_detail")
    if not isinstance(detail, dict) or str(detail.get("aweme_id")) != expected_id:
        return None
    video = detail.get("video") or {}
    urls = []
    # Combined MP4 addresses, not the separate DASH audio/video player requests.
    for field in ("play_addr_h264", "play_addr", "play_addr_265"):
        for url in (video.get(field) or {}).get("url_list", []):
            host = (urlsplit(url).hostname or "").lower()
            if (
                urlsplit(url).scheme == "https"
                and host.endswith((".douyinvod.com", ".douyin.com"))
                and url not in urls
            ):
                urls.append(url)
        if urls:
            break
    if not urls:
        return None
    return BrowserVideo(
        expected_id,
        detail.get("desc", ""),
        float(video.get("duration", 0)) / 1000,
        tuple(urls),
        user_agent,
        f"https://www.douyin.com/video/{expected_id}",
    )


def resolve_video(url: str, log) -> BrowserVideo:
    """Wait for an ID-matched response; never substitute a recommended video."""
    log("正在通过网页解析视频…")
    with sync_playwright() as playwright:
        # A separate context per task avoids old cookies and concurrent profile locks.
        browser = playwright.chromium.launch(headless=True)
        try:
            context = browser.new_context(locale="zh-CN", viewport={"width": 1280, "height": 720})
            page = context.new_page()
            responses = []
            page.on(
                "response",
                lambda response: (
                    responses.append(response)
                    if "/aweme/v1/web/aweme/detail/" in response.url
                    else None
                ),
            )
            page.goto(url, wait_until="domcontentloaded", timeout=45000)
            deadline = time.monotonic() + 55
            user_agent = page.evaluate("navigator.userAgent")
            while time.monotonic() < deadline:
                matched = VIDEO_ID.search(page.url)
                if matched:
                    while responses:
                        response = responses.pop(0)
                        try:
                            result = select_video(response.json(), matched.group(1), user_agent)
                        except (Error, ValueError, TypeError):
                            continue
                        if result:
                            log(f"已解析视频：{result.title[:70]}")
                            return result
                page.wait_for_timeout(250)
            raise RuntimeError("网页未返回此视频的可下载地址，请检查该链接是否可正常播放。")
        except TimeoutError as exc:
            raise RuntimeError("抖音网页访问超时，请检查网络连接。") from exc
        finally:
            browser.close()
