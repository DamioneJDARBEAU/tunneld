#!/usr/bin/env bash
# Signs every file in a release and lays it out for the download server.
# Usage: sign.sh <version> <output folder>   (KEYS and SRC as in build.sh)
set -euo pipefail
VERSION=$1; OUT=$2; REL="$OUT/releases/v$VERSION"; SIG="$OUT/signatures"
SIGNER="$OUT/.signer"
(cd "$SRC" && CGO_ENABLED=0 go build -o "$SIGNER" ./client/cmd/signer)
mkdir -p "$SIG/keys" "$SIG/tag/v$VERSION"
cp "$KEYS"/artifact-key-pub.pem "$KEYS"/artifact-key-pub.pem.sig "$KEYS"/revocation-list.json "$KEYS"/revocation-list.json.sig "$SIG/keys/"
"$SIGNER" verify-artifact-key --artifact-key-file "$KEYS/artifact-key-pub.pem" --root-key-file "$KEYS/root-pub.pem" \
  --signature-file "$KEYS/artifact-key-pub.pem.sig" --revocation-file "$KEYS/revocation-list.json"
for f in "$REL"/*; do
  "$SIGNER" sign-artifact --artifact-key-file "$KEYS/artifact-key.pem" --artifact-file "$f" >/dev/null
  mv "$f.sig" "$SIG/tag/v$VERSION/"
  "$SIGNER" verify-artifact --artifact-public-key-file "$KEYS/artifact-key-pub.pem" --artifact-file "$f" --signature-file "$SIG/tag/v$VERSION/$(basename "$f").sig" >/dev/null
done
(cd "$REL" && sha256sum -- * > "$OUT/checksums.txt")
rm "$SIGNER"
# written last: apps only learn about a release once every file above is in place
mkdir -p "$OUT/releases/latest"; printf '%s' "$VERSION" > "$OUT/releases/latest/version"
echo "signed $(ls "$REL" | wc -l) files for $VERSION"
