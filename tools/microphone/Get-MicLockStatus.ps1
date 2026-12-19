# Emits a read-only snapshot as JSON. Capture and Playback are keyed by CoreAudio role.
$ErrorActionPreference = 'Stop'
$exe = Join-Path $PSScriptRoot 'SayAllMicLock.exe'
[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe))

$active = [SayAll.MicLock.Audio]::ActiveCapture()
$target = [SayAll.MicLock.Audio]::SelectTarget($active)
$capture = [SayAll.MicLock.Audio]::Defaults($true)
$playback = [SayAll.MicLock.Audio]::Defaults($false)
$captureByRole = [ordered]@{}
$playbackByRole = [ordered]@{}
$onTarget = $null -ne $target
for ($i = 0; $i -lt [SayAll.MicLock.Audio]::Roles.Length; $i++) {
    $role = [SayAll.MicLock.Audio]::Roles[$i]
    $captureByRole[$role] = $capture[$i]
    $playbackByRole[$role] = $playback[$i]
    $onTarget = $onTarget -and $null -ne $capture[$i] -and [SayAll.MicLock.Audio]::SameId($target.Id, $capture[$i].Id)
}

$task = Get-ScheduledTask -TaskPath '\' -TaskName 'SayAll Mic Lock' -ErrorAction SilentlyContinue
$processes = @(Get-Process -Name SayAllMicLock -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
$errorFile = Join-Path $PSScriptRoot 'last-error.txt'
$lastError = [string](Get-Content -LiteralPath $errorFile -Raw -ErrorAction SilentlyContinue)
[ordered]@{
    Timestamp = (Get-Date -Format o)
    Capture = $captureByRole
    Playback = $playbackByRole
    ActiveCapture = $active
    Target = $target
    AllCaptureRolesOnTarget = $onTarget
    Paused = Test-Path -LiteralPath (Join-Path $PSScriptRoot 'paused') -PathType Leaf
    TaskState = if ($task) { [string]$task.State } else { $null }
    ProcessIds = @($processes | ForEach-Object Id)
    LastError = $lastError
} | ConvertTo-Json -Depth 5
