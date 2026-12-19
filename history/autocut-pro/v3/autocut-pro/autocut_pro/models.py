"""AutoCut Pro 数据模型定义。"""

from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field


class WordToken(BaseModel):
    """词级时间戳单元。"""

    word: str
    start: float
    end: float
    probability: float = 1.0


class Segment(BaseModel):
    """时间轴片段（语音子句或静音片段）。"""

    id: int
    kind: Literal["speech", "silence"]
    start: float
    end: float
    text: str = ""
    words: list[WordToken] = Field(default_factory=list)
    tags: list[str] = Field(default_factory=list)
    auto_keep: bool = True
    keep: bool = True
    reason: str = ""
    duplicate_of: int | None = None
    similarity: float | None = None
    manual_override: bool = False


class RoughCutConfig(BaseModel):
    """智能粗剪检测参数配置。"""

    enable_silence_cut: bool = True
    silence_threshold_sec: float = 0.8
    enable_filler_cut: bool = True
    custom_fillers: list[str] = Field(default_factory=list)
    enable_repeat_cut: bool = True
    repeat_similarity: float = 0.65
    repeat_window: int = 3
    repeat_max_gap_sec: float = 15.0


class RoughCutStats(BaseModel):
    """粗剪效果与交互步数统计。"""

    original_duration: float
    kept_duration: float
    removed_duration: float
    saved_ratio: float
    total_segments: int
    kept_segments: int
    cut_silence_count: int
    cut_filler_count: int
    cut_repeat_count: int
    upstream_manual_clicks: int
    pro_manual_clicks: int
    click_reduction_ratio: float


class TranscribeConfig(BaseModel):
    """语音转录与加速引擎配置。"""

    model_size: str = "small"
    device: str = "cuda"
    compute_type: str = "float16"
    language: str = "zh"
    beam_size: int = 5
    batched: bool = False
    batch_size: int = 8
    initial_prompt: str = "以下是简体中文普通话。"


class ExportOptions(BaseModel):
    """视频导出参数配置。"""

    use_nvenc: bool = True
    burn_subtitles: bool = False
    pad_sec: float = 0.06
    merge_gap_sec: float = 0.20
    crf: int = 20
    audio_fade_ms: int = 12
    normalize_audio: bool = True
    subtitle_style: Literal["classic", "highlight", "minimal"] = "classic"
    max_subtitle_chars: int = 18
    strip_trailing_punct: bool = True


class VideoInfo(BaseModel):
    """媒体文件基础元信息。"""

    path: str
    filename: str
    duration: float
    width: int
    height: int
    fps: float
    has_audio: bool
    bitrate_kbps: int = 0


class ProjectState(BaseModel):
    """Web 工作台项目完整状态。"""

    project_id: str
    video: VideoInfo
    waveform_peaks: list[float]
    transcribe_metrics: dict[str, Any]
    config: RoughCutConfig
    segments: list[Segment]
    stats: RoughCutStats
    last_export: dict[str, Any] | None = None
