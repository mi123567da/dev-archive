param([Parameter(Mandatory=$true)][string]$Exe,[Parameter(Mandatory=$true)][string]$Directory)
$ErrorActionPreference='Stop'
$stage=Join-Path ([IO.Path]::GetTempPath()) ('LaptopCheck-hardware-'+[Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage)|Out-Null
[IO.Directory]::CreateDirectory($Directory)|Out-Null
$owned=$null
try {
 $staged=Join-Path $stage ([IO.Path]::GetFileName($Exe)); Copy-Item -LiteralPath $Exe -Destination $staged
 $ini=Join-Path ([IO.Path]::GetDirectoryName($Exe)) 'cpuz.ini';if(Test-Path -LiteralPath $ini){Copy-Item -LiteralPath $ini -Destination (Join-Path $stage 'cpuz.ini')}
 $si=New-Object Diagnostics.ProcessStartInfo;$si.FileName=$staged;$si.WorkingDirectory=$stage;$si.Arguments='-jsontxt=hardware';$si.UseShellExecute=$false;$si.CreateNoWindow=$true
 $owned=[Diagnostics.Process]::Start($si);if(!$owned.WaitForExit(60000)){throw 'CPU-Z hardware export timeout'};if($owned.ExitCode -ne 0){throw 'CPU-Z hardware export failed'}
 $files=@(Get-ChildItem -LiteralPath $stage -Filter 'hardware*.json' -File);if($files.Count -ne 1){throw 'CPU-Z did not export exactly one fresh hardware JSON'}
 Copy-Item -LiteralPath $files[0].FullName -Destination (Join-Path $Directory 'cpuz-hardware.json')
}finally{if($owned -and !$owned.HasExited){$owned.Kill()};if($owned){$owned.Dispose()};if($staged -and (Test-Path -LiteralPath $staged)){Remove-Item -LiteralPath $staged -Force}}
