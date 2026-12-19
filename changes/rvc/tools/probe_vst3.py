"""
只读探测本机候选 VST3 插件在 Spotify pedalboard 下的加载能力、单帧处理耗时、
报告延迟以及 raw_state 状态保存兼容性。

用法:
  python tools/probe_vst3.py                 # 逐个子进程隔离探测全部候选插件
  python tools/probe_vst3.py --single <path> # 在当前进程探测单个插件并输出 JSON
"""

import argparse
import json
import os
import subprocess
import sys
import time
import numpy as np

CANDIDATE_VST3 = [
    ("Bertom_Denoiser_AVX2", r"C:\Program Files\Common Files\VST3\Bertom Audio\Bertom_Denoiser_x64_avx2.vst3"),
    ("Bertom_DenoiserPro", r"C:\Program Files\Common Files\VST3\Bertom Audio\Bertom_DenoiserPro.vst3"),
    ("FabFilter_ProQ4", r"C:\Program Files\Common Files\VST3\FabFilter\FabFilter Pro-Q 4.vst3"),
    ("T_De_Esser_2", r"C:\Program Files\Common Files\VST3\T-De-Esser 2.vst3"),
    ("DMG_EQuick", r"C:\Program Files\Common Files\VST3\DMGAudio\EQuick.vst3"),
    ("DMG_TrackDS", r"C:\Program Files\Common Files\VST3\DMGAudio\TrackDS.vst3"),
    ("Nuro_Xvox", r"C:\Program Files\Common Files\VST3\Nuro Audio\Xvox.vst3"),
    ("Slate_FreshAir", r"C:\Program Files\Common Files\VST3\Fresh Air.vst3"),
    ("iZotope_RX11_DeNoise", r"C:\Program Files\Common Files\VST3\iZotope\RX 11 Voice De-noise.vst3"),
    ("PA_SPL_DeEsser", r"C:\Program Files\Common Files\VST3\Plugin Alliance\SPL De-Esser.vst3"),
]


def probe_single(path: str, sample_rate: float = 48000.0, block_size: int = 512, frames: int = 20) -> dict:
    result = {
        "path": path,
        "exists": os.path.exists(path),
        "loaded": False,
        "name": "",
        "reported_latency_samples": None,
        "reported_latency_ms": None,
        "avg_frame_ms": None,
        "max_frame_ms": None,
        "nan_or_inf": None,
        "raw_state_ok": False,
        "raw_state_bytes": 0,
        "param_count": 0,
        "error": None,
    }
    if not result["exists"]:
        result["error"] = "file_not_found"
        return result

    try:
        from pedalboard import load_plugin
    except Exception as exc:
        result["error"] = f"import_pedalboard_failed: {exc}"
        return result

    try:
        t0 = time.perf_counter()
        plugin = load_plugin(path)
        load_ms = (time.perf_counter() - t0) * 1000.0
        result["loaded"] = True
        result["load_ms"] = round(load_ms, 2)
        result["name"] = getattr(plugin, "name", os.path.basename(path))
        rep_lat = getattr(plugin, "reported_latency_samples", 0) or 0
        result["reported_latency_samples"] = int(rep_lat)
        result["reported_latency_ms"] = round(rep_lat * 1000.0 / sample_rate, 3)

        try:
            result["param_count"] = len(getattr(plugin, "parameters", {}))
        except Exception:
            result["param_count"] = -1

        # 48kHz / 512 samples 立体声混合测试信号 (正弦 + 微弱白噪)
        t_axis = np.arange(block_size, dtype=np.float32) / sample_rate
        mono = (0.15 * np.sin(2.0 * np.pi * 220.0 * t_axis) + 0.002 * np.random.RandomState(42).randn(block_size)).astype(np.float32)
        buf = np.stack([mono, mono], axis=0)

        # 预热 3 帧
        for idx in range(3):
            _ = plugin.process(buf, sample_rate=sample_rate, reset=(idx == 0))

        times_ms = []
        has_bad = False
        for _ in range(frames):
            ts = time.perf_counter()
            out = plugin.process(buf, sample_rate=sample_rate, reset=False)
            dt = (time.perf_counter() - ts) * 1000.0
            times_ms.append(dt)
            if not np.all(np.isfinite(out)):
                has_bad = True

        result["avg_frame_ms"] = round(float(np.mean(times_ms)), 3)
        result["max_frame_ms"] = round(float(np.max(times_ms)), 3)
        result["nan_or_inf"] = has_bad

        try:
            state = plugin.raw_state
            if isinstance(state, (bytes, bytearray)) and len(state) > 0:
                plugin.raw_state = bytes(state)
                result["raw_state_ok"] = True
                result["raw_state_bytes"] = len(state)
        except Exception as exc:
            result["raw_state_error"] = str(exc)

    except Exception as exc:
        result["error"] = f"{type(exc).__name__}: {exc}"

    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--single", type=str, default=None)
    parser.add_argument("--out", type=str, default=None)
    args = parser.parse_args()

    if args.single:
        res = probe_single(args.single)
        print(json.dumps(res, ensure_ascii=False))
        return

    all_results = []
    for label, path in CANDIDATE_VST3:
        entry = {"label": label, "path": path}
        try:
            proc = subprocess.run(
                [sys.executable, os.path.abspath(__file__), "--single", path],
                capture_output=True,
                text=True,
                timeout=15,
                encoding="utf-8",
                errors="replace",
            )
            if proc.returncode == 0 and proc.stdout.strip():
                last_line = proc.stdout.strip().splitlines()[-1]
                data = json.loads(last_line)
                entry.update(data)
            else:
                entry["loaded"] = False
                entry["error"] = f"subprocess_rc={proc.returncode}; stderr={proc.stderr.strip()[:240]}"
        except subprocess.TimeoutExpired:
            entry["loaded"] = False
            entry["error"] = "timeout_15s"
        except Exception as exc:
            entry["loaded"] = False
            entry["error"] = str(exc)
        all_results.append(entry)
        print(f"[{label}] loaded={entry.get('loaded')} avg_ms={entry.get('avg_frame_ms')} lat_ms={entry.get('reported_latency_ms')} raw_state={entry.get('raw_state_ok')} err={entry.get('error')}")

    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            json.dump(all_results, f, ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
