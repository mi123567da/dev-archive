"""Faster-Whisper 单例缓存、词级时间戳转录与原子分句引擎。"""

from __future__ import annotations

import os
import re
import time
from pathlib import Path
from typing import Any

import opencc

from autocut_pro.engine.audio import compute_waveform_peaks, decode_audio_16k, probe_video
from autocut_pro.engine.vad import detect_speech_segments, group_vad_macro_chunks
from autocut_pro.models import Segment, TranscribeConfig, VideoInfo, WordToken

_CC_T2S = opencc.OpenCC("t2s")
_MODEL_CACHE: dict[tuple[str, str, str], Any] = {}

_HARD_END_CHARS = ("。", "！", "？", "；", "!", "?", ";")
_COMMA_CHARS = ("，", ",", "、")
_SHORT_FILLERS = {
    "嗯",
    "啊",
    "呃",
    "额",
    "哦",
    "诶",
    "唉",
    "唔",
    "呐",
    "嘛",
    "恩",
    "那个",
    "这个",
    "就是",
    "就是说",
    "然后呢",
    "对吧",
    "其实吧",
    "怎么说",
    "怎么说呢",
    "uh",
    "um",
    "erm",
    "ah",
    "like",
    "youknow",
}


def get_whisper_model(model_size: str, device: str, compute_type: str) -> tuple[Any, float]:
    """按 (model_size, device, compute_type) 缓存并返回 Faster-Whisper 模型及加载耗时。"""
    key = (model_size, device, compute_type)
    if key in _MODEL_CACHE:
        return _MODEL_CACHE[key], 0.0

    from faster_whisper import WhisperModel

    t0 = time.perf_counter()
    try:
        model = WhisperModel(
            model_size,
            device=device,
            compute_type=compute_type,
            local_files_only=True,
        )
    except Exception:
        model = WhisperModel(
            model_size,
            device=device,
            compute_type=compute_type,
            local_files_only=False,
        )
    load_sec = time.perf_counter() - t0
    _MODEL_CACHE[key] = model
    return model, load_sec


def clear_model_cache() -> None:
    """清理内存中的模型缓存（用于独立基准测试冷启动）。"""
    _MODEL_CACHE.clear()


def _normalize_clause(text: str) -> str:
    return re.sub(r"[\s\W_]+", "", text, flags=re.UNICODE).lower()


def _should_split_after_word(cur_words: list[WordToken], token_text: str) -> bool:
    stripped = token_text.strip()
    if not stripped:
        return False

    if stripped.endswith(_HARD_END_CHARS):
        return True

    if stripped.endswith(".") and not re.search(r"\d\.$", stripped):
        return True

    if stripped.endswith(_COMMA_CHARS):
        joined = "".join(w.word for w in cur_words)
        norm = _normalize_clause(joined)
        if len(norm) >= 4 or norm in _SHORT_FILLERS:
            return True

    return False


def build_atomic_segments(
    words: list[WordToken],
    total_duration: float,
    pause_split_sec: float = 0.35,
    min_silence_sec: float = 0.25,
    filler_pause_split_sec: float = 0.16,
) -> list[Segment]:
    """按词间停顿、句首口癖微停顿与标点拆分为原子语音子句，并在间隙自动插入静音片段。"""
    speech_raw: list[tuple[float, float, str, list[WordToken]]] = []

    def _flush(buf: list[WordToken]) -> None:
        if not buf:
            return
        text = _CC_T2S.convert("".join(w.word for w in buf)).strip()
        if not text:
            return
        start = round(max(0.0, buf[0].start), 3)
        end = round(min(total_duration, max(start + 0.05, buf[-1].end)), 3)
        speech_raw.append((start, end, text, list(buf)))

    cur_words: list[WordToken] = []
    for raw_w in words:
        w_text = _CC_T2S.convert(raw_w.word)
        if not w_text or not w_text.strip():
            continue

        start = max(0.0, min(total_duration, float(raw_w.start)))
        end = max(start, min(total_duration, float(raw_w.end)))
        token = WordToken(
            word=w_text,
            start=round(start, 3),
            end=round(end, 3),
            probability=round(float(raw_w.probability), 4),
        )

        if cur_words:
            gap = token.start - cur_words[-1].end
            cur_norm = _normalize_clause("".join(w.word for w in cur_words))
            # 句首口癖词后只要存在 >= 0.16s 微停顿，立即独立成段以便精准裁剪
            if gap >= pause_split_sec or (
                cur_norm in _SHORT_FILLERS and gap >= filler_pause_split_sec
            ):
                _flush(cur_words)
                cur_words = []

        cur_words.append(token)
        if _should_split_after_word(cur_words, w_text):
            _flush(cur_words)
            cur_words = []

    if cur_words:
        _flush(cur_words)

    # 填充片头、句间、片尾超阈值静音片段
    segments: list[Segment] = []
    seg_id = 1
    cursor = 0.0

    for start, end, text, seg_words in speech_raw:
        if start - cursor >= min_silence_sec:
            segments.append(
                Segment(
                    id=seg_id,
                    kind="silence",
                    start=round(cursor, 3),
                    end=round(start, 3),
                    text=f"[静音 {start - cursor:.2f}s]",
                )
            )
            seg_id += 1
        segments.append(
            Segment(
                id=seg_id,
                kind="speech",
                start=start,
                end=end,
                text=text,
                words=seg_words,
            )
        )
        seg_id += 1
        cursor = max(cursor, end)

    if total_duration - cursor >= min_silence_sec:
        segments.append(
            Segment(
                id=seg_id,
                kind="silence",
                start=round(cursor, 3),
                end=round(total_duration, 3),
                text=f"[静音 {total_duration - cursor:.2f}s]",
            )
        )

    return segments


