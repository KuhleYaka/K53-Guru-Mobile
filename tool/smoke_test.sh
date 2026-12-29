#!/usr/bin/env bash
# Installs the APK on the emulator, opens it, and fails if it crashes or closes.
set -u
APK="$1"; PKG=za.co.k53guru.k53_guru
adb install -r "$APK"
adb logcat -c
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1
sleep 25
adb logcat -d > launch-log.txt
PID=$(adb shell pidof "$PKG" | tr -d '\r')
if grep -q "FATAL EXCEPTION" launch-log.txt || [ -z "$PID" ]; then
  echo "App crashed or closed on launch:"; grep -A40 "FATAL EXCEPTION" launch-log.txt | head -60
  grep -iE "flutter|E/AndroidRuntime" launch-log.txt | tail -40
  exit 1
fi
echo "App is running (pid $PID)."
grep -i "flutter" launch-log.txt | tail -20
