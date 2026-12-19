#Requires -Version 7.0
param([switch]$仅核验)
$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$lock=Join-Path $PSScriptRoot '.lock.json'
$created=$false
$when=Get-Date -Format 'yyyyMMdd-HHmmss-fff'
if (-not $仅核验) {
    if (Test-Path -LiteralPath $lock){throw 'P12 正在写入，请等项目锁释放后复验。'}
    $record=@{session_id="check-$when";model="P12-local";started_at=[DateTimeOffset]::Now.ToString('o');expires_at=[DateTimeOffset]::Now.AddHours(1).ToString('o')}|ConvertTo-Json
    $stream=[IO.File]::Open($lock,[IO.FileMode]::CreateNew)
    try{$stream.Write([Text.Encoding]::UTF8.GetBytes($record));$stream.Flush($true);$created=$true}finally{$stream.Dispose()}
}
try{
    if (-not $仅核验) {
        $bk=Join-Path $PSScriptRoot "备份-修改前\复验-$when"
        New-Item -ItemType Directory -Path $bk | Out-Null
        Copy-Item -LiteralPath '.\运行记录\1218\P12' -Recurse -Destination $bk
        Get-ChildItem -LiteralPath (Join-Path $bk 'P12') -Recurse -File | Get-FileHash -Algorithm SHA256 | Export-Csv (Join-Path $bk 'SHA256.csv') -NoTypeInformation -Encoding utf8BOM
        node '.\复验.cjs'
        if($LASTEXITCODE){throw '路线或源码校验失败'}
        node '.\容差.cjs'
        if($LASTEXITCODE){throw '边缘、转坡或跳跃窗口校验失败'}
        python -X utf8 -B '.\源码\看屏.py'
        if($LASTEXITCODE){throw '组合键校验失败'}
        python -X utf8 -B '.\源码\浏览器.py'
        if($LASTEXITCODE){throw '离线浏览器回放失败'}
    }
    python -X utf8 -B '.\源码\核对.py'
    if($LASTEXITCODE){throw '截图、数据或对照入口核验失败'}
    Write-Output 'P12 复验通过'
}finally{
    if($created -and (Get-Content -LiteralPath $lock -Raw|ConvertFrom-Json).session_id -eq "check-$when"){Remove-Item -LiteralPath $lock}
}
