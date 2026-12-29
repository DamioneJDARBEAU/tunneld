#!/usr/bin/env bash
# Creates the update signing keys. Run once, on your own computer or VPS.
# Usage: new-keys.sh <signer program> <empty folder>
set -euo pipefail
SIGNER=$(realpath "$1"); OUT=$2
mkdir -p "$OUT"; chmod 700 "$OUT"
[ -z "$(ls -A "$OUT")" ] || { echo "$OUT is not empty, nothing was changed"; exit 1; }
cd "$OUT"
"$SIGNER" create-root-key --priv-key-file root-key.pem --pub-key-file root-pub.pem --expiration 87600h
"$SIGNER" create-artifact-key --root-private-key-file root-key.pem --artifact-priv-key-file artifact-key.pem --artifact-pub-key-file artifact-key-pub.pem --expiration 8760h
"$SIGNER" create-revocation-list --revocation-list-file revocation-list.json --private-root-key root-key.pem --expiration 8760h
echo
echo "Keep root-key.pem OFFLINE (a USB stick in a safe place). It can replace every other key."
echo "artifact-key.pem goes into the release system as a secret and expires in one year."
