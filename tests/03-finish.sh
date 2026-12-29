#!/bin/sh
# Step 3: the finish check, staged changes, speed, and every shell and awk.
. "$(dirname "$0")/lib.sh"

R=$WORK/repo
new_repo "$R"
printf 'x\n' | put "$R/src/app.js"
printf 'create table a\n' | put "$R/db/migrations/001.sql"
add_platform "$R"
git -C "$R" add -A && git -C "$R" commit -qm start && git -C "$R" switch -qc work
STATE=$R/.git/agentize

# shellcheck disable=SC2086
guard() { (cd "$R" && $SH "$R/.agentize/guard" "$@"); }
action() { printf '{"session_id":"%s","cwd":"%s","tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" "$R" "${2:-ls}" | guard hook "${3:-claude}" action 2>&1; }
finish() { printf '{"session_id":"%s","cwd":"%s"%s}' "$1" "$R" "${3:-}" | guard hook "${2:-claude}" finish 2>&1; }
# Makes the last refusal of a session look older, instead of waiting.
later() { awk 'NR == 4 { $0 = $0 - 10 } { print }' "$STATE/sessions/$1" >"$WORK/s" && cp "$WORK/s" "$STATE/sessions/$1"; }
# Makes it look as if that was just now, however slow this machine is.
just_now() { awk -v now="$(date +%s)" 'NR == 4 { $0 = now } { print }' "$STATE/sessions/$1" >"$WORK/s" && cp "$WORK/s" "$STATE/sessions/$1"; }
version() { (cd "$R" && PLATFORM=$R/.agentize sh -c '. "$PLATFORM/lib/common.sh"; start test; code_version HEAD main'); }
SAYS="This change isn't finished."

checks() {
  local label="$SH, $AWK" v
  rm -rf "$STATE"; git -C "$R" switch -q -f -C work main
  same "a session without changes may finish ($label)" "" "$(finish none)"
  action one >/dev/null
  same "so may one that changed nothing ($label)" "" "$(finish one)"
  printf 'y\n' >"$R/src/app.js"
  has "a session that skips verify is sent back ($label)" "$(finish one)" "{\"decision\":\"block\",\"reason\":\"$SAYS\\nverify hasn't run on the current code\\n"
  same "the same event through a second adapter counts once ($label)" "1" "$(just_now one; finish one copilot >/dev/null; sed -n 2p "$STATE/sessions/one")"
  action two >/dev/null
  same "a session that started after the change may finish, such as a review ($label)" "" "$(finish two)"
  same "an unknown session may finish ($label)" "" "$(finish three)"
  same "an aborted turn may finish ($label)" "{}" "$(finish one cursor ',"status":"aborted"')"
  same "so may a failed one ($label)" "{}" "$(finish one antigravity ',"terminationReason":"ERROR"')"
  has "but not one that ended normally ($label)" "$(finish one antigravity ',"terminationReason":"NO_TOOL_CALL"')" '{"decision":"continue","reason":"This change'
  has "Gemini's answer ($label)" "$(finish one gemini)" '{"decision":"deny","reason":"This change'
  has "Cursor's answer ($label)" "$(finish one cursor ',"status":"completed"')" '{"followup_message":"This change'

  has "asking a person ($label)" "$(guard waiting "Which \"one\"?")" "Noted"
  same "a session that waits may finish ($label)" "" "$(finish one)"
  same "the question is kept ($label)" 'Which "one"?' "$(cat "$STATE/waiting")"
  action one >/dev/null
  has "that covers one stop only ($label)" "$(finish one)" "$SAYS"

  # One refusal counts so far, even if a slow machine made it more.
  awk 'NR == 2 { $0 = 1 } { print }' "$STATE/sessions/one" >"$WORK/s" && cp "$WORK/s" "$STATE/sessions/one"
  later one; finish one >/dev/null
  has "the third refusal ($label)" "$(later one; finish one)" "$SAYS"
  has "then finishing is allowed, and called unfinished ($label)" "$(later one; finish one)" "This change is unfinished"
  printf 'z\n' >"$R/src/app.js"
  has "new code starts the count again ($label)" "$(finish one)" "$SAYS"

  git -C "$R" commit -qam change; v=$(version)
  mkdir -p "$STATE/verdicts"; printf 'not-done\nABC-1  MISSING  no "test"\nReview missing\n' >"$STATE/verdicts/$v"
  has "the missing items are listed ($label)" "$(finish one)" "$SAYS\\nABC-1  MISSING  no \\\"test\\\"\\nReview missing\\nFollow"
  echo done >"$STATE/verdicts/$v"
  same "a finished change may finish ($label)" "" "$(finish one)"
  printf 'note\n' >"$R/README.md"; same "a note doesn't change that ($label)" "" "$(finish one)"
  printf 'more\n' >"$R/src/new.js"; has "a new file does ($label)" "$(finish one)" "$SAYS"
  rm "$R/src/new.js" "$R/README.md"

  same "if guard breaks, finishing is allowed ($label)" "{}" "$(echo nonsense | guard hook cursor finish 2>/dev/null)"
  printf 'colour: red\n' >"$R/.agentize/project/settings.new"; mkdir -p "$R/.agentize/project"; mv "$R/.agentize/project/settings.new" "$R/.agentize/project/settings"
  same "also with broken settings ($label)" "" "$(finish one)"
  git -C "$R" checkout -q -- .agentize/project 2>/dev/null || rm -rf "$R/.agentize/project/settings"

  has "a rule in this shell ($label)" "$(action one 'cd src \u0026\u0026 git push -f')" "Blocked: this rewrites"
  has "a here-document in this shell ($label)" "$(action one 'git commit -m \"$(cat <<EOF\nIt'"'"'s :)\nEOF\n)\" --no-verify')" "Blocked: this skips the git hooks"
  has "a folder of migrations in this shell ($label)" "$(action one 'rm -r db/migr*')" "Blocked: this changes a migration"
  same "an ordinary command in this shell ($label)" "" "$(action one 'git commit -m \"it'"'"'s\" \u0026\u0026 rm -rf dist')"
}
mkdir -p "$R/.agentize/project"
section "The finish check"
each_shell checks

