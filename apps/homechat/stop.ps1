$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
& "$PSScriptRoot\disconnect.ps1"
if(Test-Path private/guest-preview){Remove-Item -LiteralPath "$PSScriptRoot\private\guest-preview"}
if(Test-Path private/guest-pid){
 $previewNumber=[int](Get-Content private/guest-pid)
 $previewProcess=Get-CimInstance Win32_Process -Filter "ProcessId=$previewNumber"
 if($previewProcess -and $previewProcess.Name -eq 'gradio-frpc.exe' -and $previewProcess.ExecutablePath -eq "$PSScriptRoot\build\gradio-frpc.exe" -and $previewProcess.CommandLine -like '*-l 18747 *'){Stop-Process -Id $previewNumber}
}
if(Test-Path private/public-host){Remove-Item -LiteralPath "$PSScriptRoot\private\public-host"}
if(Test-Path private/share-pid){
 $tn=[int](Get-Content private/share-pid)
 $t=Get-CimInstance Win32_Process -Filter "ProcessId=$tn"
 if($t -and $t.Name -eq 'cloudflared.exe' -and $t.CommandLine -like '*--url http://127.0.0.1:18747*'){Stop-Process -Id $tn}
}
if(Test-Path private/pid){
 $number=[int](Get-Content private/pid)
 $p=Get-CimInstance Win32_Process -Filter "ProcessId=$number"
 if($p -and $p.CommandLine -like "*$PSScriptRoot\server.py*" -and $p.Name -eq 'python.exe'){Stop-Process -Id $number;Wait-Process -Id $number -Timeout 8 -ErrorAction SilentlyContinue}
}
