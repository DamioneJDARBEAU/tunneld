#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."; T=$(mktemp); trap 'rm -f "$T"' EXIT
ago() { date -u -d "$1 hours ago" +%FT%TZ; }
r() { printf '{"tag_name":"%s","draft":%s,"prerelease":%s,"published_at":"%s"}' "$1" "${3:-false}" "${4:-false}" "$(ago "$2")"; }
is() { got=$(release/next-version.sh "$2" "$T"); [ "$got" = "$3" ] && echo "PASS $1" || { echo "FAIL $1: got '$got' want '$3'"; exit 1; }; }
echo "[$(r v0.86.1 100),$(r v0.9.9 900)]" > "$T"
is "picks a newer release" 0.86.0 0.86.1
is "nothing to do when current" 0.86.1 ""
is "never goes backwards" 0.87.0 ""
echo "[$(r v0.87.0 5),$(r v0.86.2 60)]" > "$T"
is "waits for the two day soak" 0.86.1 0.86.2
echo "[$(r v0.88.0-rc.1 99),$(r v0.88.0 99 true),$(r v0.89.0 99 false true)]" > "$T"
is "ignores drafts and test versions" 0.86.1 ""
