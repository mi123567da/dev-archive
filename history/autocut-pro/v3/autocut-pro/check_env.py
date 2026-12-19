"""Environment verification script for AutoCut Pro dual-engine GPU setup."""

from __future__ import annotations

import ctypes
import platform
import subprocess
import sys

from env_bootstrap import bootstrap_cuda_dlls, ensure_ffmpeg


def check_dll(name: str) -> tuple[bool, str]:
    try:
        ctypes.WinDLL(name)
        return True, "loaded"
    except OSError as exc:
        return False, str(exc)


def main() -> int:
    added_dirs = bootstrap_cuda_dlls()
    print(f"Python: {platform.python_version()} ({sys.executable})")
    print(f"Bootstrapped DLL dirs: {added_dirs}")

    failures: list[str] = []

    ffmpeg_path = ensure_ffmpeg()
    if ffmpeg_path:
        ver = subprocess.run(
            [ffmpeg_path, "-version"],
            capture_output=True,
            text=True,
            check=False,
        )
        first_line = ver.stdout.splitlines()[0] if ver.stdout else "unknown"
        print(f"ffmpeg: {ffmpeg_path} | {first_line}")
    else:
        failures.append("ffmpeg not found in PATH")

    try:
        import torch

        cuda_ok = torch.cuda.is_available()
        print(f"torch: {torch.__version__} | cuda_available={cuda_ok} | cuda={torch.version.cuda}")
        if not cuda_ok:
            failures.append("torch.cuda.is_available() is False")
        else:
            name = torch.cuda.get_device_name(0)
            cap = torch.cuda.get_device_capability(0)
            a = torch.randn((512, 512), device="cuda", dtype=torch.float16)
            b = torch.randn((512, 512), device="cuda", dtype=torch.float16)
            c = torch.matmul(a, b)
            torch.cuda.synchronize()
            print(f"GPU[0]: {name} | capability=sm_{cap[0]}{cap[1]} | matmul_sum={float(c.sum()):.2f}")
    except Exception as exc:
        failures.append(f"torch check failed: {exc}")

    for dll_name in ("cudnn_ops64_9.dll", "cudnn_cnn64_9.dll", "cublas64_12.dll"):
        ok, msg = check_dll(dll_name)
        print(f"DLL {dll_name}: {'OK' if ok else 'FAIL'} ({msg})")
        if not ok:
            failures.append(f"DLL {dll_name} failed: {msg}")

    try:
        import ctranslate2

        cnt = ctranslate2.get_cuda_device_count()
        types = ctranslate2.get_supported_compute_types("cuda") if cnt > 0 else set()
        print(f"ctranslate2: {ctranslate2.__version__} | cuda_devices={cnt} | types={sorted(types)}")
        if cnt < 1:
            failures.append("ctranslate2 cuda device count < 1")
    except Exception as exc:
        failures.append(f"ctranslate2 check failed: {exc}")

    modules = [
        "faster_whisper",
        "whisper",
        "silero_vad",
        "onnxruntime",
        "moviepy.editor",
        "opencc",
        "srt",
        "fastapi",
        "uvicorn",
        "pynvml",
        "matplotlib",
        "pandas",
        "pytest",
    ]
    for mod_name in modules:
        try:
            mod = __import__(mod_name, fromlist=["__version__"])
            ver = getattr(mod, "__version__", "ok")
            print(f"module {mod_name}: {ver}")
        except Exception as exc:
            failures.append(f"module {mod_name} import failed: {exc}")

    if failures:
        print("\nFAILURES:")
        for item in failures:
            print(f" - {item}")
        return 1

    print("\nALL ENVIRONMENT CHECKS PASSED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
