from contextlib import contextmanager
from dataclasses import replace
from threading import Event
from types import SimpleNamespace

import pytest

from linkscribe import douyin_author as author
from linkscribe import native_author as native


@pytest.mark.parametrize("cancel", [False, True])
def test_native_listing_reuses_cache_checks_owner_and_closes_only_detail_context(tmp_path, monkeypatch, cancel):
    store = author.AuthorStore(tmp_path / "author.db")
    owner = "MS4wLjABAAAAowner"

    def work(work_id, owner_id=owner):
        return author._work_from_aweme({
            "aweme_id": work_id, "desc": "作品", "create_time": 1700000000,
            "author": {"sec_uid": owner_id, "nickname": "作者"},
            "images": [{"url_list": ["https://cdn.test/image"]}],
        })

    cached = work("1")
    store.upsert([cached])
    navigated = []
    closed = []
    stop = Event()

    class Page:
        def on(self, *_args):
            pass

        def goto(self, url, **_kwargs):
            navigated.append(url)

        def wait_for_timeout(self, _milliseconds):
            pass

    page = Page()
    context = SimpleNamespace(new_page=lambda: page, close=lambda: closed.append("public-details"))

    @contextmanager
    def playwright():
        yield object()

    def listing(_url, _limit, _stop, _log):
        if cancel:
            stop.set()
        return native.NativeListing("作者", tuple(f"https://www.douyin.com/note/{i}" for i in (1, 2, 3)), 3, True)

    monkeypatch.setattr(author, "sync_playwright", playwright)
    monkeypatch.setattr(native, "collect_author", listing)
    monkeypatch.setattr(author, "_ssr_works", lambda _page, work_id: ([work(work_id, "foreign" if work_id == "3" else owner)], None))
    source = author.BrowserAuthorSource(tmp_path / "state")
    monkeypatch.setattr(source, "_context", lambda _playwright, headless: context if headless else pytest.fail("visible detail browser"))
    if cancel:
        with pytest.raises(InterruptedError):
            source._fetch_native(f"https://www.douyin.com/user/{owner}", None, store, stop, lambda _: None)
        assert not navigated
    else:
        result = source._fetch_native(f"https://www.douyin.com/user/{owner}", None, store, stop, lambda _: None)
        assert result.count == 2
        assert result.has_more
        assert "1 个作品详情" in result.warning
        assert store.get("2").author_id == owner
        assert store.get("3") is None
        assert all(not url.endswith("/1") for url in navigated)
    assert closed == ["public-details"]
    assert store.get("1") == cached


@pytest.mark.parametrize("cancel", [False, True])
def test_waits_for_late_server_details_and_honors_stop(monkeypatch, cancel):
    stop = Event()
    attempts = []
    ready = object()

    def read(_page, _id):
        attempts.append(True)
        return ([ready], None) if len(attempts) > 1 else ([], None)

    def wait(_milliseconds):
        if cancel:
            stop.set()

    monkeypatch.setattr(author, "_ssr_works", read)
    page = SimpleNamespace(wait_for_timeout=wait)
    if cancel:
        with pytest.raises(InterruptedError):
            author._wait_ssr_works(page, "123", stop)
        assert len(attempts) == 1
    else:
        assert author._wait_ssr_works(page, "123", stop) == ([ready], None)
        assert len(attempts) == 2


def test_video_api_fallback_ignores_recommended_id(monkeypatch):
    def response(work_id):
        return SimpleNamespace(json=lambda: {"aweme_detail": {
            "aweme_id": work_id, "author": {"sec_uid": "owner", "nickname": "作者"},
            "video": {"duration": 2000, "play_addr": {"url_list": ["https://cdn.test/video"]}},
        }})

    monkeypatch.setattr(author, "_ssr_works", lambda *_args: ([], None))
    responses = [response("999"), response("123")]
    works, _ = author._wait_ssr_works(object(), "123", Event(), responses=responses)
    assert len(works) == 1
    assert works[0].aweme_id == "123"
    assert works[0].kind == "video"
    assert not responses


def test_author_directory_stays_stable_when_api_adds_public_handle(tmp_path):
    work = author.Work("123", "owner", "作者", "标题", 0, "video", "", (), (), 0)
    assert author._work_folder(tmp_path, work) == author._work_folder(tmp_path, replace(work, author_handle="fish0302"))


@pytest.mark.parametrize("label,owned", [
    ("作者：标题", True),
    ("作者于20211009发布的作品 2111", True),
    ("另一个作者：标题", False),
    ("作者甲于20211009发布的作品", False),
    ("网页推荐视频", False),
])
def test_native_author_filter_keeps_untitled_works_and_excludes_recommendations(label, owned):
    assert native._belongs_to_author(label, "作者") == owned
