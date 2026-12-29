#!/bin/sh
# Step 5: pre-commit, with real commits.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/hooks.inc"

section "pre-commit"
ready repo
echo six >>app.js; git add app.js
exits "an ordinary commit" 0 commit
has "lint ran" "$OUT" "pass         lint"
echo seven >>app.js; printf 'x\n' >"a file.js"; git add -A; : >.git/linted
exits "a commit with a new file" 0 commit
same "lint got the staged code files" "a file.js,app.js" "$(sort .git/linted | paste -sd , -)"
echo x >notes.md; git add notes.md; : >.git/linted
exits "a commit without code" 0 commit
same "skips lint" "" "$(cat .git/linted)"
git rm -q "a file.js"; : >.git/linted
exits "a commit that only deletes" 0 commit
same "skips lint too" "" "$(cat .git/linted)"
echo "BAD" >>app.js; git add app.js; refused "lint findings" "app.js:8:BAD" "FAIL         lint"
echo x >.agentize/x; git add -A; refused "a platform file" "Where: .agentize/x"
echo x >.agentize/x; echo x >>.agentize/project/overview.md; git add -A; refused "a platform file together with a note" "Where: .agentize/x"
echo x >>.agentize/project/overview.md; git add -A; exits "a note alone is fine" 0 commit; git reset -q --hard HEAD~1
echo x >>db/migrations/001.sql; git add -A; refused "an old migration" "Where: db/migrations/001.sql"
echo "key = $(key)" >>app.js; git add -A; refused "a secret" "FAIL         secret" "Where: app.js:8"
grep -v platform:begin AGENTS.md >"$WORK/a"; cp "$WORK/a" AGENTS.md; git add -A; refused "a damaged platform block" "Where: AGENTS.md"
sed 's/^Onboarded: no$/Onboarded: yes/' AGENTS.md >"$WORK/a"; cp "$WORK/a" AGENTS.md; git add -A
exits "the Onboarded line can change" 0 commit
printf 'no header\n' >.agentize/project/areas/x.md; git add -A; refused "a note without a header" "Where: .agentize/project/areas/x.md"
fill area "About x" >.agentize/project/areas/x.md; git add -A
exits "an index that is out of date" 1 commit
has "names the command" "$OUT" "git add .agentize/project/areas/INDEX.md"
git add .agentize/project/areas/INDEX.md
exits "after that it can be committed" 0 commit
{ echo "BAD" >>app.js; echo "$(key)" >>notes.md; echo x >.agentize/x; printf 'x\n' >.agentize/project/areas/y.md; git add -A; }
refused "everything at once" "FAIL         lint" "FAIL         secret" "Where: .agentize/x" "Where: .agentize/project/areas/y.md"
echo eight >>app.js; git add app.js; echo nine >>app.js
exits "a file that is only partly staged" 0 commit
has "gives a warning" "$OUT" "changes that aren't staged"
exits "git commit -a" 0 git commit -qam rest
echo ten >>app.js; echo x >other.js; git add other.js
exits "git commit <path>" 0 git commit -qm only app.js
same "commits only that" "A  other.js" "$(git status --porcelain)"
exits "git commit --amend" 0 git commit -q --amend -m again
good=$(cat .agentize/project/commands/lint)
direct() { .agentize/git-hooks/pre-commit 2>&1; }
command_file lint 'env >.git/env; exit 0'; echo x >>app.js; git add -A
exits "lint" 0 commit
same "gets none of git's variables" "" "$(grep -E '^(GIT_(DIR|INDEX_FILE)|PLATFORM)=' .git/env)"
# The settings of the main branch say what is documentation.
echo 'documentation: **' >>.agentize/project/settings; rm .git/env; echo x >>app.js; git add -A
exits "with a changed documentation setting" 0 commit
[ -f .git/env ] && pass "lint still runs" || fail "lint still runs"
# Lint gets 500 files at a time. The first part has a finding, and the last says 69 or nothing.
mkdir many; i=100; while [ $i -lt 700 ]; do echo x >many/$i.js; i=$((i + 1)); done; git add -A
command_file lint 'for f; do case $f in many/100.js) echo "found $f"; exit 1 ;; esac; done; exit 0'
exits "a finding in an earlier part" 1 direct
has "is shown" "$OUT" "found many/100.js"
command_file lint 'for f; do case $f in many/100.js) echo "found $f"; exit 1 ;; esac; done; exit 69'
exits "also if a later part is unavailable" 1 direct
git reset -q --hard; git clean -qfd
printf '#!/bin/sh\nexit 2\n' >"$WORK/broken"; chmod +x "$WORK/broken"; cp -p .agentize/bin/index "$WORK/index"
echo x >>app.js; git add app.js; cp "$WORK/broken" .agentize/bin/index
exits "a tool that broke gives exit code 2" 2 direct
has "and is named" "$OUT" "index stopped with exit code 2"
cp -p "$WORK/index" .agentize/bin/index; git reset -q --hard
git update-index --skip-worktree AGENTS.md; echo x >>app.js; git add app.js
exits "a file that git leaves out of the folder" 0 commit
git update-index --no-skip-worktree AGENTS.md
printf '%s\n' "$good" >.agentize/project/commands/lint; git add -A; commit >/dev/null
command_file lint 'exit 69'; echo x >>app.js; git add -A
exits "lint is unavailable" 0 commit
has "it isn't checked" "$OUT" "not checked  lint"
command_file lint 'exit 78'; echo x >>app.js; git add -A
refused "lint isn't filled in" "lint isn't filled in"
git switch -q main; echo x >>app.js; git add -A; refused "on the main branch" "this commits to the main branch"
git switch -q work
mkdir "$WORK/stub"; printf '#!/bin/sh\nexit 1\n' >"$WORK/stub/docker"; chmod +x "$WORK/stub/docker"
echo y >>app.js; git add -A
without_docker() { (PATH=$WORK/stub:$PATH; commit); }
exits "without Docker nothing is committed" 1 without_docker
has "with the fix" "$OUT" "Start Docker"
git reset -q --hard
git config platform.develop true
echo x >.agentize/x; echo BAD >>app.js; git add -A
exits "while the platform is developed, its files can change, and lint doesn't run" 0 commit
echo "$(key)" >>app.js; git add -A; refused "but secrets are still found" "FAIL         secret"
git reset -q --hard HEAD~1; git config --unset platform.develop
same "no hook leaves files behind" "" "$(ls .git/agentize/tmp)"


done_testing
