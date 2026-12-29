#!/usr/bin/env bash
# Installs the APK on the running emulator, opens it and takes a picture.
set -euo pipefail
OUT=$1; N=$2; ID=dev.dnetix.tunneld
adb uninstall $ID >/dev/null 2>&1 || true
adb install "$OUT"/tunneld_*_android_emulator.apk
adb logcat -b crash -c || true
adb shell monkey -p $ID -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 20
adb exec-out screencap -p > "$OUT/android-$N.png"
adb logcat -d -b crash > "$OUT/crash-$N.txt"
if grep -q "$ID" "$OUT/crash-$N.txt"; then head -40 "$OUT/crash-$N.txt"; echo "FAIL the app crashed on Android $N"; exit 1; fi
adb shell pidof $ID >/dev/null || { echo "FAIL the app is not running on Android $N"; exit 1; }
echo "PASS opens on Android $N"
