#!/bin/sh
# Step 5: setup, doctor and the probe.
. "$(dirname "$0")/lib.sh"

setup() { (cd "$R" && $SH .agentize/bin/setup 2>&1); }
doctor() { (cd "$R" && $SH .agentize/bin/doctor 2>&1); }
fresh() {
  R=$WORK/$1
  new_repo "$R"
  add_platform "$R"
  printf 'x\n' | put "$R/app.js"
  git -C "$R" add -A && git -C "$R" commit -qm start --no-verify
}
command_file() { printf '#!/bin/sh\n%s\n' "$2" >"$R/.agentize/project/commands/$1" && chmod +x "$R/.agentize/project/commands/$1"; }
# Everything setup may leave behind, except times and logs.
state() { (cd "$R" && find .git/hooks .git/config .git/agentize -type f ! -path '*/logs/*' ! -path '*/results/*' ! -path '*/sessions/*' -exec cksum {} + | LC_ALL=C sort -k 3; git status --porcelain; git config --list --local); }

section "No hooks"
fresh "none"
exits "doctor before setup is broken" 1 doctor
same "it says so first" "State: broken" "$(doctor | head -n 1)"
has "and what to run" "$OUT" "Run .agentize/bin/setup"
exits "setup passes" 0 setup
has "the blank project setup isn't checked" "$OUT" "not checked  project setup"
same "nothing tracked changed" "" "$(git -C "$R" status --porcelain)"
exits "doctor is ready" 0 doctor
same "it says so first" "State: ready" "$(doctor | head -n 1)"
lacks "no word about development" "$OUT" "development"
before=$(state)
exits "a second setup passes" 0 setup
same "and changes nothing" "$before" "$(state)"
rm -r "$R/.git/hooks"
exits "without a hooks folder doctor is broken" 1 doctor
exits "setup creates it" 0 setup
exits "then doctor is ready" 0 doctor
both() {
  rm -f "$R/.git/hooks/pre-commit"
  exits "setup works ($SH)" 0 setup
  exits "doctor works ($SH)" 0 doctor
}
for SH in ${TEST_SHELLS:-dash "bash --posix" "busybox sh"}; do command -v "${SH%% *}" >/dev/null && both; done
SH=sh
git -C "$R" worktree add -q "$WORK/linked" -b other
old=$R; R=$WORK/linked
exits "a linked worktree has the hooks, but its own state" 1 doctor
exits "setup there" 0 setup
exits "makes it ready" 0 doctor
R=$old
exits "and leaves the first one ready" 0 doctor

section "Each problem and its fix"
problem() {
  exits "$1: doctor says broken" 1 doctor
  has "$1: names it" "$OUT" "$2"
  exits "$1: setup" 0 setup
  exits "$1: is fixed" 0 doctor
}
printf '#!/bin/sh\n' >"$R/.git/hooks/pre-push"
exits "an emptied hook: broken" 1 doctor
has "an emptied hook: named" "$OUT" "pre-push hook"
rm "$R/.git/hooks/pre-push"
problem "a deleted hook" "FAIL         pre-push hook"
chmod -x "$R/.git/hooks/pre-commit"
problem "a hook that isn't executable" "FAIL         pre-commit hook"
git -C "$R" config core.hooksPath nowhere
exits "core.hooksPath: broken" 1 doctor
exits "core.hooksPath: setup can't connect it, but the project's setup isn't filled in" 0 setup
exits "core.hooksPath: still broken" 1 doctor
has "core.hooksPath: says who has to connect them" "$OUT" ".agentize/project/commands/setup has to connect the platform's"
git -C "$R" config --unset core.hooksPath
exits "core.hooksPath: ready again once it is gone" 1 doctor
setup >/dev/null; exits "after setup" 0 doctor

