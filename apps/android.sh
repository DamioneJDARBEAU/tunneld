#!/usr/bin/env bash
# Builds and signs the Android app.
# Usage: android.sh <rebranded Android source> <version> <output folder>
set -euo pipefail
SRC=$(realpath "$1"); V=$2; mkdir -p "$3"; OUT=$(realpath "$3")
IFS=. read -r MA MI PA <<< "$V"
cd "$SRC"
NDK=$(sed -n 's/^readonly NDK_VERSION=//p' build-android-lib.sh)
{ yes 2>/dev/null || true; } | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --install "ndk;$NDK" > /dev/null
GOBIN_DIR="$(go env GOPATH)/bin"; export PATH="$PATH:$GOBIN_DIR"
bash build-android-lib.sh "$V"
D=$(mktemp -d); K=$D/android-key.p12
if [ -n "${SIGNING_KEYS:-}" ]; then
  base64 -d <<< "$SIGNING_KEYS" | tar -xz -C "$D" android-key.p12 android-password
  KEYSTORE_PASSWORD=$(cat "$D/android-password")
else
  echo "::notice::No Android key yet. This preview must be uninstalled before the final app."
  KEYSTORE_PASSWORD=$(openssl rand -hex 16)
  keytool -genkeypair -keystore "$K" -storepass "$KEYSTORE_PASSWORD" -keypass "$KEYSTORE_PASSWORD" -alias tunneld -keyalg RSA -keysize 3072 -validity 30 -dname "CN=tunnelD preview" 2>/dev/null
fi
export NETBIRD_APPLICATION_ID=dev.dnetix.tunneld NETBIRD_UPLOAD_STORE_FILE=$K NETBIRD_UPLOAD_KEY_ALIAS=tunneld
export NETBIRD_UPLOAD_STORE_PASSWORD=$KEYSTORE_PASSWORD NETBIRD_UPLOAD_KEY_PASSWORD=$KEYSTORE_PASSWORD
# one small APK per processor type instead of one very large file
cat >> app/build.gradle.kts <<'G'

android {
    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "armeabi-v7a", "x86_64")
            isUniversalApk = false
        }
    }
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}
G
./gradlew --no-daemon -q assembleRelease -PversionName="$V" -PversionCode=$((MA * 10000 + MI * 100 + PA))
T=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 | sort -V | tail -1)
for pair in arm64-v8a:phone armeabi-v7a:older-phone-or-tv x86_64:emulator; do
  APK="$OUT/tunneld_${V}_android_${pair#*:}.apk"
  cp "app/build/outputs/apk/release/app-${pair%:*}-release.apk" "$APK"
  "$T/apksigner" verify "$APK"
  "$T/aapt" dump badging "$APK" | grep -E "^(package|sdkVersion|targetSdk|application-label:|native-code)" | tee -a "$OUT/apk.txt"
  if unzip -p "$APK" 'classes*.dex' 'lib/*' | grep -aqE 'https?://[a-z.]*netbird\.io'; then echo "old address inside $APK"; exit 1; fi
  ls -la "$APK"
done
