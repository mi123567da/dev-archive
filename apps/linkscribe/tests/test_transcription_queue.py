import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

from linkscribe import core


def test_cancel_before_transcription_never_loads_gpu_model(monkeypatch):
    stop = threading.Event()
    stop.set()
    monkeypatch.setattr(core, "_load_whisper_model", lambda log: pytest.fail("GPU was loaded"))
    with pytest.raises(core.PipelineError, match="停止"):
        core.transcribe_video(Path("unused.mp4"), Path("unused"), lambda _m: None, stop=stop)


def test_single_link_and_batch_transcriptions_share_serial_queue(monkeypatch):
    entered = threading.Event()
    release = threading.Event()
    active = 0
    maximum = 0
    def transcribe(video, folder, log, *, stop=None):
        nonlocal active, maximum
        active += 1
        maximum = max(maximum, active)
        entered.set()
        assert release.wait(3)
        active -= 1
        return folder / "文字稿.txt", folder / "字幕.srt"
    monkeypatch.setattr(core, "_transcribe_video", transcribe)
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(core.transcribe_video, Path("single.mp4"), Path("single"), print)
        assert entered.wait(2)
        stop = threading.Event()
        second = pool.submit(
            core.transcribe_video, Path("batch.mp4"), Path("batch"), print, stop=stop
        )
        stop.set()
        with pytest.raises(core.PipelineError, match="停止"):
            second.result(timeout=2)
        release.set()
        assert first.result(timeout=2) == (Path("single/文字稿.txt"), Path("single/字幕.srt"))
    assert maximum == 1


def test_cancel_during_segments_does_not_write_transcript(monkeypatch, tmp_path):
    stop = threading.Event()
    class Model:
        def transcribe(self, *args, **kwargs):
            from types import SimpleNamespace
            def segments():
                yield SimpleNamespace(start=0, end=1, text="第一段")
                stop.set()
                yield SimpleNamespace(start=1, end=2, text="第二段")
            return segments(), SimpleNamespace(duration=2)
    monkeypatch.setattr(core, "_load_whisper_model", lambda log: Model())
    with pytest.raises(core.PipelineError, match="停止"):
        core.transcribe_video(tmp_path / "unused.mp4", tmp_path, lambda _m: None, stop=stop)
    assert not (tmp_path / "文字稿.txt").exists()
