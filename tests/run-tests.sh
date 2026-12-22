#!/usr/bin/env bash
#
# Offline tests for podman-ip-inspector: a stub `podman` serves canned
# `network ls`, `network inspect` and `ps` output and simulates failures.
#
# Usage: tests/run-tests.sh [SCRIPT]

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd) || exit 1
SCRIPT=${1:-$ROOT/podman-ip-inspector}
WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT
export STUB="$WORK/stub"
mkdir -p "$WORK/bin" "$STUB"

passes=0 failures=0
pass() { passes=$((passes + 1)); }
fail() { failures=$((failures + 1)); printf 'FAIL: %s\n%s\n' "$1" "${2:-}" | sed '2,$s/^/    /'; }

# ── Stub podman ───────────────────────────────────────────────
# Files in $STUB: net.json, ps.txt, and optionally ps2.txt (served from the
# second `ps` call on), rc-<subcommand> (exit status), hang (sleep forever),
# exists-rc (`container exists` status). Every call is appended to calls.
cat >"$WORK/bin/podman" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STUB/calls"
[[ -e $STUB/hang ]] && exec sleep 60
if [[ -e $STUB/rc-$1-$2 ]]; then echo "Error: stub failure in $1 $2" >&2; exit "$(<"$STUB/rc-$1-$2")"; fi
case "$1 $2" in
    "network ls") jq -r '.[].name' "$STUB/ls.json" 2>/dev/null || jq -r '.[].name' "$STUB/net.json" ;;
    "network inspect") cat "$STUB/net.json" ;;
    "ps --no-trunc")
        if [[ -e $STUB/ps2.txt && $(grep -c '^ps ' "$STUB/calls") -gt 1 ]]; then cat "$STUB/ps2.txt"; else cat "$STUB/ps.txt"; fi ;;
    "container exists") exit "$(cat "$STUB/exists-rc" 2>/dev/null || echo 1)" ;;
    "container inspect") echo "exited bridge" ;;
    *) exit 125 ;;
esac
EOF
chmod +x "$WORK/bin/podman"

# Two networks: web (bridge, two containers), lan (macvlan without subnets).
reset() {
    rm -rf "$STUB"; mkdir -p "$STUB"
    cat >"$STUB/net.json" <<'EOF'
[{"name":"lan","driver":"macvlan","containers":{"id3":{"name":"cam","interfaces":{"eth0":{"mac_address":"aa:bb:cc:dd:ee:ff"}}}}},
 {"name":"web","driver":"bridge","dns_enabled":true,
  "subnets":[{"subnet":"10.89.0.0/24","gateway":"10.89.0.1"}],
  "containers":{
   "id1":{"name":"nginx","interfaces":{"eth0":{"subnets":[{"ipnet":"10.89.0.2/24"}],"mac_address":"aa:bb:cc:dd:ee:01"}}},
   "id2":{"name":"app","interfaces":{"eth1":{"subnets":[{"ipnet":"10.89.0.3/24"}]}}}}}]
EOF
    printf '%s\n' 'id1|nginx|web' 'id2|app|web' 'id3|cam|lan' 'id4|podmember|' >"$STUB/ps.txt"
}

# run ARGS... — sets OUT, ERR, RC.
run() {
    OUT=$(PATH="$WORK/bin:$PATH" timeout 40 "$SCRIPT" "$@" 2>"$WORK/err"); RC=$?
    ERR=$(<"$WORK/err")
}
rc() { if [[ $RC == "$1" ]]; then pass; else fail "$2: exit $RC, expected $1" "$OUT$ERR"; fi; }
has() { if grep -Eq -- "$2" <<<"$1"; then pass; else fail "$3: no match for: $2" "$1"; fi; }
hasnt() { if grep -Eq -- "$2" <<<"$1"; then fail "$3: unexpected: $2" "$1"; else pass; fi; }
empty() { if [[ -z $1 ]]; then pass; else fail "$2: expected no output" "$1"; fi; }