mkdir "$WORK/stub"
stub() { printf '#!/bin/sh\n%s\n' "$1" >"$WORK/stub/docker"; chmod +x "$WORK/stub/docker"; }
real=$(command -v docker)
with_stub() { (PATH=$WORK/stub:$PATH; "$1"); }
stub 'case $* in "compose version --short") echo 5.1.0 ;; *) echo "Cannot connect to the Docker daemon" >&2; exit 1 ;; esac'
exits "Docker doesn't answer: broken" 1 with_stub doctor
has "Docker doesn't answer: fix" "$OUT" "Start Docker"
has "Docker doesn't answer: the image isn't checked" "$OUT" "not checked  container"
exits "Docker doesn't answer: setup fails" 1 with_stub setup
stub 'case $1 in compose) exit 1 ;; *) exec '"$real"' "$@" ;; esac'
exits "no Compose: broken" 1 with_stub doctor
has "no Compose: fix" "$OUT" "Install Docker Compose"
stub 'case $1 in compose) echo 1.29.2 ;; *) exec '"$real"' "$@" ;; esac'
exits "an old Compose: broken" 1 with_stub doctor
has "an old Compose: says which" "$OUT" "1.29.2 is too old"
stub 'case "$1 $2" in "image inspect") exit 1 ;; *) exec '"$real"' "$@" ;; esac'
exits "no image: broken" 1 with_stub doctor
has "no image: fix" "$OUT" "the platform's container isn't built"
stub 'case "$1 $2" in "image inspect") exit 1 ;; "compose version") exec '"$real"' "$@" ;; compose*) echo "no network"; exit 1 ;; *) exec '"$real"' "$@" ;; esac'
exits "the image can't be built: setup fails" 1 with_stub setup
has "the image can't be built: says why" "$OUT" "no network"
has "the image can't be built: a failure" "$OUT" "FAIL         container"
mkdir "$WORK/bare"
for tool in $(ls /usr/bin /bin | sort -u); do case $tool in docker*) ;; *) ln -sf "$(command -v "$tool" 2>/dev/null || echo /bin/true)" "$WORK/bare/$tool" 2>/dev/null ;; esac; done
without_docker() { (PATH=$WORK/bare; doctor); }
exits "no Docker: broken" 1 without_docker
has "no Docker: fix" "$OUT" "Install Docker"
rm -f "$WORK/bare/git"
exits "no git: broken" 1 without_docker
same "no git: says so first" "State: broken" "$(printf '%s\n' "$OUT" | head -n 1)"
has "no git: fix" "$OUT" "Install git"
without_git() { (PATH=$WORK/bare; setup); }
exits "no git: setup fails" 1 without_git
has "no git: setup's fix" "$OUT" "Install git"
mkdir -p "$R/.git/agentize/faults"
printf 'pid 999999\nkind frozen\ncontainer x\n' >"$R/.git/agentize/faults/db"
exits "a leftover failure doesn't make it broken" 0 doctor
has "but is listed with its fix" "$OUT" "still in effect on db. Restore it with: .agentize/bin/fault restore"
sh -c 'sleep 60; :' fault & running=$!
printf 'pid %s\nkind frozen\ncontainer x\n' "$running" >"$R/.git/agentize/faults/db"
lacks "one that is still running isn't listed" "$(doctor)" "still in effect"
printf 'pid %s\nkind frozen\ncontainer x\n' "$$" >"$R/.git/agentize/faults/db"
# BusyBox can't look up one process, and then it counts as running.
if ps -o args= -p $$ >/dev/null 2>&1; then has "another program with the same process number doesn't count" "$(doctor)" "still in effect"; fi
kill "$running"; wait "$running" 2>/dev/null
exits "CDPATH doesn't matter" 0 sh -c "cd '$R' && CDPATH=.: .agentize/bin/doctor"
git -C "$R" config core.hooksPath "$(cd "$R" && pwd -P)/.git/hooks"
exits "a new core.hooksPath needs a new probe, even with the same hooks" 1 doctor
git -C "$R" config --unset core.hooksPath
exits "without it doctor is ready" 0 doctor
git -C "$R" config hook.mine.command true
exits "so does a new hook in git's settings" 1 doctor
git -C "$R" config --unset hook.mine.command
echo "echo mine" >>"$R/.git/hooks/pre-push"
exits "a changed platform hook" 0 setup
has "is kept when it is replaced" "$OUT" "The previous one is"
same "with its content" "echo mine" "$(tail -n 1 "$R/.git/agentize/replaced/pre-push")"
git -C "$R" config platform.develop true
has "development is mentioned" "$(doctor)" "Platform development is on."

section "The project's own setup"
fresh "project"
command_file setup 'echo installing >>.git/ran; exit 0'
exits "it runs" 0 setup
same "once" "installing" "$(cat "$R/.git/ran")"
command_file setup 'echo "no compiler"; exit 3'
exits "if it fails, setup fails" 1 setup
has "with its output" "$OUT" "no compiler"
has "and its exit code" "$OUT" "exit code 3"
command_file setup 'read -r x && echo got input; exit 0'
exits "it gets no input" 0 setup
command_file setup 'env >.git/env; exit 0'
exits "with git's and the platform's variables around" 0 sh -c "cd '$R' && GIT_INDEX_FILE=/nowhere PLATFORM=/nowhere .agentize/bin/setup"
same "it gets none of them" "" "$(grep -E '^(GIT_(DIR|INDEX_FILE|WORK_TREE)|PLATFORM)=' "$R/.git/env")"
command_file setup 'sleep 300 & echo $! >.git/child; wait'
(cd "$R" && exec .agentize/bin/setup >/dev/null 2>&1) & running=$!
i=0; while [ ! -s "$R/.git/child" ] && [ $i -lt 100 ]; do sleep 0.2; i=$((i + 1)); done
kill "$running"; wait "$running" 2>/dev/null
child=$(cat "$R/.git/child"); i=0; while kill -0 "$child" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.1; i=$((i + 1)); done
kill -0 "$child" 2>/dev/null && { fail "what it started ends with it"; kill "$child"; } || pass "what it started ends with it"
command_file setup 'exit 69'
exits "unavailable isn't a failure" 0 setup
has "but not checked" "$OUT" "not checked  project setup"

