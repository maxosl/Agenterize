#!/bin/sh
# Step 8: updates, refusals and failures of install.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/install.inc"

section "An update"
R=$WORK/repo; new_repo "$R"; cd "$R" || exit 1
echo '# Ours' >AGENTS.md; echo x >app.js; echo "x = 1" | put project/build.sbt; git add -A; git commit -qm start
exits "the first install" 0 run_install "$R"
has "says that the commit needs a branch" "$OUT" "git switch -c add-platform"
git switch -qc add-platform
sed 's/^Onboarded: no$/Onboarded: yes/' AGENTS.md >"$WORK/a" && cp "$WORK/a" AGENTS.md
echo "Filled in" >.agentize/project/overview.md
python3 - <<'END'
import json
p = ".claude/settings.json"
d = json.load(open(p)); d["model"] = "ours"; d["hooks"]["Stop"].append({"hooks": [{"type": "command", "command": "ours"}]})
json.dump(d, open(p, "w"), indent=2)
END
git add -A; git commit -qm platform
# The next version: another text, another hook command, a new file, and one file less.
cd "$CLONE" || exit 1
sed 's/^# Working in this repo$/# Working here/' .agentize/adapters/AGENTS.md >"$WORK/a" && cp "$WORK/a" .agentize/adapters/AGENTS.md
sed 's/guard hook claude/guard hook  claude/g' .agentize/adapters/.claude/settings.json >"$WORK/a" && cp "$WORK/a" .agentize/adapters/.claude/settings.json
echo new >.agentize/new.md; rm .agentize/templates/about.md; git add -A; git commit -qm next
cd "$R" || exit 1
mkdir -p .agentize/project/reviews .agentize/project/areas/new; echo approved >.agentize/project/reviews/x.md; echo draft >.agentize/project/areas/new/a.md; echo more >>.agentize/project/overview.md
notes=$(cd .agentize/project && find . -type f -exec cksum {} + | sort); before=$(git status --porcelain .agentize/project)
exits "it works, also with notes that aren't committed" 0 run_install "$R"
same "the platform is the new one" "" "$(platform_diff "$CLONE" .)"
has "the block too" "$(cat AGENTS.md)" "# Working here"
same "the Onboarded line stays" 1 "$(grep -c '^Onboarded: yes$' AGENTS.md)"
same "and isn't added again" 0 "$(grep -c '^Onboarded: no$' AGENTS.md)"
same "a project/ folder of the repo itself is left alone" "build.sbt" "$(ls -A project)"
has "so does our text" "$(cat AGENTS.md)" "# Ours"
same ".agentize/project/ isn't touched" "$notes" "$(cd .agentize/project && find . -type f -exec cksum {} + | sort)"
same "also not for git" "$before" "$(git status --porcelain .agentize/project)"
git checkout -q -- .agentize/project; rm -r .agentize/project/areas/new
same "the new hook replaces the old one" "0 True" "$(grep -c 'guard hook claude' .claude/settings.json) $(json .claude/settings.json '"guard hook  claude" in str(d)')"
same "our settings stay" "ours 1" "$(json .claude/settings.json 'd["model"], str(d["hooks"]["Stop"]).count("'"'command': 'ours'"'")' | tr -d "(',)")"
has "it says how to commit" "$OUT" "git commit --no-verify"
lacks "and nothing about onboarding" "$OUT" "onboard this repo"
before=$(everything "$R")
exits "a second run" 0 run_install "$R"
same "changes nothing" "$before" "$(everything "$R")"
git add -A
exits "pre-commit blocks the update" 1 git commit -qm update
exits "a person commits it with --no-verify" 0 git commit -qm update --no-verify
exits "and doctor is ready" 0 .agentize/bin/doctor

section "Entries that the platform no longer has"
rm .agentize/bin/doctor.x 2>/dev/null
python3 - <<'END'
import json
p = ".claude/settings.json"
d = json.load(open(p)); d["env"] = {"A": "mine"}; json.dump(d, open(p, "w"), indent=2)
END
git add -A; git commit -qm ours --no-verify
(cd "$CLONE" && git rm -rq .agentize/adapters/.gemini && sed 's/^{/{ "env": {"A": "1"},/; s/guard hook  claude/guard hook   claude/' .agentize/adapters/.claude/settings.json >"$WORK/a" && cp "$WORK/a" .agentize/adapters/.claude/settings.json && chmod +x .agentize/new.md && git add -A && git commit -qm third)
exits "an update" 0 run_install "$R"
lacks "takes them out of a file it no longer has" "$(cat .gemini/settings.json)" "guard"
has "a file that needs a decision is left" "$OUT" ".claude/settings.json: it has another value for env.A"
has "with the old entries to remove" "$OUT" "They replace the previous ones."
[ -x .agentize/new.md ] && pass "a new mode arrives" || fail "a new mode arrives"
git add -A; git commit -qm third --no-verify
sed 's/"mine"/"1"/' .claude/settings.json >"$WORK/a"; cp "$WORK/a" .claude/settings.json; git commit -qam fixed --no-verify
exits "after the decision" 0 run_install "$R"
same "only the new entries are there" "0 True" "$(grep -c 'guard hook  claude' .claude/settings.json) $(json .claude/settings.json '"guard hook   claude" in str(d)')"
git add -A; git commit -qm done --no-verify
echo mine >.agentize/mine.txt; (cd "$CLONE" && echo 4 >.agentize/new.md && git commit -qam fourth)
exits "a file of the person in .agentize/" 2 run_install "$R"
has "isn't deleted silently" "$OUT" "?? .agentize/mine.txt"
rm .agentize/mine.txt; run_install "$R" >/dev/null; git add -A; git commit -qm fourth --no-verify
chmod -x .agentize/bin/index; git commit -qam mode --no-verify
exits "a script that lost its mode" 0 run_install "$R"
[ -x .agentize/bin/index ] && pass "gets it back" || fail "gets it back"
B=$WORK/branch; new_repo "$B"; echo x >"$B/x"; git -C "$B" add -A; git -C "$B" commit -qm start; git -C "$B" switch -qc mine
exits "a first install on a branch" 0 run_install "$B"
lacks "doesn't ask for another one" "$OUT" "git switch -c"

section "What stops it, changing nothing"
stops() {
  local name=$1 target=$2 part=$3
  before=$(everything "$target" 2>/dev/null)
  exits "$name" 2 run_install "$target"
  has "$name: says why" "$OUT" "$part"
  same "$name: changes nothing" "$before" "$(everything "$target" 2>/dev/null)"
}
mkdir "$WORK/plain"; stops "not a git repo" "$WORK/plain" "isn't a git repository"
stops "no such folder" "$WORK/nowhere" "there is no folder"
stops "this repository" "$CLONE" "is this repository"
git -C "$CLONE" worktree add -q "$WORK/clone-tree" -b x; stops "a worktree of it" "$WORK/clone-tree" "is this repository"
mkdir -p "$WORK/repo/sub"; stops "a folder in a repo" "$WORK/repo/sub" "Name the root of the repo"
new_repo "$WORK/beanstalk"; echo x | put "$WORK/beanstalk/.agentize/hooks/x"; stops "a .agentize/ of another kind" "$WORK/beanstalk" "already has a .agentize of its own"
new_repo "$WORK/linkedplatform"; ln -s "$CLONE/.agentize" "$WORK/linkedplatform/.agentize"; stops "a .agentize that is a link" "$WORK/linkedplatform" "already has a .agentize of its own"
git init -q --bare "$WORK/bare.git"; stops "a bare repo" "$WORK/bare.git" "git can't use"
D=$WORK/linkdirty; new_repo "$D"; echo a >"$D/CLAUDE.md"; ln -s CLAUDE.md "$D/AGENTS.md"; git -C "$D" add -A; git -C "$D" commit -qm start; echo b >>"$D/CLAUDE.md"
stops "an uncommitted edit in the file a link leads to" "$D" "uncommitted edits"
D=$WORK/running; new_repo "$D"; mkdir "$D/.git/agentize"; echo $$ >"$D/.git/agentize/install.pid"
stops "another install that is running" "$D" "install is already running here"
D=$WORK/dirty; new_repo "$D"; echo a >"$D/AGENTS.md"; echo b >"$D/other.md"; git -C "$D" add -A; git -C "$D" commit -qm start
echo edited >>"$D/AGENTS.md"; stops "an uncommitted edit in a file it would change" "$D" "uncommitted edits"
git -C "$D" checkout -q -- .; echo edited >>"$D/other.md"
exits "an edit in another file doesn't matter" 0 run_install "$D"
same "and stays" "edited" "$(tail -n 1 "$D/other.md")"
echo more >>"$D/.agentize/guard"; exits "an edited platform that isn't committed yet is replaced" 0 run_install "$D"
git -C "$D" add -A; git -C "$D" commit -qm platform --no-verify; echo more >>"$D/.agentize/guard"
stops "an uncommitted edit in .agentize/" "$D" "uncommitted edits"
exits "no argument" 2 run_install
mkdir "$WORK/stub"; printf '#!/bin/sh\nexit 1\n' >"$WORK/stub/docker"; chmod +x "$WORK/stub/docker"
new_repo "$WORK/new"
without_docker() { (PATH=$WORK/stub:$PATH; run_install "$WORK/new"); }
exits "without Docker" 2 without_docker
same "nothing is written" "" "$(ls -A "$WORK/new" | grep -v '^\.git$')"
printf '#!/bin/sh\ncase "$*" in *" build"*) echo "no network"; exit 1 ;; "image inspect"*) exit 1 ;; esac\nexec %s "$@"\n' "$(command -v docker)" >"$WORK/stub/docker"
exits "the container can't be built" 2 without_docker
has "it says why" "$OUT" "no network"
same "and writes nothing" "" "$(ls -A "$WORK/new" | grep -v '^\.git$')"

section "When something fails halfway"
N=$WORK/new; mkdir "$N/.claude"; echo '{}' >"$N/.claude/settings.json"; chmod a-w "$N/.claude/settings.json"
if [ "$(id -u)" != 0 ]; then
  exits "a file that can't be written" 2 run_install "$N"
  chmod u+w "$N/.claude/settings.json"
  exits "running it again completes it" 0 run_install "$N"
  same "with everything" "" "$(platform_diff "$CLONE" "$N")"
  same "once" 1 "$(grep -c platform:begin "$N/AGENTS.md")"
else
  chmod u+w "$N/.claude/settings.json"; run_install "$N" >/dev/null
fi
printf '#!/bin/sh\nexit 4\n' >"$N/.agentize/project/commands/setup"
exits "a failing setup is reported" 1 run_install "$N"
has "with what to do" "$OUT" "run .agentize/bin/setup again"

U=$WORK/undo; new_repo "$U"; run_install "$U" >/dev/null; echo ours >"$U/.agentize/project/overview.md"; before=$(everything "$U"); (cd "$CLONE" && echo 5 >.agentize/new.md && git commit -qam fifth)
rm -f "$WORK"/stub/*; printf '#!/bin/sh\nfor to; do :; done\n[ "$to" != .agentize/lib ] || [ -e "%s/once" ] || { : >"%s/once"; exit 1; }\nexec %s "$@"\n' "$WORK" "$WORK" "$(command -v mv)" >"$WORK/stub/mv"; chmod +x "$WORK/stub/mv"
with_stub() { (PATH=$WORK/stub:$PATH; run_install "${1:-$U}"); }
exits "the new platform can't be written" 2 with_stub
same "the previous one is back, and our notes are still there" "$before" "$(everything "$U")"
mv "$WORK/stub/mv" "$WORK/mv.stub"
exits "running it again completes it" 0 run_install "$U"
same "with everything" "" "$(platform_diff "$CLONE" "$U")"
same "and our notes" ours "$(cat "$U/.agentize/project/overview.md")"
F=$WORK/undofirst; new_repo "$F"; rm "$WORK/once"
mv "$WORK/mv.stub" "$WORK/stub/mv"; exits "the same in a first install" 2 with_stub "$F"; rm "$WORK/stub/mv"
same "nothing of the platform is left" "" "$(ls -A "$F" | grep -x .agentize)"
exits "running it again completes it" 0 run_install "$F"
# A person deleted the platform and kept the notes.
(cd "$U/.agentize" && for name in $(ls -A); do [ "$name" = project ] || rm -r "$name"; done)
exits "only the notes are left" 0 run_install "$U"
same "the platform is back" "" "$(platform_diff "$CLONE" "$U")"
same "and the notes stayed" ours "$(cat "$U/.agentize/project/overview.md")"
# An interrupt while the root files are written.
I=$WORK/interrupted; new_repo "$I"; echo "our own text" >"$I/AGENTS.md"
printf '#!/bin/sh\nfor to; do :; done\ncase $to in AGENTS.md) sleep 0.1; kill -TERM $(ps -o ppid= -p $$) ;; esac\nexec %s "$@"\n' "$(command -v mv)" >"$WORK/stub/mv"; chmod +x "$WORK/stub/mv"
(PATH=$WORK/stub:$PATH; run_install "$I" >/dev/null)
has "an interrupt while a file is written loses nothing" "$(cat "$I/AGENTS.md")" "our own text"
same "and it finishes writing" "" "$(platform_diff "$CLONE" "$I")"

section "Started from a git hook or alias"
new_repo "$WORK/hooked"
in_hook() { (GIT_DIR=$WORK/repo/.git GIT_INDEX_FILE=$WORK/repo/.git/index GIT_WORK_TREE=$WORK/repo; export GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE; run_install "$WORK/hooked"); }
exits "git's variables don't matter" 0 in_hook
[ -d "$WORK/hooked/.agentize" ] && pass "it goes to the right repo" || fail "it goes to the right repo"
done_testing
