"""FFmpeg 滤镜管线 + NVENC 硬件加速剪辑与多格式工程导出。"""

from __future__ import annotations

import datetime
import json
import os
import math
import subprocess
import time
from functools import lru_cache
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Any
from xml.sax.saxutils import escape as xml_escape

import srt

from autocut_pro.engine.audio import probe_video
from autocut_pro.models import ExportOptions, ProjectState, Segment, VideoInfo

_ENCODER_CANDIDATES: tuple[str, ...] = (
    "h264_nvenc",
    "h264_mf",
    "h264_qsv",
    "h264_amf",
    "libx264",
)


@lru_cache(maxsize=1)
def probe_hardware_encoder() -> dict[str, Any]:
    """用 1 帧极速空输出真实探测本机可用硬件/软件 H.264 编码器，避免导出时盲试失败。"""
    available: list[str] = []
    probe_notes: dict[str, str] = {}
    for enc in _ENCODER_CANDIDATES:
        cmd = [
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "color=c=black:s=256x256:d=0.04",
            "-frames:v",
            "1",
            "-pix_fmt",
            "yuv420p",
            "-c:v",
            enc,
            "-f",
            "null",
            "-",
        ]
        try:
            res = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=10,
                check=False,
            )
            if res.returncode == 0:
                available.append(enc)
                probe_notes[enc] = "ok"
            else:
                probe_notes[enc] = (res.stderr or f"exit={res.returncode}").strip()[:160]
        except Exception as exc:
            probe_notes[enc] = str(exc)[:160]

    best = available[0] if available else "libx264"
    hw_encoders = [e for e in available if e != "libx264"]
    return {
        "best_encoder": best,
        "hw_available": bool(hw_encoders),
        "nvenc_available": "h264_nvenc" in available,
        "available_encoders": available or ["libx264"],
        "probe_notes": probe_notes,
    }


def _select_hw_bitrate(
    width: int,
    height: int,
    source_bitrate_kbps: int = 0,
) -> str:
    """结合分辨率上限与源视频码率计算目标硬件编码码率，避免成片体积无意义膨胀。"""
    pixels = max(0, width) * max(0, height)
    if pixels <= 1280 * 720:
        cap_kbps = 3500
    elif pixels <= 1920 * 1080:
        cap_kbps = 6000
    else:
        cap_kbps = 14000

    if source_bitrate_kbps > 0:
        target_kbps = min(cap_kbps, max(1200, int(round(source_bitrate_kbps * 1.15))))
        return f"{target_kbps}k"
    return f"{cap_kbps}k"


def _visual_width(text: str) -> float:
    return sum(0.55 if ord(ch) < 128 else 1.0 for ch in text)


def format_subtitle_text(
    text: str,
    max_chars: int = 18,
    strip_trailing_punct: bool = True,
) -> str:
    """口播字幕自动去句末逗号句号并按视觉宽度优雅折行。"""
    cleaned = " ".join(str(text).strip().split())
    if not cleaned:
        return ""
    if strip_trailing_punct:
        cleaned = cleaned.rstrip("，,。、；;")

    if max_chars <= 0:
        return cleaned
    # 平衡行宽，优先在标点处断行，长句允许超过两行。
    lines = []
    while _visual_width(cleaned) > max_chars:
        width = _visual_width(cleaned)
        target = width / math.ceil(width / max_chars)
        candidates = []
        used = 0.0
        for i, ch in enumerate(cleaned, 1):
            used += _visual_width(ch)
            if used > max_chars:
                break
            cost = abs(used - target)
            if ch in "，,。、；;：:！？!? ":
                cost -= 3
            if i < len(cleaned) and ch.isascii() and ch.isalnum() and cleaned[i].isascii() and cleaned[i].isalnum():
                cost += 3
            candidates.append((cost, i))
        split = min(candidates)[1]
        lines.append(cleaned[:split].strip())
        cleaned = cleaned[split:].strip()
    return "\n".join(lines + [cleaned])


