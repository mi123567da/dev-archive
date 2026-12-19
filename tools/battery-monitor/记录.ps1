$file=Join-Path ([Environment]::GetFolderPath('Desktop')) '电量功耗.csv'
Add-Type -AssemblyName System.Windows.Forms
while ($true) {
    try {
        $bat=Get-CimInstance -Namespace root/wmi BatteryStatus | Select-Object -First 1
        $power=Get-CimInstance Win32_PerfFormattedData_PowerMeterCounter_EnergyMeter -Filter "Name='RAPL_Package0_PKG'" -ErrorAction SilentlyContinue
        $level=[math]::Round([Windows.Forms.SystemInformation]::PowerStatus.BatteryLifePercent*100)
        $watts=if($power){$power.Power/1000}
        $row=@((Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$level,$(if($bat.PowerOnline){'插电'}else{'电池'}),($bat.DischargeRate/1000),($bat.ChargeRate/1000),$watts,$bat.RemainingCapacity) -join ','
        $stream=[IO.File]::Open($file,'Append','Write','ReadWrite')
        try {
            $writer=[IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($true))
            if(!$stream.Length){$writer.WriteLine('时间,电量(%),供电,电池放电(W),电池充电(W),CPU封装(W),剩余电量(mWh)')}
            $writer.WriteLine($row)
            $writer.Flush()
            $stream.Flush($true)
        } finally {$stream.Dispose()}
    } catch {}
    Start-Sleep -Milliseconds 950
}
