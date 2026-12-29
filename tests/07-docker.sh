#!/bin/sh
# Step 7: Docker fails, is slow, or the container disappears. A stand-in before the real docker
# command does that. Whatever happens, fault must never say "restored" if it isn't.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/fault.inc"

real=$(command -v docker)
mkdir "$WORK/stub"
# stub <lines>: runs these lines before the real command.
stub() { printf '#!/bin/sh\nW="%s"\n%s\nexec "%s" "$@"\n' "$WORK" "$1" "$real" >"$WORK/stub/docker"; chmod +x "$WORK/stub/docker"; }
no_stub() { rm -f "$WORK"/stub/* "$WORK/down"; }
with() { (PATH=$WORK/stub:$PATH; export PATH; exec .agentize/bin/fault "$@") 2>&1; }
start() { PATH=$WORK/stub:$PATH .agentize/bin/fault "$@" >"$WORK/out" 2>&1 & FAULT=$!; }
running() { docker inspect --format '{{.State.Running}} {{.State.Paused}}' "$1"; }

section "Docker stops answering while a failure is in effect"
for kind in frozen killed unreachable; do
  stub 'if [ -e "$W/down" ]; then echo "Cannot connect to the Docker daemon" >&2; exit 1; fi'
  start $kind web --for 2; wait_for "in effect" || continue
  : >"$WORK/down"; ended "$kind" 1
  lacks "$kind: it doesn't say restored" "$(grep -x restored "$WORK/out")" restored
  has "$kind: it says why" "$(cat "$WORK/out")" "Cannot connect to the Docker daemon"
  exits "$kind: nor can restore do it" 2 with restore
  has "$kind: how to undo it is kept" "$(ls .git/agentize/faults)" web
  no_stub
  exits "$kind: later restore works" 0 fault restore
  same "$kind: web works" ok "$(from_host web)"
  port_is_right web
done

section "An interrupt while everything is restored"
stub 'case $1 in start) sleep 3 ;; esac'
start killed web --for 1; wait_for "in effect"; sleep 2; kill -TERM $FAULT; sleep 0.3; kill -TERM $FAULT
ended "it finishes first" 0
same "web works" ok "$(from_host web)"
port_is_right web
same "nothing is left to undo" "" "$(ls .git/agentize/faults)"
stub 'case $1 in unpause) sleep 1 ;; esac'
start killed worker --hold db --hold queue --hold rpc --when-log never --within 2 --for 1
wait_for "fault: \"never\" didn't appear in the log of worker within 2 seconds. Everything is being restored"; kill -TERM $FAULT; sleep 1; kill -TERM $FAULT
ended "also after the text didn't appear" 1
for name in db queue rpc worker; do same "$name runs" "true false" "$(running "$(container $name)")"; done
no_stub

section "The container disappears"
image=$(docker inspect --format '{{.Config.Image}}' "$(container web)")
extra=platform-tests-extra-$$
docker run -d --name "$extra" "$image" idle >/dev/null; printf 'extra\t%s\n' "$extra" >>$SERVICES
background frozen extra --for 2; wait_for "in effect"; docker rm -f "$extra" >/dev/null
ended "it isn't restored" 1
same "and it doesn't say so" "in effect" "$(grep -v '^fault: ' "$WORK/out")"
has "but what happened" "$(cat "$WORK/out")" "is gone, so it can't be restored"
same "nothing is left to undo" "" "$(ls .git/agentize/faults)"
docker run -d --rm --name "$extra" "$image" idle >/dev/null
exits "a container that Docker deletes when it stops" 2 fault killed extra --for 1
has "is refused" "$OUT" "Docker deletes the container of extra when it stops"
same "and untouched" "true false" "$(running "$extra")"
docker rm -f "$extra" >/dev/null

section "Slow or strange answers"
stub 'case $1 in pause) sleep 2 ;; esac'
start killed worker --hold db --when-log never --for 1; wait_for waiting
same "waiting comes after the freeze" "true true" "$(running "$(container db)")"
kill -TERM $FAULT; wait $FAULT 2>/dev/null
same "db runs again" "true false" "$(running "$(container db)")"
stub 'case $1 in info) exit 1 ;; esac'
docker exec "$(container worker)" true
exits "Docker doesn't tell its time" 2 with killed worker --hold db --when-log job --for 1
same "db runs" "true false" "$(running "$(container db)")"
same "and worker" "true false" "$(running "$(container worker)")"
# The ports appear a moment after the container is healthy.
stub 'if [ "$1" = port ]; then echo x >>"$W/ports"; n=$(wc -l <"$W/ports"); if [ "$n" -gt 1 ] && [ "$n" -lt 5 ]; then exit 0; fi; fi'
exits "ports that take a moment" 0 with killed web --for 1
[ "$(wc -l <"$WORK/ports")" -ge 5 ] && pass "are waited for" || fail "are waited for"
port_is_right web
# It never gets healthy. The clock runs faster here, so that this takes no minute.
stub 'case "$*" in *State.Health*) echo "true false starting"; exit 0 ;; esac'
printf '#!/bin/sh\nif [ "$*" = +%%s ]; then echo x >>"%s/clock"; echo $((1000 + 20 * $(wc -l <"%s/clock"))); else exec %s "$@"; fi\n' "$WORK" "$WORK" "$(command -v date)" >"$WORK/stub/date"; chmod +x "$WORK/stub/date"
exits "a container that doesn't become healthy" 1 with frozen web --for 1
has "is said" "$OUT" "web didn't become ready again within 60 seconds"
lacks "and not restored" "$OUT" "
restored"
exits "restore can't do it either" 1 with restore
no_stub
exits "until it works" 0 fault restore
printf 'pid %s\nkind frozen\ncontainer %s\n' "$$" "$(container web)" >.git/agentize/faults/web; docker pause "$(container web)" >/dev/null
exits "a process number that another program has now" 0 fault restore
same "web works" ok "$(from_host web)"
done_testing
