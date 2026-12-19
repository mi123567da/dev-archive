"""Silero VAD 单例加载与修复版语音区间后处理。"""

from __future__ import annotations

from typing import Any

import numpy as np
import torch

_VAD_MODEL: Any = None


def get_vad_model() -> Any:
    """单例加载 Silero VAD 模型，避免重复初始化开销。"""
    global _VAD_MODEL
    if _VAD_MODEL is None:
        from silero_vad import load_silero_vad

        _VAD_MODEL = load_silero_vad()
    return _VAD_MODEL


def postprocess_vad_segments(
    raw_segments: list[dict[str, float]],
    total_dur: float,
    merge_gap_sec: float = 0.35,
    min_speech_sec: float = 0.25,
    pad_head_sec: float = 0.12,
    pad_tail_sec: float = 0.12,
) -> list[dict[str, float]]:
    """对原始 VAD 区间进行“先合并短停顿、再滤极短噪、最后防重叠扩展”的后处理。

    相比原版 AutoCut 先删短段再合并的顺序，先合并相邻语音岛可避免漏掉句首短语。
    """
    if not raw_segments or total_dur <= 0.0:
        return []

    ordered = sorted(
        (
            {
                "start": max(0.0, float(seg["start"])),
                "end": min(total_dur, float(seg["end"])),
            }
            for seg in raw_segments
            if float(seg["end"]) > float(seg["start"])
        ),
        key=lambda item: item["start"],
    )
    if not ordered:
        return []

    # 1. 先合并间距 <= merge_gap_sec 的相邻语音岛
    merged: list[dict[str, float]] = [dict(ordered[0])]
    for seg in ordered[1:]:
        prev = merged[-1]
        if seg["start"] - prev["end"] <= merge_gap_sec:
            prev["end"] = max(prev["end"], seg["end"])
        else:
            merged.append(dict(seg))

    # 2. 再过滤长度小于 min_speech_sec 的极短杂音
    filtered = [seg for seg in merged if (seg["end"] - seg["start"]) >= min_speech_sec]
    if not filtered:
        return []

    # 3. 头尾微扩展，并防止与相邻段重叠
    padded: list[dict[str, float]] = []
    for idx, seg in enumerate(filtered):
        prev_end = padded[-1]["end"] if padded else 0.0
        next_start = filtered[idx + 1]["start"] if idx + 1 < len(filtered) else total_dur
        new_start = max(0.0, prev_end, seg["start"] - pad_head_sec)
        new_end = min(total_dur, next_start, seg["end"] + pad_tail_sec)
        if new_end > new_start:
            padded.append({"start": round(new_start, 3), "end": round(new_end, 3)})

    return padded


def detect_speech_segments(
    audio_np: np.ndarray,
    sr: int = 16000,
    threshold: float = 0.45,
    merge_gap_sec: float = 0.35,
    min_speech_sec: float = 0.25,
    pad_head_sec: float = 0.12,
    pad_tail_sec: float = 0.12,
) -> list[dict[str, float]]:
    """使用 Silero VAD 检测语音区间并执行无损后处理。"""
    if audio_np.size == 0:
        return []

    from silero_vad import get_speech_timestamps

    total_dur = audio_np.size / float(sr)
    vad_model = get_vad_model()
    tensor = torch.from_numpy(audio_np.astype(np.float32, copy=False))
    raw_segments = get_speech_timestamps(
        tensor,
        vad_model,
        sampling_rate=sr,
        return_seconds=True,
        threshold=threshold,
        min_speech_duration_ms=150,
        min_silence_duration_ms=250,
    )
    return postprocess_vad_segments(
        raw_segments=raw_segments,
        total_dur=total_dur,
        merge_gap_sec=merge_gap_sec,
        min_speech_sec=min_speech_sec,
        pad_head_sec=pad_head_sec,
        pad_tail_sec=pad_tail_sec,
    )


def group_vad_macro_chunks(
    vad_segments: list[dict[str, float]],
    max_chunk_sec: float = 28.0,
    break_gap_sec: float = 0.8,
) -> list[dict[str, float]]:
    """将连续 VAD 语音段分组为不超过 max_chunk_sec 的解码宏块，兼顾上下文与静音跳过。"""
    if not vad_segments:
        return []

    ordered = sorted(vad_segments, key=lambda item: item["start"])
    # 先把单个超过 max_chunk_sec 的超长语音段切分成严格 <= max_chunk_sec 的子块，避免被批处理管道截断
    normalized: list[dict[str, float]] = []
    for seg in ordered:
        s = float(seg["start"])
        e = float(seg["end"])
        if e <= s:
            continue
        while e - s > max_chunk_sec:
            split_end = round(s + max_chunk_sec, 3)
            normalized.append({"start": round(s, 3), "end": split_end})
            s = split_end
        if e > s:
            normalized.append({"start": round(s, 3), "end": round(e, 3)})

    if not normalized:
        return []

    chunks: list[dict[str, float]] = [dict(normalized[0])]
    for seg in normalized[1:]:
        cur = chunks[-1]
        gap = seg["start"] - cur["end"]
        projected_len = seg["end"] - cur["start"]
        if gap <= break_gap_sec and projected_len <= max_chunk_sec:
            cur["end"] = max(cur["end"], seg["end"])
        else:
            chunks.append(dict(seg))

    return chunks
