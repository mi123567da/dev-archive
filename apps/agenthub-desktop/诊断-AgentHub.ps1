$ErrorActionPreference = 'Continue'
Set-Location -LiteralPath $PSScriptRoot
foreach ($name in @('node','npm','npx','hermes','codex')) {
  $found = Get-Command $name -ErrorAction SilentlyContinue
  Write-Host ($name + '：' + $(if ($found) { '可用' } else { '不存在' }))
}
$envFile = Join-Path $env:USERPROFILE '.hermes\.env'
$configFile = Join-Path $env:USERPROFILE '.hermes\config.yaml'
if (Test-Path -LiteralPath $envFile) {
  foreach ($key in @('API_SERVER_ENABLED','API_SERVER_KEY','DEEPSEEK_API_KEY')) {
    $exists = Select-String -LiteralPath $envFile -Pattern ('^' + $key + '=') -Quiet
    Write-Host ($key + '：' + $(if ($exists) { '存在' } else { '不存在' }))
  }
}
$playwright = (Test-Path -LiteralPath $configFile) -and (Select-String -LiteralPath $configFile -Pattern '^\s*playwright:' -Quiet)
Write-Host ('Playwright MCP 配置：' + $(if ($playwright) { '存在' } else { '不存在' }))
try { $health = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8642/health' -TimeoutSec 3; Write-Host ('Hermes health：HTTP ' + $health.StatusCode) } catch { Write-Host 'Hermes health：不可用' }
npx.cmd -y @playwright/mcp@latest --help *> $null
Write-Host ('Playwright MCP CLI：' + $(if ($LASTEXITCODE -eq 0) { '可用' } else { '失败' }))
codex app-server --help *> $null
Write-Host ('Codex App Server：' + $(if ($LASTEXITCODE -eq 0) { '可启动' } else { '失败' }))
npm run build
Write-Host ('AgentHub build：' + $(if ($LASTEXITCODE -eq 0) { '通过' } else { '失败' }))
exit $LASTEXITCODE
