@echo off
setlocal
cd /d "%~dp0chat-lora"
"%~dp0PolyStrata-main\terminal\.venv\Scripts\python.exe" -B -X utf8 "%~dp0chat-lora\launch.py" %*
if errorlevel 1 (
 echo Qwen4 launch failed. Check chat-lora\web.log or launch-qwen4-original.bat
 pause
 exit /b 1
)
exit /b 0

