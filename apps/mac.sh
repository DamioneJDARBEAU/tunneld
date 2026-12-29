#!/usr/bin/env bash
# Builds one installer that works on both Intel and Apple Silicon Macs.
# Usage: mac.sh <rebranded source> <version> <output folder>
set -euo pipefail
SRC=$(cd "$1" && pwd); V=$2; mkdir -p "$3"; OUT=$(cd "$3" && pwd)
LD="-s -w -X github.com/netbirdio/netbird/version.version=$V"
W=$(mktemp -d); APP="$W/root/Applications/tunnelD.app/Contents"
mkdir -p "$APP"/{MacOS,Resources} "$W/scripts"
cd "$SRC"
export MACOSX_DEPLOYMENT_TARGET=11.0
for a in amd64 arm64; do
  GOARCH=$a CGO_ENABLED=0 go build -trimpath -ldflags "$LD" -o "$W/tunneld-$a" ./client
  GOARCH=$a CGO_ENABLED=1 go build -trimpath -tags production -ldflags "$LD" -o "$W/tunneld-ui-$a" ./client/ui
done
for b in tunneld tunneld-ui; do
  lipo -create "$W/$b-amd64" "$W/$b-arm64" -output "$APP/MacOS/$b"
  if grep -aqE 'https?://[a-z.]*netbird\.io' "$APP/MacOS/$b"; then echo "old address inside $b"; exit 1; fi
done
cp client/ui/build/darwin/Info.plist "$APP/Info.plist"
cp client/ui/build/darwin/icons.icns "$APP/Resources/icons.icns"
cp LICENSE "$APP/Resources/LICENSE"
set_key() { /usr/libexec/PlistBuddy -c "Set :$1 $2" "$APP/Info.plist"; }
set_key CFBundleVersion "$V"; set_key CFBundleShortVersionString "$V"
set_key CFBundleGetInfoString "tunnelD $V"; set_key NSHumanReadableCopyright "Based on NetBird, NetBird GmbH"
set_key LSMinimumSystemVersion 11.0
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$APP/Info.plist"
plutil -lint "$APP/Info.plist"
# an unregistered signature: Macs still warn until there is an Apple Developer membership
codesign --force --sign - "$APP/MacOS/tunneld"
codesign --force --sign - "$W/root/Applications/tunnelD.app"
cp release_files/darwin_pkg/{preinstall,postinstall} "$W/scripts/"; chmod 755 "$W"/scripts/*
pkgbuild --root "$W/root" --scripts "$W/scripts" --identifier dev.dnetix.tunneld --version "$V" --install-location / "$OUT/tunneld_${V}_darwin_universal.pkg"
