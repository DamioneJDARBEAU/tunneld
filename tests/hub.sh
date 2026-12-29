#!/usr/bin/env bash
# Runs the VPS hub manager against real containers and a real Caddy.
# Needs local images: local/server:0.86.1 and :0.86.2 (working), :0.87.0 (broken), local/dash:1
# Usage: hub.sh <tunneld program>   (caddy must be on PATH)
set -euo pipefail
CLIENT=$(realpath "$1"); HUB="$(cd "$(dirname "$0")/.." && pwd)/server/tunneld-hub"
W=$(mktemp -d); PIDS=()
export TUNNELD_ROOT=$W/opt TUNNELD_BACKUPS=$W/backups CADDYFILE=$W/caddy/Caddyfile XDG_DATA_HOME=$W/xdg
export SERVER_IMAGE=local/server DASHBOARD_IMAGE=local/dash:1 SKIP_DNS=1 SKIP_TIMER=1 SKIP_DOWNLOADS=1 HEALTH_TRIES=20
export CADDY_RELOAD="caddy reload --adapter caddyfile --config $CADDYFILE" NO_PROXY='*'
unset HTTPS_PROXY https_proxy no_proxy HTTP_PROXY http_proxy
B=tunneld.d-netix.dev
finish() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
  for n in hub nutmeg; do docker compose -p "tunneld-$n" down >/dev/null 2>&1 || true; done
  sed -i '/# tunneld-test$/d' /etc/hosts 2>/dev/null || true
}
trap finish EXIT
pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; exit 1; }
site() { curl -sS --cacert "$W/ca.pem" "https://$1$2"; }

mkdir -p "$W/caddy" "$W/old"; echo "existing site" > "$W/old/index.html"
printf '{\n\tlocal_certs\n\tskip_install_trust\n}\nold.example.test {\n\troot * %s\n\tfile_server\n}\n' "$W/old" > "$CADDYFILE"
chmod -R a+rX "$W"
for h in old.example.test get.$B hub.$B nutmeg.$B; do echo "127.0.0.1 $h # tunneld-test" >> /etc/hosts; done
caddy run --adapter caddyfile --config "$CADDYFILE" > "$W/caddy.log" 2>&1 & PIDS+=($!); sleep 3
cat /etc/ssl/certs/ca-certificates.crt "$W/xdg/caddy/pki/authorities/local/root.crt" > "$W/ca.pem"

"$HUB" setup >/dev/null; "$HUB" setup >/dev/null
[ "$(grep -c '^import' "$CADDYFILE")" = 1 ] && pass "setup can be run twice safely" || fail "setup can be run twice safely"
"$HUB" add hub >/dev/null; "$HUB" add nutmeg >/dev/null
site old.example.test / | grep -q existing && pass "existing website still works" || fail "existing website still works"
site hub.$B / | grep -q dashboard && pass "dashboard address answers over HTTPS" || fail "dashboard address answers over HTTPS"
"$HUB" list
"$HUB" add hub >/dev/null 2>&1 && fail "duplicate name accepted" || pass "duplicate name refused"
"$HUB" add '../x' >/dev/null 2>&1 && fail "unsafe name accepted" || pass "unsafe name refused"
[ "$(stat -c %a "$W/opt/hubs/hub/config.yaml")" = 600 ] && pass "secrets are readable by root only" || fail "secrets are readable by root only"
ss -Hltn | grep -E ':(8210|8211|8212|8213) ' | grep -qv 127.0.0.1 && fail "a hub port is open to the internet" || pass "hub web ports are private to the server"

# owner accounts and joining keys, through Caddy like a real user. NB_SETUP_PAT needs a server
# switch, so the test turns it on only for its own containers.
declare -A KEY
for n in hub nutmeg; do
  sed -i 's/NB_DISABLE_GEOLOCATION: "true"/&\n      NB_SETUP_PAT_ENABLED: "true"/' "$W/opt/hubs/$n/docker-compose.yml"
  docker compose --project-directory "$W/opt/hubs/$n" --env-file "$W/opt/hubs/$n/hub.env" -p "tunneld-$n" up -d >/dev/null 2>&1; sleep 4
  T=$(curl -sS --cacert "$W/ca.pem" -H 'Content-Type: application/json' -d '{"email":"o@example.com","name":"Owner","password":"Test-only-9x!","create_pat":true}' "https://$n.$B/api/setup" | sed -n 's/.*"personal_access_token":"\([^"]*\)".*/\1/p')
  KEY[$n]=$(curl -sS --cacert "$W/ca.pem" -H "Authorization: Token $T" -H 'Content-Type: application/json' -d '{"name":"t","type":"reusable","expires_in":86400,"auto_groups":[],"usage_limit":0}' "https://$n.$B/api/setup-keys" | sed -n 's/.*"key":"\([^"]*\)".*/\1/p')
  [ -n "${KEY[$n]}" ] || fail "no joining key from $n"