def merge_keep_intervals(
    segments: list[Segment],
    total_duration: float,
    pad_sec: float = 0.06,
    merge_gap_sec: float = 0.20,
) -> list[tuple[float, float]]:
    """提取 keep=True 片段，做防串音微扩展并合并相邻区间。"""
    ordered = sorted(
        (s for s in segments if s.end > s.start),
        key=lambda item: item.start,
    )
    if not ordered:
        return []

    max_dur = total_duration if total_duration > 0 else max(s.end for s in ordered)
    padded: list[list[float]] = []
    for idx, seg in enumerate(ordered):
        if not seg.keep:
            continue

        head_pad = pad_sec
        if idx > 0:
            prev = ordered[idx - 1]
            if not prev.keep and prev.kind == "speech":
                gap_prev = max(0.0, seg.start - prev.end)
                head_pad = min(pad_sec, gap_prev / 2.0)

        tail_pad = pad_sec
        if idx + 1 < len(ordered):
            nxt = ordered[idx + 1]
            if not nxt.keep and nxt.kind == "speech":
                gap_next = max(0.0, nxt.start - seg.end)
                tail_pad = min(pad_sec, gap_next / 2.0)

        s = max(0.0, seg.start - head_pad)
        e = min(max_dur, seg.end + tail_pad)
        if e - s < 0.04:
            continue
        if padded and s - padded[-1][1] <= merge_gap_sec:
            padded[-1][1] = max(padded[-1][1], e)
        else:
            padded.append([s, e])

    return [(round(iv[0], 3), round(iv[1], 3)) for iv in padded if iv[1] - iv[0] >= 0.04]


def remap_subtitles_to_cut_timeline(
    segments: list[Segment],
    intervals: list[tuple[float, float]],
) -> list[dict[str, Any]]:
    """将保留的语音字幕精确重映射到粗剪后的新时间轴。"""
    if not intervals:
        return []

    offsets: list[float] = []
    acc = 0.0
    for s, e in intervals:
        offsets.append(acc)
        acc += e - s

    remapped: list[dict[str, Any]] = []
    idx = 1
    for seg in sorted((s for s in segments if s.keep and s.kind == "speech"), key=lambda x: x.start):
        text = seg.text.strip()
        if not text:
            continue
        for iv_idx, (iv_s, iv_e) in enumerate(intervals):
            ov_s = max(seg.start, iv_s)
            ov_e = min(seg.end, iv_e)
            if ov_e - ov_s > 0.02:
                new_s = offsets[iv_idx] + (ov_s - iv_s)
                new_e = offsets[iv_idx] + (ov_e - iv_s)
                remapped.append(
                    {
                        "index": idx,
                        "start": round(new_s, 3),
                        "end": round(new_e, 3),
                        "text": text,
                    }
                )
                idx += 1
                break
    return remapped


def _format_ass_time(sec: float) -> str:
    total_cs = max(0, int(round(sec * 100)))
    cs = total_cs % 100
    total_sec = total_cs // 100
    s = total_sec % 60
    total_min = total_sec // 60
    m = total_min % 60
    h = total_min // 60
    return f"{h}:{m:02d}:{s:02d}.{cs:02d}"


