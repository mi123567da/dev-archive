param([switch]$KeepCurrentDefaults)

$ErrorActionPreference = 'Stop'
$taskName = 'SayAll Mic Lock'
$taskPath = '\'
$owner = 'SayAll MicLock (current-user capture defaults, v1)'
$directory = Join-Path (Join-Path $env:LOCALAPPDATA 'SayAll') 'MicLock'
$exe = Join-Path $directory 'SayAllMicLock.exe'
$baseline = Join-Path $directory 'before.json'
$task = Get-ScheduledTask | Where-Object { $_.TaskName -eq $taskName -and $_.TaskPath -eq $taskPath }
if ($task -and ($task.Description -cne $owner -or @($task.Actions).Count -ne 1 -or
    $task.Actions[0].Execute -ne $exe -or $task.Actions[0].Arguments)) {
    throw "Task '$taskName' does not match this installation."
}
if (!(Test-Path -LiteralPath $directory) -and !$task) { return }
$saved = Get-Content -LiteralPath $baseline -Raw | ConvertFrom-Json
if ($saved.Owner -cne $owner) { throw 'Baseline does not match this installation.' }

if ($task) {
    Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath | Out-Null
    Stop-ScheduledTask -TaskName $taskName -TaskPath $taskPath
}
$deadline = (Get-Date).AddSeconds(10)
do {
    $running = @(Get-Process -Name SayAllMicLock -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
    if ($running.Count -eq 0) { break }
    Start-Sleep -Milliseconds 200
} while ((Get-Date) -lt $deadline)
if ($running.Count -ne 0) { throw 'The installed process is still running. Stop it before retrying uninstall.' }

if (!$KeepCurrentDefaults) {
    [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))
    $ids = [string[]]@($saved.Status.Capture.Console.Id, $saved.Status.Capture.Multimedia.Id, $saved.Status.Capture.Communications.Id)
    [SayAll.MicLock.Audio]::SetCaptureDefaults($ids)
    $restored = [SayAll.MicLock.Audio]::Defaults($true)
    for ($i = 0; $i -lt $ids.Length; $i++) {
        if (!$restored[$i] -or ![SayAll.MicLock.Audio]::SameId($restored[$i].Id, $ids[$i])) {
            throw 'Capture default restoration did not verify. The task remains disabled and the baseline is retained.'
        }
    }
}
if ($task) { Unregister-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Confirm:$false }
foreach ($name in 'SayAllMicLock.exe', 'Get-MicLockStatus.ps1', 'paused', 'last-error.txt', 'before.json') {
    $file = Join-Path $directory $name
    if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file }
}
if (@(Get-ChildItem -LiteralPath $directory -Force).Count -eq 0) { Remove-Item -LiteralPath $directory }
[pscustomobject]@{ UninstalledAt = (Get-Date -Format o); RestoredCaptureDefaults = !$KeepCurrentDefaults }
