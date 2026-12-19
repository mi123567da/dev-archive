param([Parameter(Mandatory=$true)][string]$Exe,[Parameter(Mandatory=$true)][string]$StatusFile,[int]$Cores=1)
$ErrorActionPreference='Stop';$owned=$null
Add-Type -TypeDefinition @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class PrimeAuto {
 public delegate bool W(IntPtr h,IntPtr l);
 [DllImport("user32.dll")]public static extern bool EnumWindows(W p,IntPtr l);
 [DllImport("user32.dll")]public static extern bool EnumChildWindows(IntPtr h,W p,IntPtr l);
 [DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")]public static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll")]public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll",EntryPoint="SendMessageW",CharSet=CharSet.Unicode)]public static extern IntPtr ReadText(IntPtr h,uint m,IntPtr n,StringBuilder s);
 [DllImport("user32.dll",EntryPoint="SendMessageW",CharSet=CharSet.Unicode)]public static extern IntPtr SetText(IntPtr h,uint m,IntPtr n,string s);
 [DllImport("user32.dll")]public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 public static string Text(IntPtr h){var s=new StringBuilder(2048);ReadText(h,13,(IntPtr)2048,s);return s.ToString();}
 public static IntPtr[] Roots(uint id){var a=new List<IntPtr>();EnumWindows((h,l)=>{uint p;GetWindowThreadProcessId(h,out p);if(p==id)a.Add(h);return true;},IntPtr.Zero);return a.ToArray();}
 public static string[] Descendants(IntPtr h){var a=new List<string>();EnumChildWindows(h,(c,l)=>{a.Add(Text(c));return true;},IntPtr.Zero);return a.ToArray();}
}
'@
function Write-Status($state,$message,$extra=@{}){$r=@{state=$state;message=$message;timestamp=[DateTimeOffset]::Now.ToString('o')};foreach($key in $extra.Keys){$r[$key]=$extra[$key]};[IO.File]::WriteAllText($StatusFile,($r|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))}
function Control([IntPtr]$h,[int]$id){$c=[PrimeAuto]::GetDlgItem($h,$id);if($c -eq [IntPtr]::Zero){throw "Verified Prime95 control missing: $id"};return $c}
function Text-Value([IntPtr]$h,[int]$id,[string]$value){$c=Control $h $id;[void][PrimeAuto]::SetText($c,12,[IntPtr]::Zero,$value);if([PrimeAuto]::Text($c) -ne $value){throw "Prime95 field verification failed: $id"}}
try{
 if($Cores -lt 1 -or $Cores -gt 256){throw 'Invalid number of CPU cores'}
 Write-Status 'starting' 'Opening owned Prime95 torture configuration'
 $si=New-Object Diagnostics.ProcessStartInfo;$si.FileName=$Exe;$si.Arguments='-t';$si.WorkingDirectory=[IO.Path]::GetDirectoryName($Exe);$si.UseShellExecute=$false;$owned=[Diagnostics.Process]::Start($si)
 $watch=[Diagnostics.Stopwatch]::StartNew();$dialog=[IntPtr]::Zero
 while($watch.Elapsed.TotalSeconds -lt 20){if($owned.HasExited){throw 'Prime95 exited before torture configuration'};foreach($h in [PrimeAuto]::Roots($owned.Id)){if([PrimeAuto]::Text($h) -eq 'Run a Torture Test'){$dialog=$h;break}};if($dialog -ne [IntPtr]::Zero){break};Start-Sleep -Milliseconds 100}
 if($dialog -eq [IntPtr]::Zero){$names=@();foreach($h in [PrimeAuto]::Roots($owned.Id)){$names+=@([PrimeAuto]::Descendants($h))};$direct=@($names|Where-Object {$_ -match 'Worker'});if($direct.Count -gt 0){Write-Status 'ready' 'CLI directly started torture workers' @{pid=$owned.Id;effective=@{mode='CLI -t';cores=$Cores;configSource='isolated prime.txt'};workers=$direct};$owned.WaitForExit();return};throw 'Expected Prime95 torture dialog or active worker windows did not appear'}
 $custom=Control $dialog 1062;if([PrimeAuto]::Text($custom) -notmatch 'Custom'){throw 'Prime95 control identity changed'}
 [void][PrimeAuto]::SendMessage($custom,0xf5,[IntPtr]::Zero,[IntPtr]::Zero)
 Text-Value $dialog 1019 ([string]$Cores)
 Text-Value $dialog 1008 '4';Text-Value $dialog 1011 '4096';Text-Value $dialog 1010 '1';Text-Value $dialog 1012 '15'
 foreach($id in @(1021,1017)){$box=Control $dialog $id;if([PrimeAuto]::SendMessage($box,0xf0,[IntPtr]::Zero,[IntPtr]::Zero).ToInt32() -ne 1){[void][PrimeAuto]::SendMessage($box,0xf5,[IntPtr]::Zero,[IntPtr]::Zero)}}
 $effective=@{cores=$Cores;hyperthreading=$true;minFftK=4;maxFftK=4096;inPlace=$true;memoryGiB=1;minutesPerFft=15}
 foreach($entry in @(@{id=136;name='disableAvx512'},@{id=137;name='disableAvx2'},@{id=138;name='disableAvx'})){$c=Control $dialog $entry.id;$effective[$entry.name]=([PrimeAuto]::SendMessage($c,0xf0,[IntPtr]::Zero,[IntPtr]::Zero).ToInt32() -eq 1)}
 $ok=Control $dialog 1;if([PrimeAuto]::Text($ok) -ne 'OK'){throw 'Prime95 OK control differs'}
 [void][PrimeAuto]::SendMessage($ok,0xf5,[IntPtr]::Zero,[IntPtr]::Zero)
 $watch.Restart();$workerNames=@()
 while($watch.Elapsed.TotalSeconds -lt 15){if($owned.HasExited){throw 'Prime95 exited during torture startup'};$names=@();foreach($h in [PrimeAuto]::Roots($owned.Id)){$names+=@([PrimeAuto]::Text($h));$names+=@([PrimeAuto]::Descendants($h))};$workerNames=@($names|Where-Object {$_ -match 'Worker'});if(![PrimeAuto]::IsWindow($dialog) -and $workerNames.Count -gt 0){break};Start-Sleep -Milliseconds 100}
 if([PrimeAuto]::IsWindow($dialog) -or !$workerNames.Count){throw 'Torture workload did not reach worker windows; refused to infer startup from process presence'}
 Write-Status 'ready' 'Verified owned torture workers started' @{pid=$owned.Id;effective=$effective;workers=$workerNames}
 $owned.WaitForExit();if($owned.ExitCode -ne 0){throw 'Prime95 exited abnormally'}
}catch{Write-Status 'error' $_.Exception.Message;[Console]::Error.WriteLine($_.Exception.Message);exit 1}
finally{if($owned -and !$owned.HasExited){$owned.Kill()};if($owned){$owned.Dispose()}}
