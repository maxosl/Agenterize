# Shared by the tests of fault. Source it after lib.sh. It starts the sample's services.
R="$WORK/repo"
new_repo "$R" && add_platform "$R" && cd "$R" || exit 1
cp -R "$SOURCE/tests/samples/services/." .
git add -A && git commit -qm start
trap 'cd "$R" && .agentize/project/commands/run stop >/dev/null 2>&1; clean' EXIT
.agentize/project/commands/run || exit 1
SERVICES=.git/agentize/run/services

fault() { $SH .agentize/bin/fault "$@" 2>&1; }
container() { awk -v n="$1" '$1 == n { print $2 }' "$SERVICES"; }
address() { awk -v n="$1" '$1 == n { print $3 }' "$SERVICES"; }
# from_host <name>: what a client on this machine sees: ok, refused, timeout or the like.
from_host() { python3 "$SOURCE/tests/samples/client.py" "$1" "$(address "$1")"; }
# inside <name> <host>: the same from another container.
inside() { docker exec -i "$(container "$1")" python3 - "$2" "http://$2:8000" <"$SOURCE/tests/samples/client.py"; }
# wait_for <text>: waits until the fault in the background has printed it.
wait_for() { local i=0; until grep -q "^$1\$" "$WORK/out"; do sleep 0.1; i=$((i + 1)); [ $i -lt 300 ] || { fail "fault printed $1" "$(cat "$WORK/out")"; return 1; }; done; }
background() { fault "$@" >"$WORK/out" & FAULT=$!; }
ended() { local code=0; wait "$FAULT" || code=$?; same "$1: exit code" "$2" "$code"; }
port_is_right() { same "$1: run/services has the right port" "$(docker port "$(container "$1")" 8000 | sed -n '1s/.*://p')" "$(address "$1" | sed 's/.*://')"; }
