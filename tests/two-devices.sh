#!/usr/bin/env bash
# End to end check: one server, two devices on separate networks, real traffic.
# Usage: two-devices.sh <tunneld> <tunneld-server>
set -euo pipefail
CLIENT=$(realpath "$1"); SERVER=$(realpath "$2")
T=$(mktemp -d); PIDS=()
finish() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
  for n in a b hub; do ip netns del "td-$n" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && echo "logs: $T" || rm -rf "$T"
}
trap finish EXIT

# hub sits between two private networks and routes for both
for n in a b hub; do ip netns add "td-$n"; ip -n "td-$n" link set lo up; done
i=1
for n in a b; do
  ip link add "v$n" netns "td-$n" type veth peer name "h$n" netns td-hub
  ip -n "td-$n" addr add "10.9$i.0.2/24" dev "v$n"; ip -n "td-$n" link set "v$n" up
  ip -n td-hub addr add "10.9$i.0.1/24" dev "h$n"; ip -n td-hub link set "h$n" up
  ip -n "td-$n" route add default via "10.9$i.0.1"
  i=$((i + 1))
done
ip -n td-hub addr add 10.99.0.1/32 dev lo
ip netns exec td-hub sysctl -qw net.ipv4.ip_forward="${DIRECT:-1}"

cat > "$T/config.yaml" <<Y
server:
  listenAddress: ":8080"
  exposedAddress: "http://10.99.0.1:8080"
  healthcheckAddress: ":9000"
  metricsPort: 9091
  logFile: "console"
  authSecret: "$(openssl rand -hex 24)"
  dataDir: "$T/data"
  disableAnonymousMetrics: true
  disableGeoliteUpdate: true
  auth:
    issuer: "http://10.99.0.1:8080/oauth2"
  store:
    engine: "sqlite"
    encryptionKey: "$(openssl rand -base64 32)"
Y
mkdir -p "$T/data"
NB_DISABLE_GEOLOCATION=true NB_SETUP_PAT_ENABLED=true ip netns exec td-hub "$SERVER" --config "$T/config.yaml" > "$T/server.log" 2>&1 & PIDS+=($!)

api() { ip netns exec td-hub curl -sS --noproxy 10.99.0.1 -H 'Content-Type: application/json' "$@"; }
URL=http://10.99.0.1:8080
for _ in $(seq 60); do api -o /dev/null -w '%{http_code}' "$URL/api/instance" 2>/dev/null | grep -q 200 && break; sleep 1; done
TOKEN=$(api -d "{\"email\":\"test@example.com\",\"name\":\"Test\",\"password\":\"$(openssl rand -hex 12)Aa1!\",\"create_pat\":true}" "$URL/api/setup" | python3 -c 'import json,sys; print(json.load(sys.stdin)["personal_access_token"])')
KEY=$(api -H "Authorization: Token $TOKEN" -d "{\"name\":\"test\",\"type\":\"reusable\",\"expires_in\":86400,\"auto_groups\":[],\"usage_limit\":0}" "$URL/api/setup-keys" | python3 -c 'import json,sys; print(json.load(sys.stdin)["key"])')
echo "PASS server started and issued a joining key"

for n in a b; do
  mkdir -p "$T/$n"
  # each device gets private copies of its state, socket and DNS settings
  ip netns exec "td-$n" unshare -m bash -c "
    mkdir -p /var/lib/tunneld /etc/tunneld /var/run/tunneld $T/$n/{lib,etc,run}
    mount --bind $T/$n/lib /var/lib/tunneld; mount --bind $T/$n/etc /etc/tunneld
    cp /etc/resolv.conf $T/$n/resolv; mount --bind $T/$n/resolv /etc/resolv.conf
    exec env NO_PROXY='*' '$CLIENT' service run --daemon-addr unix://$T/$n/run/s.sock --log-file $T/$n/log" > "$T/$n/out" 2>&1 & PIDS+=($!)
done
sleep 4
cli() { local n=$1; shift; ip netns exec "td-$n" "$CLIENT" "$@" --daemon-addr "unix://$T/$n/run/s.sock"; }
for n in a b; do NO_PROXY='*' cli "$n" up --management-url "$URL" --setup-key "$KEY" --hostname "device-$n" > "$T/$n/up" 2>&1 || { cat "$T/$n/up"; tail -20 "$T/$n/log"; exit 1; }; done
echo "PASS both devices joined"

IPB=$(cli b status --ipv4)
for _ in $(seq 60); do ip netns exec td-a ping -c1 -W1 "$IPB" >/dev/null 2>&1 && break; sleep 1; done
ip netns exec td-a ping -c5 -i0.2 "$IPB" | tail -2
echo "PASS device-a reaches device-b privately at $IPB"
cli a status -d | grep -E 'Connection type|Direct|Status: Connected|Interface|Quantum' | sort -u
ip -n td-a -br link show td0 | awk '{print "network adapter:", $1}'

# nothing readable may cross the wire between them
if command -v tcpdump >/dev/null; then
  # control: the same marker must be visible inside the tunnel, or the check proves nothing
  ip netns exec td-a tcpdump -U -i td0 -w "$T/inside.pcap" 2>"$T/in.err" & IN=$!
  ip netns exec td-hub tcpdump -U -i any -w "$T/wire.pcap" udp or tcp port 8080 2>"$T/wire.err" & WIRE=$!
  for _ in $(seq 50); do grep -q listening "$T/in.err" && grep -q listening "$T/wire.err" && break; sleep 0.2; done
  ip netns exec td-a ping -c5 -i0.2 -p 54554e4e454c4453454352455454 "$IPB" >/dev/null; sleep 2
  kill -INT "$IN" "$WIRE"; wait "$IN" "$WIRE" 2>/dev/null || true
  grep -aq TUNNELDSECRET "$T/inside.pcap" || { echo "FAIL control marker not seen inside the tunnel"; exit 1; }
  if grep -aq TUNNELDSECRET "$T/wire.pcap"; then echo "FAIL readable traffic on the wire"; exit 1; fi
  echo "PASS marked traffic is unreadable on the wire ($(stat -c%s "$T/wire.pcap") bytes captured)"
fi
