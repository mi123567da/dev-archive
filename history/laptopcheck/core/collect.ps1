$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding
$errors = [System.Collections.Generic.List[object]]::new()
$raw = [ordered]@{}

function Read-Query([string]$Name, [scriptblock]$Action) {
  try {
    $value = @(& $Action)
    $script:raw[$Name] = $value
    return ,$value
  } catch {
    $script:errors.Add([ordered]@{ query = $Name; message = $_.Exception.Message })
    $script:raw[$Name] = @()
    return ,@()
  }
}
function First($Items) { if ($null -ne $Items -and $Items.Count -gt 0) { return $Items[0] }; return $null }
function Clean($Value) { if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) { return $null }; return $Value }
function As-Number($Value) { if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string]$Value)) { return $null }; try { return [double]$Value } catch { return $null } }
function Match-Pnp($Id) { if (Clean $Id) { return $script:pnp | Where-Object { $_.InstanceId -eq $Id } | Select-Object -First 1 }; return $null }
function Match-Driver($Id) { if (Clean $Id) { return $script:signedDrivers | Where-Object { $_.DeviceID -eq $Id } | Select-Object -First 1 }; return $null }

$cs = Read-Query 'computerSystem' { Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model, TotalPhysicalMemory }
$bios = Read-Query 'bios' { Get-CimInstance Win32_BIOS | Select-Object SerialNumber, SMBIOSBIOSVersion, Manufacturer, ReleaseDate }
$base = Read-Query 'baseBoard' { Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer, Product, SerialNumber }
$product = Read-Query 'computerProduct' { Get-CimInstance Win32_ComputerSystemProduct | Select-Object UUID, IdentifyingNumber }
$os = Read-Query 'operatingSystem' { Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, OSArchitecture }
$processor = Read-Query 'processor' { Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors, MaxClockSpeed, CurrentClockSpeed }
$video = Read-Query 'videoController' { Get-CimInstance Win32_VideoController | Select-Object Name, PNPDeviceID, AdapterRAM, DriverVersion }
$memoryRaw = Read-Query 'physicalMemory' { Get-CimInstance Win32_PhysicalMemory | Select-Object DeviceLocator, Capacity, Speed, Manufacturer, PartNumber, SerialNumber }
$diskRaw = Read-Query 'diskDrive' { Get-CimInstance Win32_DiskDrive | Select-Object Model, Size, SerialNumber, InterfaceType, PNPDeviceID }
$diskHealth = Read-Query 'diskHealth' { Get-CimInstance -Namespace root\Microsoft\Windows\Storage -ClassName MSFT_PhysicalDisk | Select-Object DeviceId, HealthStatus, SerialNumber }
$diskSmart = Read-Query 'diskSmartPrediction' { Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus | Select-Object InstanceName, PredictFailure, Reason }
$netRaw = Read-Query 'networkAdapters' { Get-CimInstance Win32_NetworkAdapter | Select-Object Name, PNPDeviceID, MACAddress, AdapterType, NetConnectionStatus, NetEnabled, PhysicalAdapter }
$netConfig = Read-Query 'networkConfiguration' { Get-CimInstance Win32_NetworkAdapterConfiguration | Select-Object MACAddress, IPEnabled }
$batteryRaw = Read-Query 'battery' { Get-CimInstance Win32_Battery | Select-Object DesignCapacity, FullChargeCapacity, BatteryStatus, EstimatedChargeRemaining }
$batteryStatic = Read-Query 'batteryStatic' { Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData | Select-Object DesignedCapacity, InstanceName }
$batteryFull = Read-Query 'batteryFull' { Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity | Select-Object FullChargedCapacity, InstanceName }
$batteryCycle = Read-Query 'batteryCycle' { Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount | Select-Object CycleCount, InstanceName }
$ac = Read-Query 'acStatus' { Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus | Select-Object PowerOnline, InstanceName }
$nativePower = Read-Query 'nativeSystemPowerStatus' {
  if (-not ('LaptopCheckNativePower' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class LaptopCheckNativePower {
  [StructLayout(LayoutKind.Sequential)]
  public struct SystemPowerStatus {
    public byte ACLineStatus;
    public byte BatteryFlag;
    public byte BatteryLifePercent;
    public byte SystemStatusFlag;
    public uint BatteryLifeTime;
    public uint BatteryFullLifeTime;
  }
  [DllImport("kernel32.dll", SetLastError = true)]
  [return: MarshalAs(UnmanagedType.Bool)]
  private static extern bool GetSystemPowerStatus(out SystemPowerStatus status);
  public static object[] Read() {
    SystemPowerStatus status;
    bool ok = GetSystemPowerStatus(out status);
    int error = ok ? 0 : Marshal.GetLastWin32Error();
    return new object[] { ok, status.ACLineStatus, status.BatteryFlag, status.BatteryLifePercent, status.SystemStatusFlag, status.BatteryLifeTime, status.BatteryFullLifeTime, error };
  }
}
'@
  }
  $status = [LaptopCheckNativePower]::Read()
  [pscustomobject]@{ success = [bool]$status[0]; acLineStatus = [int]$status[1]; batteryFlag = [int]$status[2]; batteryLifePercent = [int]$status[3]; systemStatusFlag = [int]$status[4]; batteryLifeTime = [uint32]$status[5]; batteryFullLifeTime = [uint32]$status[6]; errorCode = [int]$status[7] }
}
$monitors = Read-Query 'monitorEdid' { Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID | Select-Object ManufacturerName, ProductCodeID, SerialNumberID, UserFriendlyName, Active }
$audioRaw = Read-Query 'audioDevices' { Get-CimInstance Win32_SoundDevice | Select-Object Name, PNPDeviceID, Status }
$cameraRaw = Read-Query 'cameraDevices' { Get-PnpDevice -Class Camera -ErrorAction Stop | Select-Object FriendlyName, InstanceId, Status }
$usbRaw = Read-Query 'usbDevices' { Get-PnpDevice -Class USB -ErrorAction Stop | Select-Object FriendlyName, InstanceId, Status }
$pnp = Read-Query 'pnpDevices' { Get-PnpDevice -PresentOnly -ErrorAction Stop | Select-Object Class, FriendlyName, InstanceId, Status, Problem }
$signedDrivers = Read-Query 'signedDrivers' { Get-CimInstance Win32_PnPSignedDriver | Select-Object DeviceID, DeviceName, DriverVersion }
$power = Read-Query 'powerScheme' { powercfg.exe /getactivescheme 2>&1 | Out-String }

$sys = First $cs; $b = First $bios; $bd = First $base; $cp = First $product; $o = First $os; $c = First $processor
$system = [ordered]@{
  manufacturer = Clean $sys.Manufacturer; model = Clean $sys.Model
  serial = Clean $(if ($cp.IdentifyingNumber) { $cp.IdentifyingNumber } else { $b.SerialNumber })
  uuid = Clean $cp.UUID; os = Clean $(if ($o) { "$($o.Caption) $($o.Version) ($($o.OSArchitecture))" })
  bios = Clean $(if ($b) { "$($b.Manufacturer) $($b.SMBIOSBIOSVersion)" })
  boardModel = Clean $bd.Product; boardSerial = Clean $bd.SerialNumber
}
$cpu = [ordered]@{
  model = Clean $c.Name; cores = As-Number $c.NumberOfCores; threads = As-Number $c.NumberOfLogicalProcessors
  maxMHz = As-Number $c.MaxClockSpeed; currentMHz = As-Number $c.CurrentClockSpeed
}
$gpu = @($video | ForEach-Object {
  $ram = As-Number $_.AdapterRAM; $uncertain = ($null -ne $ram -and $ram -ge 4294967295); $p = Match-Pnp $_.PNPDeviceID
  [ordered]@{ model = Clean $_.Name; deviceId = Clean $_.PNPDeviceID; vramBytes = if ($uncertain) { $null } else { $ram }; vramUncertain = $uncertain; driver = Clean $_.DriverVersion; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem }
})
$memory = @($memoryRaw | ForEach-Object { [ordered]@{ slot = Clean $_.DeviceLocator; capacityBytes = As-Number $_.Capacity; speedMHz = As-Number $_.Speed; manufacturer = Clean $_.Manufacturer; model = Clean $_.PartNumber; serial = Clean $_.SerialNumber } })
$disks = @($diskRaw | ForEach-Object {
  $d = $_; $p = Match-Pnp $d.PNPDeviceID; $drv = Match-Driver $d.PNPDeviceID
  $storageMatches = @($diskHealth | Where-Object { (Clean $_.SerialNumber) -and $_.SerialNumber.Trim() -eq ([string]$d.SerialNumber).Trim() })
  $storage = if ($d.SerialNumber -and $storageMatches.Count -eq 1) { $storageMatches[0] } else { $null }
  $smartMatches = @($diskSmart | Where-Object { $_.InstanceName -and $d.PNPDeviceID -and $_.InstanceName.StartsWith([string]$d.PNPDeviceID, [StringComparison]::OrdinalIgnoreCase) })
  $smart = if ($smartMatches.Count -eq 1) { $smartMatches[0] } else { $null }
  $healthValue = if ($smart) { if ($smart.PredictFailure) { 'FailurePredicted' } else { 'OK' } } elseif ($storage) { Clean $storage.HealthStatus } else { $null }
  $healthSource = if ($smart) { 'root/wmi:MSStorageDriver_FailurePredictStatus' } elseif ($storage) { 'Storage:serial-match' } else { $null }
  $smartSupported = -not (@($errors | Where-Object { $_.query -eq 'diskSmartPrediction' }).Count -gt 0)
  [ordered]@{ model = Clean $d.Model; capacityBytes = As-Number $d.Size; serial = Clean $d.SerialNumber; interface = Clean $d.InterfaceType; health = $healthValue; healthSource = $healthSource; smartSupported = $smartSupported; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem; driverVersion = Clean $drv.DriverVersion }
})
$network = @($netRaw | Where-Object { $_.PhysicalAdapter -or $_.PNPDeviceID } | ForEach-Object {
  $p = Match-Pnp $_.PNPDeviceID; $drv = Match-Driver $_.PNPDeviceID; $hint = "$($_.Name) $($_.AdapterType) $($_.PNPDeviceID)"
  $kind = if ($hint -match '(?i)bluetooth|\bBTH') { 'bluetooth' } elseif ($hint -match '(?i)wi-?fi|wireless|802\.11') { 'wifi' } else { Clean $_.AdapterType }
  [ordered]@{ model = Clean $_.Name; deviceId = Clean $_.PNPDeviceID; mac = Clean $_.MACAddress; kind = $kind
    status = Clean $_.NetConnectionStatus; enabled = $_.NetEnabled; connected = if ($null -eq $_.NetConnectionStatus) { $null } else { [bool]($_.NetConnectionStatus -eq 2) }; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem; driverVersion = Clean $drv.DriverVersion }
})
$design = First $batteryStatic; $full = First $batteryFull; $cycle = First $batteryCycle; $acState = First $ac
$nativeState = First $nativePower
$battery0 = First $batteryRaw
$batteryPnp = $pnp | Where-Object { $_.Class -eq 'Battery' } | Select-Object -First 1
$batteryDriver = Match-Driver $batteryPnp.InstanceId
$battery = [ordered]@{
  designCapacity = As-Number $(if ($design.DesignedCapacity) { $design.DesignedCapacity } else { $battery0.DesignCapacity })
  fullChargeCapacity = As-Number $(if ($full.FullChargedCapacity) { $full.FullChargedCapacity } else { $battery0.FullChargeCapacity })
  cycles = As-Number $cycle.CycleCount
  acLineStatus = if ($nativeState.success) { As-Number $nativeState.acLineStatus } else { $null }
  acOnline = if ($nativeState.success -and $nativeState.acLineStatus -eq 1) { $true } elseif ($nativeState.success -and $nativeState.acLineStatus -eq 0) { $false } else { $null }
  acSource = if ($nativeState.success) { 'GetSystemPowerStatus' } else { $null }
  acBatteryFlag = if ($nativeState.success) { As-Number $nativeState.batteryFlag } else { $null }
  acBatteryLifePercent = if ($nativeState.success -and $nativeState.batteryLifePercent -le 100) { As-Number $nativeState.batteryLifePercent } else { $null }
  acErrorCode = if (-not $nativeState.success) { As-Number $nativeState.errorCode } else { $null }
  deviceId = Clean $batteryPnp.InstanceId; pnpStatus = Clean $batteryPnp.Status; pnpProblem = $batteryPnp.Problem; driverVersion = Clean $batteryDriver.DriverVersion
}
$screen = @($monitors | ForEach-Object {
  $name = -join ($_.UserFriendlyName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })
  $monitorMatches = @($pnp | Where-Object { $_.Class -eq 'Monitor' -and $_.FriendlyName -eq $name })
  $monitorPnp = if ($monitorMatches.Count -eq 1) { $monitorMatches[0] } else { $null }
  $monitorDriver = Match-Driver $monitorPnp.InstanceId
  [ordered]@{ model = Clean $name; deviceId = Clean $monitorPnp.InstanceId; manufacturerCode = (-join ($_.ManufacturerName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })); productCode = Clean (-join ($_.ProductCodeID | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })); serial = Clean (-join ($_.SerialNumberID | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })); active = $_.Active; pnpStatus = Clean $monitorPnp.Status; pnpProblem = $monitorPnp.Problem; driverVersion = Clean $monitorDriver.DriverVersion }
})
$audio = @($audioRaw | ForEach-Object { $p = Match-Pnp $_.PNPDeviceID; $d = Match-Driver $_.PNPDeviceID; [ordered]@{ model = Clean $_.Name; deviceId = Clean $_.PNPDeviceID; status = Clean $_.Status; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem; driverVersion = Clean $d.DriverVersion } })
$camera = @($cameraRaw | ForEach-Object { $p = Match-Pnp $_.InstanceId; $d = Match-Driver $_.InstanceId; [ordered]@{ model = Clean $_.FriendlyName; deviceId = Clean $_.InstanceId; status = Clean $_.Status; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem; driverVersion = Clean $d.DriverVersion } })
$usb = @($usbRaw | ForEach-Object { $p = Match-Pnp $_.InstanceId; $d = Match-Driver $_.InstanceId; [ordered]@{ model = Clean $_.FriendlyName; deviceId = Clean $_.InstanceId; status = Clean $_.Status; pnpStatus = Clean $p.Status; pnpProblem = $p.Problem; driverVersion = Clean $d.DriverVersion } })
$powerMode = if ($power.Count -gt 0) { Clean (($power -join '').Trim()) } else { $null }

$result = [ordered]@{
  capturedAt = [DateTime]::UtcNow.ToString('o'); toolVersion = '1.0.0'; raw = $raw; errors = @($errors.ToArray())
  system = $system; cpu = $cpu; gpu = $gpu; memory = $memory; disks = $disks; network = $network
  battery = $battery; screen = $screen; audio = $audio; camera = $camera; usb = $usb; powerMode = $powerMode
}
$result | ConvertTo-Json -Depth 10 -Compress
