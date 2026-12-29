#!/usr/bin/env bash
# Installs the tunnelD server tools, then prepares this VPS.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
[ "$(id -u)" = 0 ] || { echo "  STOP  Run this as root: sudo bash install.sh"; exit 1; }
bash ./tunneld-hub check
install -d -m 755 /usr/local/lib/tunneld
install -m 755 tunneld-hub tunneld-keys new-keys.sh /usr/local/lib/tunneld/
ln -sfn /usr/local/lib/tunneld/tunneld-hub /usr/local/bin/tunneld-hub
ln -sfn /usr/local/lib/tunneld/tunneld-keys /usr/local/bin/tunneld-keys
tunneld-hub setup
