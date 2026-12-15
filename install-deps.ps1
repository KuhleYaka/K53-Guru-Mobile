# K53 Guru: installs everything needed to run the app on Windows, then runs it.
# Flutter (to C:\src\flutter), Node.js LTS, Java 17, Android SDK tools/licences.
$ErrorActionPreference = "Continue"
function Refresh-Path {
  $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}
function Add-UserPath($dir) {
  $p = [Environment]::GetEnvironmentVariable("Path", "User")
  if ($p -notlike "*$dir*") { [Environment]::SetEnvironmentVariable("Path", "$p;$dir", "User") }
  Refresh-Path
}
Refresh-Path

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
  Write-Host "winget not found. Install 'App Installer' from the Microsoft Store, then run this again." -ForegroundColor Red
  return
}
$wg = @("--accept-source-agreements", "--accept-package-agreements", "--silent", "-e")

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Write-Host "Installing Git..." -ForegroundColor Yellow
  winget install --id Git.Git @wg; Refresh-Path
}
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Write-Host "Installing Node.js LTS (approve the Windows prompt if it appears)..." -ForegroundColor Yellow
  winget install --id OpenJS.NodeJS.LTS @wg; Refresh-Path
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
  Write-Host "Installing Java 17 (approve the Windows prompt if it appears)..." -ForegroundColor Yellow
  winget install --id EclipseAdoptium.Temurin.17.JDK @wg; Refresh-Path
  $jdk = Get-ChildItem "C:\Program Files\Eclipse Adoptium" -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($jdk) { [Environment]::SetEnvironmentVariable("JAVA_HOME", $jdk.FullName, "User"); $env:JAVA_HOME = $jdk.FullName; Add-UserPath "$($jdk.FullName)\bin" }
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  if (-not (Test-Path "C:\src\flutter")) {
    Write-Host "Downloading Flutter (stable) to C:\src\flutter. This takes a few minutes..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Force "C:\src" | Out-Null
    git clone --depth 1 -b stable https://github.com/flutter/flutter.git C:\src\flutter
  }
  Add-UserPath "C:\src\flutter\bin"
  flutter config --no-analytics | Out-Null
  flutter precache --android
}

# Android SDK: use Android Studio's default location if it exists.
$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
if (Test-Path $sdk) {
  [Environment]::SetEnvironmentVariable("ANDROID_HOME", $sdk, "User"); $env:ANDROID_HOME = $sdk
  flutter config --android-sdk $sdk | Out-Null
  Write-Host "Accepting Android SDK licences..." -ForegroundColor Yellow
  ("y`n" * 20) | flutter doctor --android-licenses | Out-Null
} else {
  Write-Host "Android SDK not found. Installing Android Studio (it sets up the SDK and an emulator on first launch)..." -ForegroundColor Yellow
  winget install --id Google.AndroidStudio @wg
  Write-Host "Open Android Studio once, finish its setup wizard and create a phone in Device Manager. Then run run-demo.ps1." -ForegroundColor Red
  return
}

Write-Host "`nflutter doctor:" -ForegroundColor Cyan
flutter doctor
Write-Host "`nAll set. Starting the app..." -ForegroundColor Green
& "$PSScriptRoot\run-demo.ps1"
