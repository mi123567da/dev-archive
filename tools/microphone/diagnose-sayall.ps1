$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$sayAllDirectory = Join-Path $env:LOCALAPPDATA 'SayAll'
$statusScript = Join-Path $sayAllDirectory 'MicLock\Get-MicLockStatus.ps1'
$audioStatus = $null
$audioStatusError = $null
if (Test-Path -LiteralPath $statusScript -PathType Leaf) {
    try {
        $audioStatus = (& $statusScript | Out-String) | ConvertFrom-Json -ErrorAction Stop
    } catch {
        $audioStatusError = $_.Exception.Message
    }
} else {
    $audioStatusError = 'Mic Lock status script is unavailable.'
}

$configPath = Join-Path $env:APPDATA 'app.getsayall.remote-mic.windows\settings.json'
$sayAllConfig = $null
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    try {
        $config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $sayAllConfig = $config | Select-Object audio_endpoint_name, audio_endpoint_id, voice_input_tool, voice_trigger_mode
    } catch {
        $sayAllConfig = @{ Error = 'Could not read SayAll audio settings.' }
    }
}

$processes = @(Get-Process -Name sayall-windows-app,sayall-helper,wetype_server,wetype_update,wetype_renderer,wetype_service -ErrorAction SilentlyContinue | ForEach-Object {
    $startTime = $null
    try { $startTime = $_.StartTime.ToString('o') } catch { }
    [pscustomobject]@{ Name = $_.ProcessName; Id = $_.Id; StartTime = $startTime }
})

$sayAllLog = Join-Path $sayAllDirectory 'Logs\sayall-diagnostic.log'
$sessionStarts = @{}
$sessions = @(foreach ($path in @("$sayAllLog.1", $sayAllLog)) {
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        foreach ($line in (Get-Content -LiteralPath $path -Tail 5000 -Encoding UTF8)) {
            if ($line -notmatch '^(?<time>\S+) pid=(?<pid>\d+) .*\baudio_session generation=(?<generation>\d+) action=(?<action>begin|finish|interrupt) phase=completed\b') { continue }
            $key = "$($Matches.pid):$($Matches.generation)"
            $action = $Matches.action
            $time = [DateTimeOffset]::Parse($Matches.time, [Globalization.CultureInfo]::InvariantCulture)
            if ($action -eq 'begin' -and $line -match '\bterminal_result=passed\b') {
                $sessionStarts[$key] = $time
                continue
            }
            if (-not $sessionStarts.ContainsKey($key)) { continue }
            $duration = ($time - $sessionStarts[$key]).TotalSeconds
            $sessionStarts.Remove($key)
            if ($action -ne 'finish' -or $duration -le 0 -or $line -notmatch '\bsubmitted_samples=(\d+)\b') { continue }
            $samples = [int64]$Matches[1]
            [pscustomobject]@{
                Session = $key
                EndedAt = $time.ToLocalTime().ToString('o')
                DurationSeconds = [Math]::Round($duration, 3)
                SubmittedSamples = $samples
                SamplesPerSecond = [Math]::Round($samples / $duration)
                PercentOfNominal = [Math]::Round(100 * $samples / ($duration * 16000), 1)
                ShortSession = $duration -lt 2
            }
        }
    }
})

$weTypeLogs = @(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Temp') -Filter 'WeTypeVoiceDiagnostic_*.log' -File -ErrorAction SilentlyContinue |
    Sort-Object -Property LastWriteTime -Descending | Select-Object -First 5)
$weTypeEvents = @(foreach ($log in $weTypeLogs) {
    foreach ($line in (Get-Content -LiteralPath $log.FullName -Tail 250 -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        if ($line -match '^(?<time>\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\b.*?\bVoiceCompositionTrace (?<event>start|start_received|abort|emit)\b') {
            $time = $Matches.time
            $event = $Matches.event
            $outcome = if ($line -match '\breason=([a-z_]+)\b') { $Matches[1] } else { $null }
            [pscustomobject]@{ TimeLocal = $time; Event = $event; Reason = $outcome; Log = $log.Name }
        }
    }
})

[pscustomobject]@{
    Timestamp = [DateTimeOffset]::Now.ToString('o')
    Audio = $audioStatus
    AudioStatusError = $audioStatusError
    SayAllConfig = $sayAllConfig
    Processes = $processes
    RecentSayAllSessions = @($sessions | Select-Object -Last 8)
    RecentWeTypeEvents = @($weTypeEvents | Sort-Object -Property TimeLocal | Select-Object -Last 16)
} | ConvertTo-Json -Depth 8