section "Details of the finish check"
R=$WORK/repo STATE=$WORK/repo/.git/agentize SH=sh
# age <session> <seconds>: moves the last refusal back in time.
age() { awk -v s="$2" 'NR == 4 { $0 = $0 - s } { print }' "$STATE/sessions/$1" >"$WORK/s" && cp "$WORK/s" "$STATE/sessions/$1"; }
rm -rf "$STATE"; git -C "$R" switch -q -f -C work main
action d1 >/dev/null; printf 'z\n' >"$R/src/app.js"
finish d1 >/dev/null; age d1 4; finish d1 >/dev/null
same "a refusal 4 seconds later doesn't count" 1 "$(sed -n 2p "$STATE/sessions/d1")"
age d1 7; finish d1 >/dev/null
same "one 7 seconds later does" 2 "$(sed -n 2p "$STATE/sessions/d1")"
age d1 7; has "the third refusal" "$(finish d1)" '"block"'
age d1 7; has "then it may finish, with a warning" "$(finish d1)" "This change is unfinished"
mkdir -p "$R/.agentize/project"; cp "$R/.agentize/project/settings" "$WORK/settings" 2>/dev/null || : >"$WORK/settings"
git -C "$R" switch -q -f -C work main; action d2 >/dev/null
printf 'z\n' >"$R/src/app.js"; printf 'finish-refusals: 1\n' >"$R/.agentize/project/settings"
has "finish-refusals: 1, the first" "$(finish d2)" '"block"'
age d2 7; has "finish-refusals: 1, the second" "$(finish d2)" "This change is unfinished"
cp "$WORK/settings" "$R/.agentize/project/settings"
printf 'unknown\n0\n-\n0\n' >"$STATE/sessions/d3"
same "a session whose start isn't known may finish" "" "$(finish d3)"
: >"$STATE/sessions/old"; touch -t 202001010000 "$STATE/sessions/old"; : >"$STATE/sessions/recent"
action d4 >/dev/null
same "old session files are deleted" "recent" "$(cd "$STATE/sessions" && ls | grep -x -e old -e recent)"
printf '{"session_id":"d4","cwd":"%s","tool_name":"Write","tool_input":{"content":"x"}}' "$R" | guard hook claude action
has "an edit without a path is logged" "$(tail -n 1 "$STATE/logs/guard.log")" "allowed Write without a file path"
git -C "$R" switch -q -f -C work main
git -C "$R" worktree add -q "$WORK/side" -b side
main=$R
in_side() { printf '{"session_id":"w","cwd":"%s","tool_name":"Bash","tool_input":{"command":"ls"}}' "$WORK/side" | (cd "$main" && .agentize/guard hook claude "$1" 2>&1); }
in_side action >/dev/null; printf 'side\n' >"$WORK/side/src/app.js"
has "a change in a linked worktree counts there" "$(in_side finish)" "$SAYS"
same "and not in the main one" "" "$(finish w)"
git -C "$R" switch -q -f -C work main

