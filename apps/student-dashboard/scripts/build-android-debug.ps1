param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'load-dev-env.ps1')

$projectRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$androidRoot = Join-Path $projectRoot 'android'
$apkPath = Join-Path $androidRoot 'app\build\outputs\apk\debug\app-debug.apk'

Write-Host 'Using development environment:'
Write-Host "JAVA_HOME=$env:JAVA_HOME"
Write-Host "ANDROID_HOME=$env:ANDROID_HOME"
Write-Host "CAPACITOR_ANDROID_STUDIO_PATH=$env:CAPACITOR_ANDROID_STUDIO_PATH"
Write-Host ''

Push-Location $projectRoot
try {
  npm run build
  npm run cap:sync
}
finally {
  Pop-Location
}

Push-Location $androidRoot
try {
  .\gradlew.bat assembleDebug
}
finally {
  Pop-Location
}

if (-not (Test-Path $apkPath)) {
  throw "APK was not generated: $apkPath"
}

Write-Host ''
Write-Host "Debug APK generated: $apkPath"
