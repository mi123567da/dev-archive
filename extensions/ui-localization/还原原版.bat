@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0还原原版.ps1"
if errorlevel 1 (
  echo.
  echo [失败] 还原原版出错，请查看上方报错信息。
  pause
  exit /b 1
)
timeout /t 2 /nobreak >nul
