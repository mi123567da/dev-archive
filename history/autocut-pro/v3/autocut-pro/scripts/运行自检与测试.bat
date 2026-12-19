@echo off
chcp 65001 >nul
setlocal EnableExtensions

cd /d "%~dp0..\.."
if not exist ".venv\Scripts\python.exe" (
    echo [错误] 未找到虚拟环境 .venv！
    echo 请先双击运行 一键安装依赖.bat 完成环境配置。
    pause
    exit /b 1
)

set "PYTHONPATH=%CD%\autocut-pro;%PYTHONPATH%"
set "VENV_PY=.venv\Scripts\python.exe"

echo ==================================================
echo   AutoCut Pro V3 - 环境自检与自动化测试
echo ==================================================
echo.

"%VENV_PY%" -c "import autocut_pro, platform, shutil, sys, torch, av, faster_whisper, silero_vad, fastapi; from autocut_pro.engine.cutter import probe_hardware_encoder; enc = probe_hardware_encoder(); print('Python:', platform.python_version(), sys.executable); print('av:', av.__version__); print('FFmpeg:', shutil.which('ffmpeg') or 'NOT FOUND'); print('CUDA available:', torch.cuda.is_available(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU'); print('Best H.264 encoder:', enc['best_encoder'], '| HW:', enc['hw_available'])"
if errorlevel 1 (
    echo [错误] 基础环境自检失败，请先确认依赖是否安装完整。
    pause
    exit /b 1
)

echo.
"%VENV_PY%" -m pytest --version >nul 2>&1
if errorlevel 1 (
    echo [提示] 当前环境未安装 pytest（仅安装了最小运行依赖）。
    echo 如需运行自动化测试，请先执行：
    echo   .venv\Scripts\python.exe -m pip install -r autocut-pro\requirements-dev.txt -i https://pypi.tuna.tsinghua.edu.cn/simple
    pause
    exit /b 0
)

"%VENV_PY%" -c "import sys, torch; sys.exit(0 if torch.cuda.is_available() else 1)"
if not errorlevel 1 (
    echo [模式] 检测到 CUDA GPU，运行全部 18 项端到端测试...
    "%VENV_PY%" -m pytest "autocut-pro\tests" -p no:cacheprovider -v
) else (
    echo [模式] 未检测到 CUDA GPU，跳过需 GPU 的 test_pipeline_e2e.py，运行 CPU 核心单元测试...
    "%VENV_PY%" -m pytest "autocut-pro\tests\test_vad.py" "autocut-pro\tests\test_analyzer.py" "autocut-pro\tests\test_cutter.py" -p no:cacheprovider -v
)

echo.
pause
exit /b 0
