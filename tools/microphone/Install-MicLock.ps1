$ErrorActionPreference = 'Stop'
$taskName = 'SayAll Mic Lock'
$taskPath = '\'
$owner = 'SayAll MicLock (current-user capture defaults, v1)'
$directory = Join-Path (Join-Path $env:LOCALAPPDATA 'SayAll') 'MicLock'
$exe = Join-Path $directory 'SayAllMicLock.exe'
$status = Join-Path $directory 'Get-MicLockStatus.ps1'
$baseline = Join-Path $directory 'before.json'
$workspaceBackup = Join-Path $PSScriptRoot ('MicLock-Before-{0}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))

if (@(Get-ScheduledTask | Where-Object TaskName -eq $taskName).Count -ne 0) {
    throw "A task named '$taskName' already exists. Existing tasks are left intact."
}
if (Test-Path -LiteralPath $directory) { throw "Deployment path already exists: $directory" }

$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$source = Join-Path $PSScriptRoot 'MicLock.cs'
[void](New-Item -ItemType Directory -Path (Split-Path -Parent $directory) -Force)
[void](New-Item -ItemType Directory -Path $directory)
$registered = $false
try {
    & $compiler /nologo /target:winexe /platform:x64 /optimize+ /warnaserror ("/out:$exe") $source
    if ($LASTEXITCODE -ne 0) { throw "MicLock compilation failed (exit $LASTEXITCODE)." }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Get-MicLockStatus.ps1') -Destination $status
    $snapshot = & $status | ConvertFrom-Json
    if (!$snapshot.Target) { throw 'No unambiguous ACTIVE capture target is present.' }
    foreach ($role in 'Console', 'Multimedia', 'Communications') {
        $endpoint = $snapshot.Capture.$role
        if (!$endpoint -or $endpoint.Id -notin $snapshot.ActiveCapture.Id) {
            throw "Cannot save a restorable capture default for role $role."
        }
    }
    $saved = [ordered]@{ Owner = $owner; Status = $snapshot } | ConvertTo-Json -Depth 7
    New-Item -ItemType File -Path $workspaceBackup | Out-Null
    Set-Content -LiteralPath $workspaceBackup -Value $saved -Encoding UTF8
    Copy-Item -LiteralPath $workspaceBackup -Destination $baseline

    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = New-ScheduledTaskAction -Execute $exe -WorkingDirectory $directory
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
        -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
    Register-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Description $owner -Action $action `
        -Trigger $trigger -Principal $principal -Settings $settings | Out-Null
    $registered = $true
    Start-ScheduledTask -TaskName $taskName -TaskPath $taskPath
    [pscustomobject]@{ InstalledAt = (Get-Date -Format o); TaskName = $taskName; StatusScript = $status; Backup = $workspaceBackup }
}
finally {
    if (!$registered) {
        foreach ($file in $exe, $status, $baseline) {
            if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file }
        }
        if (@(Get-ChildItem -LiteralPath $directory -Force).Count -eq 0) { Remove-Item -LiteralPath $directory }
    }
}
