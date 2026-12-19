param([switch]$Elevated, [switch]$Restore, [string]$ExpectedSid)
$ErrorActionPreference = 'Stop'

$install = Join-Path $env:ProgramFiles 'Docker\Docker'
$frontend = Join-Path $install 'frontend\Docker Desktop.exe'
$archive = Join-Path $install 'frontend\resources\app.asar'
$docker = Join-Path $install 'resources\bin\docker.exe'
$backup = Join-Path $PSScriptRoot 'app.original-4.63.0.220185.asar'
$candidate = Join-Path $PSScriptRoot 'app.zh-CN-4.63.0.220185.asar'
$originalHash = 'FD18F76E4C0029363C2144F31CE66E7CF7064F35C327FF2701D74CB1C1CD3243'
$translatedHash = '11F3A4D080C10544E441C63E3275BCC458DB46660712B7D57DD0075B9C0C947B'
$source = if ($Restore) { $backup } else { $candidate }
$sourceHash = if ($Restore) { $originalHash } else { $translatedHash }
$targetHash = if ($Restore) { $translatedHash } else { $originalHash }
$log = Join-Path $PSScriptRoot '行动日志.md'

function Log([string]$action, [string]$path, [string]$result) {
    $stamp = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTimeOffset]::UtcNow, 'China Standard Time').ToString('yyyy-MM-dd HH:mm:ss zzz')
    "$stamp | $action | $path | $result" | Add-Content -LiteralPath $log -Encoding utf8
}
function DesktopStatus {
    $out = & $docker desktop status --format json 2>$null
    if ($LASTEXITCODE -eq 0 -and $out) { return ($out -join [Environment]::NewLine | ConvertFrom-Json).Status }
    return 'unknown'
}
function CheckFiles {
    if ((Get-Item -LiteralPath $frontend).VersionInfo.FileVersion -ne '4.63.0.220185') { throw 'Docker version changed.' }
    if ((Get-FileHash -LiteralPath $backup).Hash -ne $originalHash) { throw 'Backup digest mismatch.' }
    if ((Get-FileHash -LiteralPath $source).Hash -ne $sourceHash) { throw 'Source digest mismatch.' }
    if ((Get-FileHash -LiteralPath $archive).Hash -ne $targetHash) { throw 'Installed digest does not match the expected baseline.' }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if ($Elevated) {
    try {
        $principal = [Security.Principal.WindowsPrincipal]::new($identity)
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $identity.User.Value -ne $ExpectedSid) {
            throw 'Expected same Windows user with administrator approval.'
        }
        CheckFiles
        if ((DesktopStatus) -ne 'running') { throw 'Docker Desktop is not in the planned running state.' }
        Log '停止' $frontend '待执行：正常停止 Docker Desktop。'
        $stopOutput = & $docker desktop stop --timeout 45 2>&1
        $stopCode = $LASTEXITCODE
        Log '停止' $frontend "退出码 $stopCode。"
        if ($stopCode -ne 0) { throw "Docker stop failed: $stopOutput" }
        $deadline = [DateTime]::UtcNow.AddSeconds(15)
        do {
            $stillRunning = Get-Process -Name 'Docker Desktop' -ErrorAction SilentlyContinue | Where-Object Path -eq $frontend
            if (-not $stillRunning) { break }
            Start-Sleep -Milliseconds 250
        } while ([DateTime]::UtcNow -lt $deadline)
        if ($stillRunning) { throw 'Docker frontend is still running.' }
        Log '停止' $frontend '前端进程已退出。'
        CheckFiles
        $staged = "$archive.dockerzh-$PID.new"
        Log '新建' $staged "待执行：从 $source 复制同卷暂存文件。"
        try {
            [IO.File]::Copy($source, $staged, $false)
            if ((Get-FileHash -LiteralPath $staged).Hash -ne $sourceHash) { throw 'Staged digest mismatch.' }
            Log '新建' $staged '暂存哈希已验证。'
            Log '替换' $archive "待执行：原子替换；回退副本 $backup。"
            [IO.File]::Replace($staged, $archive, [NullString]::Value)
            if ((Get-FileHash -LiteralPath $archive).Hash -ne $sourceHash) { throw 'Installed digest mismatch.' }
            Log '替换' $archive "已验证 SHA-256 $sourceHash，暂存文件已通过替换消耗。"
        } finally {
            if (Test-Path -LiteralPath $staged) {
                Log '删除' $staged '待执行：清理未提交临时副本，保留候选及备份。'
                Remove-Item -LiteralPath $staged
                Log '删除' $staged '已清理。'
            }
        }
        exit 0
    } catch {
        Log '失败' $archive $_.Exception.Message
        exit 1
    }
}

CheckFiles
if ((DesktopStatus) -ne 'running') { throw 'Docker Desktop did not report running.' }
$base = & $docker ps --no-trunc --format '{{.ID}} {{.Names}} {{.Status}}'
if ($LASTEXITCODE -ne 0) { throw 'Could not record running containers.' }
Log '核对' $frontend ('部署前容器：' + ($base -join ' / '))
$arguments = '-NoProfile -NonInteractive -File "{0}" -Elevated -ExpectedSid {1}' -f $PSCommandPath, $identity.User.Value
if ($Restore) { $arguments += ' -Restore' }
Log '授权' $archive '待执行：UAC 授权后才停止。'
$result = $null
try {
    $helper = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList $arguments -Verb RunAs -WindowStyle Hidden -Wait -PassThru
    $result = $helper.ExitCode
    Log '授权执行' $archive "管理员进程退出码 $result。"
} catch {
    Log '授权执行' $archive $_.Exception.Message
} finally {
    $status = DesktopStatus
    if ($status -ne 'running') {
        Log '启动' $frontend "待执行：当前状态 $status，以普通用户启动。"
        $startOutput = & $docker desktop start --timeout 60 2>&1
        $startCode = $LASTEXITCODE
        Log '启动' $frontend "退出码 $startCode；当前状态 $(DesktopStatus)。"
        $startOutput
    }
}
if ($result -ne 0) { throw 'Installation did not finish. See the action log.' }
if ((Get-FileHash -LiteralPath $archive).Hash -ne $sourceHash) { throw 'Installed digest verification failed.' }
$deadline = [DateTime]::UtcNow.AddSeconds(60)
do {
    $status = DesktopStatus
    if ($status -eq 'running') { break }
    Start-Sleep -Milliseconds 500
} while ([DateTime]::UtcNow -lt $deadline)
Log '核对' $frontend "最终状态 $status。"
if ($status -ne 'running') { throw "Docker Desktop did not report running within 60 seconds. Last status: $status." }
