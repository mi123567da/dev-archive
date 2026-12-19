@echo off
setlocal
if exist "%~dp0runtime\python.exe" (
  "%~dp0runtime\python.exe" -I -B -X utf8 "%~dp0offline.py" %*
) else (
  python -I -B -X utf8 "%~dp0offline.py" %*
)
exit /b %ERRORLEVEL%
