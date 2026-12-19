from __future__ import annotations

import json
import subprocess
import sys
import threading
import time
import tkinter as tk
from pathlib import Path

import pytest

from linkscribe.app import LinkScribeApp
from linkscribe.telegram_download import (
    DEFAULT_TDL,
    TelegramCancelled,
    TelegramDownloader,
    TelegramError,
    TelegramTask,
    downloads_folder,
    normalize_channel,
    normalize_tag,
)


@pytest.mark.parametrize("text", [
    "https://t.me/smdyd", "http://t.me/smdyd", "t.me/smdyd", "@smdyd", "smdyd",
    " https://t.me/s/smdyd/42?single ",
])
def test_channel_normalization(text):
    assert normalize_channel(text) == "smdyd"


@pytest.mark.parametrize("text", ["", "https://example.com/channel", "t.me/+invite", "a b"])
def test_invalid_channel(text):
    with pytest.raises(TelegramError):
        normalize_channel(text)


def test_private_channel_id():
    assert normalize_channel("https://t.me/c/123456/99") == "123456"
    assert normalize_channel("-100123456") == "-100123456"


@pytest.mark.parametrize("text", ["旅行", "#旅行", "##旅行", " #旅行 "])
def test_tag_normalization(text):
    assert normalize_tag(text) == "#旅行"


@pytest.mark.parametrize("text", ["", "#", "hello world", "a\nb"])
def test_empty_or_multiple_tags(text):
    with pytest.raises(TelegramError):
        normalize_tag(text)


@pytest.fixture
def task(tmp_path):
    return TelegramTask("t.me/smdyd", '#旅"行\\测试', tmp_path / "下载 文件夹 中文",
                        executable=Path(sys.executable)).validated()


def test_arguments_are_arrays_with_escaped_filter_and_required_flags(task, tmp_path):
    manifest = tmp_path / "中文 消息.json"
    scan = task.scan_args(manifest)
    expression = scan[scan.index("-f") + 1]
    assert json.loads(expression.split(" contains ", 1)[1].split(" && ", 1)[0]) == task.tag
    assert expression.endswith("Media.Size <= 500*1024*1024")
    assert scan[scan.index("-c") + 1] == "smdyd"
    assert scan[-1] == str(manifest)
    download = task.download_args(manifest)
    assert download[download.index("-d") + 1] == str(task.output)
    assert "--skip-same" in download
    assert download[download.index("-t") + 1] == "6"
    assert download[download.index("-l") + 1] == "3"
    assert download[download.index("--delay") + 1] == "0s"
    assert "mp4" in download[download.index("-i") + 1]


@pytest.mark.parametrize("change", [
    {"executable": Path("missing.exe")}, {"proxy": "bad proxy"},
    {"proxy": "http://localhost:bad"}, {"output": Path("relative")},
    {"media_type": "unknown"},
])
def test_task_validation(task, change):
    from dataclasses import replace
    with pytest.raises(TelegramError):
        replace(task, **change).validated()


@pytest.fixture
def fake_tdl(tmp_path, monkeypatch):
    """Real child processes test streaming/cancellation without Telegram access."""
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))
    script = tmp_path / "模拟 tdl.py"
    script.write_text('''
import json, pathlib, sys, time
sys.stdout.reconfigure(encoding="utf-8")
sys.stderr.reconfigure(encoding="utf-8")
args = sys.argv[1:]
mode = MODE
if "export" in args:
    print("扫描中文消息", flush=True)
    if mode == "scan-fail":
        print("proxy connection refused", file=sys.stderr, flush=True)
        sys.exit(7)
    if mode == "missing": sys.exit(0)
    if mode == "invalid":
        pathlib.Path(args[args.index("-o")+1]).write_text("bad json")
        sys.exit(0)
    if mode == "silent":
        time.sleep(0.4)
        sys.exit(0)
    messages = [] if mode == "empty" else [{"id": 1, "file": "视频.mp4"}]
    pathlib.Path(args[args.index("-o")+1]).write_text(
        json.dumps({"id": 123, "messages": messages}), encoding="utf-8")
else:
    print("下载开始", flush=True)
    time.sleep(0.25)
    if mode == "download-fail": sys.exit(8)
    out = pathlib.Path(args[args.index("-d")+1]) / "视频.mp4"
    if not out.exists(): out.write_bytes(b"fake-media")
    print("下载完成", file=sys.stderr, flush=True)
''', encoding="utf-8")
    original = script.read_text(encoding="utf-8")
    real_popen = subprocess.Popen
    calls, processes = [], []

    def popen(args, **kw):
        if args[0] == sys.executable:
            calls.append(args)
            assert kw["shell"] is False
            process = real_popen([sys.executable, "-u", str(script), *args[1:]], **kw)
            processes.append(process)
            return process
        return real_popen(args, **kw)

    monkeypatch.setattr(subprocess, "Popen", popen)

    def mode(value):
        script.write_text(original.replace("mode = MODE", f"mode = {value!r}"), encoding="utf-8")
    return mode, calls, processes


