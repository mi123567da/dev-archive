"""全链路端到端测试：转录 -> 智能分析 -> NVENC + 硬字幕导出 -> Web API。"""

from __future__ import annotations

import io
import json
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

from fastapi.testclient import TestClient

from autocut_pro.engine.analyzer import analyze_segments
from autocut_pro.engine.audio import probe_video
from autocut_pro.engine.cutter import (
    export_autocut_md,
    export_cut_srt,
    export_cut_video,
    export_edl_json,
    export_fcpxml,
    merge_keep_intervals,
)
from autocut_pro.engine.transcriber import transcribe_video
from autocut_pro.models import (
    ExportOptions,
    ProjectState,
    RoughCutConfig,
    TranscribeConfig,
)
from autocut_pro.web.server import app


def test_full_pipeline_and_nvenc_burn_subtitles(tmp_path: Path) -> None:
    sample = Path(os.path.abspath("tmp/smoke_test/sample_talk.mp4"))
    assert sample.is_file()

    t_cfg = TranscribeConfig(model_size="small", compute_type="float16", language="zh")
    r_cfg = RoughCutConfig(silence_threshold_sec=0.8, repeat_similarity=0.65)
    raw_segs, video_info, peaks, metrics = transcribe_video(sample, cfg=t_cfg)

    assert len(peaks) == 400
    assert metrics["vad_segments_count"] >= 3
    assert any("大家好" in s.text for s in raw_segs)

    analyzed, stats = analyze_segments(raw_segs, r_cfg, video_info.duration)
    assert stats.kept_duration < stats.original_duration
    assert stats.cut_silence_count >= 4
    assert stats.cut_filler_count >= 1

    out_mp4 = tmp_path / "sample_pro_cut.mp4"
    opts = ExportOptions(use_nvenc=True, burn_subtitles=True)
    cut_meta = export_cut_video(sample, analyzed, out_mp4, opts)

    assert out_mp4.is_file() and out_mp4.stat().st_size > 10_000
    assert cut_meta["encoder_used"] in ("h264_nvenc", "h264_mf", "libx264")
    assert cut_meta["burn_subtitles"] is True
    out_info = probe_video(out_mp4)
    assert out_info.has_audio is True
    assert 10.0 < out_info.duration < video_info.duration

    intervals = merge_keep_intervals(analyzed, video_info.duration)
    subs = cut_meta["remapped_subtitles"]
    srt_path = export_cut_srt(subs, tmp_path / "out.srt")
    md_path = export_autocut_md(sample.name, srt_path.name, analyzed, tmp_path / "out.md")
    state = ProjectState(
        project_id="test_e2e",
        video=video_info,
        waveform_peaks=peaks,
        transcribe_metrics=metrics,
        config=r_cfg,
        segments=analyzed,
        stats=stats,
    )
    edl_path = export_edl_json(state, intervals, subs, tmp_path / "out.edl.json")
    xml_path = export_fcpxml(video_info, intervals, tmp_path / "out.xml")

    assert srt_path.is_file() and "大家好" in srt_path.read_text(encoding="utf-8")
    assert md_path.is_file() and "- [x] <-- Mark if you are done editing." in md_path.read_text(encoding="utf-8")
    assert edl_path.is_file() and xml_path.is_file()
    assert "<xmeml" in xml_path.read_text(encoding="utf-8")


def test_batched_transcribe_reuses_repaired_vad_and_keeps_opening() -> None:
    """验证 Batched 模式复用修复版 VAD 后仍完整保留句首“大家好”。"""
    sample = Path(os.path.abspath("tmp/smoke_test/sample_talk.mp4"))
    assert sample.is_file()
    t_cfg = TranscribeConfig(model_size="small", compute_type="float16", language="zh", batched=True)
    raw_segs, _, _, metrics = transcribe_video(sample, cfg=t_cfg, min_silence_sec=0.25)
    assert metrics["batched"] is True
    assert any("大家好" in s.text for s in raw_segs)
    assert any(s.kind == "silence" for s in raw_segs)


