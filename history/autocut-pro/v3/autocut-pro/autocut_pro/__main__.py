"""AutoCut Pro 统一命令行入口（transcribe / cut / batch / serve）。"""

from __future__ import annotations

import argparse
import json
import os
import time
from pathlib import Path

import autocut_pro  # noqa: F401 - 确保提前完成 CUDA DLL 引导
from autocut_pro.engine.analyzer import analyze_segments
from autocut_pro.engine.cutter import (
    export_autocut_md,
    export_cut_srt,
    export_cut_video,
    export_edl_json,
    export_fcpxml,
    merge_keep_intervals,
    remap_subtitles_to_cut_timeline,
    write_ass_subtitles,
)
from autocut_pro.engine.transcriber import transcribe_video
from autocut_pro.models import (
    ExportOptions,
    ProjectState,
    RoughCutConfig,
    TranscribeConfig,
)

_MEDIA_EXTS = {".mp4", ".mkv", ".mov", ".avi", ".webm", ".wav", ".mp3", ".m4a"}


def _cmd_transcribe(args: argparse.Namespace) -> int:
    input_path = Path(os.path.abspath(args.input))
    out_dir = Path(os.path.abspath(args.out_dir)) if args.out_dir else input_path.parent
    out_dir.mkdir(parents=True, exist_ok=True)

    t_cfg = TranscribeConfig(
        model_size=args.model,
        device=args.device,
        compute_type=args.compute_type,
        language=args.lang,
        batched=args.batched,
        batch_size=args.batch_size,
    )
    r_cfg = RoughCutConfig(silence_threshold_sec=args.silence_threshold)

    raw_segments, video_info, waveform_peaks, metrics = transcribe_video(
        input_path,
        cfg=t_cfg,
        min_silence_sec=0.25,
    )
    analyzed, stats = analyze_segments(raw_segments, r_cfg, video_info.duration)

    state = ProjectState(
        project_id=input_path.stem,
        video=video_info,
        waveform_peaks=waveform_peaks,
        transcribe_metrics=metrics,
        config=r_cfg,
        segments=analyzed,
        stats=stats,
    )

    stem = input_path.stem
    json_path = out_dir / f"{stem}_pro_project.json"
    md_path = out_dir / f"{stem}_pro.md"
    srt_path = out_dir / f"{stem}_pro.srt"

    json_path.write_text(state.model_dump_json(indent=2), encoding="utf-8")
    intervals = merge_keep_intervals(analyzed, video_info.duration)
    subs = remap_subtitles_to_cut_timeline(analyzed, intervals)
    export_cut_srt(subs, srt_path)
    export_autocut_md(input_path.name, srt_path.name, analyzed, md_path)

    print(
        json.dumps(
            {
                "project_json": str(json_path),
                "md_path": str(md_path),
                "srt_path": str(srt_path),
                "metrics": metrics,
                "stats": stats.model_dump(),
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


def _process_single_cut(
    input_path: Path,
    out_mp4: Path,
    t_cfg: TranscribeConfig,
    r_cfg: RoughCutConfig,
    opts: ExportOptions,
) -> dict[str, object]:
    raw_segments, video_info, waveform_peaks, metrics = transcribe_video(
        input_path,
        cfg=t_cfg,
        min_silence_sec=0.25,
    )
    analyzed, stats = analyze_segments(raw_segments, r_cfg, video_info.duration)
    state = ProjectState(
        project_id=input_path.stem,
        video=video_info,
        waveform_peaks=waveform_peaks,
        transcribe_metrics=metrics,
        config=r_cfg,
        segments=analyzed,
        stats=stats,
    )

    cut_meta = export_cut_video(input_path, analyzed, out_mp4, opts)
    intervals = merge_keep_intervals(analyzed, video_info.duration, opts.pad_sec, opts.merge_gap_sec)
    subs = cut_meta.get("remapped_subtitles") or []
    export_cut_srt(
        subs,
        out_mp4.with_suffix(".srt"),
        max_chars=opts.max_subtitle_chars,
        strip_trailing_punct=opts.strip_trailing_punct,
    )
    write_ass_subtitles(
        subs,
        out_mp4.with_suffix(".ass"),
        width=video_info.width,
        height=video_info.height,
        style=opts.subtitle_style,
        max_chars=opts.max_subtitle_chars,
        strip_trailing_punct=opts.strip_trailing_punct,
    )
    export_autocut_md(input_path.name, out_mp4.with_suffix(".srt").name, analyzed, out_mp4.with_suffix(".md"))
    export_edl_json(state, intervals, subs, out_mp4.with_suffix(".edl.json"))
    export_fcpxml(video_info, intervals, out_mp4.with_suffix(".xml"))

    return {
        "input": str(input_path),
        "output": str(out_mp4),
        "transcribe_metrics": metrics,
        "stats": stats.model_dump(),
        "cut_result": {k: v for k, v in cut_meta.items() if k != "remapped_subtitles"},
    }


def _cmd_cut(args: argparse.Namespace) -> int:
    input_path = Path(os.path.abspath(args.input))
    out_mp4 = (
        Path(os.path.abspath(args.output))
        if args.output
        else input_path.with_name(f"{input_path.stem}_pro_cut.mp4")
    )

    t_cfg = TranscribeConfig(
        model_size=args.model,
        device=args.device,
        compute_type=args.compute_type,
        language=args.lang,
        batched=args.batched,
    )
    r_cfg = RoughCutConfig(
        silence_threshold_sec=args.silence_threshold,
        repeat_similarity=args.repeat_similarity,
    )
    opts = ExportOptions(
        use_nvenc=not args.cpu_encode,
        burn_subtitles=args.burn_subtitles,
        audio_fade_ms=args.audio_fade_ms,
        normalize_audio=not args.no_normalize_audio,
        subtitle_style=args.subtitle_style,
        max_subtitle_chars=args.max_sub_chars,
        strip_trailing_punct=not args.keep_sub_punct,
    )

    result = _process_single_cut(input_path, out_mp4, t_cfg, r_cfg, opts)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


def _cmd_batch(args: argparse.Namespace) -> int:
    in_dir = Path(os.path.abspath(args.input_dir))
    if not in_dir.is_dir():
        raise FileNotFoundError(f"输入目录不存在: {in_dir}")
    out_dir = Path(os.path.abspath(args.out_dir)) if args.out_dir else (in_dir / "autocut_pro_outputs")
    out_dir.mkdir(parents=True, exist_ok=True)

    media_files = sorted(
        fp
        for fp in in_dir.iterdir()
        if fp.is_file()
        and fp.suffix.lower() in _MEDIA_EXTS
        and not fp.stem.endswith("_pro_cut")
    )
    if not media_files:
        raise ValueError(f"目录下未找到可处理的音视频文件: {in_dir}")

    t_cfg = TranscribeConfig(
        model_size=args.model,
        device=args.device,
        compute_type=args.compute_type,
        language=args.lang,
        batched=args.batched,
    )
    r_cfg = RoughCutConfig(
        silence_threshold_sec=args.silence_threshold,
        repeat_similarity=args.repeat_similarity,
    )
    opts = ExportOptions(
        use_nvenc=not args.cpu_encode,
        burn_subtitles=args.burn_subtitles,
        audio_fade_ms=args.audio_fade_ms,
        normalize_audio=not args.no_normalize_audio,
        subtitle_style=args.subtitle_style,
        max_subtitle_chars=args.max_sub_chars,
        strip_trailing_punct=not args.keep_sub_punct,
    )

    t0 = time.perf_counter()
    items: list[dict[str, object]] = []
    total_orig = 0.0
    total_kept = 0.0
    for fp in media_files:
        out_mp4 = out_dir / f"{fp.stem}_pro_cut.mp4"
        item = _process_single_cut(fp, out_mp4, t_cfg, r_cfg, opts)
        st = item["stats"]
        assert isinstance(st, dict)
        total_orig += float(st["original_duration"])
        total_kept += float(st["kept_duration"])
        items.append(item)

    total_wall = round(time.perf_counter() - t0, 3)
    summary = {
        "input_dir": str(in_dir),
        "output_dir": str(out_dir),
        "processed_count": len(items),
        "total_wall_sec": total_wall,
        "total_original_sec": round(total_orig, 3),
        "total_kept_sec": round(total_kept, 3),
        "total_saved_ratio": round(max(0.0, total_orig - total_kept) / total_orig, 4)
        if total_orig > 0
        else 0.0,
        "items": items,
    }
    summary_path = out_dir / "batch_summary.json"
    summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"summary_path": str(summary_path), **{k: v for k, v in summary.items() if k != "items"}}, ensure_ascii=False, indent=2))
    return 0