def write_ass_subtitles(
    remapped_subs: list[dict[str, Any]],
    ass_path: Path,
    width: int = 1280,
    height: int = 720,
    style: str = "classic",
    max_chars: int = 18,
    strip_trailing_punct: bool = True,
) -> None:
    """生成用于 FFmpeg 烧录的简体中文 ASS 字幕文件，支持三套预设样式与智能折行。"""
    play_w = width if width > 0 else 1280
    play_h = height if height > 0 else 720
    font_size = max(24, int(round(play_h * 0.052)))
    margin_h = min(36, max(8, round(play_w * 0.045)))
    if max_chars > 0:
        font_size = min(font_size, max(12, int((play_w - 2 * margin_h) / max_chars)))
    margin_v = max(24, int(round(play_h * 0.06)))

    if style == "highlight":
        # 爆款黄字 + 粗黑描边
        style_line = (
            f"Style: Default,Microsoft YaHei,{font_size},&H0000D7FF,&H0000FFFF,&H00000000,&H80000000,"
            f"1,0,0,0,100,100,0,0,1,2.8,1.0,2,{margin_h},{margin_h},{margin_v},1\n\n"
        )
    elif style == "minimal":
        # 极简白字 + 半透明黑底框
        style_line = (
            f"Style: Default,Microsoft YaHei,{font_size},&H00FFFFFF,&H0000FFFF,&H00000000,&H88000000,"
            f"1,0,0,0,100,100,0,0,3,6,0,2,{margin_h},{margin_h},{margin_v},1\n\n"
        )
    else:
        # classic 影视白字 + 深灰粗描边
        style_line = (
            f"Style: Default,Microsoft YaHei,{font_size},&H00FFFFFF,&H0000FFFF,&H00141414,&H80000000,"
            f"1,0,0,0,100,100,0,0,1,2.2,0.8,2,{margin_h},{margin_h},{margin_v},1\n\n"
        )

    header = (
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        f"PlayResX: {play_w}\n"
        f"PlayResY: {play_h}\n"
        "WrapStyle: 0\n\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, "
        "Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, "
        "Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        + style_line
        + "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
    )

    lines = [header]
    for sub in remapped_subs:
        st = _format_ass_time(float(sub["start"]))
        et = _format_ass_time(float(sub["end"]))
        formatted = format_subtitle_text(
            str(sub["text"]),
            max_chars=max_chars,
            strip_trailing_punct=strip_trailing_punct,
        )
        txt = formatted.replace("\n", "\\N").replace("{", "(").replace("}", ")")
        if txt:
            lines.append(f"Dialogue: 0,{st},{et},Default,,0,0,0,,{txt}\n")

    ass_path.write_text("".join(lines), encoding="utf-8")


def _build_filter_script(
    intervals: list[tuple[float, float]],
    has_video: bool,
    has_audio: bool,
    burn_ass: bool,
    audio_fade_ms: int = 12,
    normalize_audio: bool = True,
) -> str:
    parts: list[str] = []
    n = len(intervals)
    for i, (start, end) in enumerate(intervals):
        dur = max(0.0, end - start)
        if has_video:
            parts.append(f"[0:v]trim=start={start:.3f}:end={end:.3f},setpts=PTS-STARTPTS[v{i}];")
        if has_audio:
            fade_chain = ""
            if audio_fade_ms > 0 and dur > 0.04:
                fade = min(audio_fade_ms / 1000.0, dur / 4.0)
                fade_out_st = max(0.0, dur - fade)
                fade_chain = (
                    f",afade=t=in:st=0:d={fade:.3f},"
                    f"afade=t=out:st={fade_out_st:.3f}:d={fade:.3f}"
                )
            parts.append(
                f"[0:a]atrim=start={start:.3f}:end={end:.3f},asetpts=PTS-STARTPTS{fade_chain}[a{i}];"
            )

    a_target = "[acat]" if (has_audio and normalize_audio) else "[aout]"
    if has_video and has_audio:
        stream_pairs = "".join(f"[v{i}][a{i}]" for i in range(n))
        v_target = "[vcat]" if burn_ass else "[vout]"
        parts.append(f"{stream_pairs}concat=n={n}:v=1:a=1{v_target}{a_target}")
        if burn_ass:
            parts.append(";[vcat]ass=subtitles.ass[vout]")
        if normalize_audio:
            parts.append(";[acat]loudnorm=I=-16:TP=-1.5:LRA=11[aout]")
    elif has_video:
        v_streams = "".join(f"[v{i}]" for i in range(n))
        v_target = "[vcat]" if burn_ass else "[vout]"
        parts.append(f"{v_streams}concat=n={n}:v=1:a=0{v_target}")
        if burn_ass:
            parts.append(";[vcat]ass=subtitles.ass[vout]")
    elif has_audio:
        a_streams = "".join(f"[a{i}]" for i in range(n))
        parts.append(f"{a_streams}concat=n={n}:v=0:a=1{a_target}")
        if normalize_audio:
            parts.append(";[acat]loudnorm=I=-16:TP=-1.5:LRA=11[aout]")

    return "\n".join(parts)


