#!/bin/sh
# Step 7: each kind of failure is visible from outside, and gone afterwards.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/fault.inc"

kind() {
  local kind=$1 name=$2
  section "$kind, $name"
  before=$(docker inspect --format '{{range $n, $x := .NetworkSettings.Networks}}{{$n}} {{$x.Aliases}} {{end}}' "$(container "$name")")
  same "$name works" ok "$(from_host "$name")"
  background "$kind" "$name" --for 4; wait_for "in effect" || return
  same "how to undo it is written down" "kind $kind" "$(grep kind ".git/agentize/faults/$name")"
  has "a second failure is refused" "$(fault frozen "$name" --for 1)" "$name already has a failure in effect"
  host=$(from_host "$name") other=$(inside queue "$name")
  case $kind in
    frozen) same "from the host" timeout "$host"; same "from a container" timeout "$other" ;;
    killed) same "from the host" refused "$host"; same "from a container" unknown "$other" ;;
    unreachable) lacks "from the host" "$host" ok; same "from a container" unknown "$other" ;;
  esac
  ended "$kind" 0
  same "the lines" "in effect restored" "$(paste -sd ' ' "$WORK/out")"
  port_is_right "$name"
  same "works again" ok "$(from_host "$name")"
  same "also from a container" ok "$(inside queue "$name")"
  same "the networks and aliases are the same" "$before" "$(docker inspect --format '{{range $n, $x := .NetworkSettings.Networks}}{{$n}} {{$x.Aliases}} {{end}}' "$(container "$name")")"
  same "nothing is left to undo" "" "$(ls .git/agentize/faults)"
}
healthy() { docker inspect --format '{{.State.Health.Status}}' "$(container "$1")"; }
for kind in unreachable frozen killed; do kind $kind web; kind $kind rpc; done
same "an alias still leads to web" ok "$(docker exec -i "$(container queue)" python3 - web http://shop:8000 <"$SOURCE/tests/samples/client.py")"

section "A fixed address and a second alias"
net=platform-tests-fixed-$$
n=$(($$ % 250))
docker network create --ipv6 --subnet 10.213.$n.0/24 --subnet fd00:213:$n::/64 "$net" >/dev/null && docker network connect --ip 10.213.$n.50 --ip6 fd00:213:$n::50 --alias fixed "$net" "$(container web)" && docker network connect "$net" "$(container queue)"
background unreachable web --for 2; wait_for "in effect"
same "it is in no network" "" "$(docker inspect --format '{{range $n, $x := .NetworkSettings.Networks}}{{$n}} {{end}}' "$(container web)")"
ended "unreachable" 0
same "the addresses are the same" "10.213.$n.50 fd00:213:$n::50" "$(docker inspect --format "{{with index .NetworkSettings.Networks \"$net\"}}{{.IPAddress}} {{.GlobalIPv6Address}}{{end}}" "$(container web)")"
same "so is the alias" ok "$(inside queue fixed)"
docker network disconnect -f "$net" "$(container web)"; docker network disconnect -f "$net" "$(container queue)"; docker network rm "$net" >/dev/null
# Docker can choose a new port for that, which fault can't know about.
.agentize/project/commands/run

section "The list of services"
old=$(address web)
printf 'again\t%s\tpostgres://me:secret@localhost:%s/db\n' "$(container web)" "${old##*:}" >>$SERVICES
printf 'other\tsomething\t%s\n' "$old" >>$SERVICES
for try in 1 2 3; do [ "$(address web)" = "$old" ] || break; fault killed web --for 1 >/dev/null; done
same "it is healthy at once" healthy "$(healthy web)"
port_is_right web
new=$(address web)
same "every line of the container gets the new port" "postgres://me:secret@localhost:${new##*:}/db" "$(address again)"
same "and no other line" "$old" "$(address other)"
mkdir .git/agentize/run/lock; background killed web --for 1; wait_for "in effect"; sleep 3
lacks "while another fault writes it, this one waits" "$(cat "$WORK/out")" restored
rmdir .git/agentize/run/lock; ended "then it goes on" 0
port_is_right web
grep -v -e '^again' -e '^other' $SERVICES >"$WORK/s"; cp "$WORK/s" $SERVICES

section "Two at once"
fault killed web --for 1 >"$WORK/a" & a=$!
fault killed rpc --for 1 >"$WORK/b" & b=$!
wait $a; wait $b
port_is_right web; port_is_right rpc
same "both work" "ok ok" "$(from_host web) $(from_host rpc)"
done_testing
