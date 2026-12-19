$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Set-Location $PSScriptRoot
$A=if($env:DUEL_PROJECT){$env:DUEL_PROJECT}else{$PSScriptRoot}
$B="$A/build"
$BT="$env:ANDROID_HOME/build-tools/36.0.0"
$OUT="$PSScriptRoot/DigitDuel-2.1.apk"
node pack.cjs
python icon.py
& "$BT/aapt2.exe" compile --dir res -o icons.zip
$manifest = [xml]::new()
$manifest.PreserveWhitespace = $true
$manifest.LoadXml((Get-Content -LiteralPath "$A/AndroidManifest.xml" -Raw -Encoding UTF8))
$androidNs = 'http://schemas.android.com/apk/res/android'
$root = $manifest.DocumentElement
if ($root.GetAttribute('versionCode', $androidNs) -eq '1') { [void]$root.SetAttribute('versionCode', $androidNs, '3') }
if ($root.GetAttribute('versionName', $androidNs) -eq '1.0') { [void]$root.SetAttribute('versionName', $androidNs, '2.1') }
$app = $root.SelectSingleNode('application')
[void]$app.SetAttribute('icon', $androidNs, '@mipmap/duel')
[void]$app.SetAttribute('roundIcon', $androidNs, '@mipmap/duel')
$manifest.OuterXml | Set-Content -LiteralPath AndroidManifest.xml -Encoding UTF8 -NoNewline
& "$BT/aapt2.exe" link -o unsigned.apk --manifest AndroidManifest.xml -I "$env:ANDROID_HOME/platforms/android-36/android.jar" "$B/resources.zip" icons.zip -A assets
jar uf unsigned.apk -C "$B/dex" classes.dex
& "$BT/zipalign.exe" -f -p 4 unsigned.apk aligned.apk
if(-not $env:DUEL_SIGN -or -not $env:DUEL_KEYSTORE){throw 'Set DUEL_SIGN and DUEL_KEYSTORE before signing.'}
try{& "$BT/apksigner.bat" sign --ks "$env:DUEL_KEYSTORE" --ks-pass env:DUEL_SIGN --ks-key-alias digitduel --out $OUT aligned.apk}finally{Remove-Item Env:DUEL_SIGN}
& "$BT/apksigner.bat" verify --print-certs $OUT
& "$BT/zipalign.exe" -c 4 $OUT
