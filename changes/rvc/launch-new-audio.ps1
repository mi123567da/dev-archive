# 新版 RVC 一键启动（直连系统默认麦克风方案，无需 Voicemeeter）
$ErrorActionPreference = "SilentlyContinue"
$mutex = New-Object System.Threading.Mutex($false, "Local\RVC-New-Voicemeeter-Launcher")
if (-not $mutex.WaitOne(0)) { exit }
$logDir = Join-Path $PSScriptRoot 'logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$env:RVC_CUDA_GRAPH = "1"
Set-Location -LiteralPath $PSScriptRoot
& python -u realtime_gui.py *>> "$logDir\launch_latest.log"
$mutex.ReleaseMutex()
