param([string]$DotnetPath = 'dotnet')
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$previousEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $sdkList = & $DotnetPath --list-sdks
} finally {
    [Console]::OutputEncoding = $previousEncoding
}
$sdk = $sdkList | ForEach-Object {
    if ($_ -match '^(\d+\.\d+\.\d+)\s+\[(.+)\]$') { [pscustomobject]@{Version=[version]$Matches[1]; Path=(Join-Path $Matches[2] $Matches[1])} }
} | Sort-Object Version -Descending | Select-Object -First 1
if (-not $sdk) { throw 'A .NET SDK with the Roslyn compiler is required for building only.' }
$framework = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
$compiler = Join-Path $sdk.Path 'Roslyn\bincore\csc.dll'
$arguments = @($compiler, '/nologo', '/noconfig', '/nostdlib+', '/langversion:latest', '/target:winexe', '/platform:x64', '/optimize+', ('/win32manifest:' + $PSScriptRoot + '\app.manifest'), ('/out:' + $taskRoot + '\验机软件\验机软件.exe'))
foreach ($reference in @('mscorlib.dll','System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll','System.Web.Extensions.dll','System.Management.dll','System.Security.dll')) { $arguments += '/reference:' + (Join-Path $framework $reference) }
$arguments += @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File | ForEach-Object FullName)
& $DotnetPath @arguments
if ($LASTEXITCODE -ne 0) { throw 'Compilation failed.' }
