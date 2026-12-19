@echo off
chcp 65001 >nul
setlocal EnableExtensions

cd /d "%~dp0..\.."
echo ==================================================
echo   AutoCut Pro V3 - Windows 一键依赖安装
echo ==================================================
echo.

set "PY_CMD="
py -3.12 -c "import sys; raise SystemExit(0 if (3,10)<=sys.version_info[:2]<=(3,12) else 1)" >nul 2>&1
if not errorlevel 1 set "PY_CMD=py -3.12"
if not defined PY_CMD (
    py -3.11 -c "import sys; raise SystemExit(0 if (3,10)<=sys.version_info[:2]<=(3,12) else 1)" >nul 2>&1
    if not errorlevel 1 set "PY_CMD=py -3.11"
)
if not defined PY_CMD (
    py -3.10 -c "import sys; raise SystemExit(0 if (3,10)<=sys.version_info[:2]<=(3,12) else 1)" >nul 2>&1
    if not errorlevel 1 set "PY_CMD=py -3.10"
)
if not defined PY_CMD (
    python -c "import sys; raise SystemExit(0 if (3,10)<=sys.version_info[:2]<=(3,12) else 1)" >nul 2>&1
    if not errorlevel 1 set "PY_CMD=python"
)

if not defined PY_CMD (
    echo [错误] 未检测到可用的 Python 3.10 - 3.12 环境！
    echo 请先安装 Python 3.12（建议勾选 Add python.exe to PATH）后重试。
    pause
    exit /b 1
)
echo [1/5] 检测到 Python 命令: %PY_CMD%

set "FFMPEG_MISSING=0"
ffmpeg -version >nul 2>&1
if errorlevel 1 (
    set "FFMPEG_MISSING=1"
    echo [警告] 当前 PATH 中未检测到 ffmpeg，导出视频前请先安装：
    echo        winget install Gyan.FFmpeg
    echo        安装后重开终端即可生效，先继续配置 Python 依赖...
) else (
    echo [2/5] 检测到 FFmpeg 已就绪。
)

if not exist ".venv\Scripts\python.exe" (
    echo [3/5] 正在创建虚拟环境 .venv ...
    %PY_CMD% -m venv ".venv"
    if errorlevel 1 (
        echo [错误] 创建虚拟环境失败！
        pause
        exit /b 1
    )
) else (
    echo [3/5] 复用已有虚拟环境 .venv。
)

set "VENV_PY=.venv\Scripts\python.exe"
set "USE_GPU="
if /i "%~1"=="gpu" set "USE_GPU=1"
if /i "%~1"=="cpu" set "USE_GPU=0"
if not defined USE_GPU (
    nvidia-smi >nul 2>&1
    if not errorlevel 1 (
        set "USE_GPU=1"
    ) else (
        set "USE_GPU=0"
    )
)

echo [4/5] 正在更新 pip 与构建工具...
"%VENV_PY%" -m pip install --upgrade pip setuptools wheel -i https://pypi.tuna.tsinghua.edu.cn/simple
if errorlevel 1 (
    echo [提示] 清华源更新 pip 失败，尝试默认源...
    "%VENV_PY%" -m pip install --upgrade pip setuptools wheel
)

if "%USE_GPU%"=="1" (
    echo [5/5] 检测到 NVIDIA GPU，正在安装 CUDA 版 PyTorch 与 GPU 运行依赖...
    "%VENV_PY%" -m pip install torch --index-url https://download.pytorch.org/whl/cu128
    if errorlevel 1 (
        echo [提示] cu128 安装失败，自动回退尝试 cu124...
        "%VENV_PY%" -m pip install torch --index-url https://download.pytorch.org/whl/cu124
        if errorlevel 1 (
            echo [错误] CUDA 版 PyTorch 安装失败，可尝试运行: 一键安装依赖.bat cpu
            pause
            exit /b 1
        )
    )
    "%VENV_PY%" -m pip install -r "autocut-pro\requirements-gpu.txt" -i https://pypi.tuna.tsinghua.edu.cn/simple
    if errorlevel 1 (
        echo [错误] GPU 运行依赖安装失败！
        pause
        exit /b 1
    )
) else (
    echo [5/5] 未检测到 NVIDIA GPU（或指定 cpu 模式），正在安装 CPU 版 PyTorch 与精简运行依赖...
    "%VENV_PY%" -m pip install torch --index-url https://download.pytorch.org/whl/cpu
    if errorlevel 1 (
        echo [错误] CPU 版 PyTorch 安装失败！
        pause
        exit /b 1
    )
    "%VENV_PY%" -m pip install -r "autocut-pro\requirements.txt" -i https://pypi.tuna.tsinghua.edu.cn/simple
    if errorlevel 1 (
        echo [错误] 运行依赖安装失败！
        pause
        exit /b 1
    )
)

"%VENV_PY%" -m pip install --no-deps -e "autocut-pro"
if errorlevel 1 (
    echo [错误] 本地包可编辑安装失败！
    pause
    exit /b 1
)

echo.
echo ==================================================
echo   全部依赖安装完成！
if "%FFMPEG_MISSING%"=="1" (
    echo   [提醒] 别忘了安装 FFmpeg: winget install Gyan.FFmpeg
)
echo   下一步请直接双击: 启动工作台.bat
echo ==================================================
pause
exit /b 0
