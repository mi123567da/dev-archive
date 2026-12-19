param([string]$Label)
$ErrorActionPreference='Stop'
$clock=[Diagnostics.Stopwatch]::StartNew()
$cc="$env:ProgramFiles\OEM\机械革命控制中心\AiStoneService\MyControlCenter\UserPofiles\MainOption.json"
for($j=0;$j -le 20;$j++){
  $delay=[int]($j*3000-$clock.ElapsedMilliseconds)
  if($delay -gt 0){Start-Sleep -Milliseconds $delay}
  $e=(Get-CimInstance Win32_PerfFormattedData_PowerMeterCounter_EnergyMeter -Filter "Name='RAPL_Package0_PKG'").Energy
  $s=$clock.Elapsed.TotalSeconds
  $cpu=Get-CimInstance Win32_PerfRawData_PerfOS_Processor -Filter "Name='_Total'"
  $mag=(Get-Process magpie -ErrorAction SilentlyContinue | Measure-Object CPU -Sum).Sum
  $tz=Get-CimInstance Win32_PerfFormattedData_Counters_ThermalZoneInformation | Where-Object Name -like '*TZ01'
  $cores=Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation | Where-Object Name -notlike '*Total*'
  $parked=@($cores | Where-Object ParkingStatus -eq 1).Count
  $oem=Get-Content -Raw $cc | ConvertFrom-Json
  $ac=(Get-CimInstance -Namespace root/wmi BatteryStatus).PowerOnline
  $overlay=(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes').ActiveOverlayAcPowerScheme
  if($j -gt 0){
    $busy=[math]::Round(100*(1-($cpu.PercentProcessorTime-$idle)/($cpu.Timestamp_Sys100NS-$time)),2)
    $power=[math]::Round(($e-$energy)*3.6e-9/($s-$sec),2)
    $magPct=[math]::Round(($mag-$prevMag)*100/($s-$sec)/32,2)
    [pscustomobject]@{Time=(Get-Date -Format 'HH:mm:ss');TZ01_C=[math]::Round($tz.HighPrecisionTemperature/10-273.15,2);Package_W=$power;Busy_pct=$busy;Magpie_pct=$magPct;Parked=$parked;Mode=$oem.OperatingMode;Fan=$oem.FanBoostEnable;AC=$ac;Overlay=$overlay} | Export-Csv "$PSScriptRoot\$Label.csv" -NoTypeInformation -Append
  }
  $idle=$cpu.PercentProcessorTime
  $time=$cpu.Timestamp_Sys100NS
  $prevMag=$mag
  $energy=$e
  $sec=$s
}

