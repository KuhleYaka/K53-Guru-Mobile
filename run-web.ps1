# K53 Guru: preview the app in Chrome (phone-sized), using the local Firebase emulators.
$ErrorActionPreference = "Continue"
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
$root = $PSScriptRoot

# Start emulators if they are not already running.
$up = $false
try { Invoke-WebRequest -UseBasicParsing "http://localhost:8080" -TimeoutSec 2 | Out-Null; $up = $true } catch {}
if (-not $up) {
  Set-Location "$root\firebase"
  Start-Process powershell -ArgumentList "-NoExit", "-Command", "npx -y firebase-tools@13 emulators:start --project demo-k53 --only auth,firestore,storage"
  for ($i = 0; $i -lt 60; $i++) { try { Invoke-WebRequest -UseBasicParsing "http://localhost:8080" -TimeoutSec 2 | Out-Null; break } catch { Start-Sleep 3 } }
  $env:FIRESTORE_EMULATOR_HOST = "localhost:8080"; $env:GCLOUD_PROJECT = "demo-k53"
  node "$root\firebase\functions\lib\scripts\seed.js"
}

Set-Location "$root\app"
if (-not (Test-Path "web")) { flutter create . --org za.co.k53guru --project-name k53_guru --platforms web }
flutter pub get
$dev = if (flutter devices | Select-String 'chrome') { 'chrome' } else { 'edge' }
flutter run -d $dev --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_HOST=localhost