section "The repo's own hooks"
fresh "own"
printf '#!/bin/sh\necho own >>.git/own\n' >"$R/.git/hooks/pre-commit"; chmod +x "$R/.git/hooks/pre-commit"
before=$(cat "$R/.git/hooks/pre-commit")
exits "before onboarding setup passes" 0 setup
has "and says what is needed" "$OUT" "This repo has its own git hooks. .agentize/project/commands/setup has to connect the platform's."
same "it doesn't touch the repo's hook" "$before" "$(cat "$R/.git/hooks/pre-commit")"
same "or add one" "" "$(ls "$R/.git/hooks" | grep -v sample | grep -v '^pre-commit$')"
exits "doctor says broken" 1 doctor
command_file setup 'exit 0'
exits "a project setup that doesn't connect them fails" 1 setup
has "it names the hook" "$OUT" "FAIL         pre-commit hook"
command_file setup 'grep -q agentize .git/hooks/pre-commit || echo "exec .agentize/git-hooks/pre-commit \"\$@\"" >>.git/hooks/pre-commit
printf "#!/bin/sh\nexec .agentize/git-hooks/pre-push \"\$@\"\n" >.git/hooks/pre-push; chmod +x .git/hooks/pre-push'
exits "one that connects them passes" 0 setup
exits "doctor is ready" 0 doctor
before=$(state)
exits "a second time" 0 setup
same "nothing changes" "$before" "$(state | sed 's/^x//')"

command_file setup 'printf "#!/bin/sh\ncat >/dev/null\n.agentize/git-hooks/pre-push \"\$@\" </dev/null\n" >.git/hooks/pre-push'
exits "one that loses the standard input of pre-push fails" 1 setup
has "it names the hook" "$OUT" "FAIL         pre-push hook"
has "and says so" "$OUT" "standard input"
fresh "dangling"
ln -s ../../tools/pc "$R/.git/hooks/pre-commit"
exits "a link that leads nowhere is the repo's own too" 0 setup
has "so nothing is installed" "$OUT" "This repo has its own git hooks"
same "and nothing is written to the repo" "" "$(git -C "$R" status --porcelain)"
fresh "blocked"
chmod -x "$R/.agentize/git-hooks/pre-commit"
exits "platform hooks that can't run are a failure" 1 setup
lacks "not the repo's own hooks" "$OUT" "has its own git hooks"

section "A hook manager"
# Works like Husky: core.hooksPath leads to a tracked folder.
fresh "manager"
mkdir "$R/.husky" && printf '#!/bin/sh\necho checks\n' >"$R/.husky/pre-commit" && chmod +x "$R/.husky/pre-commit"
command_file setup 'git config core.hooksPath .husky
for hook in pre-commit pre-push; do
  [ -f .husky/$hook ] || { echo "#!/bin/sh" >.husky/$hook; chmod +x .husky/$hook; }
  grep -q agentize .husky/$hook || echo ".agentize/git-hooks/$hook \"\$@\"" >>.husky/$hook
done'
exits "setup passes at the first try" 0 setup
exits "doctor is ready" 0 doctor
before=$(state)
exits "a second time" 0 setup
same "nothing changes" "$before" "$(state)"
# A manager that fails after calling the platform's hook, because its own checks do.
printf 'exit 1\n' >>"$R/.husky/pre-commit"
exits "the exit code of the repo's own hooks doesn't matter" 0 setup
# Git's own setting for hooks, where git knows it.
fresh "config"
git -C "$R" config hook.mine.command true
exits "a hook in git's settings counts as the repo's own" 0 setup
has "so nothing is installed" "$OUT" "This repo has its own git hooks"
same "really" "" "$(ls "$R/.git/hooks" | grep -v sample)"

section "An older git"
fresh "old"
printf '#!/bin/sh\ncase "$1 $2" in "hook run") echo "git: hook is not a git command" >&2; exit 1 ;; esac\nexec %s "$@"\n' "$(command -v git)" >"$WORK/stub/git"
chmod +x "$WORK/stub/git"; rm -f "$WORK/stub/docker"
exits "the probe runs the hook files directly" 0 with_stub setup
exits "and doctor is ready" 0 with_stub doctor

section "A newer git"
# Git 2.54 and later refuse to run a hook whose name they don't know.
fresh "new"
printf '#!/bin/sh\ncase "$*" in "hook run"*platform-none*) echo "fatal: unknown hook" >&2; exit 1 ;; "hook run"*) echo x >>"%s/ran" ;; esac\nexec %s "$@"\n' "$WORK" "$(PATH=${PATH#"$WORK/stub:"} command -v git)" >"$WORK/stub/git"
exits "the probe uses git hook run" 0 with_stub setup
[ -s "$WORK/ran" ] && pass "really" || fail "really"
exits "and doctor is ready" 0 with_stub doctor

done_testing
