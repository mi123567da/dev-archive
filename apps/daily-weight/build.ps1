# 用本机 .NET Framework 编译。产物固定在项目内，绝不部署。
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tempDir = Join-Path $project '运行记录\构建临时'
$outDir = Join-Path $project '成果'
foreach ($dir in $tempDir,$outDir) {
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir) }
}
$oldTmp = $env:TMP
$oldTemp = $env:TEMP
try {
    $env:TMP = $env:TEMP = $tempDir
    $manifest = Join-Path $PSScriptRoot 'app.manifest'
    $files = 'DailyWeight.cs','WeatherService.cs','WeatherBriefPanel.cs','WeightChartPanel.cs','WeightWindow.cs' |
        ForEach-Object { Join-Path $PSScriptRoot $_ }
    $out = Join-Path $outDir 'DailyWeight.Candidate.exe'
    & $csc /nologo /target:winexe /optimize+ /warn:4 /warnaserror+ /utf8output "/win32manifest:$manifest" /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll "/out:$out" @files
    if ($LASTEXITCODE -ne 0) { throw "构建失败，退出码 $LASTEXITCODE" }
    $exe = Get-Item -LiteralPath $out
    "BUILD_OK version=$($exe.VersionInfo.FileVersion) bytes=$($exe.Length)"
    "SHA256=$((Get-FileHash -Algorithm SHA256 -LiteralPath $out).Hash)"
} finally {
    $env:TMP = $oldTmp
    $env:TEMP = $oldTemp
}