def export_cut_video(
    video_path: Path | str,
    segments: list[Segment],
    output_mp4: Path | str,
    options: ExportOptions | None = None,
) -> dict[str, Any]:
    """使用 FFmpeg filter_complex_script 与探测硬件编码器/libx264 导出粗剪视频。"""
    opts = options or ExportOptions()
    in_path = Path(os.path.abspath(video_path))
    out_path = Path(os.path.abspath(output_mp4))
    out_path.parent.mkdir(parents=True, exist_ok=True)

    video_info = probe_video(in_path)
    intervals = merge_keep_intervals(
        segments=segments,
        total_duration=video_info.duration,
        pad_sec=opts.pad_sec,
        merge_gap_sec=opts.merge_gap_sec,
    )
    if not intervals:
        raise ValueError("没有可保留的片段，无法导出粗剪视频。")

    remapped_subs = remap_subtitles_to_cut_timeline(segments, intervals)
    has_video = video_info.width > 0 and video_info.height > 0
    has_audio = video_info.has_audio
    burn_ass = bool(opts.burn_subtitles and has_video and remapped_subs)

    t0 = time.perf_counter()
    encoder_used = "aac_audio"
    fallback_reason = ""
    mf_bitrate = _select_hw_bitrate(
        video_info.width,
        video_info.height,
        source_bitrate_kbps=video_info.bitrate_kbps,
    )

    with TemporaryDirectory(prefix="autocut-pro-cut-") as tmp:
        tmp_dir = Path(tmp)
        if burn_ass:
            write_ass_subtitles(
                remapped_subs,
                tmp_dir / "subtitles.ass",
                width=video_info.width,
                height=video_info.height,
                style=opts.subtitle_style,
                max_chars=opts.max_subtitle_chars,
                strip_trailing_punct=opts.strip_trailing_punct,
            )

        filter_script = _build_filter_script(
            intervals=intervals,
            has_video=has_video,
            has_audio=has_audio,
            burn_ass=burn_ass,
            audio_fade_ms=opts.audio_fade_ms,
            normalize_audio=opts.normalize_audio,
        )
        filter_file = tmp_dir / "filter.txt"
        filter_file.write_text(filter_script, encoding="utf-8")

        def _run_ffmpeg(encoder: str) -> subprocess.CompletedProcess[str]:
            cmd = [
                "ffmpeg",
                "-y",
                "-hide_banner",
                "-loglevel",
                "error",
                "-i",
                str(in_path),
                "-/filter_complex",
                str(filter_file),
            ]
            if has_video:
                cmd.extend(["-map", "[vout]"])
                if encoder == "h264_nvenc":
                    cmd.extend(
                        [
                            "-c:v",
                            "h264_nvenc",
                            "-preset",
                            "p4",
                            "-cq",
                            "21",
                            "-b:v",
                            "0",
                            "-pix_fmt",
                            "yuv420p",
                        ]
                    )
                elif encoder == "h264_mf":
                    cmd.extend(
                        [
                            "-c:v",
                            "h264_mf",
                            "-b:v",
                            mf_bitrate,
                            "-pix_fmt",
                            "yuv420p",
                        ]
                    )
                elif encoder in ("h264_qsv", "h264_amf"):
                    cmd.extend(
                        [
                            "-c:v",
                            encoder,
                            "-b:v",
                            mf_bitrate,
                            "-pix_fmt",
                            "yuv420p",
                        ]
                    )
                else:
                    cmd.extend(
                        [
                            "-c:v",
                            "libx264",
                            "-preset",
                            "veryfast",
                            "-crf",
                            str(opts.crf),
                            "-pix_fmt",
                            "yuv420p",
                        ]
                    )
            if has_audio:
                cmd.extend(["-map", "[aout]", "-c:a", "aac", "-b:a", "192k"])
            cmd.extend(["-movflags", "+faststart", str(out_path)])
            return subprocess.run(
                cmd,
                cwd=str(tmp_dir),
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                check=False,
            )

        if has_video and opts.use_nvenc:
            probe = probe_hardware_encoder()
            candidates = list(probe["available_encoders"])
            if "libx264" not in candidates:
                candidates.append("libx264")
            fallback_notes: list[str] = [
                f"{k}: {v}"
                for k, v in probe["probe_notes"].items()
                if v != "ok" and k in _ENCODER_CANDIDATES[: _ENCODER_CANDIDATES.index(candidates[0])]
            ]
            for enc in candidates:
                res = _run_ffmpeg(enc)
                if res.returncode == 0 and out_path.exists() and out_path.stat().st_size > 0:
                    encoder_used = enc
                    break
                err_msg = (res.stderr or f"{enc} failed").strip()[:180]
                fallback_notes.append(f"{enc}: {err_msg}")
            else:
                raise RuntimeError(f"FFmpeg 导出失败: {' | '.join(fallback_notes)}")
            fallback_reason = " | ".join(fallback_notes)
        else:
            res = _run_ffmpeg("libx264")
            if res.returncode != 0:
                raise RuntimeError(f"FFmpeg 导出失败: {res.stderr}")
            encoder_used = "libx264" if has_video else "aac"

    elapsed = round(time.perf_counter() - t0, 3)
    out_info = probe_video(out_path)
    kept_sum = round(sum(e - s for s, e in intervals), 3)

    return {
        "output_path": str(out_path),
        "elapsed_sec": elapsed,
        "encoder_used": encoder_used,
        "nvenc_fallback_reason": fallback_reason,
        "burn_subtitles": burn_ass,
        "subtitle_style": opts.subtitle_style,
        "audio_fade_ms": opts.audio_fade_ms,
        "normalize_audio": opts.normalize_audio,
        "intervals_count": len(intervals),
        "intervals": [{"start": s, "end": e} for s, e in intervals],
        "input_duration_sec": video_info.duration,
        "expected_duration_sec": kept_sum,
        "output_duration_sec": out_info.duration,
        "file_size_bytes": out_path.stat().st_size,
        "remapped_subtitles": remapped_subs,
    }


