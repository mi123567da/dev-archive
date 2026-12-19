$ErrorActionPreference = 'Stop'
$env:PYTHONIOENCODING='utf-8'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    $file=Join-Path (Get-Location) '取件码消消乐-Neon版.html'
    $initial=(Get-FileHash -LiteralPath $file).Hash
    $record=Join-Path $PSScriptRoot '验收记录.txt'
    Set-Content -LiteralPath $record -Value ("$(Get-Date -Format o)  SHA-256 $initial") -Encoding utf8
    $stages=@(
        @{exe='node';options=@('--check','Neon/check.js')},
        @{exe='node';options=@('Neon/cases.js')},
        @{exe='python';options=@('Neon/layout.py')},
        @{exe='python';options=@('Neon/photo_test.py')},
        @{exe='python';options=@('Neon/verify.py')}
    )
    $failures=@()
    foreach($stage in $stages){
        $cmd=$stage.exe
        $options=$stage.options
        $summary=$cmd+' '+($options -join ' ')
        Add-Content -LiteralPath $record -Value $summary -Encoding utf8
        $trace=& $cmd @options 2>&1
        $exitCode=$LASTEXITCODE
        $trace | ForEach-Object { $_.ToString() } | Add-Content -LiteralPath $record -Encoding utf8
        if($exitCode -ne 0){$failures+=$summary; Write-Output $trace}
        Write-Output "$summary  exit=$exitCode"
        if($exitCode -eq 0){$trace|Select-Object -Last 1}
    }
    if($failures.Length){throw ($failures -join ', ')}
    if((Get-FileHash -LiteralPath $file).Hash -ne $initial){throw 'File changed during tests'}
    $final="Verified $initial"
    $final | Add-Content -LiteralPath $record -Encoding utf8
    Write-Output $final
}finally{Pop-Location}

