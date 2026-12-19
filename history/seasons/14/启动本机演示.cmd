@echo off
setlocal
pushd "%~dp0" || exit /b 1
if exist "..\runtime\node.exe" (
  "..\runtime\node.exe" demo.mjs --open %*
) else (
  node demo.mjs --open %*
)
set "code=%errorlevel%"
if not "%code%"=="0" if "%~1"=="" pause
popd
exit /b %code%
