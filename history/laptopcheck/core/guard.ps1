param([Parameter(Mandatory=$true)][string]$Output,[Parameter(Mandatory=$true)][string]$StopFile)
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @'
using System;using System.Runtime.InteropServices;
public static class SupplyRead { [StructLayout(LayoutKind.Sequential)] public struct P {public byte ac,battery,percent,flag;public uint remaining,full;}[DllImport("kernel32.dll")]public static extern bool GetSystemPowerStatus(out P p);}
'@
$stream=[IO.File]::Open($Output,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
try{while(!(Test-Path -LiteralPath $StopFile)){[SupplyRead+P]$p=New-Object SupplyRead+P;$ok=[SupplyRead]::GetSystemPowerStatus([ref]$p);$row=@{timestamp=[DateTimeOffset]::Now.ToString('o');acConnected=if($ok -and $p.ac -eq 1){$true}elseif($ok -and $p.ac -eq 0){$false}else{$null}};$bytes=[Text.Encoding]::UTF8.GetBytes(($row|ConvertTo-Json -Compress)+[Environment]::NewLine);$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true);Start-Sleep -Milliseconds 1000}}finally{$stream.Dispose()}
