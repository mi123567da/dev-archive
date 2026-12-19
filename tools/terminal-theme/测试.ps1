$ErrorActionPreference='Stop'
$dest=Join-Path $PSScriptRoot '实测.txt'
try {
 [Console]::WriteLine("PowerShell $($PSVersionTable.PSVersion)   昼夜配色测试   ·   自动关闭")
 [Console]::WriteLine("`e[93mGet-Item `e[90m-Path `e[36m'项目'  `e[32m# 注释  `e[91mError`e[0m")
 [Console]::TreatControlCAsInput=$true
 $last=''
 $stop=[DateTime]::UtcNow.AddSeconds(18)
 while([DateTime]::UtcNow -lt $stop -and !(Test-Path "$PSScriptRoot\结束测试.flag")){
   [Console]::Write("`e]11;?`a`e]10;?`a")
   $s=''
   $timer=[Diagnostics.Stopwatch]::StartNew()
   do {
    while([Console]::KeyAvailable){$s+=[Console]::ReadKey($true).KeyChar}
    if($s -match '10;rgb:[0-9a-f]+/[0-9a-f]+/[0-9a-f]+'){break}
    Start-Sleep -Milliseconds 12
   } while($timer.ElapsedMilliseconds -lt 350)
   $answer=($s -replace '[^0-9a-zA-Z;:/]',' ').Trim()
   if(!$answer){$answer='No OSC reply'}
   if($answer -ne $last){ Add-Content -LiteralPath $dest -Value "$(Get-Date -Format HH:mm:ss.fff) $env:WT_PROFILE_ID $answer";$last=$answer }
   Start-Sleep -Milliseconds 150
 }
} catch { Add-Content -LiteralPath $dest -Value $_.Exception.Message }