def _collect_words_from_segments(
    fw_segments: Any,
    offset_sec: float = 0.0,
) -> list[WordToken]:
    words: list[WordToken] = []
    for seg in fw_segments:
        seg_words = getattr(seg, "words", None)
        if seg_words:
            for w in seg_words:
                words.append(
                    WordToken(
                        word=w.word,
                        start=float(w.start) + offset_sec,
                        end=float(w.end) + offset_sec,
                        probability=float(getattr(w, "probability", 1.0) or 1.0),
                    )
                )
        elif getattr(seg, "text", "").strip():
            words.append(
                WordToken(
                    word=seg.text.strip(),
                    start=float(seg.start) + offset_sec,
                    end=float(seg.end) + offset_sec,
                    probability=1.0,
                )
            )
    return words


def transcribe_video(
    video_path: Path | str,
    cfg: TranscribeConfig | None = None,
    min_silence_sec: float = 0.25,
) -> tuple[list[Segment], VideoInfo, list[float], dict[str, Any]]:
    """执行单次解码 -> Silero VAD -> Faster-Whisper 转录 -> 原子分句全流程。"""
    config = cfg or TranscribeConfig()
    path = Path(os.path.abspath(video_path))

    t_all0 = time.perf_counter()
    video_info = probe_video(path)

    t_dec0 = time.perf_counter()
    audio_np, audio_dur = decode_audio_16k(path)
    waveform_peaks = compute_waveform_peaks(audio_np, num_bins=400)
    decode_sec = time.perf_counter() - t_dec0

    effective_dur = max(video_info.duration, audio_dur)
    if video_info.duration <= 0.0 and audio_dur > 0.0:
        video_info.duration = round(audio_dur, 3)

    t_vad0 = time.perf_counter()
    vad_segments = detect_speech_segments(audio_np, sr=16000)
    vad_sec = time.perf_counter() - t_vad0
    vad_speech_sec = sum(s["end"] - s["start"] for s in vad_segments)

    model, load_sec = get_whisper_model(
        model_size=config.model_size,
        device=config.device,
        compute_type=config.compute_type,
    )

    t_tr0 = time.perf_counter()
    all_words: list[WordToken] = []
    detected_lang = config.language
    lang_prob = 1.0

    if audio_np.size > 0:
        macro_chunks = group_vad_macro_chunks(vad_segments, max_chunk_sec=28.0)
        if not macro_chunks:
            macro_chunks = group_vad_macro_chunks(
                [{"start": 0.0, "end": effective_dur}], max_chunk_sec=28.0
            )
        if config.batched:
            from faster_whisper import BatchedInferencePipeline

            pipeline = BatchedInferencePipeline(model=model)
            # 复用修复版 Silero VAD 生成的 macro_chunks，关闭内部重复 VAD 且避免漏掉句首短语
            fw_segments, info = pipeline.transcribe(
                audio_np,
                batch_size=config.batch_size,
                language=config.language,
                vad_filter=False,
                clip_timestamps=macro_chunks,
                word_timestamps=True,
                beam_size=config.beam_size,
                initial_prompt=config.initial_prompt,
                condition_on_previous_text=False,
            )
            all_words.extend(_collect_words_from_segments(fw_segments, offset_sec=0.0))
            detected_lang = getattr(info, "language", config.language)
            lang_prob = float(getattr(info, "language_probability", 1.0) or 1.0)
        else:
            for chunk in macro_chunks:
                s_idx = max(0, int(chunk["start"] * 16000))
                e_idx = min(audio_np.size, int(chunk["end"] * 16000))
                if e_idx <= s_idx:
                    continue
                fw_segments, info = model.transcribe(
                    audio_np[s_idx:e_idx],
                    language=config.language,
                    vad_filter=False,
                    word_timestamps=True,
                    beam_size=config.beam_size,
                    initial_prompt=config.initial_prompt,
                    condition_on_previous_text=False,
                )
                all_words.extend(_collect_words_from_segments(fw_segments, offset_sec=chunk["start"]))
                detected_lang = getattr(info, "language", config.language)
                lang_prob = float(getattr(info, "language_probability", 1.0) or 1.0)

    transcribe_sec = time.perf_counter() - t_tr0
    segments = build_atomic_segments(
        words=all_words,
        total_duration=effective_dur,
        pause_split_sec=0.35,
        min_silence_sec=min_silence_sec,
    )
    total_sec = time.perf_counter() - t_all0

    metrics: dict[str, Any] = {
        "decode_sec": round(decode_sec, 3),
        "vad_sec": round(vad_sec, 3),
        "model_load_sec": round(load_sec, 3),
        "transcribe_sec": round(transcribe_sec, 3),
        "total_sec": round(total_sec, 3),
        "vad_segments_count": len(vad_segments),
        "vad_speech_sec": round(vad_speech_sec, 2),
        "speech_ratio": round((vad_speech_sec / effective_dur) if effective_dur > 0 else 0.0, 3),
        "model_size": config.model_size,
        "device": config.device,
        "compute_type": config.compute_type,
        "batched": config.batched,
        "detected_language": detected_lang,
        "language_probability": round(lang_prob, 4),
    }
    return segments, video_info, waveform_peaks, metrics
