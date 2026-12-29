#!/bin/sh
# Step 2: the platform's container and its runner.
. "$(dirname "$0")/lib.sh"

in_repo() { (cd "$1" && PLATFORM=$1/.agentize sh -c '. "$PLATFORM/lib/common.sh"; start test; eval "$1"' sh "$2"); }
images() { docker image ls -q platform-tools | sort -u; }

R=$WORK/repo
new_repo "$R"
add_platform "$R"

section "The image"
# A changed file gives another tag, whose image doesn't exist.
M=$WORK/missing
new_repo "$M"
add_platform "$M"
echo "# $$ $(date)" >>"$M/.agentize/container/tools.py"
before=$(images)
mkdir "$M/in"
exits "a missing image stops the tool" 2 in_repo "$M" 'tools index in'
has "it says to run setup" "$OUT" "Fix: Run .agentize/bin/setup"
same "and nothing is built" "$before" "$(images)"
succeeds "the image builds" in_repo "$R" 'tools_tag; tools_compose build && tools_image_exists'
same "two repos with the same platform share it" "$(in_repo "$R" 'tools_tag; echo "$PLATFORM_TOOLS_TAG"')" "$(new_repo "$WORK/r2"; add_platform "$WORK/r2"; in_repo "$WORK/r2" 'tools_tag; echo "$PLATFORM_TOOLS_TAG"')"
same "a tag from the environment is ignored" 0 "$(PLATFORM_TOOLS_TAG=x in_repo "$R" 'tools_tag; echo "$PLATFORM_TOOLS_TAG"' | grep -c '^x$')"

section "What the container can do"
python_in() { in_repo "$R" "tools_tag; tools_compose run --rm -T --pull never --name platform-tools-probe-$$ --entrypoint python3 tools -c '$1'" 2>&1; }
same "no network" "OSError lo" "$(python_in 'import socket, os
try: socket.create_connection(("1.1.1.1", 53), 3); print("connected")
except OSError: print("OSError", *os.listdir("/sys/class/net"))' | tail -n 1 | sed 's/ \(ip6\|sit\|tun\|gre\)[^ ]*//g')"
same "it can write only in /tmp" "/tmp" "$(python_in 'import os
places = []
for folder in ["/", "/usr", "/var/tmp", "/home", "/etc", "/dev", "/tmp"]:
    try: open(folder + "/probe", "w").close(); places.append(folder)
    except OSError: pass
print(*places)' | tail -n 1)"
same "it isn't root, and can't gain capabilities or privileges" "65534 0000000000000000 1" "$(python_in 'import os
status = dict(line.split(":", 1) for line in open("/proc/self/status"))
print(os.getuid(), status["CapBnd"].strip(), status["NoNewPrivs"].strip())' | tail -n 1)"
same "it doesn't see the repo or Docker" "False False" "$(python_in 'import os
print(os.path.exists("/var/run/docker.sock"), os.path.exists("/src"))' | tail -n 1)"

section "Files"
# AWS's documented example key wouldn't be reported, so this makes up a key of the same shape.
secret="AKIA$(printf 'Q3EGR7WNX2LMZ5TV')"
IN=$WORK/in
fresh() { chmod -R u+rwx "$IN" 2>/dev/null; rm -rf "$IN"; mkdir -p "$IN/files"; }
diff_for() { # <file>: a diff that adds the whole file
  printf 'diff --git a/%s b/%s\nnew file mode 100644\n--- /dev/null\n+++ b/%s\n@@ -0,0 +1,%s @@\n' "$1" "$1" "$1" "$(wc -l <"$IN/files/$1" | tr -d ' ')"
  sed 's/^/+/' "$IN/files/$1"
}
scan() { in_repo "$R" "tools scan '$IN' && cat \"\$RESULTS\""; }

fresh; printf 'one\ntwo\n' >"$IN/files/a.txt"; diff_for a.txt >"$IN/diff"
same "nothing found" "pass${TAB}secrets${TAB}${TAB}none in the added lines${TAB}" "$(scan)"
printf 'one\naws_key = "%s"\n' "$secret" >"$IN/files/a.txt"; diff_for a.txt >"$IN/diff"
chmod 600 "$IN/files/a.txt" "$IN/diff"; chmod 700 "$IN" "$IN/files"
out=$(scan)
has "a secret in a file only its owner can read is found, with its line" "$out" "fail${TAB}secrets${TAB}a.txt:2${TAB}"
lacks "the output doesn't contain it" "$out$(cat "$R/.git/agentize/logs/test.log")" "$secret"
has "the message explains false alarms" "$out" "betterleaks:allow"
printf 'one\naws_key = "%s" # betterleaks:allow\n' "$secret" >"$IN/files/a.txt"; diff_for a.txt >"$IN/diff"
has "a marked false alarm passes" "$(scan)" "pass${TAB}secrets"
printf 'aws_key = "%s"\nnew\n' "$secret" >"$IN/files/a.txt"
printf -- 'diff --git a/a.txt b/a.txt\n--- a/a.txt\n+++ b/a.txt\n@@ -1,0 +2 @@\n+new\n' >"$IN/diff"
has "an old secret in a touched file passes" "$(scan)" "pass${TAB}secrets"
printf 'x\n++ b/other.txt\naws_key = "%s"\n' "$secret" >"$IN/files/with space é.txt"; rm "$IN/files/a.txt"
{ printf -- 'diff --git "a/with space \\303\\251.txt" "b/with space \\303\\251.txt"\n--- /dev/null\n+++ "b/with space \\303\\251.txt"\n@@ -0,0 +1,3 @@\n'; sed 's/^/+/' "$IN/files/with space é.txt"; } >"$IN/diff"
has "unusual names, and text that looks like a diff" "$(scan)" "with space é.txt:3"

