param(
  [switch]$SkipCapacitorDoctor
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'load-dev-env.ps1')

function Invoke-Check {
  param(
    [string]$Name,
    [scriptblock]$Command
  )

  Write-Host "== $Name =="
  & $Command
  if ($LASTEXITCODE -ne $null -and $LASTEXITCODE -ne 0) {
    throw "$Name failed with exit code $LASTEXITCODE"
  }
  Write-Host ''
}

function Require-Path {
  param(
    [string]$Name,
    [string]$Path
  )

  if (-not $Path -or -not (Test-Path $Path)) {
    throw "$Name is missing: $Path"
  }

  Write-Host "$Name=$Path"
}

Write-Host 'Student Dashboard development environment'
Write-Host "Project=$((Resolve-Path (Join-Path $PSScriptRoot '..')).Path)"
Write-Host ''

Require-Path 'JAVA_HOME' $env:JAVA_HOME
Require-Path 'ANDROID_HOME' $env:ANDROID_HOME
Require-Path 'CAPACITOR_ANDROID_STUDIO_PATH' $env:CAPACITOR_ANDROID_STUDIO_PATH
Write-Host ''

Invoke-Check 'node' { node --version }
Invoke-Check 'npm' { npm --version }
Invoke-Check 'git' { git --version }
Invoke-Check 'java' { java -version }
Invoke-Check 'javac' { javac -version }

$javacVersion = (& javac -version 2>&1 | Out-String).Trim()
if ($javacVersion -notmatch 'javac\s+(\d+)') {
  throw "Unable to parse javac version: $javacVersion"
}
if ([int]$Matches[1] -lt 21) {
  throw "JDK 21+ is required for this Android project. Current javac: $javacVersion"
}

Invoke-Check 'adb' { adb version }
Invoke-Check 'sdkmanager' { sdkmanager --version }

Write-Host '== Android SDK installed packages =='
$installed = sdkmanager --list_installed
$installed
foreach ($required in @('platform-tools', 'platforms;android-36', 'build-tools;36.0.0')) {
  if (-not ($installed | Select-String -SimpleMatch $required)) {
    throw "Missing Android SDK package: $required"
  }
}
Write-Host ''

if (-not $SkipCapacitorDoctor) {
  Invoke-Check 'Capacitor doctor' { npx cap doctor }
}

Write-Host 'Environment check passed.'
