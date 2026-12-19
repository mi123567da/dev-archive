$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
function Test-HomeChatTunnel {
 try {
  $res=Invoke-RestMethod -NoProxy -TimeoutSec 3 'http://127.0.0.1:18749/ready'
  return ($res.readyConnections -gt 0)
 } catch { return $false }
}
if(-not (Test-Path private/cf.dpapi)){throw 'Named tunnel credential unavailable'}
if(Test-Path private/connector.off){Remove-Item -LiteralPath private/connector.off}
$active=$false
if(Test-Path private/connector.pid){
 $number=[int](Get-Content private/connector.pid)
 $c=Get-CimInstance Win32_Process -Filter "ProcessId=$number"
 $active=($c.Name -eq 'cloudflared.exe' -and $c.CommandLine -like '*127.0.0.1:18749*')
}
if(!$active){
 if(Get-NetTCPConnection -State Listen -LocalPort 18749 -ErrorAction SilentlyContinue){throw 'Port in use'}
 $py=(Get-Command pythonw.exe).Source
 $cmd='"'+$py+'" -X utf8 "'+$PSScriptRoot+'\connector.py"'
 $proc=Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{CommandLine=$cmd;CurrentDirectory=$PSScriptRoot}
 if($proc.ReturnValue -ne 0){throw "Connector startup failed"}
}
for($i=0;$i -lt 65;$i++){
 if(Test-HomeChatTunnel){Write-Output 'Cloudflare connected';return}
 Start-Sleep -Seconds 1
}
throw 'Waiting for Cloudflare. See private/connector-status.'