def test_real_process_two_stages_streaming_and_duplicate_preservation(task, tmp_path, fake_tdl):
    mode, calls, processes = fake_tdl
    mode("ok")
    log, stages = [], []
    runner = TelegramDownloader(log.append, stages.append)
    result = runner.run(task, tmp_path / "cache")
    assert result.matched == 1
    assert len(calls) == 2
    assert "export" in calls[0] and "dl" in calls[1]
    assert len(stages) == 2 and stages[1].startswith("[2/2]")
    assert "扫描中文消息" in log and "下载完成" in log
    assert all(p.poll() == 0 and p.stdout.closed for p in processes)
    output = task.output / "视频.mp4"
    before = output.stat().st_mtime_ns
    runner.run(task, tmp_path / "cache")
    assert output.stat().st_mtime_ns == before
    assert not list((tmp_path / "cache").iterdir())


@pytest.mark.parametrize("mode_name, message", [
    ("scan-fail", "扫描频道失败"), ("download-fail", "下载媒体失败"),
    ("missing", "消息列表没有生成"), ("invalid", "消息列表无法读取"),
])
def test_failures_reported_and_manifest_cleaned(task, tmp_path, fake_tdl, mode_name, message):
    mode, _calls, _processes = fake_tdl
    mode(mode_name)
    runner = TelegramDownloader(lambda _s: None, lambda _s: None)
    with pytest.raises(TelegramError, match=message):
        runner.run(task, tmp_path / "cache")
    assert runner.process is None
    assert not list((tmp_path / "cache").iterdir())


def test_empty_scan_does_not_download(task, tmp_path, fake_tdl):
    mode, calls, _processes = fake_tdl
    mode("empty")
    result = TelegramDownloader(lambda _s: None, lambda _s: None).run(task, tmp_path / "cache")
    assert result.matched == 0 and len(calls) == 1


def test_cancel_silent_child_waits_for_safe_exit_and_reaps(task, tmp_path, fake_tdl):
    mode, _calls, processes = fake_tdl
    mode("silent")
    seen = threading.Event()
    runner = TelegramDownloader(lambda _s: seen.set(), lambda _s: None)
    errors = []

    def work():
        try:
            runner.run(task, tmp_path / "cache")
        except TelegramCancelled as exc:
            errors.append(exc)

    thread = threading.Thread(target=work)
    thread.start()
    assert seen.wait(5), "stdout must stream before task completes"
    assert thread.is_alive()
    runner.cancel()
    thread.join(8)
    assert not thread.is_alive() and len(errors) == 1
    assert processes[0].returncode == 0 and processes[0].stdout.closed
    assert runner.process is None


def test_cancel_before_spawn(task, tmp_path, fake_tdl):
    _mode, calls, _processes = fake_tdl
    runner = TelegramDownloader(lambda _s: None, lambda _s: None)
    runner.cancel()
    with pytest.raises(TelegramCancelled):
        runner.run(task, tmp_path / "cache")
    assert not calls


def test_downloads_folder_is_absolute():
    assert downloads_folder().is_absolute()


@pytest.fixture
def app(tmp_path):
    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return tmp_path / "settings.json"
    root = tk.Tk()
    root.withdraw()
    application = App(root)
    yield application
    root.destroy()


