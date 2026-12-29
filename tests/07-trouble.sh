#!/bin/sh
# Step 7: interrupts, crashes and wrong calls.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/fault.inc"

for kind in unreachable frozen killed; do
  section "An interrupt while $kind"
  # As its own process, so that the signal reaches fault itself.
  .agentize/bin/fault $kind web --for 60 >"$WORK/out" 2>&1 & FAULT=$!
  wait_for "in effect" || continue
  start=$(date +%s); kill -TERM $FAULT; ended "it stops" 143
  [ $(($(date +%s) - start)) -lt 20 ] && pass "at once" || fail "at once"
  port_is_right web
  same "web works" ok "$(from_host web)"
  .agentize/bin/fault $kind web --for 60 >"$WORK/out" 2>&1 & FAULT=$!
  wait_for "in effect" || continue
  has "while it runs, restore leaves it alone" "$(fault restore)" "is still running, and will restore it"
  kill -KILL $FAULT; wait $FAULT 2>/dev/null
  lacks "after a crash web stays broken" "$(from_host web)" ok
  has "doctor says so" "$(.agentize/bin/doctor)" "still in effect on web. Restore it with: .agentize/bin/fault restore"
  exits "restore" 0 fault restore
  has "says what it did" "$OUT" "web: restored"
  port_is_right web
  same "web works then" ok "$(from_host web)"
done
exits "nothing to restore" 0 fault restore
has "is said" "$OUT" "Nothing to restore"

section "An interrupt while waiting"
.agentize/bin/fault killed worker --hold db --when-log never --for 1 >"$WORK/out" 2>&1 & FAULT=$!
wait_for waiting; sleep 7
kill -0 $FAULT 2>/dev/null && pass "it waits longer than a few seconds" || fail "it waits longer than a few seconds" "$(cat "$WORK/out")"
kill -INT $FAULT 2>/dev/null; sleep 1; kill -TERM $FAULT 2>/dev/null; wait $FAULT 2>/dev/null
same "the database works" ok "$(from_host db)"

section "Wrong calls"
exits "an unknown name" 2 fault frozen nobody --for 1
has "lists the valid ones" "$OUT" "web"
for call in "frozen web" "frozen web --for 0" "frozen web --for 601" "frozen web --for x" "frozen web --for" "melted web --for 1" "frozen web --for 1 --when-log x" "killed web --for 1 --hold db" "killed web --for 1 --what x" "frozen web --for 08" "killed web --for 1 --when-log x --within 08" ""; do
  exits "fault $call" 2 fault $call
  has "fault $call: shows how to call it" "$OUT" "--for <seconds>"
done
exits "the host's network" 2 fault unreachable hosted --for 1
has "can't be made unreachable" "$OUT" "can't be made unreachable"
exits "a log that can't be read" 2 fault killed quiet --hold db --when-log x --for 1
has "is said" "$OUT" "the log of quiet can't be read"
same "and nothing was frozen" ok "$(from_host db)"
exits "holding the target" 2 fault killed worker --hold worker --when-log x --for 1
has "is said" "$OUT" "--hold can't name worker itself"
exits "a text of two lines" 2 fault killed worker --for 1 --when-log "a
"
exits "an empty --within" 2 fault killed worker --for 1 --when-log a --within ""
printf 'my db\t%s\n../db\t%s\n' "$(container db)" "$(container db)" >>$SERVICES
exits "a name with a space" 2 fault frozen "my db" --for 1
has "says which characters it can have" "$OUT" "use only letters, digits, dots, dashes and underscores"
exits "a name that is a path" 2 fault frozen "../db" --for 1
same "and nothing was frozen" ok "$(from_host db)"
docker stop -t 0 "$(container rpc)" >/dev/null
exits "a container that is stopped" 2 fault frozen rpc --for 1
docker start "$(container rpc)" >/dev/null

section "Without .git"
mkdir "$WORK/bare"; cp -R .agentize "$WORK/bare/"; cp -R .git/agentize "$WORK/bare/out"; rm -rf "$WORK/bare/out/faults"
elsewhere() { (cd "$WORK/bare" && PLATFORM_OUT=$1 .agentize/bin/fault killed web --for 1 2>&1); }
exits "PLATFORM_OUT says where the services are" 0 elsewhere "$WORK/bare/out"
same "its file gets the new port" "$(docker port "$(container web)" 8000 | sed -n '1s/.*://p')" "$(awk '$1 == "web" { print $3 }' "$WORK/bare/out/run/services" | sed 's/.*://')"
exits "also as a relative path" 0 elsewhere out
rm $SERVICES
exits "without services" 2 fault frozen web --for 1
has "says to start them" "$OUT" ".agentize/project/commands/run"
printf 'web\t%s\n' gone >$SERVICES
exits "a container that is gone" 2 fault frozen web --for 1
.agentize/project/commands/run
done_testing