# ── Normal output ─────────────────────────────────────────────
reset; run
rc 0 "table"
has "$OUT" '^web +10\.89\.0\.0/24 +nginx \(10\.89\.0\.2\)$' "table row"
has "$OUT" '^lan +- +cam \(No IP\)$' "network without subnets keeps its columns"
has "$OUT" '^Displayed: 3 container entries \(from 2 total networks\)$' "count"
empty "$ERR" "no stderr on success"
run -a
has "$OUT" '^lan +macvlan +- +no +no +- +cam ' "all columns filled"
run -m -u
rc 0 "tree"
has "$OUT" '── nginx 10\.89\.0\.2$' "tree row"
has "$OUT" '^web: 10\.89\.0\.0/24 +Used: 2/253 +Free: 251$' "usage"
run --color
rc 0 "color"
has "$OUT" $'\033\\[33mweb' "color codes"
run -c nginx; rc 0 "container filter"
run -c nope; rc 2 "no match"; empty "$OUT" "no match prints nothing on stdout"
run -n nope; rc 2 "unknown network"

# ── Containers in motion ──────────────────────────────────────
reset; echo 'id9|plex|web' >>"$STUB/ps.txt"
run; rc 3 "running container missing from network data"
has "$ERR" 'plex on web' "missing container named"
has "$OUT" 'nginx' "the rest is still listed"
run -c plex; rc 3 "-c on a container mid-restart is incomplete, not 'no match'"
run -c nginx; rc 0 "a filter ignores unrelated missing containers"
run -n lan; rc 0 "a network filter ignores other networks"
reset; cp "$STUB/ps.txt" "$STUB/ps2.txt"; echo 'id9|plex|web' >>"$STUB/ps.txt"
run; rc 0 "a retry resolves a transient mismatch"

# ── Bad or failing podman ─────────────────────────────────────
reset; jq 'map(del(.containers))' "$STUB/net.json" >"$STUB/n" && mv "$STUB/n" "$STUB/net.json"
run; rc 1 "podman < 5 refused"; has "$ERR" 'podman 5\.0 or newer' "old podman explained"; empty "$OUT" "no false 'nothing attached'"
reset; jq '.' "$STUB/net.json" >"$STUB/ls.json"; jq '.[:1]' "$STUB/ls.json" >"$STUB/net.json"
run; rc 1 "fewer networks than requested"
reset; cp "$STUB/net.json" "$STUB/ls.json"; : >"$STUB/net.json"
run; rc 1 "empty inspect output"
reset; cp "$STUB/net.json" "$STUB/ls.json"; head -c 200 "$STUB/ls.json" >"$STUB/net.json"
run; rc 1 "truncated JSON"
reset; jq '.[1].containers.id1.interfaces.eth0.subnets[0].ipnet = 5' "$STUB/net.json" >"$STUB/n" && mv "$STUB/n" "$STUB/net.json"
run -m -u; rc 1 "unexpected value type is exit 1, not jq's own status"; empty "$OUT" "no half report"
for call in network-ls network-inspect ps---no-trunc; do
    reset; echo 125 >"$STUB/rc-$call"
    run; rc 1 "$call failure"; empty "$OUT" "$call failure prints no report"
    has "$ERR" 'Error: stub failure' "$call: podman's error is shown"
done
reset; echo 125 >"$STUB/exists-rc"
run -c nope; rc 1 "'container exists' error is not 'no match'"; hasnt "$ERR" 'no container named' "no false claim"
reset; : >"$STUB/hang"
PODMAN_IP_INSPECTOR_TIMEOUT=1 run; rc 1 "hung podman times out"; has "$ERR" 'did not answer within 1s' "timeout explained"
if [[ $(wc -l <"$STUB/calls") == 1 ]]; then pass; else fail "a timeout is not retried"; fi
reset; PODMAN_IP_INSPECTOR_TIMEOUT=0 run; rc 1 "timeout 0 rejected"

# ── Output streams ────────────────────────────────────────────
reset; echo 125 >"$STUB/rc-network-ls"
{ echo "earlier log line" >&2; PATH="$WORK/bin:$PATH" "$SCRIPT" >/dev/null; } 2>"$WORK/log"
has "$(<"$WORK/log")" '^earlier log line$' "a stderr log file is not truncated"
if [[ -w /dev/full ]]; then
    reset; PATH="$WORK/bin:$PATH" "$SCRIPT" >/dev/full 2>/dev/null; RC=$?
    rc 1 "failed stdout write"
fi
if command -v perl >/dev/null; then
    reset; printf '#!/bin/sh\nexit 9\n' >"$WORK/bin/perl"; chmod +x "$WORK/bin/perl"
    run --color; rc 0 "perl failure"; has "$OUT" 'nginx' "perl failure falls back to plain output"
    rm "$WORK/bin/perl"
fi

echo "$passes passed, $failures failed"
((failures == 0))
