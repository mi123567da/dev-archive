param([Parameter(Mandatory=$true)][string]$Exe,[Parameter(Mandatory=$true)][string]$Output,[Parameter(Mandatory=$true)][string]$StopFile)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -TypeDefinition @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public class HWNative {
 public delegate bool W(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(W e,IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h,W e,IntPtr l);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h,StringBuilder b,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h,StringBuilder b,int n);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll",EntryPoint="SendMessageW",CharSet=CharSet.Unicode)] public static extern IntPtr SendText(IntPtr h,uint m,IntPtr w,string l);
 [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetMenuItemID(IntPtr h,int n);
 [DllImport("user32.dll")] public static extern IntPtr GetSubMenu(IntPtr h,int n);
 [DllImport("user32.dll",EntryPoint="SendMessageW",CharSet=CharSet.Unicode)] public static extern IntPtr ReadText(IntPtr h,uint m,IntPtr w,StringBuilder b);
 public static string Text(IntPtr h){var b=new StringBuilder(2048);ReadText(h,0xd,(IntPtr)2048,b);return b.ToString();}
 public static IntPtr[] Windows(uint p){var a=new List<IntPtr>();EnumWindows((h,l)=>{uint id;GetWindowThreadProcessId(h,out id);if(id==p)a.Add(h);return true;},IntPtr.Zero);return a.ToArray();}
 public static IntPtr Find(IntPtr h,int id,string c){IntPtr r=IntPtr.Zero;EnumChildWindows(h,(a,l)=>{var b=new StringBuilder(256);GetClassName(a,b,256);if(GetDlgCtrlID(a)==id&&(c==null||b.ToString()==c)){r=a;return false;}return true;},IntPtr.Zero);return r;}
 public static bool MenuHas(IntPtr m,uint id){for(int i=0;i<GetMenuItemCount(m);i++){if(GetMenuItemID(m,i)==id)return true;var s=GetSubMenu(m,i);if(s!=IntPtr.Zero&&MenuHas(s,id))return true;}return false;}
}
'@
$Output=[IO.Path]::GetFullPath($Output)
$statusPath=$Output+'.status.json'
$process=$null; $sensor=[IntPtr]::Zero; $logging=$false
function Status($state,$message,$extra=@{}) {
 $o=@{state=$state;message=$message;updatedAt=[DateTime]::UtcNow.ToString('o');source='HWiNFO GUI CSV';intervalMs=1000;output=$Output}
 foreach($k in $extra.Keys){$o[$k]=$extra[$k]}
 $tmp=$statusPath+'.tmp'; [IO.File]::WriteAllText($tmp,($o|ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false))); Move-Item -LiteralPath $tmp -Destination $statusPath -Force
}
function Wait-Window([scriptblock]$condition,[int]$seconds=45) {
 $until=[DateTime]::UtcNow.AddSeconds($seconds)
 do { if(Test-Path -LiteralPath $StopFile){throw 'Stopped before sensor readiness'}; if($process.HasExited){throw 'HWiNFO exited'}
  foreach($h in [HWNative]::Windows([uint32]$process.Id)){
   # Only dismiss the verified update notice belonging to our own HWiNFO.
   # Never activate download/update buttons or touch another user's monitor.
   if([HWNative]::Text($h) -match '^HWiNFO.* Update$'){
    $close=[HWNative]::Find($h,2,'Button')
    if($close -ne [IntPtr]::Zero -and [HWNative]::Text($close) -match '关闭|Close'){
     [void][HWNative]::PostMessage($close,0xf5,[IntPtr]::Zero,[IntPtr]::Zero)
     continue
    }
   }
   if(& $condition $h){return $h}
  }
  Start-Sleep -Milliseconds 100
 } while([DateTime]::UtcNow -lt $until)
 throw 'Timed out waiting for a verified HWiNFO control'
}
function Click-Control([IntPtr]$h,[int]$id,[string]$expected) {
 $c=[HWNative]::Find($h,$id,'Button'); if($c -eq [IntPtr]::Zero){throw "HWiNFO button $id missing"}
 $label=[HWNative]::Text($c); if($expected -and $label -notmatch $expected){throw "Unexpected HWiNFO control $id ($label)"}
 [void][HWNative]::PostMessage($c,0xf5,[IntPtr]::Zero,[IntPtr]::Zero)
}
function Save-Log([string]$file) {
 Click-Control $sensor 1437 '日志|Logging|Log'
 $dialog=Wait-Window {param($h) ([HWNative]::Find($h,1001,'Edit') -ne [IntPtr]::Zero) -and ([HWNative]::Text($h) -match '另存为|Save As')}
 $edit=[HWNative]::Find($dialog,1001,'Edit')
 [void][HWNative]::SendText($edit,0xc,[IntPtr]::Zero,$file)
 if([HWNative]::Text($edit) -ne $file){throw 'HWiNFO save filename did not accept the absolute path'}
 Status 'starting' 'Saving HWiNFO raw log' @{savePath=$file;dialogTitle=[HWNative]::Text($dialog)}
 Click-Control $dialog 1 '保存|Save'
 $until=[DateTime]::UtcNow.AddSeconds(20)
 while(!(Test-Path -LiteralPath $file)){if([DateTime]::UtcNow -gt $until){$titles=@([HWNative]::Windows([uint32]$process.Id)|ForEach-Object {[HWNative]::Text($_)});throw ('HWiNFO did not create sensor CSV: '+$file+'; windows: '+($titles -join ' | '))};Start-Sleep -Milliseconds 100}
 $script:logging=$true
}
function Shared-Lines([string]$file) {
$stream=New-Object IO.FileStream($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
$reader=New-Object IO.StreamReader($stream,[Text.Encoding]::UTF8,$true)
try {return $reader.ReadToEnd().Split([char]10)|ForEach-Object {$_.TrimEnd([char]13)}} finally {$reader.Dispose();$stream.Dispose()}
}
function Stop-Log {
 if($script:logging){Click-Control $sensor 1437 '日志|Logging|Log';$script:logging=$false}
}
try {
 if(Test-Path -LiteralPath $Output){throw 'Refusing to replace existing sensor CSV'}
 if(!(Test-Path -LiteralPath $Exe -PathType Leaf)){throw 'HWiNFO executable missing'}
 [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Output))|Out-Null
 Status 'starting' 'Preparing isolated HWiNFO sensor capture'
 $stage=Join-Path ([IO.Path]::GetTempPath()) ('LaptopCheck-hwinfo-'+[Guid]::NewGuid().ToString('N'))
 [IO.Directory]::CreateDirectory($stage)|Out-Null
 $staged=Join-Path $stage 'HWiNFO64.exe';Copy-Item -LiteralPath $Exe -Destination $staged
 $sourceIni=Join-Path ([IO.Path]::GetDirectoryName($Exe)) 'HWiNFO64.INI'
 if(Test-Path -LiteralPath $sourceIni){Copy-Item -LiteralPath $sourceIni -Destination (Join-Path $stage 'HWiNFO64.INI')}
 $process=Start-Process -FilePath $staged -WorkingDirectory $stage -WindowStyle Hidden -PassThru
 Status 'starting' 'Waiting for startup or already-open sensor controls'
 $startup=Wait-Window {param($h) ([HWNative]::Find($h,2746,'ComboBox') -ne [IntPtr]::Zero) -or ([HWNative]::Find($h,1437,'Button') -ne [IntPtr]::Zero) -or [HWNative]::MenuHas([HWNative]::GetMenu($h),32779)}
 if([HWNative]::Find($startup,2746,'ComboBox') -ne [IntPtr]::Zero){
  # This validated 8.26 build exposes mode as ComboBox 2746, not checkboxes.
  # Enumerate the real choices and select by text; never guess an item index.
  $mode=[HWNative]::Find($startup,2746,'ComboBox')
  $count=[HWNative]::SendMessage($mode,0x146,[IntPtr]::Zero,[IntPtr]::Zero).ToInt32()
  if($count -lt 1 -or $count -gt 20){throw 'HWiNFO startup mode list is unavailable'}
  $modes=@()
  for($index=0;$index -lt $count;$index++){$text=New-Object Text.StringBuilder 512;[void][HWNative]::ReadText($mode,0x148,[IntPtr]$index,$text);$modes+=@{index=$index;label=$text.ToString()}}
  $only=@($modes|Where-Object {$_.label -match 'Sensors|传感器'})
  Status 'starting' 'Selecting Sensors-only from verified mode list' @{modeOptions=$modes}
  if($only.Count -ne 1){throw 'HWiNFO Sensors-only mode cannot be unambiguously located'}
  [void][HWNative]::SendMessage($mode,0x14e,[IntPtr]$only[0].index,[IntPtr]::Zero)
  [void][HWNative]::PostMessage($startup,0x111,[IntPtr]((1 -shl 16) -bor 2746),$mode)
  if([HWNative]::SendMessage($mode,0x147,[IntPtr]::Zero,[IntPtr]::Zero).ToInt32() -ne $only[0].index -or [HWNative]::Text($mode) -ne $only[0].label){throw 'HWiNFO sensor mode selection verification failed'}
  Click-Control $startup 1 '开始|Start'
 }
 # HWiNFO remembers Sensors-only mode across runs. In that mode there is no
 # main-window Sensors menu; the verified logging control is already present.
 Status 'starting' 'Waiting for verified sensor window'
 $main=Wait-Window {param($h) ([HWNative]::Find($h,1437,'Button') -ne [IntPtr]::Zero) -or [HWNative]::MenuHas([HWNative]::GetMenu($h),32779)} 90
 if([HWNative]::Find($main,1437,'Button') -eq [IntPtr]::Zero){[void][HWNative]::PostMessage($main,0x111,[IntPtr]32779,[IntPtr]::Zero)}
 $sensor=Wait-Window {param($h) ([HWNative]::Find($h,1437,'Button') -ne [IntPtr]::Zero)}
 Click-Control $sensor 1436 '配置|Configure|Settings'
 $settings=Wait-Window {param($h) ([HWNative]::Find($h,2158,'Edit') -ne [IntPtr]::Zero)}
 $poll=[HWNative]::Find($settings,2158,'Edit')
 [void][HWNative]::SendText($poll,0xc,[IntPtr]::Zero,'1000')
 Click-Control $settings 2159 '设置|Set'
 if([HWNative]::Text($poll) -ne '1000'){throw 'Polling interval control verification failed'}
 $direct=[HWNative]::Find($settings,2181,'Button')
 if($direct -ne [IntPtr]::Zero -and [HWNative]::SendMessage($direct,0xf0,[IntPtr]::Zero,[IntPtr]::Zero).ToInt32() -eq 0){Click-Control $settings 2181 '直接写入|Direct.*write|Direct.*disk'}
 Click-Control $settings 1 '确定|OK'
 # HWiNFO writes sensor identities as the final CSV footer. A separate probe
 # provides that exact column-to-device mapping before the live log starts.
 $probe=Join-Path $stage 'mapping-probe.csv';Save-Log $probe
 $schemaWatch=[Diagnostics.Stopwatch]::StartNew()
 $stableWidth=-1;$stableSince=0.0;$schemaReady=$false;$lastNotice=-10.0
 # DDR5 SPD temperatures can appear after initial sensor enumeration. HWiNFO
 # appends these fields to live rows, but emits the new header only on Stop Log.
 # Probe until the column count has settled, then use that verified final header.
 while($schemaWatch.Elapsed.TotalSeconds -lt 90){
  if(Test-Path -LiteralPath $StopFile){throw 'Stopped during sensor schema warmup'}
  if($process.HasExited){throw 'HWiNFO exited during sensor schema warmup'}
  $lines=@(Shared-Lines $probe)
  $probeData=@($lines|Select-Object -SkipLast 1|Where-Object {$_ -match '^\d{1,2}\.\d{1,2}\.\d{4},\d{1,2}:\d{1,2}:\d{1,2}'})
  $elapsed=$schemaWatch.Elapsed.TotalSeconds
  if($probeData.Count -gt 0){
   $width=$probeData[-1].Split(',').Count
   if($width -ne $stableWidth){$stableWidth=$width;$stableSince=$elapsed}
   if($probeData.Count -ge 10 -and $elapsed -ge 35 -and ($elapsed-$stableSince) -ge 15){$schemaReady=$true;break}
  }
  if(($elapsed-$lastNotice) -ge 5){Status 'starting' 'Waiting for stable HWiNFO sensor columns' @{elapsedSeconds=[Math]::Round($elapsed,1);columns=$stableWidth};$lastNotice=$elapsed}
  Start-Sleep -Milliseconds 200
 }
 if(!$schemaReady){throw 'HWiNFO sensor columns did not stabilize before timeout'}
 Stop-Log
 $until=[DateTime]::UtcNow.AddSeconds(10)
 do {$lines=@(Shared-Lines $probe);$footer=$lines|Where-Object {$_ -match 'GPU \[#\d+\]:'}|Select-Object -Last 1;if($footer){break};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)
 if(!$footer){throw 'HWiNFO CSV lacks hardware identity footer'}
 $probeHeaders=@($lines|Where-Object {$_ -match '^\uFEFF?Date,Time,' -or $_ -match '^Date,Time,'})
 if($probeHeaders.Count -lt 1){throw 'HWiNFO probe lacks a completed header'}
 $mappingHeader=$probeHeaders[-1].TrimStart([char]0xFEFF)
 [IO.File]::WriteAllText($Output+'.mapping.json',(@{header=$mappingHeader;groups=$footer;probe=$probe;schemaWarmupSeconds=[Math]::Round($schemaWatch.Elapsed.TotalSeconds,3);stableColumns=$stableWidth}|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
 Save-Log $Output
 $until=[DateTime]::UtcNow.AddSeconds(20)
 do {$lines=@(Shared-Lines $Output);$data=@($lines|Where-Object {$_ -match '^\d{1,2}\.\d{1,2}\.\d{4},\d{1,2}:\d{1,2}:\d{1,2}'});if($data.Count -ge 4){break};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)
 if($data.Count -lt 4){throw 'No fresh HWiNFO sensor rows'}
 $times=@($data|Select-Object -Last 3|ForEach-Object { $parts=$_.Split(',');[DateTime]::ParseExact($parts[0]+' '+$parts[1],'d.M.yyyy H:m:s.fff',[Globalization.CultureInfo]::InvariantCulture) })
 for($i=1;$i -lt $times.Count;$i++){if(($times[$i]-$times[$i-1]).TotalMilliseconds -lt 700 -or ($times[$i]-$times[$i-1]).TotalMilliseconds -gt 1400){throw 'Observed sensor interval is not 1 second'}}
 Status 'ready' 'Fresh HWiNFO sensor CSV at 1 second intervals' @{pid=$process.Id;rows=$data.Count;sourceTimestamp=$times[-1].ToUniversalTime().ToString('o');mappingPath=$Output+'.mapping.json'}
 while(!(Test-Path -LiteralPath $StopFile)){if($process.HasExited){throw 'HWiNFO exited during logging'};Start-Sleep -Milliseconds 200}
 Stop-Log
 Status 'stopped' 'Sensor CSV logging stopped' @{pid=$process.Id}
} catch {
 $extra=@{}
 if($startup -ne [IntPtr]::Zero){try{$element=[Windows.Automation.AutomationElement]::FromHandle($startup);$extra.startupUIA=@($element.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)|ForEach-Object {@{name=$_.Current.Name;type=$_.Current.ControlType.ProgrammaticName;handle=$_.Current.NativeWindowHandle;id=$_.Current.AutomationId}})}catch{}}
 if($buttons){$extra.startupButtons=@($buttons.ToArray()|ForEach-Object {@{id=$_.id;class=$_.class;label=$_.label;checked=$_.checked}})}
 Status 'error' $_.Exception.Message $extra
 exit 1
}
finally {
 if($logging){try{Stop-Log}catch{}}
 if($process -and !$process.HasExited){foreach($h in [HWNative]::Windows([uint32]$process.Id)){if([HWNative]::MenuHas([HWNative]::GetMenu($h),32779)){[void][HWNative]::PostMessage($h,0x10,[IntPtr]::Zero,[IntPtr]::Zero)}};if(!$process.WaitForExit(3000)){$process.Kill()}}
 # Retain raw probe/config evidence but never leave a redistributable executable
 # among report artifacts. Only remove the uniquely staged copy we created.
 if($staged -and (Test-Path -LiteralPath $staged)){Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue}
}