fresh; printf 'aws_key = "%s"\n' "$secret" >"$IN/files/a.txt"; diff_for a.txt >"$IN/diff"
cat >"$IN/.betterleaks.toml" <<'END'
prefilter = '''
matchesAny(attributes["path"], [`(?:^|/)a\.txt$`])
'''
[extend]
useDefault = true
END
has "the repo's own configuration counts" "$(scan)" "pass${TAB}secrets"
rm "$IN/.betterleaks.toml"
printf '%s' "$secret" | python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())' >"$IN/.betterleaksignore"
has "so do the values it ignores" "$(scan)" "pass${TAB}secrets"
rm "$IN/.betterleaksignore"
ln -s ../../../etc/passwd "$IN/files/outside"; ln -s a.txt "$IN/files/inside"
has "links don't break it" "$(scan)" "fail${TAB}secrets${TAB}a.txt:1"
printf 'diff --git a/a.txt b/a.txt\nold mode 100644\nnew mode 100755\n' >"$IN/diff"
has "a file that only changed its mode passes" "$(scan)" "pass${TAB}secrets"
printf 'diff --git a/b.txt b/b.txt\n--- a/b.txt\n+++ b/b.txt\n@@ -0,0 +1 @@\n+x\n' >"$IN/diff"
exits "a finding in a file the diff doesn't have is an error" 2 in_repo "$R" "tools scan '$IN'"
printf 'nonsense\n' >"$IN/diff"
exits "so is a diff that can't be read" 2 in_repo "$R" "tools scan '$IN'"
rm "$IN/diff"
exits "a broken run is an error, not a pass" 2 in_repo "$R" "tools scan '$IN'"
exits "so is an unknown subcommand" 2 in_repo "$R" "tools nonsense '$IN'"

section "Generated files"
printf 'pass\ta\tb\tc\td\nFILE\t.agentize/project/a b/INDEX.md\t3\none\nFILE\tnot\t9\n\nFILE\tlast\t0\n' >"$WORK/answer"
same "they arrive exactly" ".agentize/project/a b/INDEX.md,last,|one,FILE${TAB}not${TAB}9,,|" "$(in_repo "$R" "cp '$WORK/answer' \"\$SCRATCH/answer\"; generated_files '$WORK/out'; tr '\\n' , <\"\$SCRATCH/generated\"; printf '|'; tr '\\n' , <'$WORK/out/.agentize/project/a b/INDEX.md'; cat '$WORK/out/last'; printf '|'")"

section "Interrupted runs"
fresh; printf '' >"$IN/diff"
# interrupt <signal> <when>: before the container exists, or while it runs. The container
# sleeps, so that the interrupt can't come too late.
interrupt() {
  local pid code repo=$WORK/slow-$1-$2
  new_repo "$repo"; add_platform "$repo"
  (cd "$repo" && PLATFORM=$repo/.agentize exec python3 -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
os.execvp("sh", ["sh"] + sys.argv[1:])' -c '. "$PLATFORM/lib/common.sh"; start slow
    tools_compose() { shift; : >"$STATE/began"; docker compose --progress quiet -f "$PLATFORM/compose.yaml" run --entrypoint sleep "$@"; }
    tools 60 "$1"' sh "$IN") >/dev/null 2>&1 &
  pid=$!
  while [ ! -e "$repo/.git/agentize/began" ]; do sleep 0.02; done
  [ "$2" = early ] || while [ -z "$(docker ps -q --filter "name=platform-tools-$pid$")" ]; do sleep 0.05; done
  kill -"$1" "$pid"; wait "$pid"; code=$?
  # Give a container that was still being created time to appear.
  sleep 2
  echo "exit $code, containers: $(docker ps -aq --filter "name=platform-tools-$pid$"), files: $(ls "$repo/.git/agentize/tmp")" >"$WORK/slow-$1-$2.log"
}
for signal in INT TERM; do for when in early running; do interrupt $signal $when & done; done
wait
for when in early running; do
  same "INT leaves nothing behind ($when)" "exit 130, containers: , files: " "$(cat "$WORK/slow-INT-$when.log")"
  same "TERM leaves nothing behind ($when)" "exit 143, containers: , files: " "$(cat "$WORK/slow-TERM-$when.log")"
done

done_testing
