param()

$ErrorActionPreference = 'Stop'

$projectRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$screenshotDir = Join-Path $projectRoot 'screenshots'
$baseUrl = 'http://127.0.0.1:5173'

function Wait-For-Vite {
  for ($i = 0; $i -lt 30; $i++) {
    try {
      $response = Invoke-WebRequest -Uri $baseUrl -UseBasicParsing -TimeoutSec 2
      if ($response.StatusCode -eq 200) {
        return
      }
    } catch {
      Start-Sleep -Milliseconds 500
    }
  }

  throw "Vite dev server did not respond at $baseUrl"
}

function Capture-Route {
  param(
    [string]$Route,
    [string]$FileName
  )

  $url = "$baseUrl$Route"
  $target = Join-Path $screenshotDir $FileName
  $playwrightArgs = @(
    'playwright',
    'screenshot',
    '--channel',
    'chrome',
    '--viewport-size=375,812',
    '--wait-for-timeout=800',
    $url,
    $target
  )

  & npx @playwrightArgs
  if ($LASTEXITCODE -eq 0) {
    return
  }

  Write-Host "Chrome screenshot failed for $Route, retrying with Edge..."
  $playwrightArgs[3] = 'msedge'
  & npx @playwrightArgs
  if ($LASTEXITCODE -ne 0) {
    throw "Screenshot failed for $Route"
  }
}

Set-Location $projectRoot
New-Item -ItemType Directory -Force -Path $screenshotDir | Out-Null

$vite = Get-NetTCPConnection -LocalPort 5173 -State Listen -ErrorAction SilentlyContinue
if (-not $vite) {
  Start-Process -FilePath 'npm.cmd' -ArgumentList 'run', 'dev' -WorkingDirectory $projectRoot -WindowStyle Hidden
}

Wait-For-Vite

$routes = @(
  @{ Route = '/'; File = 'dashboard-mobile.png' },
  @{ Route = '/log'; File = 'healthlog-mobile.png' },
  @{ Route = '/water'; File = 'water-mobile.png' },
  @{ Route = '/charts'; File = 'charts-mobile.png' },
  @{ Route = '/settings'; File = 'settings-mobile.png' }
)

foreach ($item in $routes) {
  Capture-Route -Route $item.Route -FileName $item.File
}

Write-Host "UI smoke screenshots saved to $screenshotDir"
