"""Silero VAD 修复版后处理与实音频验证测试。"""

from __future__ import annotations

from pathlib import Path

from autocut_pro.engine.audio import decode_audio_16k
from autocut_pro.engine.vad import (
    detect_speech_segments,
    group_vad_macro_chunks,
    postprocess_vad_segments,
)


def test_postprocess_preserves_short_opening_before_filtering() -> None:
    """验证先合并短停顿、再删极短噪声，避免漏掉 0.7s 句首短语。"""
    raw = [
        {"start": 0.10, "end": 0.80},  # 0.70s 句首（原版 < 1.0s 会被直接删掉）
        {"start": 1.10, "end": 4.90},  # 与前段仅间隔 0.30s <= merge_gap_sec(0.35s)
        {"start": 6.50, "end": 6.65},  # 0.15s 孤立短噪声（< min_speech_sec 0.25s）
        {"start": 8.00, "end": 10.50},
    ]
    res = postprocess_vad_segments(
        raw_segments=raw,
        total_dur=12.0,
        merge_gap_sec=0.35,
        min_speech_sec=0.25,
        pad_head_sec=0.10,
        pad_tail_sec=0.10,
    )
    assert len(res) == 2
    assert res[0]["start"] == 0.0
    assert res[0]["end"] == 5.0
    assert res[1]["start"] == 7.9
    assert res[1]["end"] == 10.6


def test_group_vad_macro_chunks_respects_gap_and_max_len() -> None:
    """验证宏块聚合在长静音断点与最大块长处切分。"""
    segs = [
        {"start": 0.0, "end": 10.0},
        {"start": 10.4, "end": 22.0},
        {"start": 22.3, "end": 31.0},  # 总长 31s > 28s，应切新块
        {"start": 33.5, "end": 36.0},  # 间隔 2.5s > 0.8s，应切新块
    ]
    chunks = group_vad_macro_chunks(segs, max_chunk_sec=28.0, break_gap_sec=0.8)
    assert len(chunks) == 3
    assert chunks[0] == {"start": 0.0, "end": 22.0}
    assert chunks[1] == {"start": 22.3, "end": 31.0}
    assert chunks[2] == {"start": 33.5, "end": 36.0}


def test_group_vad_macro_chunks_splits_oversized_single_segment() -> None:
    """验证单个超过 28s 的超长语音段会被切分为严格 <= 28s 的宏块。"""
    segs = [{"start": 1.0, "end": 61.0}]
    chunks = group_vad_macro_chunks(segs, max_chunk_sec=28.0, break_gap_sec=0.8)
    assert len(chunks) == 3
    assert all((c["end"] - c["start"]) <= 28.001 for c in chunks)
    assert chunks[0] == {"start": 1.0, "end": 29.0}
    assert chunks[1] == {"start": 29.0, "end": 57.0}
    assert chunks[2] == {"start": 57.0, "end": 61.0}


def test_real_smoke_audio_keeps_opening_phrase() -> None:
    """在真实 36.47s 中文测试音频上验证句首“大家好”所在区间被完整检出。"""
    sample = Path("tmp/smoke_test/sample_talk.mp4")
    audio_np, _ = decode_audio_16k(sample)
    segs = detect_speech_segments(audio_np, sr=16000)
    assert len(segs) >= 3
    assert segs[0]["start"] <= 0.25
    assert segs[0]["end"] >= 0.7
    chunks = group_vad_macro_chunks(segs)
    assert len(chunks) >= 1
    assert chunks[0]["start"] <= 0.25
    assert chunks[0]["end"] >= 4.8
