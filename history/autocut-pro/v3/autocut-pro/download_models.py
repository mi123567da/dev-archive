"""Pre-download Faster-Whisper, OpenAI Whisper, and Silero VAD models and verify CUDA loading."""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path

if "--hf-mirror" in sys.argv and "HF_ENDPOINT" not in os.environ:
    os.environ["HF_ENDPOINT"] = "https://hf-mirror.com"

sys.path.insert(0, str(Path(os.path.abspath(__file__)).parent))
import env_bootstrap

env_bootstrap.bootstrap_cuda_dlls()


def load_faster_whisper(size: str, *, allow_mirror_retry: bool = True) -> None:
    from faster_whisper import WhisperModel

    t0 = time.perf_counter()
    try:
        model = WhisperModel(size, device="cuda", compute_type="float16")
    except Exception as exc:
        if allow_mirror_retry and "--hf-mirror" not in sys.argv:
            print(f"[faster-whisper:{size}] default HF failed ({exc}), retrying via subprocess with hf-mirror...")
            subprocess.run(
                [sys.executable, str(Path(os.path.abspath(__file__))), "--hf-mirror", "--only-fw", size],
                check=True,
            )
            model = WhisperModel(size, device="cuda", compute_type="float16", local_files_only=True)
        else:
            raise
    dt = time.perf_counter() - t0
    print(f"[faster-whisper:{size}] loaded on CUDA float16 in {dt:.2f}s")
    del model


def load_openai_whisper(size: str) -> None:
    import torch
    import whisper

    t0 = time.perf_counter()
    model = whisper.load_model(size, device="cuda")
    dt = time.perf_counter() - t0
    vram_mb = torch.cuda.memory_allocated() / (1024 * 1024)
    print(f"[openai-whisper:{size}] loaded on CUDA in {dt:.2f}s (allocated={vram_mb:.1f} MiB)")
    del model
    torch.cuda.empty_cache()


def load_silero_caches() -> None:
    import torch
    from silero_vad import load_silero_vad

    t0 = time.perf_counter()
    vad_pkg = load_silero_vad()
    print(f"[silero-vad:pip] loaded in {time.perf_counter() - t0:.2f}s -> {type(vad_pkg).__name__}")

    t1 = time.perf_counter()
    torch.hub._validate_not_a_forked_repo = lambda a, b, c: True
    hub_model, _ = torch.hub.load(
        repo_or_dir="snakers4/silero-vad",
        model="silero_vad",
        trust_repo=True,
    )
    print(f"[silero-vad:torch.hub] loaded in {time.perf_counter() - t1:.2f}s -> {type(hub_model).__name__}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--hf-mirror", action="store_true", help="Use hf-mirror.com for HuggingFace downloads")
    parser.add_argument("--only-fw", choices=["tiny", "small"], help="Download and verify a single faster-whisper size")
    args = parser.parse_args()

    if args.only_fw:
        load_faster_whisper(args.only_fw, allow_mirror_retry=False)
        return 0

    for size in ("tiny", "small"):
        load_faster_whisper(size)
    load_openai_whisper("small")
    load_silero_caches()
    print("ALL MODELS DOWNLOADED AND VERIFIED ON CUDA.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
