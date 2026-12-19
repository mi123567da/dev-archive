@echo off
setlocal
pushd "%~dp0" || exit /b 1
node dev.mjs %*
set "code=%errorlevel%"
if not "%code%"=="0" pause
popd
exit /b %code%
