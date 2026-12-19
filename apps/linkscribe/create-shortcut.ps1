$ErrorActionPreference = 'Stop'
$launcher = Join-Path $PSScriptRoot '启动程序.vbs'
if (!(Test-Path -LiteralPath $launcher)) { throw 'The startup script is missing.' }
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut((Join-Path $PSScriptRoot 'LinkScribe.lnk'))
$shortcut.TargetPath = Join-Path $env:WINDIR 'System32\wscript.exe'
$shortcut.Arguments = '"' + $launcher + '"'
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.IconLocation = (Join-Path $PSScriptRoot 'src\linkscribe\assets\linkscribe.ico') + ',0'
$shortcut.Description = 'LinkScribe - local video transcription'
$shortcut.Save()
Write-Output 'Created LinkScribe.lnk'
