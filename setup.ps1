# K53 Guru first-time setup (Windows). Run from VS Code: Terminal > Run Task > "K53 Guru: first-time setup".
$ErrorActionPreference = "Stop"
Set-Location "$PSScriptRoot\app"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Write-Host "Flutter is not installed or not on PATH. Install it: https://docs.flutter.dev/get-started/install/windows" -ForegroundColor Red
  exit 1
}

Write-Host "1/4 Generating Android and iOS folders..." -ForegroundColor Yellow
flutter create . --org za.co.k53guru --project-name k53_guru --platforms android,ios

Write-Host "2/4 Android settings (minSdk 23, AdMob test id, location)..." -ForegroundColor Yellow
$gradle = Get-ChildItem "android\app\build.gradle*" | Select-Object -First 1
(Get-Content $gradle.FullName) -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23' -replace 'minSdkVersion flutter\.minSdkVersion', 'minSdkVersion 23' | Set-Content $gradle.FullName
$manifest = "android\app\src\main\AndroidManifest.xml"
$xml = Get-Content $manifest -Raw
if ($xml -notmatch 'APPLICATION_ID') {
  $xml = $xml -replace '<application', "<uses-permission android:name=`"android.permission.INTERNET`"/>`n    <uses-permission android:name=`"android.permission.ACCESS_COARSE_LOCATION`"/>`n    <application"
  $xml = $xml -replace '(<application[^>]*>)', "`$1`n        <meta-data android:name=`"com.google.android.gms.ads.APPLICATION_ID`" android:value=`"ca-app-pub-3940256099942544~3347511713`"/>"
  Set-Content $manifest $xml
}

Write-Host "3/4 Getting packages..." -ForegroundColor Yellow
flutter pub get

Write-Host "4/4 Connecting Firebase (log in when the browser opens)..." -ForegroundColor Yellow
if (-not (Get-Command firebase -ErrorAction SilentlyContinue)) { npm install -g firebase-tools }
if (-not (Get-Command flutterfire -ErrorAction SilentlyContinue)) { dart pub global activate flutterfire_cli }
firebase login
flutterfire configure --platforms=android,ios

Write-Host "Done. Start an Android emulator or plug in a phone, then press F5." -ForegroundColor Green
