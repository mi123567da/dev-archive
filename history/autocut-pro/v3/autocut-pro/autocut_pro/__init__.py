"""AutoCut Pro：口播视频智能粗剪与可视化系统。"""

from __future__ import annotations

import env_bootstrap

# 在导入 faster_whisper / ctranslate2 前注入 Windows CUDA/cuDNN DLL 目录
env_bootstrap.bootstrap_cuda_dlls()

__version__ = "3.0.0"
