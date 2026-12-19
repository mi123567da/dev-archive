[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$MainPack,
  [string]$Output=("release-"+(Get-Date -Format "yyyyMMdd-HHmmss-fff")),
  [string]$Godot='godot.exe'
)
$ErrorActionPreference="Stop"
$pack=(Resolve-Path -LiteralPath $MainPack).Path
$tool=Join-Path $PSScriptRoot "run.py"
$target=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot $Output))
python -X utf8 -B "$tool" --main-pack "$pack" --godot "$Godot" --output "$target"
if($LASTEXITCODE -ne 0){throw "Capture or acceptance failed. See $target"}
$reportFile=Join-Path $target "验收.json"
$report=Get-Content -LiteralPath $reportFile -Raw -Encoding UTF8 | ConvertFrom-Json
if($report.checks -ne "passed"){throw "Missing acceptance report"}
$movie=Join-Path $target $report.file
if((Get-FileHash -LiteralPath $movie -Algorithm SHA256).Hash -ne $report.sha256){throw "Unexpected MP4 digest"}
Write-Output $movie
