#!/usr/bin/env bash
# Builds the Linux package and the Windows programs.
# Usage: desktop.sh <rebranded source> <version> <output folder>
set -euo pipefail
SRC=$(realpath "$1"); V=$2; mkdir -p "$3/windows"; OUT=$(realpath "$3")
IFS=. read -r MA MI PA <<< "$V"
LD="-s -w -X github.com/netbirdio/netbird/version.version=$V"
cd "$SRC"
icon() { goversioninfo -64 -icon client/ui/build/windows/icon.ico -manifest "$1" -product-name "$2" -description "$2" \
  -company tunnelD -copyright "Based on NetBird, NetBird GmbH" -ver-major "$MA" -ver-minor "$MI" -ver-patch "$PA" -ver-build 0 \
  -file-version "$V.0" -product-version "$V.0" -o "$3" .goversion.json; }
[ -f versioninfo.json ] && cp versioninfo.json .goversion.json || echo '{}' > .goversion.json
icon client/manifest.xml tunnelD client/resources_windows_amd64.syso
icon client/ui/build/windows/wails.exe.manifest "tunnelD" client/ui/resources_windows_amd64.syso

export GOOS=windows GOARCH=amd64
CGO_ENABLED=0 go build -trimpath -tags load_wgnt_from_rsrc -ldflags "$LD" -o "$OUT/windows/tunnelD.exe" ./client
CGO_ENABLED=1 CC=x86_64-w64-mingw32-gcc go build -trimpath -tags production -ldflags "$LD -H windowsgui" -o "$OUT/windows/tunnelD-ui.exe" ./client/ui
export GOOS=linux
P=$(mktemp -d); mkdir -p "$P"/{DEBIAN,usr/bin,usr/share/{applications,icons/hicolor/256x256/apps,polkit-1/actions,doc/tunneld}}
CGO_ENABLED=0 go build -trimpath -ldflags "$LD" -o "$P/usr/bin/tunneld" ./client
CGO_ENABLED=1 go build -trimpath -tags production -ldflags "$LD" -o "$P/usr/bin/tunneld-ui" ./client/ui
unset GOOS GOARCH

cp client/ui/assets/netbird.png "$P/usr/share/icons/hicolor/256x256/apps/tunneld-ui.png"
sed -e 's/^Name=.*/Name=tunnelD/' -e 's/^Categories=.*/Categories=Network;/' -e 's/^Keywords=.*/Keywords=vpn;network;/' \
  client/ui/build/linux/netbird-ui.desktop > "$P/usr/share/applications/tunneld-ui.desktop"
cp client/ui/build/linux/polkit/*.policy "$P/usr/share/polkit-1/actions/dev.dnetix.tunneld.settings.policy"
cp LICENSE "$P/usr/share/doc/tunneld/copyright"
cat > "$P/DEBIAN/control" <<C
Package: tunneld
Version: $V
Architecture: amd64
Maintainer: tunnelD <support@d-netix.dev>
Depends: libgtk-4-1, libwebkitgtk-6.0-4, ca-certificates
Section: net
Priority: optional
Homepage: https://tunneld.d-netix.dev
Description: Private, encrypted networks for the places you look after
 tunnelD joins your devices into one private network. Based on NetBird.
C
cp release_files/post_install.sh "$P/DEBIAN/postinst"; cp release_files/pre_remove.sh "$P/DEBIAN/prerm"
chmod 755 "$P"/DEBIAN/p* "$P"/usr/bin/*
for f in "$P"/usr/bin/* "$OUT"/windows/*; do
  if grep -aqE 'https?://[a-z.]*netbird\.io' "$f"; then echo "old address inside $f"; exit 1; fi
done
dpkg-deb --root-owner-group -b "$P" "$OUT/tunneld_${V}_linux_amd64.deb"
