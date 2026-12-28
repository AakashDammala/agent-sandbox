#!/bin/bash
# Smoke test for asb: makes throwaway sandboxes (named asbtest-PID-*), checks the isolation and
# the main features from the host, and deletes them again. Needs no agents and no logins; the
# first run builds the image (a few minutes). Your own sandboxes are not touched.
#   tests/smoke.sh            run it (exit code = number of failed checks)
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
ASB="$here/../asb"
N="asbtest-$$"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/asb-smoke.XXXXXX")
STATE=~/.local/share/agent-sandbox
fails=0
made=()

ok()   { printf '  ✅ %s\n' "$1"; }
fail() { printf '  ❌ %s\n' "$1"; fails=$((fails + 1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else fail "$what"; fi; }
refused() {   # refused WHAT NAME ARGS...: asb new must fail and leave nothing behind
    local what=$1 name=$2; shift 2
    if "$ASB" new "$name" "$@" >/dev/null 2>&1; then fail "$what (was allowed)"; made+=("$name")
    elif [ -e "$STATE/$name" ]; then fail "$what (left $STATE/$name)"
    else ok "$what"; fi
}
in_sb() { "$ASB" shell "$N" bash -c "$1"; }
cleanup() {
    for n in "${made[@]}"; do "$ASB" rm "$n" --purge --yes >/dev/null 2>&1; done
    rm -rf "$TMP"
}
trap cleanup EXIT

port=$(/usr/bin/python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
mkdir -p "$TMP/project" "$TMP/ref"
echo "reference" > "$TMP/ref/file.txt"

echo "Making sandbox $N (the first run builds the image)..."
if ! "$ASB" new "$N" --path "$TMP/project" --readonly "$TMP/ref" --port "$port:8000"; then
    echo "❌ asb new failed; stopping"; exit 1
fi
made+=("$N")

echo "Config"
check "config.json lists every agent, none ticked" \
    /usr/bin/python3 -I -c 'import json,sys; t=json.load(open(sys.argv[1]))["tools"]; sys.exit(not t or any(t.values()))' "$STATE/$N/config.json"

echo "Isolation"
check "the agent has your uid (files stay yours)" test "$(in_sb 'id -u')" = "$(id -u)"
check "no sudo" in_sb '! command -v sudo'
check "no capabilities" in_sb 'grep -q "^CapEff:[[:space:]]*0*$" /proc/self/status'
check "your home isn't visible" in_sb "[ ! -e '$HOME' ] && [ \"\$(ls /home)\" = agent ]"
check "the project is writable at /workspace" in_sb 'echo hi > /workspace/hello.txt'
check "  ... and the file is on the host, owned by you" test -O "$TMP/project/hello.txt"
check "read-only folder readable at ~/readonly" in_sb 'grep -q reference ~/readonly/file.txt'
check "read-only folder not writable" in_sb '! touch ~/readonly/x 2>/dev/null'
check "no mount point left in the project" test ! -e "$TMP/project/readonly"

echo "Ports"
"$ASB" shell "$N" sh -c 'cd /workspace && nohup python3 -m http.server 8000 --bind 0.0.0.0 >/dev/null 2>&1 &' >/dev/null 2>&1
got=
for _ in $(seq 20); do got=$(curl -s -m 2 "http://127.0.0.1:$port/hello.txt") && [ "$got" = hi ] && break; sleep 0.5; done
check "a server on 0.0.0.0:8000 opens at http://127.0.0.1:$port" test "$got" = hi
lan=$(hostname -I 2>/dev/null | awk '{print $1}')
if [ -n "$lan" ]; then
    check "  ... but not from the network ($lan)" test -z "$(curl -s -m 2 "http://$lan:$port/hello.txt")"
fi

echo "Refused folders and ports"
refused "your home folder" "$N-x1" --path "$HOME"
refused "a credentials folder (~/.ssh)" "$N-x2" --path "$HOME/.ssh"
refused "this repository" "$N-x3" --path "$here/.."
refused "a read-only folder inside the writable one" "$N-x4" --path "$TMP/project" --readonly "$TMP/project"
refused "a laptop port below 1024" "$N-x5" --path "$TMP/project" --port 80
refused "a laptop port another sandbox has" "$N-x6" --path "$TMP/ref" --readonly none --port "$port"

echo "Config changes"
/usr/bin/python3 -I -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["memory"]="4g"; json.dump(d, open(p,"w"), indent=2)' "$STATE/$N/config.json"
check "asb ls marks the changed sandbox" sh -c "'$ASB' ls | grep -q '^$N .*\*'"
"$ASB" rebuild "$N" >/dev/null 2>&1
check "asb rebuild applies it" sh -c "! '$ASB' ls | grep -q '^$N .*\*'"

echo "Removing"
"$ASB" rm "$N" --purge --yes >/dev/null 2>&1
made=()
check "its state is gone" test ! -e "$STATE/$N"
check "the project folder is kept" test -f "$TMP/project/hello.txt"

echo
if [ "$fails" -eq 0 ]; then echo "All checks passed."; else echo "$fails check(s) failed."; fi
exit "$fails"
