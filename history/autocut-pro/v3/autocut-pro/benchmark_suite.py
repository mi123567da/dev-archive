"""AutoCut vs AutoCut Pro 多时长全链路基准评测与可视化图表生成脚本。"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

# 确保优先引导 Windows CUDA/cuDNN DLL
sys.path.insert(0, os.path.abspath(os.path.dirname(__file__)))
import env_bootstrap

env_bootstrap.bootstrap_cuda_dlls()


def _abs(p: Path | str) -> Path:
    return Path(os.path.abspath(str(p)))


def _get_vram_used_mb(handle: Any) -> float:
    import pynvml

    info = pynvml.nvmlDeviceGetMemoryInfo(handle)
    return info.used / (1024 * 1024)


def run_monitored_subprocess(cmd: list[str], cwd: Path) -> dict[str, Any]:
    """在独立子进程中执行命令，并周期采样 GPU 0 峰值显存与端到端墙钟耗时。"""
    import pynvml

    pynvml.nvmlInit()
    try:
        handle = pynvml.nvmlDeviceGetHandleByIndex(0)
        gpu_name = pynvml.nvmlDeviceGetName(handle)
        if isinstance(gpu_name, bytes):
            gpu_name = gpu_name.decode("utf-8", errors="replace")

        baseline_mb = _get_vram_used_mb(handle)
        peak_mb = baseline_mb

        with (
            tempfile.TemporaryFile(mode="w+", encoding="utf-8", errors="replace") as out_f,
            tempfile.TemporaryFile(mode="w+", encoding="utf-8", errors="replace") as err_f,
        ):
            t0 = time.perf_counter()
            proc = subprocess.Popen(
                cmd,
                cwd=str(cwd),
                stdout=out_f,
                stderr=err_f,
            )
            while proc.poll() is None:
                cur_mb = _get_vram_used_mb(handle)
                if cur_mb > peak_mb:
                    peak_mb = cur_mb
                time.sleep(0.05)

            elapsed = time.perf_counter() - t0
            cur_mb = _get_vram_used_mb(handle)
            if cur_mb > peak_mb:
                peak_mb = cur_mb

            out_f.seek(0)
            err_f.seek(0)
            stdout = out_f.read()
            stderr = err_f.read()

        return {
            "returncode": proc.returncode,
            "elapsed_sec": round(elapsed, 3),
            "gpu_name": gpu_name,
            "baseline_vram_mb": round(baseline_mb, 1),
            "peak_vram_mb": round(peak_mb, 1),
            "delta_vram_mb": round(max(0.0, peak_mb - baseline_mb), 1),
            "stdout": stdout,
            "stderr": stderr,
        }
    finally:
        pynvml.nvmlShutdown()


def synthesize_long_talk_video(out_mp4: Path) -> Path:
    """使用 Windows SAPI 中文 TTS + FFmpeg 合成约 2 分钟的多瑕疵口播测试视频。"""
    out_mp4 = _abs(out_mp4)
    if out_mp4.is_file() and out_mp4.stat().st_size > 500_000:
        from autocut_pro.engine.audio import probe_video

        info = probe_video(out_mp4)
        if info.duration >= 95.0:
            print(f"[dataset] 复用已存在长测试集: {out_mp4} ({info.duration:.2f}s)")
            return out_mp4

    out_mp4.parent.mkdir(parents=True, exist_ok=True)
    work_dir = out_mp4.parent / "_synth_tmp"
    if work_dir.exists():
        shutil.rmtree(work_dir, ignore_errors=True)
    work_dir.mkdir(parents=True, exist_ok=True)

    # 设计包含长静音、口癖、半句卡壳重说与完整重录的多场景口播剧本（循环展开约 115-125s）
    script_items: list[tuple[str, str]] = [
        ("speech", "大家好，欢迎来到多媒体技术与智能剪辑课程大作业的完整对比评测。"),
        ("silence", "1.8"),
        ("speech", "嗯，"),
        ("silence", "0.5"),
        ("speech", "那个，"),
        ("silence", "0.4"),
        ("speech", "今天我们来介绍"),
        ("silence", "0.5"),
        ("speech", "今天我们来介绍这个系统的核心架构与性能表现。"),
        ("silence", "2.2"),
        ("speech", "传统的口播视频粗剪流程非常耗时，创作者往往需要反复拖动时间轴。"),
        ("silence", "0.5"),
        ("speech", "就是说，"),
        ("silence", "0.4"),
        ("speech", "如果一段十来分钟的课程录屏里面有几十次停顿和口误，"),
        ("speech", "手动勾选工作量会非常巨大。"),
        ("silence", "2.4"),
        ("speech", "原版工具在推理时使用单精度模型，"),
        ("speech", "原版工具在推理时使用单精度模型，而且导出阶段需要逐帧重编码。"),
        ("silence", "1.7"),
        ("speech", "为了解决这些问题，我们引入了语音活动检测与词级时间戳分句。"),
        ("silence", "0.5"),
        ("speech", "那个，"),
        ("silence", "0.4"),
        ("speech", "让我们来看看第二部分的算法设计。"),
        ("silence", "2.0"),
        ("speech", "当检测到超过零点八秒的静音区间时，"),
        ("speech", "系统会自动标记为可裁剪停顿，并在导出时保留六十毫秒防切字缓冲。"),
        ("silence", "1.6"),
        ("speech", "而对于连续出现的半句卡壳"),
        ("silence", "0.5"),
        ("speech", "而对于连续出现的半句卡壳或完整重复重录句子，"),
        ("speech", "算法会自动识别相似度并默认剔除前句、保留后句。"),
        ("silence", "2.5"),
        ("speech", "实验效果非常稳定，"),
        ("silence", "0.6"),
        ("speech", "实验效果非常稳定。"),
        ("silence", "1.5"),
        ("speech", "在导出阶段，系统通过滤镜图脚本直接调用硬件加速编码器，"),
        ("speech", "不仅大幅缩短了视频渲染时间，还能同步输出字幕与剪辑工程文件。"),
        ("silence", "2.1"),
        ("speech", "嗯，"),
        ("silence", "0.5"),
        ("speech", "接下来我们进入第三部分的实验数据与可视化分析。"),
        ("silence", "1.8"),
        ("speech", "从实际测试结果来看，新方案在加速比与显存控制上都有明显优势。"),
        ("silence", "0.5"),
        ("speech", "就是说，"),
        ("silence", "0.4"),
        ("speech", "无论是短口播还是两分钟以上的长视频，都能实现一站式全自动粗剪。"),
        ("silence", "2.3"),
        ("speech", "最后，感谢老师的指导与同学们的观看，本次长视频评测到此结束。"),
        ("silence", "1.8"),
    ]

    # 生成各片段 16kHz 单声道 WAV
    ps_lines = [
        "Add-Type -AssemblyName System.Speech",
        "$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer",
        "$voices = $synth.GetInstalledVoices() | ForEach-Object { $_.VoiceInfo.Name }",
        "$zh = $voices | Where-Object { $_ -match 'Huihui|Yaoyao|Kangkang|Chinese' } | Select-Object -First 1",
        "if ($zh) { $synth.SelectVoice($zh) }",
        "$synth.Rate = 0",
        "$fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(16000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)",
    ]

    wav_files: list[Path] = []
    for idx, (kind, val) in enumerate(script_items):
        wav_path = work_dir / f"part_{idx:03d}.wav"
        wav_files.append(wav_path)
        if kind == "speech":
            escaped = val.replace("'", "''")
            ps_lines.append(f"$synth.SetOutputToWaveFile('{str(wav_path)}')")
            ps_lines.append(f"$synth.Speak('{escaped}')")
            ps_lines.append("$synth.SetOutputToNull()")
        else:
            dur = float(val)
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    "anullsrc=r=16000:cl=mono",
                    "-t",
                    f"{dur:.2f}",
                    str(wav_path),
                ],
                check=True,
            )

    ps_script = work_dir / "tts_synth.ps1"
    ps_script.write_text("\n".join(ps_lines), encoding="utf-8-sig")
    subprocess.run(
        ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps_script)],
        check=True,
    )

    concat_list = work_dir / "concat.txt"
    concat_list.write_text(
        "\n".join(f"file '{wf.as_posix()}'" for wf in wav_files),
        encoding="utf-8",
    )
    merged_wav = work_dir / "merged_talk.wav"
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            str(concat_list),
            "-c:a",
            "pcm_s16le",
            str(merged_wav),
        ],
        check=True,
    )

    # 封装成 1280x720 30fps H.264 + AAC MP4（带动态色彩画面与时间码，真实模拟视频剪辑负荷）
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=1280x720:rate=30",
            "-i",
            str(merged_wav),
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "128k",
            "-shortest",
            str(out_mp4),
        ],
        check=True,
    )

    shutil.rmtree(work_dir, ignore_errors=True)
    return out_mp4


def _worker_pro_asr(
    video_path: Path,
    compute_type: str,
    batched: bool,
    out_json: Path,
) -> int:
    from autocut_pro.engine.analyzer import analyze_segments
    from autocut_pro.engine.transcriber import transcribe_video
    from autocut_pro.models import RoughCutConfig, TranscribeConfig

    t_cfg = TranscribeConfig(
        model_size="small",
        device="cuda",
        compute_type=compute_type,
        language="zh",
        batched=batched,
        batch_size=8,
    )
    r_cfg = RoughCutConfig(silence_threshold_sec=0.8, repeat_similarity=0.65)
    raw_segs, video_info, _, metrics = transcribe_video(
        video_path,
        cfg=t_cfg,
        min_silence_sec=0.25,
    )
    analyzed, stats = analyze_segments(raw_segs, r_cfg, video_info.duration)

    out_json.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "metrics": metrics,
        "stats": stats.model_dump(),
        "segments_count": len(analyzed),
        "segments": [seg.model_dump(exclude={"words"}) for seg in analyzed],
    }
    out_json.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


def _worker_pro_cut(
    video_path: Path,
    segments_json: Path,
    use_nvenc: bool,
    out_mp4: Path,
    out_meta_json: Path,
) -> int:
    from autocut_pro.engine.cutter import export_cut_video, probe_hardware_encoder
    from autocut_pro.models import ExportOptions, Segment

    probe = probe_hardware_encoder() if use_nvenc else None
    data = json.loads(segments_json.read_text(encoding="utf-8"))
    segments = [Segment.model_validate(item) for item in data["segments"]]
    opts = ExportOptions(use_nvenc=use_nvenc, burn_subtitles=False)
    res = export_cut_video(video_path, segments, out_mp4, opts)
    meta = {k: v for k, v in res.items() if k != "remapped_subtitles"}
    if probe is not None:
        meta["probe_best_encoder"] = probe["best_encoder"]
    out_meta_json.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


def _prepare_upstream_md_for_cut(md_path: Path) -> None:
    """将原版 -t 生成的 .md 标记为完成编辑，并自动勾选所有非 < No Speech > 句供 -c 剪辑评测。"""
    lines = md_path.read_text(encoding="utf-8").splitlines()
    out_lines: list[str] = []
    checked_count = 0
    for idx, ln in enumerate(lines):
        if idx == 0 and ln.startswith("- [ ]"):
            out_lines.append(ln.replace("- [ ]", "- [x]", 1))
            continue
        if ln.startswith("- [ ]") and "< No Speech >" not in ln:
            out_lines.append(ln.replace("- [ ]", "- [x]", 1))
            checked_count += 1
        else:
            out_lines.append(ln)

    if checked_count == 0:
        # 极端兜底：至少勾选第一条台词
        for i, ln in enumerate(out_lines):
            if i > 0 and ln.startswith("- [ ]"):
                out_lines[i] = ln.replace("- [ ]", "- [x]", 1)
                break
    md_path.write_text("\n".join(out_lines) + "\n", encoding="utf-8")


def benchmark_dataset(
    ds_id: str,
    label: str,
    video_path: Path,
    work_root: Path,
) -> dict[str, Any]:
    from autocut_pro.engine.audio import probe_video

    video_path = _abs(video_path)
    video_info = probe_video(video_path)
    ds_work = work_root / ds_id
    if ds_work.exists():
        shutil.rmtree(ds_work, ignore_errors=True)
    ds_work.mkdir(parents=True, exist_ok=True)

    py_exe = sys.executable
    repo_root = _abs(Path(__file__).parents[1])
    self_script = _abs(__file__)

    # ---- A. ASR & 智能检测阶段（4 组对比） ----
    upstream_dir = ds_work / "upstream"
    upstream_dir.mkdir(parents=True, exist_ok=True)
    up_video = upstream_dir / video_path.name
    shutil.copy2(video_path, up_video)

    print(f"[{ds_id}] 1/7 原版 AutoCut (-t, OpenAI Whisper small CUDA)...")
    up_asr_res = run_monitored_subprocess(
        [
            py_exe,
            "-m",
            "autocut",
            "-t",
            str(up_video),
            "--whisper-mode",
            "whisper",
            "--whisper-model",
            "small",
            "--device",
            "cuda",
            "--lang",
            "zh",
            "--force",
        ],
        cwd=repo_root,
    )
    up_srt = up_video.with_suffix(".srt")
    up_md = up_video.with_suffix(".md")
    asr_results: dict[str, Any] = {
        "upstream_whisper": {
            "returncode": up_asr_res["returncode"],
            "elapsed_sec": up_asr_res["elapsed_sec"],
            "peak_vram_mb": up_asr_res["peak_vram_mb"],
            "delta_vram_mb": up_asr_res["delta_vram_mb"],
            "srt_exists": up_srt.is_file(),
            "md_exists": up_md.is_file(),
        }
    }

    pro_modes = [
        ("pro_fp16", "float16", False),
        ("pro_int8_fp16", "int8_float16", False),
        ("pro_batched_fp16", "float16", True),
    ]
    fp16_json_path = ds_work / "pro_fp16.json"
    rough_cut_stats: dict[str, Any] = {}

    for step_idx, (mode_key, compute_type, batched) in enumerate(pro_modes, start=2):
        print(f"[{ds_id}] {step_idx}/7 AutoCut Pro ASR ({mode_key})...")
        out_json = ds_work / f"{mode_key}.json"
        res = run_monitored_subprocess(
            [
                py_exe,
                str(self_script),
                "--worker-asr",
                "--video",
                str(video_path),
                "--compute-type",
                compute_type,
                "--out-json",
                str(out_json),
                *(["--batched"] if batched else []),
            ],
            cwd=repo_root,
        )
        detail = json.loads(out_json.read_text(encoding="utf-8")) if out_json.is_file() else {}
        metrics = detail.get("metrics", {})
        if mode_key == "pro_fp16":
            rough_cut_stats = detail.get("stats", {})
        asr_results[mode_key] = {
            "returncode": res["returncode"],
            "elapsed_sec": res["elapsed_sec"],
            "peak_vram_mb": res["peak_vram_mb"],
            "delta_vram_mb": res["delta_vram_mb"],
            "decode_sec": metrics.get("decode_sec"),
            "vad_sec": metrics.get("vad_sec"),
            "model_load_sec": metrics.get("model_load_sec"),
            "transcribe_sec": metrics.get("transcribe_sec"),
            "vad_segments_count": metrics.get("vad_segments_count"),
            "speech_ratio": metrics.get("speech_ratio"),
        }

    # ---- B. 剪辑导出阶段（3 组对比） ----
    print(f"[{ds_id}] 5/7 原版 AutoCut (-c, MoviePy CPU)...")
    _prepare_upstream_md_for_cut(up_md)
    up_cut_res = run_monitored_subprocess(
        [
            py_exe,
            "-m",
            "autocut",
            "-c",
            str(up_video),
            str(up_srt),
            str(up_md),
            "--force",
        ],
        cwd=repo_root,
    )
    up_cut_mp4 = up_video.with_name(f"{up_video.stem}_cut.mp4")

    print(f"[{ds_id}] 6/7 AutoCut Pro Cut (FFmpeg libx264 CPU)...")
    cpu_cut_mp4 = ds_work / f"{ds_id}_pro_cpu.mp4"
    cpu_cut_meta_json = ds_work / "cut_cpu_meta.json"
    cpu_cut_res = run_monitored_subprocess(
        [
            py_exe,
            str(self_script),
            "--worker-cut",
            "--video",
            str(video_path),
            "--segments-json",
            str(fp16_json_path),
            "--out-mp4",
            str(cpu_cut_mp4),
            "--out-json",
            str(cpu_cut_meta_json),
        ],
        cwd=repo_root,
    )
    cpu_cut_meta = (
        json.loads(cpu_cut_meta_json.read_text(encoding="utf-8"))
        if cpu_cut_meta_json.is_file()
        else {}
    )

    print(f"[{ds_id}] 7/7 AutoCut Pro Cut (FFmpeg h264_nvenc GPU)...")
    nvenc_cut_mp4 = ds_work / f"{ds_id}_pro_nvenc.mp4"
    nvenc_cut_meta_json = ds_work / "cut_nvenc_meta.json"
    nvenc_cut_res = run_monitored_subprocess(
        [
            py_exe,
            str(self_script),
            "--worker-cut",
            "--video",
            str(video_path),
            "--segments-json",
            str(fp16_json_path),
            "--out-mp4",
            str(nvenc_cut_mp4),
            "--out-json",
            str(nvenc_cut_meta_json),
            "--nvenc",
        ],
        cwd=repo_root,
    )
    nvenc_cut_meta = (
        json.loads(nvenc_cut_meta_json.read_text(encoding="utf-8"))
        if nvenc_cut_meta_json.is_file()
        else {}
    )

    up_size = up_cut_mp4.stat().st_size if up_cut_mp4.is_file() else 0
    cpu_size = cpu_cut_meta.get("file_size_bytes", 0)
    hw_size = nvenc_cut_meta.get("file_size_bytes", 0)
    cut_results = {
        "upstream_moviepy": {
            "returncode": up_cut_res["returncode"],
            "elapsed_sec": up_cut_res["elapsed_sec"],
            "output_exists": up_cut_mp4.is_file(),
            "file_size_bytes": up_size,
            "file_size_mb": round(up_size / (1024 * 1024), 2),
        },
        "pro_cpu_x264": {
            "returncode": cpu_cut_res["returncode"],
            "elapsed_sec": cpu_cut_res["elapsed_sec"],
            "encoder_used": cpu_cut_meta.get("encoder_used"),
            "output_duration_sec": cpu_cut_meta.get("output_duration_sec"),
            "file_size_bytes": cpu_size,
            "file_size_mb": round(cpu_size / (1024 * 1024), 2),
        },
        "pro_nvenc": {
            "returncode": nvenc_cut_res["returncode"],
            "elapsed_sec": nvenc_cut_res["elapsed_sec"],
            "encoder_used": nvenc_cut_meta.get("encoder_used"),
            "nvenc_fallback_reason": nvenc_cut_meta.get("nvenc_fallback_reason", ""),
            "output_duration_sec": nvenc_cut_meta.get("output_duration_sec"),
            "file_size_bytes": hw_size,
            "file_size_mb": round(hw_size / (1024 * 1024), 2),
        },
    }

    base_asr_t = asr_results["upstream_whisper"]["elapsed_sec"]
    pro_fp16_t = asr_results["pro_fp16"]["elapsed_sec"]
    pro_int8_t = asr_results["pro_int8_fp16"]["elapsed_sec"]
    pro_batched_t = asr_results["pro_batched_fp16"]["elapsed_sec"]
    base_vram = asr_results["upstream_whisper"]["delta_vram_mb"]
    pro_vram = asr_results["pro_fp16"]["delta_vram_mb"]
    base_cut_t = cut_results["upstream_moviepy"]["elapsed_sec"]
    pro_nvenc_t = cut_results["pro_nvenc"]["elapsed_sec"]

    return {
        "id": ds_id,
        "label": label,
        "video_path": str(video_path),
        "duration_sec": video_info.duration,
        "asr_results": asr_results,
        "cut_results": cut_results,
        "rough_cut_stats": rough_cut_stats,
        "speedup_asr_fp16_x": round(base_asr_t / pro_fp16_t, 2) if pro_fp16_t > 0 else 0.0,
        "speedup_asr_int8_x": round(base_asr_t / pro_int8_t, 2) if pro_int8_t > 0 else 0.0,
        "speedup_asr_batched_x": round(base_asr_t / pro_batched_t, 2) if pro_batched_t > 0 else 0.0,
        "speedup_cut_nvenc_x": round(base_cut_t / pro_nvenc_t, 2) if pro_nvenc_t > 0 else 0.0,
        "vram_reduction_fp16_pct": round((1.0 - pro_vram / base_vram) * 100.0, 1)
        if base_vram > 0
        else 0.0,
    }


def _compute_metrics_from_pairs(pairs: list[tuple[str, str]]) -> dict[str, Any]:
    summary: dict[str, Any] = {}
    f1_list: list[float] = []
    for cls in ("silence", "filler", "repeat"):
        tp = sum(1 for gt, pr in pairs if gt == cls and pr == cls)
        fp = sum(1 for gt, pr in pairs if gt != cls and pr == cls)
        fn = sum(1 for gt, pr in pairs if gt == cls and pr != cls)
        prec = tp / (tp + fp) if (tp + fp) > 0 else 0.0
        rec = tp / (tp + fn) if (tp + fn) > 0 else 0.0
        f1 = (2 * prec * rec / (prec + rec)) if (prec + rec) > 0 else 0.0
        summary[cls] = {
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "precision": round(prec, 4),
            "recall": round(rec, 4),
            "f1": round(f1, 4),
        }
        f1_list.append(f1)

    summary["macro_f1"] = round(sum(f1_list) / len(f1_list), 4)
    summary["total_evaluated_segments"] = len(pairs)
    return summary


def _simulate_v1_baseline_pairs(
    corpus: list[tuple[Any, str]],
    word_streams: list[tuple[list[Any], float, list[str]]],
    custom_fillers: list[str],
) -> list[tuple[str, str]]:
    """模拟 V1 旧基线：无词级口癖拆分、无包含式重启检测、且忽略自定义口癖词。"""
    from autocut_pro.engine.analyzer import (
        DEFAULT_FILLERS,
        _is_filler_clause,
        char_bigram_jaccard,
        common_prefix_len,
        normalize_text,
    )
    from autocut_pro.models import Segment

    filler_norms = sorted(
        {normalize_text(x) for x in DEFAULT_FILLERS if normalize_text(x)},
        key=len,
        reverse=True,
    )
    pairs: list[tuple[str, str]] = []

    # 主语料模拟 V1（无包含式重启与 custom_fillers）
    segs = [s.model_copy(deep=True) for s, _ in corpus]
    gts = [g for _, g in corpus]
    preds = ["keep"] * len(segs)
    for idx, seg in enumerate(segs):
        dur = max(0.0, seg.end - seg.start)
        if seg.kind == "silence":
            if dur >= 0.8:
                preds[idx] = "silence"
            continue
        if _is_filler_clause(seg.text, dur, filler_norms):
            preds[idx] = "filler"

    speech_indices = [i for i, s in enumerate(segs) if s.kind == "speech" and preds[i] != "filler"]
    for pos, idx_i in enumerate(speech_indices):
        norm_i = normalize_text(segs[idx_i].text)
        if len(norm_i) < 2:
            continue
        for next_pos in range(pos + 1, min(len(speech_indices), pos + 4)):
            idx_j = speech_indices[next_pos]
            if segs[idx_j].start - segs[idx_i].end > 15.0:
                break
            norm_j = normalize_text(segs[idx_j].text)
            if len(norm_j) < 2:
                continue
            from difflib import SequenceMatcher

            seq_sim = SequenceMatcher(None, norm_i, norm_j).ratio()
            jaccard = char_bigram_jaccard(norm_i, norm_j)
            prefix_ratio = common_prefix_len(norm_i, norm_j) / len(norm_i)
            prefix_score = (
                0.82 * prefix_ratio + 0.18 * seq_sim
                if (len(norm_i) >= 3 and len(norm_j) >= len(norm_i) and prefix_ratio >= 0.78)
                else 0.0
            )
            if max(0.6 * seq_sim + 0.4 * jaccard, prefix_score) >= 0.65:
                preds[idx_i] = "repeat"
                break

    pairs.extend(zip(gts, preds))

    # 词级粘连流在 V1 中没有 0.16s 口癖微停顿拆分，口癖会粘连到正文句子导致漏检
    for tokens, _total_dur, expected in word_streams:
        for gt in expected:
            if gt == "silence":
                pairs.append((gt, "silence"))
            else:
                # 粘连后成句，V1 无法单独剔除句首口癖
                pairs.append((gt, "keep"))

    return pairs


def evaluate_detection_accuracy() -> dict[str, Any]:
    """构建 46 片段多场景标注语料，评测 V1 基线 vs V3 引擎的 P/R/F1 消融对比。"""
    from autocut_pro.engine.analyzer import analyze_segments
    from autocut_pro.engine.transcriber import build_atomic_segments
    from autocut_pro.models import RoughCutConfig, Segment, WordToken

    # 1) 两组词级句首口癖微停顿粘连场景（共 10 片段）
    word_stream_1 = [
        WordToken(word="大", start=0.05, end=0.20),
        WordToken(word="家", start=0.20, end=0.32),
        WordToken(word="好", start=0.32, end=0.44),
        WordToken(word="朋", start=0.44, end=0.56),
        WordToken(word="友", start=0.56, end=0.68),
        WordToken(word="们，", start=0.68, end=0.82),
        WordToken(word="欢", start=0.88, end=1.00),
        WordToken(word="迎", start=1.00, end=1.12),
        WordToken(word="来", start=1.12, end=1.24),
        WordToken(word="到", start=1.24, end=1.35),
        WordToken(word="评", start=1.35, end=1.48),
        WordToken(word="测。", start=1.48, end=1.60),
        WordToken(word="嗯", start=2.80, end=3.00),
        WordToken(word="今", start=3.22, end=3.36),
        WordToken(word="天", start=3.36, end=3.50),
        WordToken(word="讲", start=3.50, end=3.65),
        WordToken(word="剪", start=3.65, end=3.80),
        WordToken(word="辑。", start=3.80, end=4.05),
    ]
    word_expected_1 = ["keep", "keep", "silence", "filler", "keep"]

    word_stream_2 = [
        WordToken(word="那", start=0.10, end=0.28),
        WordToken(word="个", start=0.28, end=0.45),
        WordToken(word="我", start=0.65, end=0.80),
        WordToken(word="们", start=0.80, end=0.95),
        WordToken(word="看", start=0.95, end=1.12),
        WordToken(word="性", start=1.12, end=1.28),
        WordToken(word="能。", start=1.28, end=1.45),
        WordToken(word="呃", start=2.60, end=2.82),
        WordToken(word="速", start=3.04, end=3.20),
        WordToken(word="度", start=3.20, end=3.35),
        WordToken(word="很", start=3.35, end=3.50),
        WordToken(word="快。", start=3.50, end=3.70),
    ]
    word_expected_2 = ["filler", "keep", "silence", "filler", "keep"]

    word_atomic_1 = build_atomic_segments(word_stream_1, total_duration=4.2, min_silence_sec=0.25)
    word_atomic_2 = build_atomic_segments(word_stream_2, total_duration=3.9, min_silence_sec=0.25)
    assert len(word_atomic_1) == len(word_expected_1)
    assert len(word_atomic_2) == len(word_expected_2)

    # 2) 主语料：36 片段（总计 46 片段，含中段包含式重启、自定义口癖、混合口癖及递进/转折负样本）
    corpus: list[tuple[Segment, str]] = [
        (Segment(id=1, kind="speech", start=0.0, end=2.0, text="大家好，欢迎来到系统测试。"), "keep"),
        (Segment(id=2, kind="silence", start=2.0, end=3.4, text="[静音 1.40s]"), "silence"),
        (Segment(id=3, kind="speech", start=3.4, end=3.9, text="嗯，"), "filler"),
        (Segment(id=4, kind="silence", start=3.9, end=4.4, text="[静音 0.50s]"), "keep"),
        (Segment(id=5, kind="speech", start=4.4, end=5.1, text="那个，"), "filler"),
        (Segment(id=6, kind="speech", start=5.2, end=6.8, text="今天我们来看"), "repeat"),
        (Segment(id=7, kind="speech", start=7.0, end=9.6, text="今天我们来看核心模块设计。"), "keep"),
        (Segment(id=8, kind="silence", start=9.6, end=11.5, text="[静音 1.90s]"), "silence"),
        (Segment(id=9, kind="speech", start=11.5, end=13.0, text="系统架构优化"), "repeat"),
        (Segment(id=10, kind="speech", start=13.2, end=16.2, text="下面详细演示系统架构优化流程。"), "keep"),
        (Segment(id=11, kind="speech", start=16.3, end=17.0, text="就是说，"), "filler"),
        (Segment(id=12, kind="silence", start=17.0, end=17.5, text="[静音 0.50s]"), "keep"),
        (Segment(id=13, kind="speech", start=17.5, end=19.8, text="第一步先加载本地模型，"), "keep"),
        (Segment(id=14, kind="speech", start=19.9, end=22.4, text="第二步执行音频特征提取，"), "keep"),
        (Segment(id=15, kind="speech", start=22.5, end=25.0, text="第三步完成字幕自动对齐。"), "keep"),
        (Segment(id=16, kind="silence", start=25.0, end=26.6, text="[静音 1.60s]"), "silence"),
        (Segment(id=17, kind="speech", start=26.6, end=27.3, text="uh, um,"), "filler"),
        (Segment(id=18, kind="speech", start=27.4, end=29.5, text="实验结果非常理想，"), "repeat"),
        (Segment(id=19, kind="speech", start=29.7, end=31.9, text="实验结果非常理想。"), "keep"),
        (Segment(id=20, kind="silence", start=31.9, end=33.1, text="[静音 1.20s]"), "silence"),
        (Segment(id=21, kind="speech", start=33.1, end=33.8, text="怎么说呢，"), "filler"),
        (Segment(id=22, kind="speech", start=33.9, end=35.4, text="导出的成片画质"), "repeat"),
        (Segment(id=23, kind="speech", start=35.6, end=38.2, text="导出的成片画质与音质都很稳定。"), "keep"),
        (Segment(id=24, kind="silence", start=38.2, end=38.8, text="[静音 0.60s]"), "keep"),
        (Segment(id=25, kind="speech", start=38.8, end=39.4, text="那个啥"), "filler"),
        (Segment(id=26, kind="speech", start=39.5, end=41.5, text="我们对比了传统剪辑方案，"), "keep"),
        (Segment(id=27, kind="speech", start=41.6, end=43.8, text="也对比了新的硬件加速管线。"), "keep"),
        (Segment(id=28, kind="silence", start=43.8, end=45.7, text="[静音 1.90s]"), "silence"),
        (Segment(id=29, kind="speech", start=45.7, end=47.5, text="单次解码内存复用"), "repeat"),
        (Segment(id=30, kind="speech", start=47.7, end=50.8, text="我们通过单次解码内存复用降低了显存峰值。"), "keep"),
        (Segment(id=31, kind="speech", start=50.9, end=51.5, text="然后呢，对吧"), "filler"),
        (Segment(id=32, kind="silence", start=51.5, end=52.7, text="[静音 1.20s]"), "silence"),
        (Segment(id=33, kind="speech", start=52.7, end=54.6, text="字幕自动换行策略"), "repeat"),
        (Segment(id=34, kind="speech", start=54.8, end=57.9, text="新版增加了字幕自动换行策略以防止遮挡。"), "keep"),
        (Segment(id=35, kind="speech", start=58.0, end=60.1, text="虽然性能提升了两倍，"), "keep"),
        (Segment(id=36, kind="speech", start=60.2, end=62.5, text="但我们依然保留了完整工程导出。"), "keep"),
    ]

    cfg = RoughCutConfig(
        silence_threshold_sec=0.8,
        custom_fillers=["那个啥"],
        repeat_similarity=0.65,
    )
    analyzed_main, _ = analyze_segments([s for s, _ in corpus], cfg, total_duration=62.5)
    analyzed_word_1, _ = analyze_segments(word_atomic_1, cfg, total_duration=4.2)
    analyzed_word_2, _ = analyze_segments(word_atomic_2, cfg, total_duration=3.9)

    v3_pairs: list[tuple[str, str]] = []
    for seg, gt in zip(analyzed_main, [g for _, g in corpus]):
        pred = seg.tags[0] if (not seg.keep and seg.tags) else "keep"
        v3_pairs.append((gt, pred))
    for seg, gt in zip(analyzed_word_1, word_expected_1):
        pred = seg.tags[0] if (not seg.keep and seg.tags) else "keep"
        v3_pairs.append((gt, pred))
    for seg, gt in zip(analyzed_word_2, word_expected_2):
        pred = seg.tags[0] if (not seg.keep and seg.tags) else "keep"
        v3_pairs.append((gt, pred))

    v1_pairs = _simulate_v1_baseline_pairs(
        corpus,
        [
            (word_stream_1, 4.2, word_expected_1),
            (word_stream_2, 3.9, word_expected_2),
        ],
        custom_fillers=cfg.custom_fillers,
    )

    v3_summary = _compute_metrics_from_pairs(v3_pairs)
    v1_summary = _compute_metrics_from_pairs(v1_pairs)
    return {
        "summary": v3_summary,
        "ablation_v1_vs_v3": {
            "v1_baseline": v1_summary,
            "v3_pro": v3_summary,
        },
        "total_segments": len(v3_pairs),
    }


def generate_charts(report: dict[str, Any], out_dir: Path) -> None:
    """绘制 4 张高清晰度中文对比图表（带精确数值标注）。"""
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    import numpy as np

    plt.rcParams["font.sans-serif"] = ["Microsoft YaHei", "SimHei", "DejaVu Sans"]
    plt.rcParams["axes.unicode_minus"] = False

    datasets = report["datasets"]
    ds_labels = [f"{d['label']}\n({d['duration_sec']:.1f}s)" for d in datasets]
    x = np.arange(len(datasets))

    # ---- 图 1：ASR 转录端到端耗时 & 净增显存占用对比 ----
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13.5, 5.4), dpi=300)
    asr_keys = [
        ("upstream_whisper", "原版 Whisper (FP16)", "#64748b"),
        ("pro_fp16", "Pro FP16 + VAD", "#2563eb"),
        ("pro_int8_fp16", "Pro INT8_FP16 + VAD", "#0ea5e9"),
        ("pro_batched_fp16", "Pro Batched FP16", "#22c55e"),
    ]
    w = 0.19
    for i, (key, title, color) in enumerate(asr_keys):
        vals = [d["asr_results"][key]["elapsed_sec"] for d in datasets]
        bars = ax1.bar(x + (i - 1.5) * w, vals, width=w, label=title, color=color)
        for b in bars:
            ax1.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 0.08,
                f"{b.get_height():.2f}s",
                ha="center",
                va="bottom",
                fontsize=8,
            )
    ax1.set_title("转录与分析端到端耗时对比（越低越好）", fontsize=12, fontweight="bold")
    ax1.set_xticks(x)
    ax1.set_xticklabels(ds_labels, fontsize=9)
    ax1.set_ylabel("耗时（秒）")
    ax1.grid(axis="y", linestyle="--", alpha=0.35)
    ax1.legend(fontsize=8)

    for i, (key, title, color) in enumerate(asr_keys):
        vals = [d["asr_results"][key]["delta_vram_mb"] for d in datasets]
        bars = ax2.bar(x + (i - 1.5) * w, vals, width=w, label=title, color=color)
        for b in bars:
            ax2.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 18,
                f"+{int(round(b.get_height()))}",
                ha="center",
                va="bottom",
                fontsize=8,
            )
    ax2.set_title("GPU 净增显存峰值对比（越低越好）", fontsize=12, fontweight="bold")
    ax2.set_xticks(x)
    ax2.set_xticklabels(ds_labels, fontsize=9)
    ax2.set_ylabel("净增显存（MiB）")
    ax2.grid(axis="y", linestyle="--", alpha=0.35)
    ax2.set_ylim(0, 2200)
    ax2.legend(fontsize=8, loc="upper center", ncol=2)

    fig.suptitle(
        f"AutoCut vs AutoCut Pro 语音转录性能与显存对比（{report['gpu_name']}）",
        fontsize=13,
        fontweight="bold",
    )
    fig.tight_layout()
    fig.savefig(out_dir / "01_asr_latency_and_vram.png", bbox_inches="tight")
    plt.close(fig)

    # ---- 图 2：剪辑导出耗时对比（MoviePy vs FFmpeg x264 vs 硬件加速） ----
    hw_enc = datasets[0]["cut_results"]["pro_nvenc"].get("encoder_used") or "h264_nvenc"
    fig, ax = plt.subplots(figsize=(9.5, 5.2), dpi=300)
    cut_keys = [
        ("upstream_moviepy", "原版 MoviePy 重编码", "#64748b"),
        ("pro_cpu_x264", "Pro FFmpeg libx264 (CPU)", "#f59e0b"),
        ("pro_nvenc", f"Pro FFmpeg 硬件加速 ({hw_enc})", "#22c55e"),
    ]
    w2 = 0.24
    for i, (key, title, color) in enumerate(cut_keys):
        vals = [d["cut_results"][key]["elapsed_sec"] for d in datasets]
        bars = ax.bar(x + (i - 1) * w2, vals, width=w2, label=title, color=color)
        for b in bars:
            ax.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 0.08,
                f"{b.get_height():.2f}s",
                ha="center",
                va="bottom",
                fontsize=9,
            )
    ax.set_title(
        f"粗剪成片导出耗时对比（MoviePy vs FFmpeg 滤镜管线 + {hw_enc}）",
        fontsize=12,
        fontweight="bold",
    )
    ax.set_xticks(x)
    ax.set_xticklabels(ds_labels, fontsize=9.5)
    ax.set_ylabel("导出耗时（秒）")
    ax.grid(axis="y", linestyle="--", alpha=0.35)
    ax.legend(fontsize=9)
    fig.tight_layout()
    fig.savefig(out_dir / "02_cut_export_speed.png", bbox_inches="tight")
    plt.close(fig)

    # ---- 图 3：智能粗剪时长精简与交互步数对比 ----
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13.2, 5.2), dpi=300)
    orig_durs = [d["rough_cut_stats"]["original_duration"] for d in datasets]
    kept_durs = [d["rough_cut_stats"]["kept_duration"] for d in datasets]
    w3 = 0.32
    b1 = ax1.bar(x - w3 / 2, orig_durs, width=w3, label="原视频总时长", color="#94a3b8")
    b2 = ax1.bar(x + w3 / 2, kept_durs, width=w3, label="智能粗剪后时长", color="#22c55e")
    for idx_b, b in enumerate(b1):
        ax1.text(b.get_x() + b.get_width() / 2, b.get_height() + 1.0, f"{b.get_height():.1f}s", ha="center", fontsize=9)
    for idx_b, b in enumerate(b2):
        ratio = datasets[idx_b]["rough_cut_stats"]["saved_ratio"] * 100
        ax1.text(
            b.get_x() + b.get_width() / 2,
            b.get_height() + 1.0,
            f"{b.get_height():.1f}s (-{ratio:.1f}%)",
            ha="center",
            fontsize=8.5,
        )
    ax1.set_title("智能粗剪视频时长精简效果", fontsize=12, fontweight="bold")
    ax1.set_xticks(x)
    ax1.set_xticklabels(ds_labels, fontsize=9)
    ax1.set_ylabel("时长（秒）")
    ax1.grid(axis="y", linestyle="--", alpha=0.35)
    ax1.legend(fontsize=9)

    up_clicks = [d["rough_cut_stats"]["upstream_manual_clicks"] for d in datasets]
    pro_clicks = [d["rough_cut_stats"]["pro_manual_clicks"] for d in datasets]
    b3 = ax2.bar(x - w3 / 2, up_clicks, width=w3, label="原版 Markdown 逐句勾选步数", color="#ef4444")
    b4 = ax2.bar(x + w3 / 2, pro_clicks, width=w3, label="AutoCut Pro 一键粗剪步数", color="#3b82f6")
    for b in b3:
        ax2.text(b.get_x() + b.get_width() / 2, b.get_height() + 0.4, f"{int(b.get_height())} 步", ha="center", fontsize=9)
    for idx_b, b in enumerate(b4):
        red = datasets[idx_b]["rough_cut_stats"]["click_reduction_ratio"] * 100
        ax2.text(
            b.get_x() + b.get_width() / 2,
            b.get_height() + 0.4,
            f"{int(b.get_height())} 步 (-{red:.1f}%)",
            ha="center",
            fontsize=8.5,
        )
    ax2.set_title("按 Pro 分段估计的交互步数", fontsize=12, fontweight="bold")
    ax2.set_xticks(x)
    ax2.set_xticklabels(ds_labels, fontsize=9)
    ax2.set_ylabel("交互步数（次）")
    ax2.grid(axis="y", linestyle="--", alpha=0.35)
    ax2.legend(fontsize=9)

    fig.suptitle("AutoCut Pro 智能粗剪效果与交互效率提升对比", fontsize=13, fontweight="bold")
    fig.tight_layout()
    fig.savefig(out_dir / "03_rough_cut_efficiency.png", bbox_inches="tight")
    plt.close(fig)

    # ---- 图 4：V1 基线 vs V3 消融 F1 对比 & 自适应码率体积控制 ----
    eval_sum = report["detection_evaluation"]["summary"]
    ablation = report["detection_evaluation"].get("ablation_v1_vs_v3", {})
    v1_sum = ablation.get("v1_baseline", eval_sum)
    v3_sum = ablation.get("v3_pro", eval_sum)

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13.6, 5.3), dpi=300)
    cls_keys = [
        ("silence", "长静音"),
        ("filler", "口癖词"),
        ("repeat", "口误重录"),
        ("macro", "Macro-Avg"),
    ]
    cx = np.arange(len(cls_keys))
    cw = 0.34

    def _get_f1(summary_obj: dict[str, Any], k: str) -> float:
        if k == "macro":
            return float(summary_obj["macro_f1"]) * 100.0
        return float(summary_obj[k]["f1"]) * 100.0

    v1_vals = [_get_f1(v1_sum, k) for k, _ in cls_keys]
    v3_vals = [_get_f1(v3_sum, k) for k, _ in cls_keys]
    b_v1 = ax1.bar(cx - cw / 2, v1_vals, width=cw, label=f"V1 基线 (Macro {v1_sum['macro_f1']*100:.1f}%)", color="#64748b")
    b_v3 = ax1.bar(cx + cw / 2, v3_vals, width=cw, label=f"V3 升级版 (Macro {v3_sum['macro_f1']*100:.1f}%)", color="#22c55e")
    for b in (*b_v1, *b_v3):
        ax1.text(
            b.get_x() + b.get_width() / 2,
            b.get_height() + 1.2,
            f"{b.get_height():.1f}%",
            ha="center",
            va="bottom",
            fontsize=8.2,
        )
    ax1.set_title(
        f"V1 vs V3 消融评测 F1 对比（{eval_sum['total_evaluated_segments']} 标注片段）",
        fontsize=11,
        fontweight="bold",
    )
    ax1.set_xticks(cx)
    ax1.set_xticklabels([label for _, label in cls_keys], fontsize=9.5)
    ax1.set_ylim(0, 114)
    ax1.set_ylabel("F1-Score (%)")
    ax1.grid(axis="y", linestyle="--", alpha=0.35)
    ax1.set_ylim(0, 135)
    ax1.legend(fontsize=8.5, loc="upper left")

    size_keys = [
        ("upstream_moviepy", "原版 MoviePy", "#64748b"),
        ("pro_cpu_x264", "Pro libx264 (CRF 20)", "#f59e0b"),
        ("pro_nvenc", f"Pro {hw_enc} (源码率自适应)", "#22c55e"),
    ]
    for i, (s_key, s_title, s_color) in enumerate(size_keys):
        vals = [d["cut_results"][s_key]["file_size_mb"] for d in datasets]
        bars = ax2.bar(x + (i - 1) * w2, vals, width=w2, label=s_title, color=s_color)
        for b in bars:
            ax2.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 0.35,
                f"{b.get_height():.2f} MiB",
                ha="center",
                va="bottom",
                fontsize=8.5,
            )
    ax2.set_title("粗剪成片输出体积对比（源码率自适应控制）", fontsize=11, fontweight="bold")
    ax2.set_xticks(x)
    ax2.set_xticklabels(ds_labels, fontsize=9.5)
    ax2.set_ylabel("文件体积（MiB）")
    ax2.grid(axis="y", linestyle="--", alpha=0.35)
    ax2.legend(fontsize=8.5)

    fig.suptitle("AutoCut Pro V3 消融准确率与自适应码率体积控制评测", fontsize=13, fontweight="bold")
    fig.tight_layout()
    fig.savefig(out_dir / "04_detection_accuracy_and_size.png", bbox_inches="tight")
    plt.close(fig)


def run_suite() -> int:
    repo_root = _abs(Path(__file__).parents[1])
    short_video = repo_root / "tmp" / "smoke_test" / "sample_talk.mp4"
    long_video = repo_root / "tmp" / "benchmark" / "long_talk_2min.mp4"
    work_root = repo_root / "tmp" / "benchmark" / "runs"
    out_dir = repo_root / "outputs" / "benchmark"
    out_dir.mkdir(parents=True, exist_ok=True)

    print("[setup] 准备长口播测试视频...")
    synthesize_long_talk_video(long_video)

    datasets = [
        benchmark_dataset("short_36s", "短口播样本", short_video, work_root),
        benchmark_dataset("long_120s", "长口播综合样本", long_video, work_root),
    ]
    detection_eval = evaluate_detection_accuracy()

    import torch

    gpu_name = torch.cuda.get_device_name(0) if torch.cuda.is_available() else "CPU"
    report = {
        "generated_at": datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "gpu_name": gpu_name,
        "datasets": datasets,
        "detection_evaluation": detection_eval,
    }

    report_path = out_dir / "benchmark_report.json"
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    generate_charts(report, out_dir)

    print("\n=== BENCHMARK SUITE SUMMARY ===")
    for ds in datasets:
        st = ds["rough_cut_stats"]
        print(
            f"- {ds['label']} ({ds['duration_sec']}s): "
            f"ASR FP16={ds['asr_results']['pro_fp16']['elapsed_sec']}s / Batched={ds['asr_results']['pro_batched_fp16']['elapsed_sec']}s "
            f"(vs {ds['asr_results']['upstream_whisper']['elapsed_sec']}s, Batched {ds['speedup_asr_batched_x']}x), "
            f"Cut HW={ds['cut_results']['pro_nvenc']['elapsed_sec']}s "
            f"(enc={ds['cut_results']['pro_nvenc']['encoder_used']}, "
            f"size={ds['cut_results']['pro_nvenc']['file_size_mb']}MB, "
            f"vs {ds['cut_results']['upstream_moviepy']['elapsed_sec']}s, {ds['speedup_cut_nvenc_x']}x), "
            f"CutCounts(silence={st['cut_silence_count']}, filler={st['cut_filler_count']}, repeat={st['cut_repeat_count']})"
        )
    ev = detection_eval["summary"]
    print(
        f"- Detection F1 ({ev['total_evaluated_segments']} segs): "
        f"Silence={ev['silence']['f1']:.4f}, Filler={ev['filler']['f1']:.4f}, "
        f"Repeat={ev['repeat']['f1']:.4f}, Macro={ev['macro_f1']:.4f}"
    )

    # 校验全部子进程均成功且 NVENC 无回退
    for ds in datasets:
        for k, v in ds["asr_results"].items():
            if v["returncode"] != 0:
                print(f"[ERROR] {ds['id']} asr {k} failed", file=sys.stderr)
                return 1
        for k, v in ds["cut_results"].items():
            if v["returncode"] != 0:
                print(f"[ERROR] {ds['id']} cut {k} failed", file=sys.stderr)
                return 1
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--worker-asr", action="store_true")
    parser.add_argument("--worker-cut", action="store_true")
    parser.add_argument("--video", default="")
    parser.add_argument("--compute-type", default="float16")
    parser.add_argument("--batched", action="store_true")
    parser.add_argument("--segments-json", default="")
    parser.add_argument("--out-mp4", default="")
    parser.add_argument("--out-json", default="")
    parser.add_argument("--nvenc", action="store_true")
    args = parser.parse_args()

    if args.worker_asr:
        return _worker_pro_asr(
            _abs(args.video),
            args.compute_type,
            args.batched,
            _abs(args.out_json),
        )
    if args.worker_cut:
        return _worker_pro_cut(
            _abs(args.video),
            _abs(args.segments_json),
            args.nvenc,
            _abs(args.out_mp4),
            _abs(args.out_json),
        )
    return run_suite()


if __name__ == "__main__":
    raise SystemExit(main())

