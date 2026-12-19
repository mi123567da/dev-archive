$ErrorActionPreference = 'Stop'
$path = './bin/aida64.ini'
$source = Join-Path $PSScriptRoot '备份-修改前\aida64.ini'
if ((Get-FileHash -LiteralPath $path).Hash -ne (Get-FileHash -LiteralPath $source).Hash) { throw '配置已变化，请复核。' }
$encoding = [Text.Encoding]::Latin1
$original = [IO.File]::ReadAllText($path, $encoding)
$match = [regex]::new('(?m)^OSDItem_PBATTCHR=(?:<ORD>\d+</ORD>)?<SHOW>0</SHOW>')
if ($match.Matches($original).Count -ne 1) { throw '电池项不唯一' }
$changed = $match.Replace($original, { param($entry) $entry.Value.Replace('<SHOW>0','<SHOW>1') })
$stage = $path + '.osd-d62dc719a1e84fea9de46f618b4f929b'
[IO.File]::WriteAllText($stage, $changed, $encoding)
if ([IO.File]::ReadAllText($stage, $encoding) -cne $changed) { throw '暂存校验失败' }
[IO.File]::Move($stage, $path, $true)
if ([IO.File]::ReadAllText($path, $encoding) -cne $changed) { Copy-Item -LiteralPath $source -Destination $path -Force; throw '校验未过，已还原' }
Select-String -LiteralPath $path -Pattern '^OSDItem_PBATTCHR='