def test_web_api_endpoints_end_to_end() -> None:
    client = TestClient(app)

    r_root = client.get("/")
    assert r_root.status_code == 200
    assert "AutoCut Pro" in r_root.text

    r_health = client.get("/api/health")
    assert r_health.status_code == 200
    assert r_health.json()["status"] == "ok"

    r_samples = client.get("/api/samples")
    assert r_samples.status_code == 200
    samples = r_samples.json()["samples"]
    assert len(samples) >= 1

    r_load = client.post(
        "/api/projects/load",
        data={
            "sample_path": "tmp/smoke_test/sample_talk.mp4",
            "model_size": "small",
            "compute_type": "float16",
        },
    )
    assert r_load.status_code == 200
    proj = r_load.json()
    pid = proj["project_id"]
    assert len(proj["segments"]) >= 5

    try:
        r_get = client.get(f"/api/projects/{pid}")
        assert r_get.status_code == 200

        r_re = client.post(
            f"/api/projects/{pid}/reanalyze",
            json={"silence_threshold_sec": 0.4, "repeat_similarity": 0.7},
        )
        assert r_re.status_code == 200
        assert r_re.json()["config"]["silence_threshold_sec"] == 0.4

        first_id = proj["segments"][0]["id"]
        r_patch = client.patch(
            f"/api/projects/{pid}/segments",
            json={"updates": [{"id": first_id, "keep": False}]},
        )
        assert r_patch.status_code == 200
        assert r_patch.json()["segments"][0]["keep"] is False
        assert r_patch.json()["segments"][0]["manual_override"] is True

        # preserve_manual=true 调参数时不应覆盖人工操作
        r_re2 = client.post(
            f"/api/projects/{pid}/reanalyze?preserve_manual=true",
            json={"silence_threshold_sec": 0.8, "repeat_similarity": 0.65},
        )
        assert r_re2.status_code == 200
        assert r_re2.json()["segments"][0]["keep"] is False

        # 测试批量恢复 AI 默认建议与历史项目接口
        r_batch = client.post(
            f"/api/projects/{pid}/segments/batch",
            json={"action": "apply_auto"},
        )
        assert r_batch.status_code == 200
        assert r_batch.json()["segments"][0]["keep"] is True

        r_hist = client.get("/api/projects")
        assert r_hist.status_code == 200
        assert any(p["project_id"] == pid for p in r_hist.json()["projects"])

        r_media = client.get(
            f"/api/projects/{pid}/media",
            headers={"Range": "bytes=0-1023"},
        )
        assert r_media.status_code in (200, 206)

        r_exp = client.post(
            f"/api/projects/{pid}/export",
            json={"use_nvenc": True, "burn_subtitles": False, "subtitle_style": "minimal"},
        )
        assert r_exp.status_code == 200
        exp_data = r_exp.json()
        assert exp_data["files"]["mp4"].endswith(".mp4")
        assert exp_data["files"]["ass"].endswith(".ass")
        assert exp_data["zip_url"].endswith("/export.zip")

        # 验证片段起止时间微调、last_export 持久化恢复、ZIP 打包与项目删除
        r_nudge = client.patch(
            f"/api/projects/{pid}/segments",
            json={"updates": [{"id": first_id, "start": 0.05, "end": proj["segments"][0]["end"]}]},
        )
        assert r_nudge.status_code == 200
        assert r_nudge.json()["segments"][0]["start"] == 0.05

        r_get2 = client.get(f"/api/projects/{pid}")
        assert r_get2.status_code == 200
        assert r_get2.json()["last_export"]["files"]["mp4"] == exp_data["files"]["mp4"]

        r_dl = client.get(exp_data["files"]["mp4"])
        assert r_dl.status_code == 200
        assert len(r_dl.content) > 10_000

        r_zip = client.get(exp_data["zip_url"])
        assert r_zip.status_code == 200
        with zipfile.ZipFile(io.BytesIO(r_zip.content), "r") as zf:
            names = zf.namelist()
            assert any(n.endswith(".mp4") for n in names)
            assert any(n.endswith(".srt") for n in names)
            assert any(n.endswith(".ass") for n in names)
            assert any(n.endswith(".xml") for n in names)

        r_del = client.delete(f"/api/projects/{pid}")
        assert r_del.status_code == 200
        assert r_del.json()["deleted"] is True
        assert client.get(f"/api/projects/{pid}").status_code == 404
    finally:
        # 清理测试创建的临时 Web 项目目录
        proj_dir = Path("tmp/web_projects") / pid
        if proj_dir.exists():
            shutil.rmtree(proj_dir, ignore_errors=True)


def test_cli_batch_command_e2e(tmp_path: Path) -> None:
    sample = Path(os.path.abspath("tmp/smoke_test/sample_talk.mp4"))
    assert sample.is_file()
    in_dir = tmp_path / "inputs"
    out_dir = tmp_path / "outputs"
    in_dir.mkdir()
    shutil.copy2(sample, in_dir / "clip_01.mp4")

    res = subprocess.run(
        [
            sys.executable,
            "-m",
            "autocut_pro",
            "batch",
            str(in_dir),
            "--out-dir",
            str(out_dir),
            "--batched",
            "--subtitle-style",
            "highlight",
        ],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    assert res.returncode == 0, res.stderr
    summary_file = out_dir / "batch_summary.json"
    assert summary_file.is_file()
    summary = json.loads(summary_file.read_text(encoding="utf-8"))
    assert summary["processed_count"] == 1
    assert (out_dir / "clip_01_pro_cut.mp4").is_file()
    assert (out_dir / "clip_01_pro_cut.ass").is_file()