def test_platform_tab_switches_one_page_and_preserves_input(app):
    assert list(app.platform_buttons) == ["douyin", "author", "telegram"]
    assert app.platform_buttons["douyin"].cget("text") == "抖音"
    assert app.platform_buttons["telegram"].cget("text") == "TG电报"
    app.input_box.insert("1.0", "保持原来的链接")
    app.platform_buttons["telegram"].invoke()
    assert app.douyin_page.winfo_manager() == ""
    assert app.telegram_panel.frame.winfo_manager() == "pack"
    app.telegram_panel.channel_var.set("@example")
    app.platform_buttons["douyin"].invoke()
    assert app.telegram_panel.frame.winfo_manager() == ""
    assert app.douyin_page.winfo_manager() == "pack"
    assert app.input_box.get("1.0", "end").strip() == "保持原来的链接"
    assert app.telegram_panel.channel_var.get() == "@example"


def test_settings_keep_channel_paths_and_type_but_not_tag(app):
    panel = app.telegram_panel
    panel.channel_var.set("private_channel")
    panel.tag_var.set("#private")
    panel.media_var.set("image")
    panel.save_settings()
    saved = json.loads(panel.settings_path.read_text(encoding="utf-8"))
    assert saved["media"] == "image"
    assert saved["channel"] == "private_channel"
    assert "tag" not in saved


def test_normal_window_close_restores_both_platform_paths_and_channel(tmp_path):
    class App(LinkScribeApp):
        @property
        def settings_path(self):
            return tmp_path / "settings.json"

    root = tk.Tk()
    root.withdraw()
    first = App(root)
    first.output_var.set(str(tmp_path / "抖音保存位置"))
    first.telegram_panel.channel_var.set("https://t.me/example_channel")
    first.telegram_panel.output_var.set(str(tmp_path / "TG保存位置"))
    first.telegram_panel.tdl_var.set(str(tmp_path / "工具 中文" / "tdl.exe"))
    first._close()
    root = tk.Tk()
    root.withdraw()
    second = App(root)
    try:
        assert second.output_var.get() == str(tmp_path / "抖音保存位置")
        assert second.telegram_panel.channel_var.get() == "https://t.me/example_channel"
        assert second.telegram_panel.output_var.get() == str(tmp_path / "TG保存位置")
        assert second.telegram_panel.tdl_var.get() == str(tmp_path / "工具 中文" / "tdl.exe")
    finally:
        second._close()


def test_ui_start_stop_restore_and_no_duplicate_spawn(app, fake_tdl, tmp_path):
    mode, calls, processes = fake_tdl
    mode("silent")
    panel = app.telegram_panel
    panel.channel_var.set("t.me/example")
    panel.tag_var.set("旅行")
    panel.output_var.set(str(tmp_path / "媒体 中文"))
    panel.tdl_var.set(sys.executable)
    panel.start()
    panel.start()
    assert panel.start_button.cget("state") == "disabled"
    assert panel.stop_button.cget("state") == "normal"
    assert panel.tag_var.get() == "#旅行"
    end = time.monotonic() + 5
    while len(calls) < 1 and time.monotonic() < end:
        app.root.update()
        time.sleep(0.01)
    assert len(calls) == 1
    panel.stop_button.invoke()
    end = time.monotonic() + 8
    while panel.running and time.monotonic() < end:
        app.root.update()
        time.sleep(0.01)
    assert not panel.running
    assert panel.start_button.cget("state") == "normal"
    assert panel.status_var.get() == "任务已取消"
    assert processes[0].poll() is not None


def test_ui_blocks_other_platform_while_running(app):
    app.telegram_panel.running = True
    app._start()
    assert "TG" in app.status_var.get()
    app.telegram_panel.running = False
    app.running = True
    app.telegram_panel.start()
    assert "抖音" in app.telegram_panel.status_var.get()


def test_real_tdl_help_contains_used_features():
    if not DEFAULT_TDL.is_file():
        pytest.skip("tdl.exe not installed")
    result = subprocess.run([str(DEFAULT_TDL), "dl", "--help"],
                            capture_output=True, encoding="utf-8", timeout=10, check=False)
    assert result.returncode == 0
    assert all(flag in result.stdout for flag in ("--skip-same", "--continue", "--include"))
