@echo off
title AgentHub Desktop
cd /d "%~dp0"
set "ELECTRON_MIRROR=https://npmmirror.com/mirrors/electron/"

if not exist "node_modules" (
  echo [AgentHub] Installing dependencies...
  call npm install
  if errorlevel 1 goto :error
)

echo [AgentHub] Starting desktop windows...
call npm run dev
if errorlevel 1 goto :error
exit /b 0

:error
echo.
echo [AgentHub] Startup failed. Review the error above.
pause
exit /b 1
