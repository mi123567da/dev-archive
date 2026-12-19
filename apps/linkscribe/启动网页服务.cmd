@echo off
setlocal
cd /d "%~dp0"
if not defined LINKSCRIBE_ACCESS_KEY for /f %%i in ('powershell -NoProfile -Command "[guid]::NewGuid().ToString('N').Substring(0,10)"') do set "LINKSCRIBE_ACCESS_KEY=%%i"
echo.
echo LinkScribe submission password: %LINKSCRIBE_ACCESS_KEY%
echo Share this password only with people who may submit jobs.
echo The browser will open at http://127.0.0.1:8765/
echo.
uv run python -m linkscribe.web --host 0.0.0.0 --port 8765 --open-browser
pause
