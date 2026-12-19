param([switch]$Headless)
$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$python=(Get-Command python.exe).Source
function Test-HomeListener {
 try {return (Invoke-WebRequest -NoProxy -TimeoutSec 2 'http://127.0.0.1:18746/logo.svg').Content.Length -gt 100} catch{return $false}
}
if(-not (Test-HomeListener)){
 if(Get-NetTCPConnection -LocalPort 18746,18747 -State Listen -ErrorAction SilentlyContinue){throw "Port 18746/18747 busy"}
 $cmd='"'+$python+'" -X utf8 "'+$PSScriptRoot+'\server.py"'
 $startup=New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ShowWindow=[uint16]0}
 $proc=Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{CommandLine=$cmd;CurrentDirectory=$PSScriptRoot;ProcessStartupInformation=$startup}
 if($proc.ReturnValue -ne 0){throw "Server startup failed"}
 for($i=0;$i -lt 12;$i++){if(Test-HomeListener){break};Start-Sleep -Milliseconds 300}
}
if(-not (Test-HomeListener)){throw 'Server unavailable'}
$listener=(Get-NetTCPConnection -LocalPort 18746 -State Listen).OwningProcess
$p=Get-CimInstance Win32_Process -Filter "ProcessId=$listener"
if($p.CommandLine -notlike "*$PSScriptRoot\server.py*" -or [int](Get-Content private\pid) -ne $listener){throw 'Unexpected owner'}
if(!$Headless){& $python -X utf8 owner.py}
