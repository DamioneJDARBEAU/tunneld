#!/usr/bin/env bash
# Proves the apps refuse altered updates and updates signed by a stranger.
# Usage: tamper.sh <release folder> <version>   (SRC = rebranded source)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd); REL=$(realpath "$1"); V=$2
F=$(mktemp -d); T="$SRC/client/internal/updater/reposign/zz_tamper_test.go"
trap 'rm -rf "$F" "$T"' EXIT
(cd "$SRC" && CGO_ENABLED=0 go build -o "$F/signer" ./client/cmd/signer)
"$HERE/release/new-keys.sh" "$F/signer" "$F/stranger" >/dev/null
mkdir -p "$F/fake/releases"; cp -r "$REL/releases/v$V" "$F/fake/releases/"
KEYS="$F/stranger" "$HERE/release/sign.sh" "$V" "$F/fake" >/dev/null
cp "$HERE/tests/tamper_test.go" "$T"; cd "$SRC"
TD_RELEASE="$REL" TD_VERSION="$V" TD_FORGED="$F/fake" TD_FILE="tunneld_${V}_windows_amd64.tar.gz" \
  go test -count=1 -run TestTampering -v ./client/internal/updater/reposign | grep -E '^(---|ok|FAIL|\s+\w+_test)'
echo "PASS genuine update accepted, altered and foreign-signed updates refused"
