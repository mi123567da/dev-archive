$ErrorActionPreference = 'Stop'
$oldTemp = $env:TEMP
$oldTmp = $env:TMP
Push-Location -LiteralPath $PSScriptRoot
try {
    $env:TEMP = $env:TMP = Join-Path $PSScriptRoot 'tmp'
    $framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
    $csc = Join-Path $framework 'csc.exe'
    $null = New-Item -ItemType Directory -Path 'tmp' -Force
    $common = @('/nologo','/codepage:65001','/optimize+','/platform:x64','/warn:4',"/reference:$framework\System.Xaml.dll")
    foreach ($dll in 'WindowsBase','PresentationCore','PresentationFramework') {
        $common += "/reference:$framework\WPF\$dll.dll"
    }
    & $csc @common /target:exe /out:tmp\Icon.exe src\Icon.cs src\Ink.cs
    if ($LASTEXITCODE -ne 0) { throw 'Icon compiler failed' }
    & .\tmp\Icon.exe tmp\ShanXing.ico
    if ($LASTEXITCODE -ne 0) { throw 'Icon generation failed' }
    & $csc @common /target:winexe /win32manifest:src\app.manifest /win32icon:tmp\ShanXing.ico /resource:src\Shell.xaml,ShanXing.Shell /out:tmp\ShanXing.exe src\Launcher.cs src\Ink.cs
    if ($LASTEXITCODE -ne 0) { throw 'Launcher compiler failed' }
    $name = '开始游戏.exe'
    Copy-Item -LiteralPath tmp\ShanXing.exe -Destination (Join-Path $PSScriptRoot $name) -Force
    $hash=[Security.Cryptography.SHA256]::Create()
    try {
        $target=Join-Path $PSScriptRoot $name
        [BitConverter]::ToString($hash.ComputeHash([IO.File]::ReadAllBytes($target))).Replace('-', '') + '  ' + $target
    } finally {
        $hash.Dispose()
    }
} finally {
    $env:TEMP = $oldTemp
    $env:TMP = $oldTmp
    Pop-Location
}
