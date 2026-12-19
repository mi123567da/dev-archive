"""裁剪导出引擎单元测试：硬件编码探测、防串音、ASS 样式与响度均衡导出。"""

from __future__ import annotations

import os
from pathlib import Path

from autocut_pro.engine.audio import probe_video
from autocut_pro.engine.cutter import (
    _select_hw_bitrate,
    export_cut_video,
    format_subtitle_text,
    merge_keep_intervals,
    probe_hardware_encoder,
    write_ass_subtitles,
)
from autocut_pro.models import ExportOptions, Segment


def test_probe_hardware_encoder_structure() -> None:
    res = probe_hardware_encoder()
    assert res["best_encoder"] in ("h264_nvenc", "h264_mf", "h264_qsv", "h264_amf", "libx264")
    assert isinstance(res["available_encoders"], list) and len(res["available_encoders"]) >= 1
    assert "libx264" in res["available_encoders"]
    assert isinstance(res["probe_notes"], dict)


def test_merge_keep_intervals_prevents_bleed_into_deleted_speech() -> None:
    """相邻已删口癖语音段紧贴保留段时，micro-pad 不应跨入中点造成串音。"""
    segs = [
        Segment(id=1, kind="speech", start=1.00, end=1.40, text="嗯", keep=False),
        Segment(id=2, kind="speech", start=1.42, end=3.00, text="今天我们开始", keep=True),
        Segment(id=3, kind="speech", start=3.02, end=3.50, text="那个", keep=False),
    ]
    ivs = merge_keep_intervals(segs, total_duration=4.0, pad_sec=0.06, merge_gap_sec=0.20)
    assert len(ivs) == 1
    assert ivs[0][0] >= 1.41
    assert ivs[0][1] <= 3.01


def test_write_ass_subtitles_presets(tmp_path: Path) -> None:
    subs = [{"index": 1, "start": 0.0, "end": 1.5, "text": "字幕样式测试"}]
    p_classic = tmp_path / "classic.ass"
    p_highlight = tmp_path / "highlight.ass"
    p_minimal = tmp_path / "minimal.ass"

    write_ass_subtitles(subs, p_classic, style="classic")
    write_ass_subtitles(subs, p_highlight, style="highlight")
    write_ass_subtitles(subs, p_minimal, style="minimal")

    assert "&H00FFFFFF" in p_classic.read_text(encoding="utf-8")
    assert "&H0000D7FF" in p_highlight.read_text(encoding="utf-8")
    assert "BorderStyle" in p_minimal.read_text(encoding="utf-8")
    assert ",3,6,0," in p_minimal.read_text(encoding="utf-8")


def test_export_with_fade_and_loudnorm_real_sample(tmp_path: Path) -> None:
    sample = Path(os.path.abspath("tmp/smoke_test/sample_talk.mp4"))
    assert sample.is_file()
    segs = [
        Segment(id=1, kind="speech", start=0.0, end=2.2, text="大家好", keep=True),
        Segment(id=2, kind="silence", start=2.2, end=3.4, text="[静音]", keep=False),
        Segment(id=3, kind="speech", start=3.4, end=6.0, text="欢迎测试", keep=True),
    ]
    out_mp4 = tmp_path / "fade_loudnorm.mp4"
    meta = export_cut_video(
        sample,
        segs,
        out_mp4,
        ExportOptions(
            use_nvenc=True,
            burn_subtitles=True,
            audio_fade_ms=12,
            normalize_audio=True,
            subtitle_style="highlight",
        ),
    )
    assert out_mp4.is_file() and out_mp4.stat().st_size > 10_000
    assert meta["audio_fade_ms"] == 12
    assert meta["normalize_audio"] is True
    assert meta["subtitle_style"] == "highlight"
    info = probe_video(out_mp4)
    assert info.has_audio is True and 4.0 < info.duration < 6.0


def test_adaptive_hw_bitrate_respects_source() -> None:
    assert _select_hw_bitrate(1280, 720, source_bitrate_kbps=0) == "3500k"
    assert _select_hw_bitrate(1280, 720, source_bitrate_kbps=2000) == "2300k"
    assert _select_hw_bitrate(1280, 720, source_bitrate_kbps=5000) == "3500k"
    assert _select_hw_bitrate(1920, 1080, source_bitrate_kbps=400) == "1200k"


def test_format_subtitle_text_wrap_and_punct() -> None:
    short = format_subtitle_text("大家好，欢迎来到系统测试。", max_chars=18, strip_trailing_punct=True)
    assert short == "大家好，欢迎来到系统测试"

    keep_q = format_subtitle_text("今天讲什么？", max_chars=18, strip_trailing_punct=True)
    assert keep_q.endswith("？")

    long_text = format_subtitle_text(
        "我们通过单次解码与硬件加速显著缩短了成片导出耗时。",
        max_chars=14,
        strip_trailing_punct=True,
    )
    assert "\n" in long_text
    assert not long_text.endswith("。")

    phrase = "抗战时期，学者云集，图书馆的读者越来越多。" * 4
    rows = format_subtitle_text(phrase, max_chars=18).splitlines()
    assert max(map(len, rows)) <= 18
    assert "".join(rows) == phrase.rstrip("。")
