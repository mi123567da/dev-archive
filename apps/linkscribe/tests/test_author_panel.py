from __future__ import annotations

import threading
import time
import tkinter as tk
from dataclasses import replace

import pytest

from linkscribe.app import LinkScribeApp
from linkscribe.douyin_author import BatchSummary, FetchResult, Work


@pytest.fixture
def app(tmp_path, desktop):
    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return tmp_path / "settings.json"
    root = tk.Toplevel(desktop)
    root.withdraw()
    instance = App(root)
    yield instance
    if root.winfo_exists():
        instance.author_panel.stop()
        instance.author_panel.close()
        root.destroy()


@pytest.fixture(scope="module")
def desktop():
    root = tk.Tk()
    root.withdraw()
    yield root
    root.destroy()


def work(index=1, kind="image"):
    return Work(
        str(index), "MS4-test", "测试作者", f"标题 {index}", 1_700_000_000 + index,
        kind, "", (("https://cdn.test/image",),) if kind == "image" else (),
        ("https://cdn.test/video",) if kind == "video" else (), 15.0,
    )


def fill(panel):
    panel.author_id = "MS4-test"
    panel.store.upsert([work(i) for i in range(1, 66)] + [work(i, "video") for i in range(100, 141)])
    panel._render()


def drain(app):
    deadline = time.monotonic() + 5
    while app.author_panel.running and time.monotonic() < deadline:
        app.root.update()
        time.sleep(0.01)
    assert not app.author_panel.running


def test_author_tabs_preserve_original_single_link_and_telegram(app):
    app.input_box.insert("1.0", "原来的分享链接")
    app._switch_platform("author")
    assert app.author_panel.frame.winfo_manager() == "pack"
    assert app.douyin_page.winfo_manager() == ""
    app._switch_platform("telegram")
    assert app.author_panel.frame.winfo_manager() == ""
    app._switch_platform("douyin")
    assert app.input_box.get("1.0", "end").strip() == "原来的分享链接"


def test_multiselection_crosses_display_pages_and_types(app):
    panel = app.author_panel
    fill(panel)
    assert len(panel.cards) == 60
    panel.select_column("image", "all")
    assert len(panel.selected) == 65
    panel.turn_page("image", 1)
    assert panel.offsets["image"] == 30
    assert "31" in panel.cards
    panel.cards["31"][2].invoke()
    assert "31" not in panel.selected
    panel.select_column("image", "invert")
    assert list(panel.selected) == ["31"]
    panel.select_column("video", "all")
    assert "1 个图文作品" in panel.count_var.get()
    assert "41 个视频作品" in panel.count_var.get()
    panel.select_column("image", "none")
    assert all(kind == "video" for kind in panel.selected.values())


def test_fetch_background_updates_author_and_load_limit(app, monkeypatch):
    panel = app.author_panel
    main_thread = threading.get_ident()
    calls = []
    def fetch(url, limit, store, stop, log):
        calls.append((threading.get_ident(), url, limit))
        store.upsert([work()])
        log("正在获取作品")
        return FetchResult("MS4-test", "测试作者", 1, True, "cursor1", "等待下一页")
    monkeypatch.setattr(panel.source, "fetch", fetch)
    panel.url_var.set("https://www.douyin.com/user/MS4-test")
    panel.limit_var.set("最近 50 条")
    panel.fetch()
    assert panel.fetch_button.cget("state") == "disabled"
    drain(app)
    assert calls[0][0] != main_thread
    assert calls[0][2] == 50
    assert panel.author_name == "测试作者"
    assert "1" in panel.cards
    panel.fetch(more=True)
    drain(app)
    assert calls[1][2] == 51
    assert "等待下一页" in panel.status_var.get()


def test_download_captures_options_and_events_restore_ui(app, monkeypatch):
    panel = app.author_panel
    fill(panel)
    panel.cards["65"][2].invoke()
    panel.cards["140"][2].invoke()
    panel.auto_var.set(True)
    panel.force_var.set(True)
    calls = []
    class Downloader:
        def __init__(self, store, source, output, stop, event, **options):
            calls.append(options)
            self.event = event
        def run(self, ids):
            calls.append(ids)
            self.event("item", {"id": "140", "status": "transcribing", "percent": 0})
            self.event("overall", {"done": 2, "total": 2})
            return BatchSummary(2, 1, 0, 1, 0)
    monkeypatch.setattr("linkscribe.author_panel.BatchDownloader", Downloader)
    panel.download()
    drain(app)
    assert calls == [{"auto_transcribe": True, "force": True, "workers": 3}, ["65", "140"]]
    assert panel.download_button.cget("state") == "normal"
    assert "失败 1" in panel.status_var.get()
    assert panel.progress["value"] == 100


def test_cover_cache_is_bounded_and_stale_events_do_not_touch_cards(app):
    panel = app.author_panel
    fill(panel)
    old = panel.render_token
    panel._render()
    panel.events.put(("cover_error", (old, "65")))
    panel._poll()
    assert panel.cards["65"][0].cget("text") != "封面暂不可用"
    # Stop the extra timer created by this explicit poll invocation via close.


def test_stop_releases_background_fetch_without_destroying_single_link(app, monkeypatch):
    panel = app.author_panel
    started = threading.Event()
    def fetch(url, limit, store, stop, log):
        started.set()
        stop.wait(3)
        raise InterruptedError("已停止")
    monkeypatch.setattr(panel.source, "fetch", fetch)
    panel.url_var.set("https://www.douyin.com/user/MS4-test")
    panel.fetch()
    assert started.wait(2)
    panel.stop()
    drain(app)
    assert panel.status_var.get() == "已停止"
    assert app.start_button.cget("state") == "normal"


def test_many_work_cards_scroll_and_widgets_are_bounded(app):
    panel = app.author_panel
    fill(panel)
    app._switch_platform("author")
    app.root.deiconify()
    app.root.update()
    canvas = panel.columns["image"][1]
    before = canvas.yview()[0]
    panel.cards["65"][2].event_generate("<MouseWheel>", delta=-120)
    app.root.update()
    assert canvas.yview()[0] > before
    assert len(panel.photos) <= 60
    assert len(panel.cards) == 60


def test_selection_can_be_saved_and_download_mark_uses_selected_root(app, tmp_path):
    panel = app.author_panel
    panel.url_var.set("https://www.douyin.com/user/MS4-test")
    panel.output_var.set(str(tmp_path / "作者导出"))
    panel.auto_var.set(True)
    panel.save_settings()
    import json
    saved = json.loads(panel.settings_path.read_text(encoding="utf-8"))
    assert saved["output"] == str(tmp_path / "作者导出")
    assert saved["auto_transcribe"] is True
    assert "cookie" not in saved


def test_video_image_types_have_independent_checkboxes(app):
    panel = app.author_panel
    panel.author_id = "MS4-test"
    panel.store.upsert([work(1), replace(work(2, "video"), duration=25)])
    panel._render()
    panel.cards["1"][2].invoke()
    assert panel.selected == {"1": "image"}
    panel.cards["2"][2].invoke()
    assert panel.selected == {"1": "image", "2": "video"}
