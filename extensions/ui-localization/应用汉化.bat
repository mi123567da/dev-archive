@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0应用汉化.ps1"
if errorlevel 1 (
  echo.
  echo [失败] 汉化补丁应用出错，请查看上方报错信息。
  pause
  exit /b 1
)
timeout /t 2 /nobreak >nul
