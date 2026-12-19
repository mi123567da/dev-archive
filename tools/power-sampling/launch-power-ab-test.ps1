$targetScript = Join-Path $PSScriptRoot 'run-power-ab-test.ps1'
$childArguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $targetScript
$powerShellExecutable = Get-Command pwsh.exe -ErrorAction SilentlyContinue
if (-not $powerShellExecutable) {
    $powerShellExecutable = Get-Command powershell.exe -ErrorAction Stop
    Write-Warning 'pwsh.exe not found; falling back to Windows PowerShell 5.1.'
}
Start-Process -FilePath $powerShellExecutable.Source -ArgumentList $childArguments -Verb RunAs -WindowStyle Hidden

[pscustomobject]@{
    Launched = $true
    Script = $targetScript
    Started = (Get-Date).ToString('o')
}
