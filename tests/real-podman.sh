#!/usr/bin/env bash
#
# podman-ip-inspector against a real Podman. The other tests use a fake podman,
# so they cannot notice that a new Podman release changed its output.
#
#   tests/real-podman.sh          (IMAGE=... to use another busybox image)
#
# Creates its own containers, network and pod, named rp<pid>-*, and removes them again.
# shellcheck disable=SC2046  # word splitting of container IDs is wanted

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="${IMAGE:-quay.io/libpod/busybox:latest}"
PODMAN_MAJOR="$(podman version --format '{{.Client.Version}}' | cut -d. -f1)"
P="rp$$"        # prefix of everything created here
FAIL=0

cleanup() {
    podman rm -f -t 0 $(podman ps -aq --filter "name=^$P-") >/dev/null 2>&1
    podman pod rm -f -t 0 "$P-pod" >/dev/null 2>&1
    podman network rm -f "$P-net" >/dev/null 2>&1
}
trap cleanup EXIT

# check DESCRIPTION COMMAND... - run COMMAND and report whether it succeeded.
check() {
    local desc="$1"; shift
    if "$@"; then echo "  ok   $desc"; else echo "  FAIL $desc"; FAIL=1; fi
}
has() { grep -qE -- "$1" <<< "$OUT"; }          # regex in the tool's output
setup() { "$@" >/dev/null || { echo "setup failed: $*"; exit 1; }; }

run() { OUT="$("$HERE/../podman-ip-inspector" --no-color "$@" 2>&1)"; RC=$?; }
ip_of() { podman container inspect --format "{{(index .NetworkSettings.Networks \"$P-net\").IPAddress}}" "$1"; }

setup podman network create "$P-net"
setup podman run -d --name "$P-solo" --network "$P-net" "$IMAGE" sleep 600
setup podman pod create --name "$P-pod" --network "$P-net"
setup podman run -d --pod "$P-pod" --name "$P-member" "$IMAGE" sleep 600
echo "Podman $PODMAN_MAJOR, uid $(id -u)"

run -n "$P-net"
check "table: exit 0 (a pod member is not reported as missing)" [ "$RC" -eq 0 ]
check "table: container with the address podman reports" has "$P-solo \\($(ip_of "$P-solo" | sed 's/\./\\./g')\\)"
check "table: the pod is listed" has "infra \\([0-9.]+\\)"
run -n "$P-net" -m -u -a
check "tree, usage and all columns: exit 0" [ "$RC" -eq 0 ]
check "usage counts both addresses" has "$P-net: .*Used: 2/"
run -c "$P-solo"
check "container filter: exit 0" [ "$RC" -eq 0 ]
setup podman stop -t 0 "$P-solo"
run -c "$P-solo"
check "stopped container: exit 2" [ "$RC" -eq 2 ]
check "stopped container: says why" has "state: exited"

if [[ "$FAIL" -ne 0 ]]; then echo "--- last output"; echo "$OUT"; fi
exit "$FAIL"
