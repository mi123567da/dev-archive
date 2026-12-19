Set-Content -LiteralPath (Join-Path $PSScriptRoot 'private/connector.off') -Value 'off'
if(Test-Path private/connector.pid){$n=[int](Get-Content private/connector.pid);$c=Get-CimInstance Win32_Process -Filter "ProcessId=$n";if($c.Name -eq 'cloudflared.exe' -and $c.CommandLine -like '*127.0.0.1:18749*'){Stop-Process -Id $n;Start-Sleep -Milliseconds 650}};
