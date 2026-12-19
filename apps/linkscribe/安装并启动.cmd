@echo off
chcp 65001 >nul
cd /d "%~dp0"
where uv >nul 2>nul
if errorlevel 1 (
  echo 未找到 uv，请先安装 uv：https://docs.astral.sh/uv/
  pause
  exit /b 1
)
echo 正在检查运行环境，首次启动会安装依赖……
uv sync
if errorlevel 1 (
  echo 依赖安装失败，请检查网络。
  pause
  exit /b 1
)
uv run python -m playwright install chromium
if errorlevel 1 (
  echo Browser installation failed. Please check network.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0create-shortcut.ps1"
uv run python -m linkscribe
