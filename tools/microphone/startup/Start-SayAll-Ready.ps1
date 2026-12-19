$ErrorActionPreference = 'Stop'
$configDir = Join-Path $env:APPDATA 'app.getsayall.remote-mic.windows'
$logPath = Join-Path $env:LOCALAPPDATA 'SayAll/Logs/sayall-diagnostic.log'
$deadline = [DateTime]::UtcNow.AddMinutes(3)
while ($true) {
    try {
        foreach ($name in @('settings.json', 'button-mappings.json', 'voice-hold-hotkey.json')) {
            $content = [IO.File]::ReadAllText((Join-Path $configDir $name))
            $null = ConvertFrom-Json -InputObject $content -ErrorAction Stop
        }
        $null = New-Item -ItemType Directory -Path (Split-Path $logPath) -Force
        $stream = [IO.File]::Open($logPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
        $stream.Dispose()
        break
    } catch {
        if ([DateTime]::UtcNow -ge $deadline) {
            [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'startup-readiness-error.txt'), ($_ | Out-String))
            exit 1
        }
        Start-Sleep -Milliseconds 1000
    }
}
if (-not (Get-Process -Name 'sayall-windows-app' -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath (Join-Path $PSScriptRoot 'sayall-windows-app.exe') -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
}