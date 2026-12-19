$ErrorActionPreference = 'Stop'

$csc = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $csc -PathType Leaf)) {
    throw "未找到 C# 编译器: $csc"
}

$src = Join-Path $PSScriptRoot 'DailyWeight.cs'
$manifest = Join-Path $PSScriptRoot 'app.manifest'
$outExe = Join-Path $PSScriptRoot 'DailyWeight.exe'

& $csc /nologo /target:winexe /optimize+ /warn:4 /utf8output "/win32manifest:$manifest" /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll "/out:$outExe" $src
if ($LASTEXITCODE -ne 0) {
    throw "编译失败，退出码: $LASTEXITCODE"
}

$info = Get-Item -LiteralPath $outExe
$hash = (Get-FileHash -LiteralPath $outExe -Algorithm SHA256).Hash
Write-Host "BUILD_OK=true"
Write-Host "OUT_EXE=$outExe"
Write-Host "SIZE=$($info.Length)"
Write-Host "SHA256=$hash"