def _cmd_serve(args: argparse.Namespace) -> int:
    import uvicorn

    uvicorn.run(
        "autocut_pro.web.server:app",
        host=args.host,
        port=args.port,
        reload=False,
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="autocut_pro", description="AutoCut Pro 智能粗剪命令行工具")
    sub = parser.add_subparsers(dest="command", required=True)

    p_tr = sub.add_parser("transcribe", help="转录视频并生成智能粗剪分析方案")
    p_tr.add_argument("input", help="输入视频或音频路径")
    p_tr.add_argument("--out-dir", default=None, help="输出目录")
    p_tr.add_argument("--model", default="small", help="Whisper 模型规格")
    p_tr.add_argument("--device", default="cuda", choices=["cuda", "cpu"])
    p_tr.add_argument("--compute-type", default="float16", help="CTranslate2 精度类型")
    p_tr.add_argument("--lang", default="zh")
    p_tr.add_argument("--batched", action="store_true")
    p_tr.add_argument("--batch-size", type=int, default=8)
    p_tr.add_argument("--silence-threshold", type=float, default=0.8)
    p_tr.set_defaults(func=_cmd_transcribe)

    p_cut = sub.add_parser("cut", help="全自动转录、检测并导出粗剪视频")
    p_cut.add_argument("input", help="输入视频路径")
    p_cut.add_argument("-o", "--output", default=None, help="输出 MP4 路径")
    p_cut.add_argument("--model", default="small")
    p_cut.add_argument("--device", default="cuda", choices=["cuda", "cpu"])
    p_cut.add_argument("--compute-type", default="float16")
    p_cut.add_argument("--lang", default="zh")
    p_cut.add_argument("--batched", action="store_true")
    p_cut.add_argument("--silence-threshold", type=float, default=0.8)
    p_cut.add_argument("--repeat-similarity", type=float, default=0.65)
    p_cut.add_argument("--cpu-encode", action="store_true", help="强制使用 libx264 CPU 编码")
    p_cut.add_argument("--burn-subtitles", action="store_true", help="烧录 ASS 硬字幕")
    p_cut.add_argument("--no-normalize-audio", action="store_true", help="关闭 EBU R128 响度均衡")
    p_cut.add_argument("--audio-fade-ms", type=int, default=12, help="切点微淡入淡出毫秒数")
    p_cut.add_argument(
        "--subtitle-style",
        default="classic",
        choices=["classic", "highlight", "minimal"],
        help="ASS 字幕样式预设",
    )
    p_cut.add_argument("--max-sub-chars", type=int, default=18, help="单行字幕最大视觉字符宽度（0 不折行）")
    p_cut.add_argument("--keep-sub-punct", action="store_true", help="保留字幕句末逗号和句号")
    p_cut.set_defaults(func=_cmd_cut)

    p_batch = sub.add_parser("batch", help="批量扫描目录音视频并单例复用模型导出粗剪成片")
    p_batch.add_argument("input_dir", help="输入媒体目录")
    p_batch.add_argument("--out-dir", default=None, help="输出目录")
    p_batch.add_argument("--model", default="small")
    p_batch.add_argument("--device", default="cuda", choices=["cuda", "cpu"])
    p_batch.add_argument("--compute-type", default="float16")
    p_batch.add_argument("--lang", default="zh")
    p_batch.add_argument("--batched", action="store_true")
    p_batch.add_argument("--silence-threshold", type=float, default=0.8)
    p_batch.add_argument("--repeat-similarity", type=float, default=0.65)
    p_batch.add_argument("--cpu-encode", action="store_true")
    p_batch.add_argument("--burn-subtitles", action="store_true")
    p_batch.add_argument("--no-normalize-audio", action="store_true")
    p_batch.add_argument("--audio-fade-ms", type=int, default=12)
    p_batch.add_argument(
        "--subtitle-style",
        default="classic",
        choices=["classic", "highlight", "minimal"],
    )
    p_batch.add_argument("--max-sub-chars", type=int, default=18, help="单行字幕最大视觉字符宽度（0 不折行）")
    p_batch.add_argument("--keep-sub-punct", action="store_true", help="保留字幕句末逗号和句号")
    p_batch.set_defaults(func=_cmd_batch)

    p_srv = sub.add_parser("serve", help="启动本地 Web 可视化工作台")
    p_srv.add_argument("--host", default="127.0.0.1")
    p_srv.add_argument("--port", type=int, default=8765)
    p_srv.set_defaults(func=_cmd_serve)

    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
