#!/bin/sh
# Step 7: an event-based service, and a job that is killed halfway.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/fault.inc"

get() { python3 -c 'import json, sys, urllib.request; print(json.load(urllib.request.urlopen(sys.argv[1], timeout=5))'"$2"')' "$(address "${1%%/*}")/${1#*/}"; }
push() { get "queue/push/$1" '["jobs"][0]["id"]' >/dev/null; }
effects() { get db/state '["effects"].count("'"$1"'")'; }
soon() { local i=0; until [ "$(effects "$1")" = 1 ] || [ $i -ge 150 ]; do sleep 0.1; i=$((i + 1)); done; same "$2" 1 "$(effects "$1")"; }
started() { docker logs "$(container worker)" 2>&1 | grep -c "job started $1\$"; }

push first; soon first "a job is done"
for kind in unreachable frozen killed; do
  section "$kind, worker"
  background $kind worker --for 3; wait_for "in effect" || continue
  push "$kind"; sleep 1
  same "a job isn't done meanwhile" 0 "$(effects "$kind")"
  ended "$kind" 0
  soon "$kind" "and is afterwards"
done

halfway() {
  section "A job that is killed halfway ($SH)"
  job=halfway$1
  background killed worker --hold db --when-log "job started" --for 1; wait_for waiting || return
  same "the database is frozen" timeout "$(from_host db)"
  push "$job"; wait_for "in effect" || return
  same "the database works again" ok "$(from_host db)"
  same "the worker is gone" false "$(docker inspect --format '{{.State.Running}}' "$(container worker)")"
  ended "killed" 0
  same "the lines" "waiting in effect restored" "$(paste -sd ' ' "$WORK/out")"
  soon "$job" "the job is done once"
  sleep 1
  same "it was started twice" 2 "$(started "$job")"
  same "nothing is left to undo" "" "$(ls .git/agentize/faults)"
}
i=0; for SH in ${TEST_SHELLS:-dash "bash --posix" "busybox sh"}; do command -v "${SH%% *}" >/dev/null || continue; i=$((i + 1)); halfway $i; done
SH=sh

section "The text doesn't appear"
exits "it gives up" 1 fault killed worker --hold db --when-log "no such text" --within 2 --for 1
has "and says why" "$OUT" "\"no such text\" didn't appear in the log of worker within 2 seconds"
same "the database works" ok "$(from_host db)"
push last; soon last "so does the worker"
background killed worker --hold db --when-log "job st[a]rted" --within 4 --for 1; wait_for waiting; push literal
ended "the text isn't a pattern" 1
soon literal "the job is done"
done_testing
