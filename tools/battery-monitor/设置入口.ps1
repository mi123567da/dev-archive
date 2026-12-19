param([switch]$Withdraw)
$ErrorActionPreference = 'Stop'
$desktop = [Environment]::GetFolderPath('Desktop')
$python = Join-Path $env:ProgramFiles 'Python312\pythonw.exe'
$scriptPath = Join-Path $PSScriptRoot '功耗助手.pyw'
$folder = Join-Path $PSScriptRoot '功耗记录'
$shell = New-Object -ComObject WScript.Shell
$entries = @(
    @{Name='一键功耗记录 (HWiNFO)'; Target=$python; Args=('-B "' + $scriptPath + '"'); Description='立即开始记录，停止后复制或定位 CSV'; Icon=($env:ProgramFiles + '\HWiNFO64\HWiNFO64.exe,0')},
    @{Name='功耗记录文件'; Target=$folder; Args=''; Description='按时间查看历次功耗 CSV'; Icon=($env:SystemRoot + '\System32\shell32.dll,3')}
)
if (!$Withdraw) {
    foreach ($source in $python,$scriptPath,(Join-Path $PSScriptRoot 'power_sensors.py')) {
        if (!(Test-Path -LiteralPath $source -PathType Leaf)) { throw "文件不存在：$source" }
    }
    [IO.Directory]::CreateDirectory($folder) | Out-Null
}
foreach ($entry in $entries) {
    $path = Join-Path $desktop ($entry.Name + '.lnk')
    $link = $shell.CreateShortcut($path)
    if (Test-Path -LiteralPath $path) {
        if ($link.TargetPath -ne $entry.Target -or $link.Arguments -ne $entry.Args) { throw "已存在其他同名入口：$path" }
        if ($Withdraw) { Remove-Item -LiteralPath $path }
    } elseif (!$Withdraw) {
        $link.TargetPath = $entry.Target
        $link.WorkingDirectory = $PSScriptRoot
        $link.Arguments = $entry.Args
        $link.Description = $entry.Description
        $link.IconLocation = $entry.Icon
        $link.Save()
        $saved = $shell.CreateShortcut($path)
        if ($saved.TargetPath -ne $entry.Target -or $saved.Arguments -ne $entry.Args) { throw "入口未正确保存：$path" }
    }
    if ((Test-Path -LiteralPath $path) -eq [bool]$Withdraw) { throw "入口核验失败：$path" }
    $path
}
