param([string]$Label,[int]$Intervals=24)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$window=[Windows.Automation.AutomationElement]::FromHandle([IntPtr]18743754)
$timer=[Diagnostics.Stopwatch]::StartNew()
$procStart=@{}
foreach($p in (Get-Process)){if($null -ne $p.CPU){$procStart[$p.Id]=$p.CPU}}
for($j=0;$j -le $Intervals;$j++){
  $delay=[int]($j*3000-$timer.ElapsedMilliseconds)
  if($delay -gt 0){Start-Sleep -Milliseconds $delay}
  $energy=(Get-CimInstance Win32_PerfFormattedData_PowerMeterCounter_EnergyMeter -Filter "Name='RAPL_Package0_PKG'").Energy
  $sec=$timer.Elapsed.TotalSeconds
  $cpu=Get-CimInstance Win32_PerfRawData_PerfOS_Processor -Filter "Name='_Total'"
  $tz=Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation | Where-Object Name -like '*TZ01'
  $all=$window.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
  $names=foreach($node in $all){$node.Current.Name}
  $temps=@($names -match '^[0-9]+ .C$')
  $rpms=@($names -match 'RPM$')
  $mhz=@($names -match 'MHZ$')
  $settings=Get-Content "$env:ProgramFiles\OEM\机械革命控制中心\AiStoneService\MyControlCenter\UserPofiles\MainOption.json" -Raw | ConvertFrom-Json
  $magpie=(Get-Process -Name magpie -ErrorAction SilentlyContinue | Measure-Object CPU -Sum).Sum
  $busy=$watts=$magPct=$null
  if($j -gt 0){
    $busy=[math]::Round(100*(1-($cpu.PercentProcessorTime-$prevIdle)/($cpu.Timestamp_Sys100NS-$prevTime)),2)
    $watts=[math]::Round(($energy-$prevE)*3.6e-9/($sec-$prevS),2)
    $magPct=[math]::Round(($magpie-$prevMag)*100/($sec-$prevS)/[Environment]::ProcessorCount,2)
  }
  $row=[pscustomobject]@{Time=(Get-Date -Format 'HH:mm:ss.fff');Seconds=[math]::Round($sec,3);CPU_C=($temps[0] -replace '\D');GPU_C=($temps[1] -replace '\D');CPU_RPM=($rpms[0] -replace '\D');GPU_RPM=($rpms[1] -replace '\D');OEM_MHz=($mhz[0] -replace '\D');TZ01_C=[math]::Round($tz.HighPrecisionTemperature/10-273.15,2);Package_pWh=$energy;Package_W=$watts;Busy_pct=$busy;Magpie_pct=$magPct;Mode=$settings.OperatingMode;FanBoost=$settings.FanBoostEnable;AC=(Get-CimInstance -Namespace root/wmi BatteryStatus).PowerOnline}
  $row | Export-Csv "$PSScriptRoot\$Label.csv" -Encoding UTF8 -NoTypeInformation -Append
  $prevIdle=$cpu.PercentProcessorTime
  $prevTime=$cpu.Timestamp_Sys100NS
  $prevE=$energy
  $prevS=$sec
  $prevMag=$magpie
}
$duration=$timer.Elapsed.TotalSeconds
$top=Get-Process | Where-Object {$procStart.ContainsKey($_.Id) -and $null -ne $_.CPU} | Group-Object ProcessName | ForEach-Object {
  $total=0
  foreach($p in $_.Group){$total+=[math]::Max(0,$p.CPU-$procStart[$p.Id])}
  [pscustomobject]@{Process=$_.Name;CPU_pct=[math]::Round($total*100/$duration/[Environment]::ProcessorCount,3)}
} | Sort-Object CPU_pct -Descending | Select-Object -First 10
$top | Export-Csv "$PSScriptRoot\$Label-process.csv" -NoTypeInformation -Encoding UTF8
$top
