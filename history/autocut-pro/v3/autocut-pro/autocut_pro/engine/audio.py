"""统一媒体探测、单次 16kHz 音频解码与波形包络计算。"""

from __future__ import annotations

import os
from pathlib import Path

import av
import numpy as np

from autocut_pro.models import VideoInfo


def probe_video(video_path: Path | str) -> VideoInfo:
    """使用 PyAV 探测媒体分辨率、帧率、时长与音轨状态。"""
    path = Path(os.path.abspath(video_path))
    with av.open(str(path)) as container:
        duration = 0.0
        if container.duration is not None and container.duration > 0:
            duration = float(container.duration / av.time_base)

        width = 0
        height = 0
        fps = 0.0
        if container.streams.video:
            v_stream = container.streams.video[0]
            width = int(v_stream.width or 0)
            height = int(v_stream.height or 0)
            rate = v_stream.average_rate or v_stream.guessed_rate
            if rate is not None:
                fps = float(rate)
            if duration <= 0.0 and v_stream.duration is not None and v_stream.time_base is not None:
                duration = float(v_stream.duration * v_stream.time_base)

        has_audio = bool(container.streams.audio)
        if duration <= 0.0 and has_audio:
            a_stream = container.streams.audio[0]
            if a_stream.duration is not None and a_stream.time_base is not None:
                duration = float(a_stream.duration * a_stream.time_base)

        bitrate_kbps = 0
        if container.bit_rate is not None and container.bit_rate > 0:
            bitrate_kbps = int(round(container.bit_rate / 1000.0))

    if bitrate_kbps <= 0 and duration > 0.0 and path.is_file():
        bitrate_kbps = int(round(path.stat().st_size * 8.0 / duration / 1000.0))

    return VideoInfo(
        path=str(path),
        filename=path.name,
        duration=round(max(0.0, duration), 3),
        width=width,
        height=height,
        fps=round(fps, 3),
        has_audio=has_audio,
        bitrate_kbps=max(0, bitrate_kbps),
    )


def decode_audio_16k(video_path: Path | str) -> tuple[np.ndarray, float]:
    """单次解码为 16kHz 单声道 float32 PCM 数组，并返回 (audio_np, duration_sec)。"""
    path = Path(os.path.abspath(video_path))
    chunks: list[np.ndarray] = []

    with av.open(str(path)) as container:
        if not container.streams.audio:
            return np.zeros(0, dtype=np.float32), 0.0

        resampler = av.AudioResampler(format="flt", layout="mono", rate=16000)
        for frame in container.decode(audio=0):
            for resampled in resampler.resample(frame):
                arr = resampled.to_ndarray()
                chunks.append(arr.reshape(-1).astype(np.float32, copy=False))
        # 刷新重采样器尾部缓存，避免丢失末尾采样
        for resampled in resampler.resample(None):
            arr = resampled.to_ndarray()
            chunks.append(arr.reshape(-1).astype(np.float32, copy=False))

    if not chunks:
        return np.zeros(0, dtype=np.float32), 0.0

    audio_np = np.concatenate(chunks).astype(np.float32, copy=False)
    audio_dur = len(audio_np) / 16000.0
    return audio_np, float(audio_dur)


def compute_waveform_peaks(audio_np: np.ndarray, num_bins: int = 400) -> list[float]:
    """计算归一化音频波形包络，供前端时间轴绘制。"""
    if num_bins <= 0:
        return []
    if audio_np.size == 0:
        return [0.0] * num_bins

    total = audio_np.size
    edges = np.linspace(0, total, num_bins + 1, dtype=np.int64)
    raw_vals = np.zeros(num_bins, dtype=np.float32)

    for idx in range(num_bins):
        start_i = int(edges[idx])
        end_i = int(edges[idx + 1])
        if end_i <= start_i:
            end_i = min(total, start_i + 1)
        slice_arr = audio_np[start_i:end_i]
        if slice_arr.size == 0:
            continue
        abs_slice = np.abs(slice_arr)
        rms = float(np.sqrt(np.mean(abs_slice * abs_slice)))
        peak = float(np.max(abs_slice))
        raw_vals[idx] = 0.65 * rms + 0.35 * peak

    max_val = float(np.max(raw_vals))
    if max_val <= 1e-8:
        return [0.0] * num_bins

    norm_vals = np.clip(raw_vals / max_val, 0.0, 1.0)
    return [round(float(v), 4) for v in norm_vals]
