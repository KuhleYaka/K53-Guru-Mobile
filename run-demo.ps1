# K53 Guru: run the app locally on an Android emulator against local Firebase emulators.
# No Firebase account needed. In VS Code: open this file, then Terminal > Run Active File.
$ErrorActionPreference = "Continue"
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
$root = $PSScriptRoot
function Need($cmd, $hint) {
  if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { Write-Host "Missing: $cmd. $hint Run install-deps.ps1 first." -ForegroundColor Red; exit 1 }
}
Need flutter "Install Flutter: https://docs.flutter.dev/get-started/install/windows"
Need node "Install Node.js LTS: https://nodejs.org"
Need java "Install a JDK 17+ (needed by the Firebase emulators)"

Set-Location "$root\app"
if (-not (Test-Path "android")) {
  Write-Host "Creating Android project files..." -ForegroundColor Yellow
  flutter create . --org za.co.k53guru --project-name k53_guru --platforms android,ios
  $gradle = Get-ChildItem "android\app\build.gradle*" | Select-Object -First 1
  (Get-Content $gradle.FullName) -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23' -replace 'minSdkVersion flutter\.minSdkVersion', 'minSdkVersion 23' | Set-Content $gradle.FullName
  $manifest = "android\app\src\main\AndroidManifest.xml"
  $xml = Get-Content $manifest -Raw
  $xml = $xml -replace '<application', "<uses-permission android:name=`"android.permission.INTERNET`"/>`n    <uses-permission android:name=`"android.permission.ACCESS_COARSE_LOCATION`"/>`n    <application"
  $xml = $xml -replace '(<application[^>]*>)', "`$1`n        <meta-data android:name=`"com.google.android.gms.ads.APPLICATION_ID`" android:value=`"ca-app-pub-3940256099942544~3347511713`"/>"
  $xml = $xml -replace '<application', '<application android:usesCleartextTraffic="true"'
  Set-Content $manifest $xml
}
flutter pub get

Write-Host "Starting Firebase emulators in a new window..." -ForegroundColor Yellow
Set-Location "$root\firebase\functions"
if (-not (Test-Path "node_modules")) { npm install --no-audit --no-fund }
npm run build
Set-Location "$root\firebase"
Start-Process powershell -ArgumentList "-NoExit", "-Command", "npx -y firebase-tools@13 emulators:start --project demo-k53 --only auth,firestore,storage"
Write-Host "Waiting for emulators..." -ForegroundColor Yellow
for ($i = 0; $i -lt 60; $i++) {
  try { Invoke-WebRequest -UseBasicParsing "http://localhost:8080" -TimeoutSec 2 | Out-Null; break } catch { Start-Sleep 3 }
}
$env:FIRESTORE_EMULATOR_HOST = "localhost:8080"
$env:GCLOUD_PROJECT = "demo-k53"
node "$root\firebase\functions\lib\scripts\seed.js"

Set-Location "$root\app"
$devices = flutter devices --machine | ConvertFrom-Json
if (-not ($devices | Where-Object { $_.targetPlatform -like "android*" })) {
  Write-Host "Starting an Android emulator..." -ForegroundColor Yellow
  $line = flutter emulators | Select-String ([char]0x2022) | Select-Object -First 1
  $emuId = if ($line) { ($line.ToString() -split [char]0x2022)[0].Trim() } else { $null }
  if ($emuId) { flutter emulators --launch $emuId; Start-Sleep 40 } else { Write-Host "No Android emulator found. Create one in Android Studio > Device Manager, or plug in a phone." -ForegroundColor Red }
}
Write-Host "Running K53 Guru..." -ForegroundColor Green
flutter run --dart-define=USE_EMULATORS=true
