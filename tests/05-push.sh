#!/bin/sh
# Step 5: pre-push, and what install adds.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/hooks.inc"

section "What install adds can be committed and pushed with all hooks on"
R=$WORK/target; new_repo "$R"; cd "$R" || exit 1
printf 'bin/\nlib/\n' >.gitignore; echo x >app.js; git add -A; git commit -qm start
git init -q --bare "$WORK/target.git"; git remote add origin "$WORK/target.git"; git push -q -u origin main
git switch -qc add-platform
add_platform "$R"; .agentize/bin/setup >/dev/null 2>&1; .agentize/bin/doctor >/dev/null || fail "doctor should be ready"
git add -A
exits "the commit" 0 commit platform
same "nothing is missing, although bin/ and lib/ are ignored" "" "$(cd "$SOURCE" && find .agentize -type f | sort | (cd "$R" && while IFS= read -r f; do git ls-files --error-unmatch "$f" >/dev/null 2>&1 || echo "$f"; done))"
exits "the push" 0 git push -q -u origin add-platform
git clone -q -b add-platform "$WORK/target.git" "$WORK/other" && cd "$WORK/other"
exits "another clone is complete" 0 .agentize/bin/setup

section "pre-push"
ready push
git init -q --bare "$WORK/push.git"; git remote add origin "$WORK/push.git"; git push -q --no-verify origin main; git fetch -q
push() { git push "$@" 2>&1; }
# A stand-in, because this only tests the hook: it says what .git/say holds.
stub_verify() { mv .agentize/bin/verify "$WORK/verify" 2>/dev/null; mkdir -p .agentize/bin; printf '#!/bin/sh\necho judged >>.git/judged\nenv >.git/env\nexit $(cat .git/say)\n' >.agentize/bin/verify; chmod +x .agentize/bin/verify; }
stub_verify
git switch -qc notes; echo x >notes.md; git add notes.md; git commit -qm notes
exits "a change without code" 0 push origin notes
same "needs no verify" "" "$(cat .git/judged 2>/dev/null)"
git switch -qc code; echo x >>app.js; git add app.js; git commit -qm code
echo 1 >.git/say
git tag t1
exits "a tag that is pushed to a branch" 1 push origin t1:refs/heads/fromtag
git tag -d t1 >/dev/null
line="refs/heads/code $(git rev-parse HEAD) refs/heads/code 0000000000000000000000000000000000000000"
direct() { printf "$1" "$line" | .agentize/git-hooks/pre-push origin url 2>&1; }
exits "a last line without a line break" 1 direct '%s'
echo 2 >.git/say
exits "a broken verify gives exit code 2" 2 direct '%s\n'
echo 1 >.git/say
exits "with git's variables around" 1 sh -c "GIT_DIR='$R/.git' GIT_INDEX_FILE=/nowhere git push origin code"
same "verify gets none of git's variables" "" "$(grep -E '^GIT_(DIR|INDEX_FILE)=' .git/env)"
exits "code without a verdict" 1 push origin code
has "names the branch" "$OUT" "code: verify says this change isn't done"
echo 2 >.git/say
exits "verify is broken" 1 push origin code
echo 0 >.git/say
exits "verify says done" 0 push origin code
git tag v1; exits "a tag" 0 push origin v1
git notes add -m note; exits "git's notes" 0 push origin refs/notes/commits
exits "a deletion" 0 push origin --delete code
version=$(PLATFORM=$PWD/.agentize sh -c '. "$PLATFORM/lib/common.sh"; start test; code_version HEAD "$(change_base HEAD)"')
mkdir -p .git/agentize/verdicts; echo done >".git/agentize/verdicts/$version"; : >.git/judged
exits "a saved verdict is enough" 0 push origin code
same "verify doesn't run" "" "$(cat .git/judged)"
git switch -qc second; echo y >>app.js; git add app.js; git commit -qm second; git switch -q code
exits "another branch than the current one" 1 push origin second
has "says what to do" "$OUT" "Check out second and run .agentize/bin/verify"
exits "one good and one bad branch" 1 push origin code:refs/heads/code2 second
git switch -q --detach second; echo 0 >.git/say
exits "a detached head" 0 push origin HEAD:refs/heads/third
git config platform.develop true; git switch -q second; echo z >>app.js; git add app.js; git commit -qm more; echo 1 >.git/say
exits "while the platform is developed every push is allowed" 0 push origin second

section "Without the platform's files"
git config --unset platform.develop
echo q >>app.js
mv .agentize "$WORK/moved"
exits "a commit isn't let through" 1 git commit -qam x
has "it says why" "$(git commit -qam x 2>&1)" "nothing was checked"
exits "nor is a push from another folder" 1 git --git-dir="$R/.git" push origin second
git update-ref refs/heads/plain "$(git commit-tree -m start "$(git mktree </dev/null)")"; git symbolic-ref HEAD refs/heads/plain; git read-tree HEAD; echo x >plain.txt; git add plain.txt
exits "but a branch without the platform is fine" 0 git commit -qm plain

done_testing
