"""Dual-engine GPU smoke benchmark: upstream AutoCut (OpenAI Whisper) vs Faster-Whisper + Silero VAD."""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import os
import sys
import time
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(os.path.abspath(__file__)).parent))
import env_bootstrap

env_bootstrap.bootstrap_cuda_dlls()


def _get_vram_used_mb(handle: Any) -> float:
    import pynvml

    info = pynvml.nvmlDeviceGetMemoryInfo(handle)
    return info.used / (1024 * 1024)


def run_monitored_subprocess(cmd: list[str], cwd: Path) -> dict[str, Any]:
    import pynvml

    pynvml.nvmlInit()
    try:
        handle = pynvml.nvmlDeviceGetHandleByIndex(0)
        gpu_name = pynvml.nvmlDeviceGetName(handle)
        if isinstance(gpu_name, bytes):
            gpu_name = gpu_name.decode("utf-8", errors="replace")

        baseline_mb = _get_vram_used_mb(handle)
        peak_mb = baseline_mb

        t0 = time.perf_counter()
        proc = subprocess.Popen(
            cmd,
            cwd=str(cwd),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        while proc.poll() is None:
            cur_mb = _get_vram_used_mb(handle)
            if cur_mb > peak_mb:
                peak_mb = cur_mb
            time.sleep(0.05)

        elapsed = time.perf_counter() - t0
        stdout, stderr = proc.communicate()
        cur_mb = _get_vram_used_mb(handle)
        if cur_mb > peak_mb:
            peak_mb = cur_mb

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


def run_upgraded_worker(video_path: Path, out_json: Path) -> int:
    import av
    import numpy as np
    import torch
    from faster_whisper import WhisperModel
    from silero_vad import get_speech_timestamps, load_silero_vad

    t_all0 = time.perf_counter()

    # Decode 16kHz mono float32 audio using PyAV for Silero VAD check
    container = av.open(str(video_path))
    resampler = av.AudioResampler(format="flt", layout="mono", rate=16000)
    chunks: list[np.ndarray] = []
    for frame in container.decode(audio=0):
        for resampled in resampler.resample(frame):
            arr = resampled.to_ndarray()
            chunks.append(arr.reshape(-1))
    container.close()
    audio_np = np.concatenate(chunks) if chunks else np.zeros(0, dtype=np.float32)
    audio_dur = len(audio_np) / 16000.0

    t_vad0 = time.perf_counter()
    vad_model = load_silero_vad()
    timestamps = get_speech_timestamps(
        torch.from_numpy(audio_np),
        vad_model,
        sampling_rate=16000,
        return_seconds=True,
    )
    vad_sec = time.perf_counter() - t_vad0
    speech_dur = sum(seg["end"] - seg["start"] for seg in timestamps)

    t_load0 = time.perf_counter()
    model = WhisperModel("small", device="cuda", compute_type="float16", local_files_only=True)
    load_sec = time.perf_counter() - t_load0

    t_tr0 = time.perf_counter()
    segments_iter, info = model.transcribe(
        str(video_path),
        language="zh",
        vad_filter=True,
        beam_size=5,
    )
    segments = [
        {"start": round(s.start, 2), "end": round(s.end, 2), "text": s.text.strip()}
        for s in segments_iter
    ]
    transcribe_sec = time.perf_counter() - t_tr0
    total_sec = time.perf_counter() - t_all0

    payload = {
        "audio_duration_sec": round(audio_dur, 2),
        "vad_detect_sec": round(vad_sec, 3),
        "vad_segments_count": len(timestamps),
        "vad_speech_sec": round(speech_dur, 2),
        "vad_speech_ratio": round((speech_dur / audio_dur) if audio_dur > 0 else 0.0, 3),
        "vad_segments": timestamps,
        "model_load_sec": round(load_sec, 3),
        "transcribe_sec": round(transcribe_sec, 3),
        "worker_total_sec": round(total_sec, 3),
        "detected_language": info.language,
        "language_probability": round(info.language_probability, 4),
        "segments_count": len(segments),
        "segments": segments,
        "transcript_text": " ".join(s["text"] for s in segments if s["text"]),
    }
    out_json.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0 if payload["transcript_text"].strip() else 1


def run_benchmark(video_path: Path, out_dir: Path) -> int:
    baseline_dir = out_dir / "baseline"
    baseline_dir.mkdir(parents=True, exist_ok=True)
    baseline_video = baseline_dir / video_path.name
    shutil.copy2(video_path, baseline_video)

    for ext in (".srt", ".md"):
        old_file = baseline_video.with_suffix(ext)
        if old_file.exists():
            old_file.unlink()

    py_exe = sys.executable
    repo_root = Path(os.path.abspath(__file__)).parent.parent

    # 1. Upstream AutoCut baseline
    baseline_cmd = [
        py_exe,
        "-m",
        "autocut",
        "-t",
        str(baseline_video),
        "--whisper-model",
        "small",
        "--device",
        "cuda",
        "--lang",
        "zh",
    ]
    print("[1/2] Running upstream AutoCut baseline...")
    base_res = run_monitored_subprocess(baseline_cmd, cwd=repo_root)

    srt_path = baseline_video.with_suffix(".srt")
    md_path = baseline_video.with_suffix(".md")
    srt_text = srt_path.read_text(encoding="utf-8", errors="replace") if srt_path.exists() else ""
    md_text = md_path.read_text(encoding="utf-8", errors="replace") if md_path.exists() else ""
    srt_lines = [
        ln.strip()
        for ln in srt_text.splitlines()
        if ln.strip() and not ln.strip().isdigit() and "-->" not in ln
    ]
    baseline_summary = {
        "returncode": base_res["returncode"],
        "elapsed_sec": base_res["elapsed_sec"],
        "gpu_name": base_res["gpu_name"],
        "baseline_vram_mb": base_res["baseline_vram_mb"],
        "peak_vram_mb": base_res["peak_vram_mb"],
        "delta_vram_mb": base_res["delta_vram_mb"],
        "srt_exists": srt_path.exists(),
        "md_exists": md_path.exists(),
        "srt_nonempty": bool(srt_text.strip()),
        "md_nonempty": bool(md_text.strip()),
        "transcript_text": " ".join(srt_lines),
        "stderr_tail": "\n".join(base_res["stderr"].splitlines()[-15:]),
    }

    # 2. Upgraded Faster-Whisper + Silero VAD
    upgraded_worker_json = out_dir / "upgraded_worker.json"
    if upgraded_worker_json.exists():
        upgraded_worker_json.unlink()

    upgraded_cmd = [
        py_exe,
        str(Path(os.path.abspath(__file__))),
        "--run-upgraded-worker",
        "--video",
        str(video_path),
        "--worker-out",
        str(upgraded_worker_json),
    ]
    print("[2/2] Running upgraded Faster-Whisper + Silero VAD...")
    upg_res = run_monitored_subprocess(upgraded_cmd, cwd=repo_root)
    upg_detail = (
        json.loads(upgraded_worker_json.read_text(encoding="utf-8"))
        if upgraded_worker_json.exists()
        else {}
    )
    upgraded_summary = {
        "returncode": upg_res["returncode"],
        "elapsed_sec": upg_res["elapsed_sec"],
        "gpu_name": upg_res["gpu_name"],
        "baseline_vram_mb": upg_res["baseline_vram_mb"],
        "peak_vram_mb": upg_res["peak_vram_mb"],
        "delta_vram_mb": upg_res["delta_vram_mb"],
        **upg_detail,
        "stderr_tail": "\n".join(upg_res["stderr"].splitlines()[-15:]),
    }

    speedup = (
        round(baseline_summary["elapsed_sec"] / upgraded_summary["elapsed_sec"], 2)
        if upgraded_summary["elapsed_sec"] > 0
        else None
    )
    final_result = {
        "video": str(video_path),
        "baseline_autocut": baseline_summary,
        "upgraded_faster_whisper": upgraded_summary,
        "speedup_e2e_x": speedup,
    }
    out_result = out_dir / "smoke_result.json"
    out_result.write_text(json.dumps(final_result, ensure_ascii=False, indent=2), encoding="utf-8")

    print("\n=== SMOKE BENCHMARK SUMMARY ===")
    print(f"GPU: {baseline_summary['gpu_name']}")
    print(
        f"Baseline (AutoCut + OpenAI Whisper small): rc={baseline_summary['returncode']}, "
        f"e2e={baseline_summary['elapsed_sec']}s, peak_vram={baseline_summary['peak_vram_mb']} MiB "
        f"(+{baseline_summary['delta_vram_mb']} MiB), text={baseline_summary['transcript_text'][:100]}"
    )
    print(
        f"Upgraded (Faster-Whisper small fp16 + Silero VAD): rc={upgraded_summary['returncode']}, "
        f"e2e={upgraded_summary['elapsed_sec']}s (load={upgraded_summary.get('model_load_sec')}s, "
        f"transcribe={upgraded_summary.get('transcribe_sec')}s), "
        f"peak_vram={upgraded_summary['peak_vram_mb']} MiB (+{upgraded_summary['delta_vram_mb']} MiB), "
        f"vad_segs={upgraded_summary.get('vad_segments_count')}, "
        f"text={upgraded_summary.get('transcript_text', '')[:100]}"
    )
    print(f"End-to-end speedup: {speedup}x | saved: {out_result}")

    ok = (
        baseline_summary["returncode"] == 0
        and baseline_summary["srt_nonempty"]
        and baseline_summary["md_nonempty"]
        and upgraded_summary["returncode"] == 0
        and bool(upgraded_summary.get("transcript_text", "").strip())
    )
    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--run-upgraded-worker", action="store_true")
    parser.add_argument("--video", default="tmp/smoke_test/sample_talk.mp4")
    parser.add_argument("--worker-out", default="tmp/smoke_test/upgraded_worker.json")
    parser.add_argument("--out-dir", default="tmp/smoke_test")
    args = parser.parse_args()

    if args.run_upgraded_worker:
        return run_upgraded_worker(Path(os.path.abspath(args.video)), Path(os.path.abspath(args.worker_out)))
    return run_benchmark(Path(os.path.abspath(args.video)), Path(os.path.abspath(args.out_dir)))


if __name__ == "__main__":
    raise SystemExit(main())
