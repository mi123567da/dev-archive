param([string]$Manufacturer='')
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$out=@{timestamp=[DateTimeOffset]::Now.ToString('o');manufacturer=$Manufacturer;fans=@();errors=@();writesPerformed=$false}
if($Manufacturer -match 'Lenovo|联想'){
 try{
  $class=Get-CimClass -Namespace root\WMI -ClassName LENOVO_FAN_METHOD -ErrorAction Stop
  if(!$class.CimClassMethods['Fan_GetCurrentFanSpeed']){throw 'This Lenovo firmware does not expose Fan_GetCurrentFanSpeed'}
  $instance=Get-CimInstance -Namespace root\WMI -ClassName LENOVO_FAN_METHOD -ErrorAction Stop|Select-Object -First 1
  # Fan IDs are obtained from firmware tables, never guessed from a model name.
  $table=@(Get-CimInstance -Namespace root\WMI -ClassName LENOVO_FAN_TABLE_DATA -ErrorAction Stop)
  $ids=@($table|ForEach-Object {$_.Fan_Id}|Select-Object -Unique)
  if(!$ids.Count){throw 'Lenovo fan identity table is missing'}
  foreach($id in $ids){$value=Invoke-CimMethod -InputObject $instance -MethodName Fan_GetCurrentFanSpeed -Arguments @{FanID=[int]$id};$rpm=[int]$value.CurrentFanSpeed;if($rpm -lt 0 -or $rpm -gt 30000){throw 'Fan speed outside validated RPM range'};$out.fans+=@{name=('风扇 '+$id);rpm=$rpm;source='Lenovo root/WMI LENOVO_FAN_METHOD.Fan_GetCurrentFanSpeed';identity=[string]$id}}
 }catch{$out.errors+=$_.Exception.Message}
}elseif($Manufacturer -match 'ASUS|ASUSTeK|华硕'){
 Add-Type -TypeDefinition @'
using System;using System.ComponentModel;using System.Runtime.InteropServices;
public static class AsusPassiveFans {
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern IntPtr CreateFile(string path,uint access,uint share,IntPtr security,uint mode,uint attrs,IntPtr template);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool DeviceIoControl(IntPtr h,uint code,byte[] input,uint n,byte[] output,uint m,out uint returned,IntPtr overlapped);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
 public static int ReadRpm(uint sensor) {
  if(sensor!=0x00110013 && sensor!=0x00110014 && sensor!=0x00110031)throw new ArgumentException("Only read-only fan sensor endpoints are permitted");
  var h=CreateFile(@"\\.\ATKACPI",0xC0000000,3,IntPtr.Zero,3,0x80,IntPtr.Zero);
  if(h==new IntPtr(-1))throw new Win32Exception(Marshal.GetLastWin32Error(),"ASUS System Control Interface driver unavailable");
  try {var input=new byte[16];Array.Copy(BitConverter.GetBytes(0x53545344u),0,input,0,4);Array.Copy(BitConverter.GetBytes(8u),0,input,4,4);Array.Copy(BitConverter.GetBytes(sensor),0,input,8,4);var output=new byte[16];uint bytes;if(!DeviceIoControl(h,0x0022240C,input,16,output,16,out bytes,IntPtr.Zero)||bytes<4)throw new Win32Exception(Marshal.GetLastWin32Error(),"ASUS DSTS read failed");int raw=BitConverter.ToInt32(output,0)-65536;int value=raw&0xffff;if(value>120||(value==0&&raw<0))return -1;return value*100;}finally{CloseHandle(h);}
 }
}
'@
 foreach($entry in @(@{name='CPU 风扇';id=[uint32]0x00110013},@{name='GPU 风扇';id=[uint32]0x00110014},@{name='系统风扇';id=[uint32]0x00110031})){
  try{$rpm=[AsusPassiveFans]::ReadRpm($entry.id);if($rpm -ge 0){$out.fans+=@{name=$entry.name;rpm=$rpm;source='ASUS ATKACPI DSTS passive read';identity=$entry.id.ToString('X8')}}}catch{$out.errors+=$_.Exception.Message}
 }
}else{$out.errors+='当前品牌优先通过HWiNFO可用的RPM传感器读取；不猜测通用WMI风扇转速'}
$out|ConvertTo-Json -Depth 6 -Compress
