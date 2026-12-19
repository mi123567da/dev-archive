@echo off
setlocal
chcp 65001 >nul
pushd "%~dp0"
python -I -B -X utf8 "接片.py" --flow --chapter 19
set "result=%errorlevel%"
if not "%result%"=="0" echo 请先查看上面的提示。Python、FFmpeg 和 FFprobe 均需已安装。
if "%result%"=="0" echo 操作完成。
popd
if /i not "%~1"=="--no-pause" pause
exit /b %result%
