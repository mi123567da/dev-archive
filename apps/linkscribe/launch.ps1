[CmdletBinding()]
param([switch]$CheckOnly)
$ErrorActionPreference = 'Stop'

try {
    $candidates = @((Join-Path $PSScriptRoot '.venv\Scripts\python.exe'))
    $systemPython = Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($systemPython) { $candidates += $systemPython.Source }
    $probe = "import importlib.util,json; print(json.dumps({m:bool(importlib.util.find_spec(m)) for m in ['tkinter','PIL','playwright','yt_dlp','av','faster_whisper','uiautomation']}))"
    $python = $null
    $missing = @()
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (!(Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
        try {
            $raw = & $candidate -c $probe 2>$null
            if ($LASTEXITCODE -ne 0) { continue }
            $modules = $raw | ConvertFrom-Json
            $missing = @('tkinter','PIL','playwright','yt_dlp','av','faster_whisper' | Where-Object { !$modules.$_ })
            if ($missing.Count -eq 0) { $python = $candidate; break }
        } catch { continue }
    }
    if (!$python) {
        throw 'No usable Python runtime was found. Run the existing installation CMD in this project to restore dependencies.'
    }
    $pythonw = Join-Path (Split-Path $python) 'pythonw.exe'
    if (!(Test-Path -LiteralPath $pythonw -PathType Leaf)) { $pythonw = $python }
    $source = Join-Path $PSScriptRoot 'src'
    if (!(Test-Path -LiteralPath (Join-Path $source 'linkscribe\__main__.py'))) {
        throw 'The LinkScribe source folder is missing.'
    }
    $status = [ordered]@{
        python=$python; pythonw=$pythonw; project=$PSScriptRoot
        gui_dependencies_ready=$true; author_browser_ready=[bool]$modules.uiautomation
    }
    if ($CheckOnly) { $status | ConvertTo-Json; exit 0 }
    $env:PYTHONPATH = if ($env:PYTHONPATH) { $source + [IO.Path]::PathSeparator + $env:PYTHONPATH } else { $source }
    Start-Process -FilePath $pythonw -ArgumentList @('-m','linkscribe') -WorkingDirectory $PSScriptRoot -WindowStyle Hidden | Out-Null
} catch {
    if ($CheckOnly) { Write-Error $_; exit 1 }
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'LinkScribe startup') | Out-Null
    exit 1
}
