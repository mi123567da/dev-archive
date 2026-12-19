import json
import threading
import time
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from linkscribe.core import PipelineError, PipelineResult
from linkscribe.web import JobManager, build_server


def _fake_pipeline(share_text: str, output_root: Path, log) -> PipelineResult:
    assert "v.douyin.com" in share_text
    folder = output_root / "job"
    folder.mkdir(parents=True, exist_ok=True)
    video = folder / "视频.mp4"
    transcript = folder / "文字稿.txt"
    subtitles = folder / "字幕.srt"
    video.write_bytes(b"video")
    transcript.write_text("测试文字稿", encoding="utf-8")
    subtitles.write_text("1\n00:00:00,000 --> 00:00:01,000\n测试\n", encoding="utf-8")
    log(f"任务文件夹：{folder}")
    return PipelineResult(folder, video, transcript, subtitles)


def _post(url: str, key: str, share_text: str):
    body = json.dumps({"share_text": share_text}).encode()
    request = Request(
        url,
        data=body,
        method="POST",
        headers={"Content-Type": "application/json", "X-LinkScribe-Key": key},
    )
    return urlopen(request, timeout=3)


def test_web_job_flow_and_private_result_link(tmp_path):
    manager = JobManager(tmp_path, runner=_fake_pipeline)
    server = build_server(("127.0.0.1", 0), manager, "secret")
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    base = f"http://127.0.0.1:{server.server_port}"
    try:
        with _post(base + "/api/jobs", "secret", "分享 https://v.douyin.com/abc/") as response:
            assert response.status == 202
            created = json.load(response)
        assert "token=" in created["result_url"]
        for _ in range(50):
            with urlopen(base + created["status_url"], timeout=3) as response:
                status = json.load(response)
            if status["status"] == "done":
                break
            time.sleep(0.02)
        assert status["status"] == "done"
        assert "job" not in status["progress"]
        file_url = (
            base
            + f"/api/jobs/{created['job_id']}/files/transcript?"
            + created["status_url"].split("?", 1)[1]
        )
        with urlopen(file_url, timeout=3) as response:
            assert response.read().decode() == "测试文字稿"
    finally:
        server.shutdown()
        server.server_close()


def test_web_rejects_wrong_key_and_non_douyin(tmp_path):
    manager = JobManager(tmp_path, runner=_fake_pipeline)
    server = build_server(("127.0.0.1", 0), manager, "secret")
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    try:
        try:
            _post(base + "/api/jobs", "wrong", "https://v.douyin.com/abc/")
            raise AssertionError("wrong access key unexpectedly accepted")
        except HTTPError as exc:
            assert exc.code == 403
        try:
            _post(base + "/api/jobs", "secret", "https://v.douyin.com.evil.test/abc/")
            raise AssertionError("untrusted domain unexpectedly accepted")
        except HTTPError as exc:
            assert exc.code == 400
    finally:
        server.shutdown()
        server.server_close()


def test_web_accepts_bilibili_link(tmp_path):
    manager = JobManager(tmp_path, runner=_fake_pipeline, start_worker=False)
    job = manager.submit("https://www.bilibili.com/video/BV1vkWbzSEUh/?p=2")
    assert job.share_text.startswith("https://www.bilibili.com/")


def test_client_messages_do_not_expose_local_paths(tmp_path):
    manager = JobManager(tmp_path, runner=_fake_pipeline, start_worker=False)
    drive = "X:"
    assert manager._safe_progress(r"正在加载本机语音模型：" + drive + r"\demo\input") == (
        "正在加载本机语音模型…"
    )
    error = manager._safe_error(PipelineError(r"下载失败。日志：" + drive + r"\output\demo.txt"))
    assert (drive + r"\output") not in error
    assert "本机日志" in error