section "A main branch that exists only on the remote"
git clone -q "$WORK/repo" "$WORK/only" && R=$WORK/only STATE=$WORK/only/.git/agentize
git -C "$R" remote set-head origin main; git -C "$R" switch -q -c mine && git -C "$R" branch -q -D work main 2>/dev/null
has "switching to it with checkout" "$(action x 'git checkout main \u0026\u0026 git commit -m x')" "Blocked: this commits to the main branch"

section "In a fresh clone, and while the platform is developed"
git clone -q "$WORK/repo" "$WORK/fresh"
R=$WORK/fresh STATE=$WORK/fresh/.git/agentize
git -C "$R" switch -qc more
same "guard works before setup" "" "$(action x)"
has "and blocks" "$(action x 'echo > .agentize/guard')" "Blocked: this changes the platform"
git -C "$R" config platform.develop true
same "with platform.develop, rule 1 is off" "" "$(action x 'echo > .agentize/guard')"
printf 'new\n' >"$R/src/app.js"
same "and finishing is always allowed" "" "$(finish x)"
git -C "$R" switch -q -f main 2>/dev/null || git -C "$R" switch -q -f -c main origin/main
same "and rule 2 is off" "" "$(action x 'git commit -m x')"
has "the other rules stay" "$(action x 'git push -f')" "Blocked"
git -C "$R" config --unset platform.develop
E=$WORK/empty; new_repo "$E"; add_platform "$E"; R=$E STATE=$E/.git/agentize
same "a repo without commits: everything can be committed" "" "$(action x 'git add -A \u0026\u0026 git commit -m first')"
same "and the platform changed" "" "$(action x 'echo > .agentize/guard')"
same "and it may finish" "" "$(finish x)"
git -C "$E" add -A; git -C "$E" commit -qm first
git init -q --bare "$WORK/bare.git"; git -C "$E" remote add origin "$WORK/bare.git"
same "a new remote gets its first push" "" "$(action x 'git push -u origin main')"
git -C "$E" push -q -u origin main
has "but not the second" "$(action x 'git push')" "Blocked: this pushes to the main branch"

section "Staged changes"
S=$WORK/staged; new_repo "$S"; R=$S STATE=$S/.git/agentize
printf 'create table a\n' | put "$S/db/migrations/001.sql"; printf 'a\n' >"$S/app.js"; add_platform "$S"
exits "before the first commit" 0 guard staged
git -C "$S" add -A
exits "the first commit" 0 guard staged
git -C "$S" commit -qm first
printf 'b\n' >"$S/app.js"; git -C "$S" add -A
exits "on the main branch" 1 guard staged
has "says so" "$OUT" "Blocked: this commits to the main branch"
git -C "$S" switch -qc work
exits "on another branch" 0 guard staged
printf 'x\n' >"$S/.first"; git -C "$S" add .first; printf 'x\n' >>"$S/.agentize/guard.md"; git -C "$S" rm -q --cached db/migrations/001.sql; printf 'y\n' >"$S/db/migrations/002.sql"; git -C "$S" add .agentize db/migrations/002.sql
exits "the platform and an old migration" 1 guard staged
has "the platform" "$OUT" "Where: .agentize/guard.md"
has "the migration" "$OUT" "Where: db/migrations/001.sql"
lacks "not the new one" "$OUT" "002.sql"
git -C "$S" reset -q --hard; rm -f "$S/.agentize/guard.md"
# The main branch gets a migration and a platform update, and both branches change app.js.
git -C "$S" switch -q main; printf 'main\n' >"$S/app.js"; printf 'z\n' >"$S/db/migrations/003.sql"; echo x >"$S/.agentize/new"; git -C "$S" add -A; git -C "$S" commit -qm main
git -C "$S" switch -q work; printf 'work\n' >"$S/app.js"; git -C "$S" commit -qam work
git -C "$S" merge main >/dev/null 2>&1; printf 'both\n' >"$S/app.js"; git -C "$S" add -A
exits "a merge with conflicts from the main branch" 0 guard staged

section "Speed"
R=$WORK/repo STATE=$WORK/repo/.git/agentize SH=sh
i=0; while [ $i -lt 3000 ]; do i=$((i + 1)); echo "$i" >"$R/src/f$i.js"; done
git -C "$R" add -A; git -C "$R" commit -qm many
action fast >/dev/null
# Other tests may be running, so the best of three counts.
took=9999
for _ in 1 2 3; do
  now=$(python3 "$SOURCE/tests/guard/speed.py" "$R")
  if [ "$now" -lt "$took" ]; then took=$now; fi
  if [ "$took" -lt 150 ]; then break; fi
  sleep 2
done
echo "An ordinary action takes $took ms"
if [ "$took" -lt 150 ]; then pass "under 150 ms"; else fail "under 150 ms" "$took ms"; fi

done_testing
