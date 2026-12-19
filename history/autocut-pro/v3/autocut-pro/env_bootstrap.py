"""Environment bootstrap helpers for CUDA/cuDNN DLL discovery on Windows."""

from __future__ import annotations

import os
import shutil
import sys
from pathlib import Path
from typing import List


_DLL_DIR_HANDLES: List[object] = []


def find_nvidia_bin_dirs() -> List[Path]:
    """Locate nvidia/*/bin directories inside the active Python environment."""
    candidates: List[Path] = []
    roots = [Path(sys.prefix)]
    project_venv = Path(os.path.abspath(__file__)).parent.parent / ".venv"
    if project_venv.exists() and project_venv not in roots:
        roots.append(project_venv)

    subpaths = [
        Path("Lib/site-packages/nvidia/cudnn/bin"),
        Path("Lib/site-packages/nvidia/cublas/bin"),
        Path("Lib/site-packages/nvidia/cuda_runtime/bin"),
        Path("Lib/site-packages/nvidia/cuda_nvrtc/bin"),
    ]
    for root in roots:
        for rel in subpaths:
            p = root / rel
            if p.is_dir() and p not in candidates:
                candidates.append(p)
    return candidates


def bootstrap_cuda_dlls() -> List[str]:
    """Prepend NVIDIA wheel bin dirs to PATH and register via os.add_dll_directory."""
    added: List[str] = []
    current_path = os.environ.get("PATH", "")
    path_parts = [p for p in current_path.split(os.pathsep) if p]

    for bin_dir in find_nvidia_bin_dirs():
        s_dir = str(bin_dir)
        if hasattr(os, "add_dll_directory"):
            try:
                _DLL_DIR_HANDLES.append(os.add_dll_directory(s_dir))
            except OSError:
                pass
        if s_dir not in path_parts:
            path_parts.insert(0, s_dir)
            added.append(s_dir)

    if added:
        os.environ["PATH"] = os.pathsep.join(path_parts)
    return added


def ensure_ffmpeg() -> str | None:
    """Return resolved ffmpeg executable path if available."""
    return shutil.which("ffmpeg")
