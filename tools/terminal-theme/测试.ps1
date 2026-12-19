$ErrorActionPreference='Stop'
$dest=Join-Path $PSScriptRoot '实测.txt'
function Get-OscColorReply([string]$Reply) {
 # Keep only complete OSC color responses, including their BEL or ST terminator.
 $pattern='(?:\x1B\]|\x9D)(1[01]);rgb:([0-9A-Fa-f]{1,4}(?:/[0-9A-Fa-f]{1,4}){2})(?:\x07|\x1B\\|\x9C)'
 $colors=@{}
 foreach($m in [regex]::Matches($Reply,$pattern)){
   $id=$m.Groups[1].Value
   $colors[$id]=$id+';rgb:'+$m.Groups[2].Value.ToLowerInvariant()
 }
 if(!$colors.Count){return 'No OSC reply'}
 return (($colors['10'],$colors['11']) -join ' ').Trim()
}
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
    $answer=Get-OscColorReply $s
    if($answer.Contains('10;rgb:') -and $answer.Contains('11;rgb:')){break}
    Start-Sleep -Milliseconds 12
   } while($timer.ElapsedMilliseconds -lt 350)
   if($answer -ne $last){ Add-Content -LiteralPath $dest -Encoding UTF8 -Value "$(Get-Date -Format HH:mm:ss.fff) $answer";$last=$answer }
   Start-Sleep -Milliseconds 150
 }
} catch { Add-Content -LiteralPath $dest -Encoding UTF8 -Value "$(Get-Date -Format HH:mm:ss.fff) No OSC reply" }
