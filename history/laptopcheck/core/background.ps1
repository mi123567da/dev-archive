param([Parameter(Mandatory=$true)][string]$PayloadBase64)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
$request=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($PayloadBase64)) | ConvertFrom-Json
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class BackgroundNative {
 [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint rights, bool inherit, int pid);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool IsProcessCritical(IntPtr process, out bool critical);
 [DllImport("advapi32.dll", SetLastError=true)] public static extern bool OpenProcessToken(IntPtr process, uint rights, out IntPtr token);
 [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetProcessTimes(IntPtr process, out long created, out long exited, out long kernel, out long user);
 [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool QueryFullProcessImageName(IntPtr process, uint flags, System.Text.StringBuilder path, ref int size);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
}
'@
$currentSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$currentSession=[Diagnostics.Process]::GetCurrentProcess().SessionId
$hashes=@{}
function Get-Hash([string]$file) {
 if(!$file){return $null}
 if(!$hashes.ContainsKey($file)){
  $stream=$null;$algorithm=$null
  try{$stream=[IO.File]::Open($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite);$algorithm=[Security.Cryptography.SHA256]::Create();$hashes[$file]=[BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}
  catch{$hashes[$file]=$null}
  finally{if($stream){$stream.Dispose()};if($algorithm){$algorithm.Dispose()}}
 }
 return $hashes[$file]
}
function Get-Services {
 $result=@{}; foreach($service in @(Get-CimInstance Win32_Service)){if($service.ProcessId -gt 0){$result[[int]$service.ProcessId]=$true}}; return $result
}
function Identity($cim) {
 $owner=$null;$actualPath=$null
 $ticks=$null; if($cim.CreationDate){$ticks=$cim.CreationDate.ToUniversalTime().Ticks.ToString()}
 $critical=$null; $handle=[BackgroundNative]::OpenProcess(0x1000,$false,[int]$cim.ProcessId)
 if($handle -ne [IntPtr]::Zero){try{[bool]$value=$false;if([BackgroundNative]::IsProcessCritical($handle,[ref]$value)){$critical=$value};[long]$created=0;[long]$exited=0;[long]$kernel=0;[long]$user=0;if([BackgroundNative]::GetProcessTimes($handle,[ref]$created,[ref]$exited,[ref]$kernel,[ref]$user)){$ticks=[DateTime]::FromFileTimeUtc($created).Ticks.ToString()};$buffer=New-Object Text.StringBuilder(4096);[int]$size=$buffer.Capacity;if([BackgroundNative]::QueryFullProcessImageName($handle,0,$buffer,[ref]$size)){$actualPath=$buffer.ToString()};$token=[IntPtr]::Zero;if([BackgroundNative]::OpenProcessToken($handle,8,[ref]$token)){try{$who=New-Object Security.Principal.WindowsIdentity($token);$owner=$who.User.Value;$who.Dispose()}finally{[void][BackgroundNative]::CloseHandle($token)}}}finally{[void][BackgroundNative]::CloseHandle($handle)}}
 $window=$false;try{$p=[Diagnostics.Process]::GetProcessById([int]$cim.ProcessId);$window=$p.MainWindowHandle -ne [IntPtr]::Zero;$p.Dispose()}catch{}
 return [ordered]@{pid=[int]$cim.ProcessId;startTime=$ticks;path=$actualPath;name=$cim.Name;session=[int]$cim.SessionId;ownerSid=$owner;sameUser=($owner -eq $currentSid);sameSession=([int]$cim.SessionId -eq $currentSession -and $currentSession -gt 0);critical=$critical;hasWindow=$window;sha256=(Get-Hash $actualPath)}
}
function Is-Prohibited($entry,$services,$options) {
 if(!$entry.path -or !$entry.startTime -or !$entry.sha256 -or !$entry.sameUser -or !$entry.sameSession -or $entry.critical -ne $false -or $services.ContainsKey($entry.pid)){return $true}
 if($entry.path.StartsWith($env:WINDIR+'\',[StringComparison]::OrdinalIgnoreCase)){return $true}
 if($entry.name -match '^(System|Registry|Idle|csrss|wininit|winlogon|services|lsass|svchost|dwm|explorer|sihost|taskhostw|fontdrvhost|conhost|audiodg|spoolsv|SearchIndexer|MsMpEng|NisSrv|SecurityHealthService|SecurityHealthSystray|smartscreen|Sense|Codex|LaptopCheck|LaptopAutoTest|ProcessSupervisor|HardwareSensors|LibreHardwareMonitor|OpenHardwareMonitor|HWiNFO.*|HWMonitor|CoreTemp|AIDA64|RTSS|MSIAfterburner|prime95|furmark|cpuz.*|CPU-Z|GPU-Z|nvcontainer|nvidia.*|amdrsserv|atiesrxx|atieclxx|igfx.*|Intel.*|ArmouryCrate.*|Corsair.*|iCUE|Razer.*|AVP|Avast.*|Avira.*|McAfee.*|ekrn|360.*|QQPCRTP.*|Huorong.*|Hips.*)(\.exe)?$'){return $true}
 if($entry.path -match '(?i)\\(Windows Defender|Windows Security|CrowdStrike|SentinelOne|Sophos|ESET|Bitdefender|Kaspersky Lab|Malwarebytes|Symantec|Trend Micro|Huorong|360safe|Tencent\\QQPCMgr|Codex|LaptopCheck|LaptopAutoTest)\\'){return $true}
 if(@($options.protectedPids) -contains $entry.pid){return $true}
 foreach($file in @($options.protectedPaths)){if($file -and [string]::Equals($entry.path,$file,[StringComparison]::OrdinalIgnoreCase)){return $true}}
 return $false
}
function Scan {
 $warnings=@();$services=@{};$servicesKnown=$true
 try{$services=Get-Services}catch{$servicesKnown=$false;$warnings+='Service inventory unavailable; closing disabled'}
 $watch=[Diagnostics.Stopwatch]::StartNew();$first=@{}
 foreach($p in @(Get-CimInstance Win32_Process)){$first[[int]$p.ProcessId]=[ordered]@{ticks=$p.CreationDate;time=([double]$p.KernelModeTime+[double]$p.UserModeTime)}}
 $sampleStart=$watch.Elapsed.TotalSeconds;Start-Sleep -Milliseconds 500
 $second=@(Get-CimInstance Win32_Process);$sampleSeconds=$watch.Elapsed.TotalSeconds-$sampleStart
 $gpu=@{};$gpuAvailable=$false
 try{foreach($engine in @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop)){if($engine.Name -match '^pid_(\d+)_'){$gpuAvailable=$true;$key=[int]$Matches[1];if(!$gpu.ContainsKey($key)){$gpu[$key]=0};$gpu[$key]=[Math]::Max($gpu[$key],[double]$engine.UtilizationPercentage)}}}catch{$warnings+='Per-process GPU counters unavailable'}
 $entries=@();$totalCpu=0;$totalMemory=0
 foreach($p in $second){
  $entry=Identity $p;$entry.service=$services.ContainsKey($entry.pid);$entry.servicesKnown=$servicesKnown;$entry.cpuPercent=$null
  $previous=$first[$entry.pid]
  if($previous -and $previous.ticks -eq $p.CreationDate){$entry.cpuPercent=[Math]::Round([Math]::Max(0,([double]$p.KernelModeTime+[double]$p.UserModeTime-$previous.time)/10000000/$sampleSeconds/[Environment]::ProcessorCount*100),2);if($entry.pid -ne 0){$totalCpu+=$entry.cpuPercent}}
  $entry.memoryMB=[Math]::Round([double]$p.WorkingSetSize/1MB,2);$totalMemory+=$entry.memoryMB
  $entry.gpuPercent=$null;if($gpuAvailable -and $gpu.ContainsKey($entry.pid)){$entry.gpuPercent=[Math]::Round([Math]::Min(100,$gpu[$entry.pid]),2)}
  $entries+=[pscustomobject]$entry
 }
 return @{processes=$entries;warnings=$warnings;load=@{cpuPercent=[Math]::Round([Math]::Min(100,$totalCpu),2);processWorkingSetMB=[Math]::Round($totalMemory,2);gpuPercent=$null;gpuCountersAvailable=$gpuAvailable;perProcessGpuMetric='busiest-engine'};currentSession=$currentSession;currentSid=$currentSid;sampleSeconds=$sampleSeconds;capturedAt=[DateTimeOffset]::Now.ToString('o')}
}
function Close-Selected {
 $services=Get-Services;$results=@();$pending=@()
 foreach($selected in @($request.selection)){
  $script:hashes=@{} # Re-read each executable identity immediately before its own close request.
  $out=[ordered]@{id=$selected.id;pid=$selected.pid;status='failed';reason='Identity changed or unavailable'}
  try{
   $p=[Diagnostics.Process]::GetProcessById([int]$selected.pid);$boundHandle=$p.Handle
   try{
    $cim=Get-CimInstance Win32_Process -Filter ('ProcessId = '+[int]$selected.pid)
    if(!$cim){$out.status='alreadyExited';$out.reason='Already exited'}else{
     $entry=Identity $cim
     if($entry.startTime -eq $selected.startTime -and [string]::Equals($entry.path,$selected.path,[StringComparison]::OrdinalIgnoreCase) -and $entry.sha256 -eq $selected.sha256 -and !(Is-Prohibited $entry $services $request.options)){
      # Refresh the original Process object: its handle binds to the original PID instance.
      $p.Refresh()
      if($p.StartTime.ToUniversalTime().Ticks.ToString() -ne $selected.startTime){$out.reason='PID identity changed'}
      elseif($p.MainWindowHandle -eq [IntPtr]::Zero){$out.status='pending';$out.reason='No interactive main window; no forced termination'}
      elseif(!$p.CloseMainWindow()){$out.status='pending';$out.reason='Window disabled or close refused; dialog untouched'}
      else{$out.status='requested';$out.reason='Graceful close requested';$pending+=@{process=$p;result=$out};$p=$null}
     }else{$out.reason='Immutable protection or identity mismatch'}
    }
   }finally{if($p){$p.Dispose()}}
  }catch{$out.reason=$_.Exception.Message}
  $results+=$out
 }
 $wait=[Diagnostics.Stopwatch]::StartNew();$timeout=[Math]::Min(15000,[Math]::Max(100,[int]$request.timeoutMs))
 while($pending.Count -gt 0 -and $wait.ElapsedMilliseconds -lt $timeout){
  foreach($item in @($pending)){if($item.process.HasExited){$item.result.status='closed';$item.result.reason='Application exited after graceful request';$item.process.Dispose();$pending=@($pending | Where-Object {$_ -ne $item})}}
  if($pending.Count -gt 0){Start-Sleep -Milliseconds 50}
 }
 foreach($item in $pending){$item.result.status='pending';$item.result.reason='Still running; possible save dialog or application refusal';$item.process.Dispose()}
 return @{results=$results;capturedAt=[DateTimeOffset]::Now.ToString('o')}
}
try{
 if($request.action -eq 'scan'){$result=Scan}elseif($request.action -eq 'close'){$result=Close-Selected}else{throw 'Unsupported action'}
 $result | ConvertTo-Json -Depth 12 -Compress
}catch{[Console]::Error.WriteLine($_.Exception.ToString());exit 1}
