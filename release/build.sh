#!/usr/bin/env bash
# Builds, tests and signs one tunnelD release. Any failed gate stops it, so the
# last good release stays live.
# Usage: build.sh <upstream version> <output folder>
# Needs: KEYS (folder with root-pub.pem, artifact-key.pem and the public key files)
set -euo pipefail
VERSION=${1#v}; OUT=$(mkdir -p "$2" && realpath "$2")
HERE=$(cd "$(dirname "$0")/.." && pwd); KEYS=$(realpath "$KEYS")
export SRC=${SRC:-$(mktemp -d)/src} KEYS
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "not a stable version: $VERSION"; exit 1; }

step() { printf '\n== %s\n' "$1"; }
step "source v$VERSION"
[ -d "$SRC" ] || git clone -q --depth 1 -b "v$VERSION" https://github.com/netbirdio/netbird "$SRC"
[ "$(git -C "$SRC" describe --tags --exact-match)" = "v$VERSION" ] || { echo "wrong source version"; exit 1; }

export CGO_ENABLED=1
step "server, unmodified upstream source"
(cd "$SRC" && go build -trimpath -ldflags "-s -w" -o "$OUT/tunneld-server" ./combined)

step "rebrand"
(cd "$HERE/rebrand" && export GOFLAGS= && go test ./... && go build -o "$OUT/.rebrand" .)
"$OUT/.rebrand" "$SRC" "$HERE/brand.json" "$KEYS/root-pub.pem"; rm "$OUT/.rebrand"

cd "$SRC"
step "original project tests on the rebranded code"
go test -count=1 -timeout 15m ./version ./client/internal/profilemanager ./client/status ./client/cmd ./client/internal/updater/... ./client/ssh/...

step "programs"
export CGO_ENABLED=0
REL="$OUT/releases/v$VERSION"; mkdir -p "$REL"
for t in linux/amd64 linux/arm64 linux/arm darwin/amd64 darwin/arm64 windows/amd64 windows/arm64; do
  os=${t%/*}; arch=${t#*/}; bin=tunneld; [ "$os" = windows ] && bin=tunneld.exe
  dir=$(mktemp -d)
  GOOS=$os GOARCH=$arch go build -trimpath -ldflags "-s -w -X github.com/netbirdio/netbird/version.version=$VERSION" -o "$dir/$bin" ./client
  if grep -aqE 'https?://[a-z.]*netbird\.io' "$dir/$bin"; then echo "old address inside $t"; exit 1; fi
  cp LICENSE "$dir/LICENSE"
  tar -C "$dir" --owner=0 --group=0 --sort=name --mtime=@0 -czf "$REL/tunneld_${VERSION}_${os}_${arch}.tar.gz" .
  [ "$t" = linux/amd64 ] && cp "$dir/$bin" "$OUT/tunneld"
done

if [ "$(id -u)" = 0 ] && [ -c /dev/net/tun ]; then
  step "two real devices, direct then relayed"
  "$HERE/tests/two-devices.sh" "$OUT/tunneld" "$OUT/tunneld-server"
  DIRECT=0 "$HERE/tests/two-devices.sh" "$OUT/tunneld" "$OUT/tunneld-server"
elif [ -n "${CI:-}" ]; then
  echo "the device test needs root and /dev/net/tun"; exit 1
fi

"$HERE/release/sign.sh" "$VERSION" "$OUT"
"$HERE/tests/tamper.sh" "$OUT" "$VERSION"