def export_cut_srt(
    remapped_subs: list[dict[str, Any]],
    out_path: Path | str,
    max_chars: int = 18,
    strip_trailing_punct: bool = True,
) -> Path:
    """导出重映射时间轴后的标准 SRT 字幕文件（带智能折行与标点清理）。"""
    target = Path(os.path.abspath(out_path))
    target.parent.mkdir(parents=True, exist_ok=True)
    subs = [
        srt.Subtitle(
            index=int(item["index"]),
            start=datetime.timedelta(seconds=float(item["start"])),
            end=datetime.timedelta(seconds=float(item["end"])),
            content=format_subtitle_text(
                str(item["text"]),
                max_chars=max_chars,
                strip_trailing_punct=strip_trailing_punct,
            )
            or str(item["text"]).strip(),
        )
        for item in remapped_subs
    ]
    target.write_text(srt.compose(subs), encoding="utf-8")
    return target


def export_autocut_md(
    video_filename: str,
    srt_filename: str,
    segments: list[Segment],
    out_path: Path | str,
) -> Path:
    """导出兼容原版 AutoCut `-c` 的 Markdown 勾选文件（保留段已预勾选）。"""
    target = Path(os.path.abspath(out_path))
    target.parent.mkdir(parents=True, exist_ok=True)
    ext = Path(video_filename).suffix.lstrip(".") or "mp4"
    lines = [
        "- [x] <-- Mark if you are done editing.",
        "",
        f'<video controls="true" allowfullscreen="true"> <source src="{video_filename}" type="video/{ext}"> </video>',
        "",
        f"Texts generated from [{srt_filename}]({srt_filename}). Mark the sentences to keep for autocut.",
        "",
    ]
    sub_idx = 1
    for seg in segments:
        mark = "x" if seg.keep else " "
        sec = int(seg.start)
        pre = f"[{sub_idx},{sec // 60:02d}:{sec % 60:02d}]"
        tag_note = f" <!-- {','.join(seg.tags)} -->" if seg.tags else ""
        lines.append(f"- [{mark}] {pre:11} {seg.text.strip()}{tag_note}")
        sub_idx += 1

    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return target


