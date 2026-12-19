@echo off
setlocal
pushd "%~dp0" || exit /b 1
if exist "..\runtime\node.exe" (
  "..\runtime\node.exe" dev.mjs --open %*
) else (
  node dev.mjs --open %*
)
set "code=%errorlevel%"
if not "%code%"=="0" if "%~1"=="" pause
popd
exit /b %code%
