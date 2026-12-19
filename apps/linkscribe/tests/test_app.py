from __future__ import annotations

import subprocess
import tkinter as tk
from pathlib import Path

import pytest

from linkscribe.app import BilibiliSelectorDialog, LinkScribeApp
from linkscribe.bilibili_download import BilibiliPart
from linkscribe.core import PipelineResult


@pytest.fixture(scope="module")
def desktop():
    # Keep one Tcl interpreter; separate windows isolate each app instance.
    root = tk.Tk()
    root.withdraw()
    yield root
    root.destroy()


def test_open_folder_selects_transcript(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path, desktop
) -> None:
    transcript = tmp_path / "文字稿.txt"
    transcript.write_text("测试", encoding="utf-8")
    launched: list[list[str]] = []

    def fake_popen(command: list[str], **_: object) -> object:
        launched.append(command)
        return object()

    monkeypatch.setattr(subprocess, "Popen", fake_popen)
    root = tk.Toplevel(desktop)
    root.withdraw()
    try:
        app = LinkScribeApp(root)
        app.last_transcript = transcript
        app._open_folder()
    finally:
        root.destroy()

    assert launched == [["explorer.exe", f"/select,{transcript}"]]


def test_settings_result_and_file_buttons_survive_restart(tmp_path, monkeypatch, desktop):
    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return tmp_path / "settings.json"

    root = tk.Toplevel(desktop)
    root.withdraw()
    app = App(root)
    files = [tmp_path / name for name in ("视频.mp4", "文字稿.txt", "字幕.srt")]
    for path in files:
        path.write_text("content", encoding="utf-8")
    app.output_var.set(str(tmp_path / "永久保存位置"))
    app.separate_var.set(True)
    root.update()
    app._finish(PipelineResult(tmp_path, *files))
    app._close()
    launched = []
    opened = []
    monkeypatch.setattr(subprocess, "Popen", lambda command, **kw: launched.append(command))
    monkeypatch.setattr("linkscribe.app.os.startfile", lambda path: opened.append(path))
    root = tk.Toplevel(desktop)
    root.withdraw()
    try:
        app = App(root)
        assert app.output_var.get() == str(tmp_path / "永久保存位置")
        assert app.separate_var.get()
        for kind in ("video", "transcript", "subtitles"):
            assert app.file_buttons[kind].cget("state") == "normal"
            app.file_buttons[kind].invoke()
        app._open_task_folder()
        assert launched == [["explorer.exe", f"/select,{path}"] for path in files]
        assert opened == [tmp_path]
    finally:
        app._close()


def test_path_edit_saved_without_starting_job(tmp_path, desktop):
    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return tmp_path / "settings.json"

    root = tk.Toplevel(desktop)
    root.withdraw()
    app = App(root)
    app.output_var.set(str(tmp_path / "另选目录"))
    app._close()
    import json

    assert json.loads((tmp_path / "settings.json").read_text(encoding="utf-8"))["output"] == str(
        tmp_path / "另选目录"
    )


def test_startup_recovers_newer_completed_folder(tmp_path, desktop):
    old = tmp_path / "old"
    new = tmp_path / "new"
    old.mkdir()
    new.mkdir()
    names = ("视频.mp4", "文字稿.txt", "字幕.srt")
    for name in names:
        (old / name).write_bytes(b"old")
    settings = {
        "output": str(tmp_path),
        "last_folder": str(old),
        "last_video": str(old / names[0]),
        "last_transcript": str(old / names[1]),
        "last_subtitles": str(old / names[2]),
    }
    import json
    import time

    time.sleep(0.02)
    for name in names:
        (new / name).write_bytes(b"new")
    settings_path = tmp_path / "settings.json"
    settings_path.write_text(json.dumps(settings), encoding="utf-8")

    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return settings_path

    root = tk.Toplevel(desktop)
    root.withdraw()
    try:
        app = App(root)
        assert app.last_folder == new
        assert app.last_video == new / names[0]
        assert app.last_transcript == new / names[1]
        assert app.last_subtitles == new / names[2]
    finally:
        root.destroy()


def test_bilibili_selector_keeps_per_part_choices_and_full_width_footer(desktop):
    parts = (
        BilibiliPart(1, "第一讲", "https://www.bilibili.com/video/BV1?p=1", 60),
        BilibiliPart(2, "第二讲", "https://www.bilibili.com/video/BV1?p=2", 120),
    )
    submitted = []
    dialog = BilibiliSelectorDialog(desktop, parts, submitted.append)
    dialog.withdraw()
    try:

        def descendants(widget):
            children = widget.winfo_children()
            return children + [child for item in children for child in descendants(item)]

        button_texts = [
            item.cget("text") for item in descendants(dialog) if isinstance(item, tk.Button)
        ]
        assert all(text in button_texts for text in ("仅音频", "360P", "720P", "1080P"))
        assert all(
            text in button_texts for text in ("全部音频", "全部360P", "全部720P", "全部1080P")
        )
        assert button_texts.count("仅音频") == len(parts)
        assert button_texts.count("360P") == len(parts)
        assert button_texts.count("720P") == len(parts)
        assert button_texts.count("1080P") == len(parts)
        assert not any(isinstance(item, tk.Radiobutton) for item in descendants(dialog))
        dialog._set_all_quality("720p")
        assert all(variable.get() == "720p" for variable in dialog.variables)
        dialog._set_quality(0, "audio")
        dialog._set_quality(1, "1080p")
        dialog.deiconify()
        dialog.update_idletasks()
        assert dialog.footer.winfo_width() == dialog.winfo_width()
        dialog._submit()
        assert [(item.part.index, item.quality) for item in submitted[0]] == [
            (1, "audio"),
            (2, "1080p"),
        ]
    finally:
        if dialog.winfo_exists():
            dialog.destroy()


def test_bilibili_selector_mouse_wheel_scrolls_part_list(desktop):
    parts = tuple(
        BilibiliPart(
            index,
            f"第 {index} 讲",
            f"https://www.bilibili.com/video/BV1?p={index}",
            3600,
        )
        for index in range(1, 20)
    )
    desktop.deiconify()
    dialog = BilibiliSelectorDialog(desktop, parts, lambda _items: None)
    dialog.geometry("900x560")
    dialog.update()
    try:
        before = dialog.canvas.yview()[0]
        dialog.quality_buttons[0]["audio"].event_generate("<MouseWheel>", delta=-120)
        dialog.update()
        assert dialog.canvas.yview()[0] > before
    finally:
        dialog.destroy()
        desktop.withdraw()
