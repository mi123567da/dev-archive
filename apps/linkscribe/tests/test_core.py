import os
from pathlib import Path

import pytest

from linkscribe import core
from linkscribe.core import (
    PipelineError,
    TranscriptSegment,
    extract_url,
    format_srt_timestamp,
    write_transcript_files,
)


def test_extract_url_from_full_share_text() -> None:
    text = "复制口令 https://v.douyin.com/W7TXVCOEh2Q/ 打开抖音观看"
    assert extract_url(text) == "https://v.douyin.com/W7TXVCOEh2Q/"


def test_extract_url_rejects_missing_link() -> None:
    with pytest.raises(PipelineError, match="没有找到"):
        extract_url("只有一段普通文字")


def test_pipeline_rejects_unsupported_domain_without_creating_job(tmp_path: Path) -> None:
    with pytest.raises(PipelineError, match="只支持抖音或 B站"):
        core.run_pipeline("https://example.com/video/1", tmp_path)
    assert list(tmp_path.iterdir()) == []


def test_format_srt_timestamp() -> None:
    assert format_srt_timestamp(3661.234) == "01:01:01,234"


def test_write_transcript_and_srt(tmp_path: Path) -> None:
    rows = [
        TranscriptSegment(0.0, 1.25, "第一句"),
        TranscriptSegment(1.25, 2.5, "第二句"),
    ]
    transcript, subtitles = write_transcript_files(rows, tmp_path)
    assert transcript.read_text(encoding="utf-8-sig") == "第一句\n第二句\n"
    srt = subtitles.read_text(encoding="utf-8-sig")
    assert "00:00:00,000 --> 00:00:01,250" in srt
    assert "第二句" in srt


def test_write_transcript_rejects_empty_audio(tmp_path: Path) -> None:
    with pytest.raises(PipelineError, match="没有识别到人声"):
        write_transcript_files([], tmp_path)


def test_edge_profile_visits_target_video(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    commands: list[list[str]] = []
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))
    monkeypatch.setattr(core, "_find_edge", lambda: Path("msedge.exe"))

    def fake_run(command: list[str], **_: object) -> None:
        commands.append(command)
        cookies = tmp_path / "LinkScribe/edge-profile/Default/Network/Cookies"
        cookies.parent.mkdir(parents=True, exist_ok=True)
        cookies.touch()

    monkeypatch.setattr(core.subprocess, "run", fake_run)
    target = "https://v.douyin.com/example/"
    core._prepare_edge_profile(target, lambda _: None)
    assert len(commands) == 2
    assert "https://www.douyin.com/" in commands[0]
    assert target in commands[1]


@pytest.mark.parametrize(
    "failure",
    [
        "curl: (35) BoringSSL SSL_connect: Connection closed abruptly",
        "ERROR: Fresh cookies (not necessarily logged in) are needed",
        "HTTP Error 403: Forbidden",
    ],
)
def test_download_retries_without_impersonation_on_tls_error(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path, failure: str
) -> None:
    commands: list[list[str]] = []
    logs: list[str] = []
    profile = tmp_path / "profile"
    profile.mkdir()
    attempts = iter(
        [
            (1, [failure]),
            (0, []),
        ]
    )
    monkeypatch.setattr(core, "_prepare_edge_profile", lambda _url, _log: profile)
    monkeypatch.setattr(core, "_find_yt_dlp", lambda: "yt-dlp.exe")

    def fake_run(command: list[str], _log: core.Log) -> tuple[int, list[str]]:
        commands.append(command)
        return_code, tail = next(attempts)
        if return_code == 0:
            (tmp_path / "视频.mp4").write_bytes(b"video")
        return return_code, tail

    monkeypatch.setattr(core, "_run_download_command", fake_run)
    result = core._download_legacy_video("https://v.douyin.com/example/", tmp_path, logs.append)

    assert result == tmp_path / "视频.mp4"
    assert "--impersonate" in commands[0]
    assert "--impersonate" not in commands[1]
    assert any("普通网络模式" in message for message in logs)


def test_persistent_refusal_is_bounded_and_keeps_log(monkeypatch, tmp_path):
    warmups = []
    attempts = []

    def prepare(url, log):
        warmups.append(url)
        return tmp_path

    def run(command, log):
        attempts.append(command)
        return 1, ["HTTP Error 403: Forbidden; Fresh cookies are needed"]

    monkeypatch.setattr(core, "_prepare_edge_profile", prepare)
    monkeypatch.setattr(core, "_find_yt_dlp", lambda: "yt-dlp.exe")
    monkeypatch.setattr(core, "_run_download_command", run)
    with pytest.raises(PipelineError, match="日志"):
        core._download_legacy_video("https://v.douyin.com/example/", tmp_path, lambda _: None)
    assert len(attempts) == 3
    assert len(warmups) == 2
    assert "403" in (tmp_path / "download.log").read_text(encoding="utf-8")


def _write_complete_model(path: Path) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    for filename in core.MODEL_FILES:
        (path / filename).write_bytes(b"x")
    with (path / "model.bin").open("r+b") as stream:
        stream.truncate(1_100_000_000)
    return path


def test_local_buzz_model_is_pinned_and_prevents_download(monkeypatch, tmp_path):
    model = _write_complete_model(
        tmp_path / "Buzz/Buzz/Cache/models" / core.MODEL_CACHE_NAME / "snapshots/commit"
    )
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))
    monkeypatch.delenv("LINKSCRIBE_MODEL_PATH", raising=False)
    monkeypatch.setattr(core, "_PINNED_MODEL_SOURCE", None)

    first = core.prepare_model_source()
    assert first == str(model.resolve())
    assert os.environ["LINKSCRIBE_MODEL_PATH"] == first

    # Once pinned, unrelated cache/environment changes cannot switch a job to the network ID.
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path / "missing"))
    assert core._find_local_model() == first


def test_incomplete_huggingface_download_is_not_selected(monkeypatch, tmp_path):
    snapshot = tmp_path / "hub" / core.MODEL_CACHE_NAME / "snapshots/commit"
    snapshot.mkdir(parents=True)
    (snapshot / "model.bin").write_bytes(b"")
    monkeypatch.setenv("HF_HUB_CACHE", str(tmp_path / "hub"))
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path / "missing"))
    monkeypatch.setenv("USERPROFILE", str(tmp_path / "user"))
    monkeypatch.delenv("LINKSCRIBE_MODEL_PATH", raising=False)
    monkeypatch.delenv("HF_HOME", raising=False)
    monkeypatch.setattr(core, "_PINNED_MODEL_SOURCE", None)
    assert core._find_local_model() == core.MODEL_REPOSITORY


def test_model_download_reports_progress_and_creates_complete_model(monkeypatch, tmp_path):
    logs = []
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))

    def fake_snapshot_download(_repo, *, local_dir, **_kwargs):
        return str(_write_complete_model(Path(local_dir)))

    monkeypatch.setattr("huggingface_hub.snapshot_download", fake_snapshot_download)
    result = core._download_model(logs.append)
    assert Path(result).is_dir()
    assert logs[-1] == "语音模型下载 100%"