def export_edl_json(
    project_state: ProjectState,
    intervals: list[tuple[float, float]],
    remapped_subs: list[dict[str, Any]],
    out_path: Path | str,
) -> Path:
    """导出结构化 EDL JSON 剪辑决策表。"""
    target = Path(os.path.abspath(out_path))
    target.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "project_id": project_state.project_id,
        "source_video": project_state.video.model_dump(),
        "config": project_state.config.model_dump(),
        "stats": project_state.stats.model_dump(),
        "keep_intervals": [
            {"index": i + 1, "start": s, "end": e, "duration": round(e - s, 3)}
            for i, (s, e) in enumerate(intervals)
        ],
        "remapped_subtitles": remapped_subs,
        "segments": [seg.model_dump(exclude={"words"}) for seg in project_state.segments],
    }
    target.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    return target


def export_fcpxml(
    video_info: VideoInfo,
    intervals: list[tuple[float, float]],
    out_path: Path | str,
) -> Path:
    """导出 Premiere Pro / DaVinci Resolve 兼容的 XMEML v4 时间轴 XML。"""
    target = Path(os.path.abspath(out_path))
    target.parent.mkdir(parents=True, exist_ok=True)
    timebase = max(1, int(round(video_info.fps or 30.0)))
    total_frames = max(1, int(round(video_info.duration * timebase)))
    cut_frames = sum(max(1, int(round((e - s) * timebase))) for s, e in intervals)
    media_uri = Path(os.path.abspath(video_info.path)).as_uri()
    safe_name = xml_escape(video_info.filename)

    clip_nodes: list[str] = []
    audio_nodes: list[str] = []
    timeline_pos = 0
    for idx, (s, e) in enumerate(intervals, start=1):
        in_f = int(round(s * timebase))
        out_f = max(in_f + 1, int(round(e * timebase)))
        span = out_f - in_f
        end_pos = timeline_pos + span
        clip_nodes.append(
            f"""          <clipitem id="clipitem-v-{idx}">
            <name>{safe_name}</name>
            <duration>{total_frames}</duration>
            <rate><timebase>{timebase}</timebase><ntsc>FALSE</ntsc></rate>
            <start>{timeline_pos}</start>
            <end>{end_pos}</end>
            <in>{in_f}</in>
            <out>{out_f}</out>
            <file id="file-1"/>
          </clipitem>"""
        )
        if video_info.has_audio:
            audio_nodes.append(
                f"""          <clipitem id="clipitem-a-{idx}">
            <name>{safe_name}</name>
            <duration>{total_frames}</duration>
            <rate><timebase>{timebase}</timebase><ntsc>FALSE</ntsc></rate>
            <start>{timeline_pos}</start>
            <end>{end_pos}</end>
            <in>{in_f}</in>
            <out>{out_f}</out>
            <file id="file-1"/>
          </clipitem>"""
            )
        timeline_pos = end_pos

    width = video_info.width if video_info.width > 0 else 1920
    height = video_info.height if video_info.height > 0 else 1080
    xml_text = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xmeml>
<xmeml version="4">
  <sequence id="sequence-autocut-pro">
    <name>{safe_name}_AutoCutPro</name>
    <duration>{cut_frames}</duration>
    <rate><timebase>{timebase}</timebase><ntsc>FALSE</ntsc></rate>
    <media>
      <video>
        <format>
          <samplecharacteristics>
            <width>{width}</width>
            <height>{height}</height>
          </samplecharacteristics>
        </format>
        <track>
{chr(10).join(clip_nodes)}
        </track>
      </video>
      <audio>
        <track>
{chr(10).join(audio_nodes)}
        </track>
      </audio>
    </media>
  </sequence>
  <file id="file-1">
    <name>{safe_name}</name>
    <pathurl>{xml_escape(media_uri)}</pathurl>
    <rate><timebase>{timebase}</timebase><ntsc>FALSE</ntsc></rate>
    <duration>{total_frames}</duration>
  </file>
</xmeml>
"""
    target.write_text(xml_text, encoding="utf-8")
    return target
