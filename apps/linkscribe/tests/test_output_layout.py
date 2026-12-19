import json

import pytest

from linkscribe import core
from linkscribe.bilibili_download import BilibiliPart, BilibiliSelection


@pytest.mark.parametrize("separate", [False, True])
def test_pipeline_names_and_groups_only_new_job(tmp_path, monkeypatch, separate):
    existing = tmp_path / "用户原有文件.txt"
    existing.write_text("keep", encoding="utf-8")

    def download(url, folder, log):
        (folder / "video-info.json").write_text(
            json.dumps({"title": "沟通:技巧/十五句? #话术"}), encoding="utf-8"
        )
        video = folder / "视频.mp4"
        video.write_bytes(b"test-video")
        return video

    def transcribe(video, folder, log):
        assert video.is_file()
        return core.write_transcript_files([core.TranscriptSegment(0, 2, "你好")], folder)

    monkeypatch.setattr(core, "download_video", download)
    monkeypatch.setattr(core, "transcribe_video", transcribe)
    result = core.run_pipeline("分享 https://v.douyin.com/test/", tmp_path, separate_files=separate)
    assert result.folder.parent == tmp_path
    assert result.folder.name.endswith("_沟通 技巧 十五句")
    for path, category in (
        (result.video, "视频"),
        (result.transcript, "文字稿"),
        (result.subtitles, "字幕"),
    ):
        assert path.is_file()
        assert path.parent == (result.folder / category if separate else result.folder)
    assert result.transcript.read_text(encoding="utf-8-sig") == "你好\n"
    assert existing.read_text(encoding="utf-8") == "keep"


def test_transcription_failure_preserves_named_video(tmp_path, monkeypatch):
    def download(url, folder, log):
        video = folder / "视频.mp4"
        video.write_bytes(b"test-video")
        return video

    def fail(*args):
        raise core.PipelineError("转写失败")

    monkeypatch.setattr(core, "download_video", download)
    monkeypatch.setattr(core, "transcribe_video", fail)
    with pytest.raises(core.PipelineError, match="转写失败"):
        core.run_pipeline("https://v.douyin.com/test/", tmp_path)
    assert len(list(tmp_path.glob("*_视频/视频.mp4"))) == 1


def test_discovers_newest_complete_result_in_flat_or_grouped_layout(tmp_path):
    old = tmp_path / "20260912-100000_旧任务"
    new = tmp_path / "20260912-110000_新任务"
    incomplete = tmp_path / "20260912-120000_未完成"
    for folder, grouped in ((old, False), (new, True)):
        for name, category in (
            ("视频.mp4", "视频"),
            ("文字稿.txt", "文字稿"),
            ("字幕.srt", "字幕"),
        ):
            parent = folder / category if grouped else folder
            parent.mkdir(parents=True, exist_ok=True)
            (parent / name).write_bytes(b"content")
    incomplete.mkdir()
    (incomplete / "视频.mp4").write_bytes(b"content")
    for path in new.rglob("*"):
        if path.is_file():
            path.touch()

    result = core.discover_latest_result(tmp_path)
    assert result is not None
    assert result.folder == new
    assert result.video == new / "视频/视频.mp4"
    assert result.transcript == new / "文字稿/文字稿.txt"
    assert result.subtitles == new / "字幕/字幕.srt"


def test_bilibili_batch_downloads_selected_parts_without_transcription(tmp_path, monkeypatch):
    selections = (
        BilibiliSelection(
            BilibiliPart(1, "函数", "https://www.bilibili.com/video/BV1?p=1", 60),
            "audio",
        ),
        BilibiliSelection(
            BilibiliPart(3, "循环", "https://www.bilibili.com/video/BV1?p=3", 90),
            "720p",
        ),
    )

    def fake_download(selection, folder, log, **_kwargs):
        suffix = ".m4a" if selection.quality == "audio" else ".mp4"
        path = folder / f"P{selection.part.index:02d}{suffix}"
        path.write_bytes(b"media")
        return path

    monkeypatch.setattr(core, "download_bilibili_part", fake_download)
    monkeypatch.setattr(core, "_find_yt_dlp", lambda: "yt-dlp.exe")
    monkeypatch.setattr(core, "transcribe_video", lambda *_args: pytest.fail("must not transcribe"))
    result = core.run_bilibili_batch(selections, tmp_path, lambda _message: None)
    assert result.folder.name.endswith("_函数")
    assert [path.name for path in result.media] == ["P01.m4a", "P03.mp4"]
    assert all(path.is_file() for path in result.media)
