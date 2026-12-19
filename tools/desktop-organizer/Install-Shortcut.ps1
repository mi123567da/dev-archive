[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = Join-Path $desktop '整理桌面到Start11.lnk'
$scriptPath = Join-Path $PSScriptRoot 'Organize-DesktopToStart11.ps1'
$powerShellPath = Join-Path $PSHOME 'powershell.exe'

if (-not (Test-Path -LiteralPath $scriptPath)) {
    throw "找不到整理脚本：$scriptPath"
}

$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $powerShellPath
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scriptPath`""
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.Description = '将个人桌面内容移动到 Start11 的 Tools 分组'
$start11Icon = "${env:ProgramFiles(x86)}\Stardock\Start11\Start11Config.exe"
$shortcut.IconLocation = if (Test-Path -LiteralPath $start11Icon) { "$start11Icon,0" } else { "$env:SystemRoot\System32\shell32.dll,167" }
$shortcut.WindowStyle = 7
$shortcut.Save()

Write-Output $shortcutPath
