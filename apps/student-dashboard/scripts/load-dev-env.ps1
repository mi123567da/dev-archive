param()

$ErrorActionPreference = 'Stop'

function Add-PathEntry {
  param([string]$PathEntry)

  if (-not $PathEntry -or -not (Test-Path $PathEntry)) {
    return
  }

  $parts = @()
  if ($env:Path) {
    $parts = $env:Path -split ';' | Where-Object { $_ }
  }

  $normalized = $PathEntry.TrimEnd('\')
  if (-not ($parts | Where-Object { $_.TrimEnd('\') -ieq $normalized })) {
    $env:Path = (($PathEntry, $env:Path) -join ';')
  }
}

function First-ExistingPath {
  param([string[]]$Candidates)

  foreach ($candidate in $Candidates) {
    if ($candidate -and (Test-Path $candidate)) {
      return $candidate
    }
  }

  return $null
}

$projectRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$localProperties = Join-Path $projectRoot 'android\local.properties'
$sdkFromLocalProperties = $null

if (Test-Path $localProperties) {
  $line = Get-Content -LiteralPath $localProperties | Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
  if ($line) {
    $sdkFromLocalProperties = ($line -replace '^sdk\.dir=', '').Replace('/', '\')
  }
}

$javaHome = First-ExistingPath @(
  "$env:ProgramFiles\Eclipse Adoptium\jdk-21.0.11.10-hotspot",
  [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User'),
  [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine'),
  "$env:ProgramFiles\Android\Android Studio\jbr"
)

$androidHome = First-ExistingPath @(
  [Environment]::GetEnvironmentVariable('ANDROID_HOME', 'User'),
  [Environment]::GetEnvironmentVariable('ANDROID_SDK_ROOT', 'User'),
  [Environment]::GetEnvironmentVariable('ANDROID_HOME', 'Machine'),
  [Environment]::GetEnvironmentVariable('ANDROID_SDK_ROOT', 'Machine'),
  $sdkFromLocalProperties,
  (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
)

$studioPath = First-ExistingPath @(
  [Environment]::GetEnvironmentVariable('CAPACITOR_ANDROID_STUDIO_PATH', 'User'),
  [Environment]::GetEnvironmentVariable('CAPACITOR_ANDROID_STUDIO_PATH', 'Machine'),
  "$env:ProgramFiles\Android\Android Studio\bin\studio64.exe"
)

if ($javaHome) {
  $env:JAVA_HOME = $javaHome
  Add-PathEntry (Join-Path $javaHome 'bin')
}

if ($androidHome) {
  $env:ANDROID_HOME = $androidHome
  $env:ANDROID_SDK_ROOT = $androidHome
  Add-PathEntry (Join-Path $androidHome 'platform-tools')
  Add-PathEntry (Join-Path $androidHome 'cmdline-tools\latest\bin')
  Add-PathEntry (Join-Path $androidHome 'emulator')
}

if ($studioPath) {
  $env:CAPACITOR_ANDROID_STUDIO_PATH = $studioPath
  Add-PathEntry (Split-Path $studioPath -Parent)
}

Add-PathEntry './local/gradle/bin'