done
pass "each hub has its own owner and joining key"

join() { # device, hub, key
  mkdir -p "$W/$1"/{lib,etc}
  unshare -m bash -c "mkdir -p /var/lib/tunneld /etc/tunneld; mount --bind $W/$1/lib /var/lib/tunneld; mount --bind $W/$1/etc /etc/tunneld
    exec env SSL_CERT_FILE=$W/ca.pem NB_USE_NETSTACK_MODE=true '$CLIENT' service run --daemon-addr unix://$W/$1/s.sock --log-file $W/$1/log" >/dev/null 2>&1 & PIDS+=($!)
  sleep 4
  timeout 60 "$CLIENT" up --daemon-addr "unix://$W/$1/s.sock" --management-url "https://$2.$B" --setup-key "$3" --hostname "$1" > "$W/$1/up" 2>&1
}
join office-pc hub "${KEY[hub]}" && join laptop hub "${KEY[hub]}" && join bar-tv nutmeg "${KEY[nutmeg]}" || { cat "$W"/*/up; fail "a device could not join through Caddy"; }
pass "devices joined over HTTPS through Caddy"
seen() { "$CLIENT" status -d --daemon-addr "unix://$W/$1/s.sock"; }
for _ in $(seq 30); do seen office-pc | grep -q laptop && break; sleep 1; done
seen office-pc | grep -q laptop || fail "devices on one hub cannot see each other"
seen office-pc | grep -q bar-tv && fail "a customer device is visible from another hub" || pass "customers are invisible to each other"
join intruder nutmeg "${KEY[hub]}" && fail "a key from one hub worked on another" || pass "a key from one hub is refused by the other"

devices() { sqlite3 "$W/opt/hubs/$1/data/store.db" 'select count(*) from peers'; }
before=$(devices hub)
"$HUB" auto 0.86.2; grep -q VERSION=0.86.2 "$W/opt/hubs/hub/hub.env" && grep -q VERSION=0.86.1 "$W/opt/hubs/nutmeg/hub.env" && pass "your hub updates first, customers wait" || fail "your hub updates first, customers wait"
CUSTOMER_DELAY=0 "$HUB" auto 0.86.2 >/dev/null; grep -q VERSION=0.86.2 "$W/opt/hubs/nutmeg/hub.env" && pass "customers follow after the waiting time" || fail "customers follow after the waiting time"
HEALTH_TRIES=5 "$HUB" auto 0.87.0 && fail "a broken version was reported as good" || true
grep -q VERSION=0.86.2 "$W/opt/hubs/hub/hub.env" && HEALTH_TRIES=20 "$HUB" list | grep -E '^hub .*running' >/dev/null && pass "a broken update was undone by itself" || fail "a broken update was undone by itself"
[ "$(devices hub)" = "$before" ] && [ "$before" -ge 2 ] && pass "all $before devices kept through update and undo" || fail "all $before devices kept through update and undo"
"$HUB" auto 0.87.0 | grep -q "failed here before" && pass "the broken version is not tried again" || fail "the broken version is not tried again"
start=$SECONDS; for _ in $(seq 90); do seen office-pc | grep -q "Management: Connected" && break; sleep 2; done
seen office-pc | grep -q "Management: Connected" || { seen office-pc | head -20; tail -5 "$W/office-pc/log"; fail "device did not reconnect"; }
pass "devices reconnected on their own after $((SECONDS - start)) seconds"
"$HUB" remove nutmeg >/dev/null 2>&1 && fail "removed without confirmation" || pass "remove asks for confirmation"
"$HUB" remove nutmeg --yes >/dev/null; site old.example.test / | grep -q existing && site hub.$B / | grep -q dashboard && pass "removing one customer leaves the rest running" || fail "removing one customer leaves the rest running"
