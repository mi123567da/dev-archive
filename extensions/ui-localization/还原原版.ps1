$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AntigravityDir = Join-Path $env:LOCALAPPDATA 'Programs\antigravity'
$ExePath = Join-Path $AntigravityDir 'Antigravity.exe'
$AsarPath = Join-Path $AntigravityDir 'resources\app.asar'

Write-Host '[1/4] 正在检查并关闭运行中的 Antigravity 桌面端进程...'
$targets = Get-CimInstance Win32_Process | Where-Object {
    $_.ExecutablePath -and
    $_.ExecutablePath.StartsWith($AntigravityDir, [System.StringComparison]::OrdinalIgnoreCase) -and
    ($_.Name -eq 'Antigravity.exe' -or $_.Name -eq 'language_server.exe')
}
foreach ($p in $targets) {
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
}

Write-Host '[2/4] 正在等待 app.asar 文件锁释放...'
$unlocked = $false
for ($i = 0; $i -lt 40; $i++) {
    try {
        if (Test-Path -LiteralPath $AsarPath) {
            $fs = [System.IO.File]::Open($AsarPath, 'Open', 'ReadWrite', 'None')
            $fs.Close()
        }
        $unlocked = $true
        break
    } catch {
        Start-Sleep -Milliseconds 250
    }
}
if (-not $unlocked) {
    throw "等待超过 10 秒，app.asar 仍被占用：$AsarPath"
}

Write-Host '[3/4] 正在还原原版 app.asar...'
& node (Join-Path $ScriptDir 'patch.mjs') restore
if ($LASTEXITCODE -ne 0) {
    throw "patch.mjs restore 失败（退出码 $LASTEXITCODE）"
}

Write-Host '[4/4] 正在重新启动原版 Antigravity...'
if (Test-Path -LiteralPath $ExePath) {
    Start-Process -FilePath $ExePath -WorkingDirectory $AntigravityDir | Out-Null
}
Write-Host '已成功还原原版 Antigravity。'
