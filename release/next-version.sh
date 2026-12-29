#!/usr/bin/env bash
# Prints the upstream version to build, or nothing when there is no work.
# A release must be public for SOAK_HOURS first, so upstream mistakes surface
# before they reach customers.
# Usage: next-version.sh <last released version or 0.0.0> <releases.json>
set -euo pipefail
python3 - "$1" "$2" "${SOAK_HOURS:-48}" <<'P'
import json, re, sys
from datetime import datetime, timedelta, timezone
num = lambda v: tuple(map(int, v.lstrip("v").split(".")))
last, soak = num(sys.argv[1]), timedelta(hours=float(sys.argv[3]))
now = datetime.now(timezone.utc)
ready = [
    num(r["tag_name"]) for r in json.load(open(sys.argv[2]))
    if re.fullmatch(r"v\d+\.\d+\.\d+", r["tag_name"]) and not r["draft"] and not r["prerelease"]
    and now - datetime.fromisoformat(r["published_at"].replace("Z", "+00:00")) >= soak
]
new = [v for v in ready if v > last]
if new:
    print(".".join(map(str, max(new))))
P
