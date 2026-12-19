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
if not defined HF_ENDPOINT set "HF_ENDPOINT=https://hf-mirror.com"

ffmpeg -version >nul 2>&1
if errorlevel 1 (
    echo [警告] 未在 PATH 中检测到 ffmpeg，导出视频可能失败。
    echo        建议先执行: winget install Gyan.FFmpeg
    echo.
)

echo 正在启动 AutoCut Pro V3 可视化工作台 (http://127.0.0.1:8765)...
echo 首次加载模型将自动通过 %HF_ENDPOINT% 镜像拉取，请耐心等待。
echo 按 Ctrl+C 可停止服务。
echo.

start "" cmd /c "timeout /t 2 /nobreak >nul & start "" http://127.0.0.1:8765"
".venv\Scripts\python.exe" -m autocut_pro serve --host 127.0.0.1 --port 8765
if errorlevel 1 (
    echo.
    echo [错误] Web 工作台异常退出，请查看上方报错信息。
    pause
    exit /b 1
)
exit /b 0
