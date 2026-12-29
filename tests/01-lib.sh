#!/bin/sh
# Step 1: shared code, formats and the code version.
. "$(dirname "$0")/lib.sh"

# in_repo <repo> <script>: runs shell code with common.sh loaded, in shell $SH.
in_repo() {
  local repo=$1
  shift
  # shellcheck disable=SC2086
  (cd "$repo" && PLATFORM=$repo/.agentize $SH -c '
    set -u
    . "$PLATFORM/lib/common.sh"; start test; eval "$1"' sh "$1")
}

R=$WORK/repo
new_repo "$R"
mkdir "$R/.agentize" && cp -R "$SOURCE/.agentize/lib" "$R/.agentize/"
put "$R/src/app.js" <<'END'
one
END
put "$R/src/with space é.js" <<'END'
two
END
put "$R/README.md" <<'END'
readme
END
git -C "$R" add -A && git -C "$R" commit -qm base
git -C "$R" checkout -qb work

add_project() {
  put "$R/.agentize/project/specs/order/spec.md" <<'END'
---
description: Orders
prefix: ABC
status: active
---
status: this line is text
## Criteria
- ABC-1: Works
END
  put "$R/.agentize/project/specs/group/two/spec.md" <<'END'
---
description: Two
prefix: TWO
status: active
---
## Criteria
- TWO-1: Works
END
  printf '#!/bin/sh\nexit 0\n' | put "$R/.agentize/project/commands/test"
  printf '# nothing\n' | put "$R/.agentize/project/settings"
  printf 'note\n' | put "$R/.agentize/project/areas/a.md"
}
commit() { git -C "$R" add -A && git -C "$R" commit -qm "$1"; }
version() { in_repo "$R" "code_version HEAD main"; }

patterns() {
  local label="$SH, $AWK"
  same "patterns ($label)" "a.md docs/B.MDX LICENSE sub/LICENSE.txt c.rst d.adoc|db/migrations/1.sql migrations/x/2.sql" "$(
    in_repo "$R" '
      match() { re=$(pattern "$1"); for p in a.md docs/B.MDX LICENSE sub/LICENSE.txt c.rst d.adoc a.mdc src/license.go src/x.c db/migrations/1.sql migrations/x/2.sql amigrations/1.sql; do
        printf "%s\n" "$p"; done | RE=$re cawk "tolower(\$0) ~ ENVIRON[\"RE\"]" | tr "\n" " " | sed "s/ $//"; }
      match "$S_DOCUMENTATION"; printf "|"; match "$S_MIGRATIONS"')"
  same "one star stops at a slash ($label)" "a/x.c" "$(in_repo "$R" 're=$(pattern "a/*.c"); printf "%s\n" a/x.c a/b/x.c a/xxc a/x.c.d | RE=$re cawk "\$0 ~ ENVIRON[\"RE\"]"')"
  same "special characters are plain text ($label)" 'a+(b)[c]{1}^$|\.x' "$(in_repo "$R" 're=$(pattern "a+(b)[c]{1}^\$|\\.x"); printf "%s\n" "a+(b)[c]{1}^\$|\\.x" "aab" | RE=$re cawk "\$0 ~ ENVIRON[\"RE\"]"')"
  same "no pattern matches nothing ($label)" "" "$(in_repo "$R" 're=$(pattern ""); printf "%s\n" a b/c | RE=$re cawk "\$0 ~ ENVIRON[\"RE\"]"')"
}

settings() {
  local label="$SH, $AWK"
  printf '# a comment\n\nindex-entries: 5\nmain-branch: trunk\ndocumentation: docs/**, *.txt: x\n' >"$WORK/settings"
  same "settings are read ($label)" "5 200 trunk docs/**, *.txt: x" "$(in_repo "$R" "settings_load '$WORK/settings'; echo \"\$S_INDEX_ENTRIES \$S_AGENTS_LINES \$S_MAIN_BRANCH \$S_DOCUMENTATION\"")"
  printf 'index-entries: 5\nindex-entries: 30\nagents-lines: 9\n' >"$WORK/settings"
  same "only changed settings are listed ($label)" "agents-lines: 9" "$(in_repo "$R" "settings_load '$WORK/settings'; settings_changed")"
  for bad in 'colour: red' 'index-entries: many' 'index-entries: 0' 'finish-refusals: -1' 'no colon' 'index-entries:5'; do
    printf '# first\n%s\n' "$bad" >"$WORK/settings"
    has "bad setting names its line: $bad ($label)" "$(in_repo "$R" "settings_load '$WORK/settings' && echo accepted; echo \"\$SETTINGS_ERROR\"")" ".agentize/project/settings line 2: "
  done
}

results() {
  local label="$SH, $AWK" out
  out=$(in_repo "$R" 'check pass one "" "fine" ""; check fail "two" "a \"b\" \\ c" "tab	and
newline" "do it"; check unchecked three "" "no" ""; report demo; echo "exit $?"; cat "$STATE/results/demo.json"')
  has "a failure fails the report ($label)" "$out" "exit 1"
  has "a failure prints its fix ($label)" "$out" "             Fix:   do it"
  same "the JSON is valid ($label)" "demo fail 3 a \"b\" \\ c|tab and newline" "$(printf '%s\n' "$out" | sed -n '/^{/,$p' |
    python3 -c 'import json,sys; d=json.load(sys.stdin); c=d["checks"]; print(d["tool"], d["outcome"], len(c), c[1]["where"]+"|"+c[1]["message"])')"
  in_repo "$R" 'broke "it broke" "mend it"' >/dev/null 2>&1
  same "a broken tool exits 2 ($label)" 2 $?
  same "a broken tool says so in its result ($label)" "error" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["outcome"])' "$R/.git/agentize/results/test.json")"
  same "nothing is left in tmp ($label)" "" "$(ls "$R/.git/agentize/tmp")"
}

versions() {
  VERSIONS="$VERSIONS$(version)$(printf ' ')$(in_repo "$R" "code_version HEAD~1 main")
"
}

git_versions() {
  same "version_ge ($SH, $AWK)" "yes no yes yes no" "$(in_repo "$R" 'v() { if version_ge "$1" "$2"; then printf "yes "; else printf "no "; fi; }; v 2.31.0 2.31; v 2.30.9 2.31; v v5.1.4 2; v "git version 2.53.0 (Apple Git-1)" 2.31; v 1.29 2' | sed 's/ $//')"
}

section "Patterns, settings, results"
each_shell patterns
each_shell settings
each_shell results
each_shell git_versions

section "Code version"
SH=sh
base=$(version)
add_project
commit project
with_project=$(version)
printf 'new\n' >"$R/README.md"; printf 'x\n' >>"$R/.agentize/project/areas/a.md"; printf 'x\n' >"$R/.agentize/project/specs/order/plan.md"
printf 'x\n' >"$R/.agentize/extra"; printf '{}\n' >"$R/opencode.json"; printf 'x\n' >"$R/AGENTS.md"
commit notes
same "notes, documents and the platform's files don't change it" "$with_project" "$(version)"
sed 's/^status: active$/status: finished/' "$R/.agentize/project/specs/order/spec.md" >"$WORK/x" && cp "$WORK/x" "$R/.agentize/project/specs/order/spec.md"
commit finished
same "marking a spec finished doesn't change it" "$with_project" "$(version)"

changes() { # <name> <file> <text>
  cp "$R/$2" "$WORK/saved"
  printf '%s\n' "$3" >>"$R/$2"
  commit "$1"
  if [ "$(version)" != "$with_project" ]; then pass "$1 changes it"; else fail "$1 changes it"; fi
  cp "$WORK/saved" "$R/$2"
  commit "undo $1"
  same "undoing it brings the version back" "$with_project" "$(version)"
}
changes "code" "src/with space é.js" more
changes "a criterion" .agentize/project/specs/group/two/spec.md "- TWO-2: More"
changes "text that looks like a status" .agentize/project/specs/order/spec.md "status: more"
changes "a command" .agentize/project/commands/test "exit 1"
changes "a setting" .agentize/project/settings "index-entries: 7"
chmod +x "$R/src/app.js"; commit mode
if [ "$(version)" != "$with_project" ]; then pass "a file's mode changes it"; else fail "a file's mode changes it"; fi
chmod -x "$R/src/app.js"; commit "mode back"

section "The change"
same "installing and filling in .agentize/project/ doesn't touch code" no "$(in_repo "$R" 'if touches_code main HEAD; then echo yes; else echo no; fi')"
printf 'x\n' >>"$R/src/app.js"; commit code
same "code does" yes "$(in_repo "$R" 'if touches_code main HEAD; then echo yes; else echo no; fi')"
same "the changed files" "src/app.js" "$(in_repo "$R" 'touches_code main HEAD; cat "$SCRATCH/changed.code"')"

section "Uncommitted files"
printf 'more\n' >>"$R/src/app.js"; printf 'new\n' >"$R/src/new.js"
before=$(git -C "$R" status --porcelain; cat "$R/.git/index" | cksum; find "$R/.git/objects" -type f | wc -l)
uncommitted=$(in_repo "$R" 'tree=$(worktree_tree "$SCRATCH/wt"); GIT_ALTERNATE_OBJECT_DIRECTORIES=$(as_alternate "$SCRATCH/wt/objects"); export GIT_ALTERNATE_OBJECT_DIRECTORIES; code_version "$tree" main')
same "reading them changes nothing" "$before" "$(git -C "$R" status --porcelain; cat "$R/.git/index" | cksum; find "$R/.git/objects" -type f | wc -l)"
commit new
same "they have the version they get once committed" "$(version)" "$uncommitted"

section "Every shell and awk gives the same version"
VERSIONS=
each_shell versions
same "one result" 1 "$(printf '%s' "$VERSIONS" | sort -u | wc -l | tr -d ' ')"
has "and it is a hash" "$(version)" "$(printf '%s' "$VERSIONS" | head -n 1 | cut -d ' ' -f 1)"
same "the version is a full hash" 40 "$(version | tr -d '\n' | wc -c | tr -d ' ')"

section "A linked worktree"
git -C "$R" worktree add -q "$WORK/linked tree" -b linked
main_version=$(version)
same "same version there" "$main_version" "$(in_repo "$WORK/linked tree" 'code_version HEAD main')"
same "its own state folder" "$R/.git/worktrees/linked-tree/agentize" "$(in_repo "$WORK/linked tree" 'echo "$STATE"' | sed 's/linked tree/linked-tree/')"
linked() {
  same "same version there ($SH, $AWK)" "$main_version" "$(in_repo "$WORK/linked tree" 'code_version HEAD main')"
}
each_shell linked

section "The main branch"
M=$WORK/mainref
new_repo "$M"
mkdir "$M/.agentize" && cp -R "$SOURCE/.agentize/lib" "$M/.agentize/"
ref() { in_repo "$M" 'need_settings; main_ref && main_name "$(main_ref)" || echo none' | tr '\n' ' ' | sed 's/ $//'; }
same "none before the first commit" none "$(ref)"
git -C "$M" add -A && git -C "$M" commit -qm one
same "local main" "refs/heads/main main" "$(ref)"
git -C "$M" branch -m main master
same "local master" "refs/heads/master master" "$(ref)"
git clone -q --bare "$M" "$WORK/remote.git"
git -C "$M" remote add up "$WORK/remote.git" && git -C "$M" fetch -q up
same "the only remote" "refs/remotes/up/master master" "$(ref)"
git -C "$M" remote add origin "$WORK/remote.git"
same "origin is preferred, and nothing is fetched" "refs/heads/master master" "$(ref)"
git -C "$M" push -q origin master:release/1 master:master && git -C "$M" fetch -q origin
same "origin's master" "refs/remotes/origin/master master" "$(ref)"
git -C "$M" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/release/1
same "origin's HEAD" "refs/remotes/origin/release/1 release/1" "$(ref)"
mkdir "$M/.agentize/project" && echo 'main-branch: trunk' >"$M/.agentize/project/settings"
git -C "$M" branch trunk
same "the setting, local" "refs/heads/trunk trunk" "$(ref)"
git -C "$M" push -q origin trunk && git -C "$M" fetch -q origin
same "the setting, remote" "refs/remotes/origin/trunk trunk" "$(ref)"

section "What git can hide"
W=$WORK/hidden
new_repo "$W"
mkdir "$W/.agentize" && cp -R "$SOURCE/.agentize/lib" "$W/.agentize/"
printf 'v10\n' | put "$W/src/a.js"
printf 'some text that git would recognise after a rename\n' | put "$W/src/old name.js"
new_repo "$WORK/sub" && git -C "$WORK/sub" commit -q --allow-empty -m one
git -C "$W" -c protocol.file.allow=always submodule --quiet add "$WORK/sub" lib/sub 2>/dev/null
git -C "$W" add -A && git -C "$W" commit -qm base && git -C "$W" checkout -qb work
hidden() { in_repo "$W" 'if touches_code main HEAD; then tr "\n" " " <"$SCRATCH/changed.code"; else echo no; fi'; }
again() { git -C "$W" checkout -q -f -B work main; }
READ_A='tree=$(worktree_tree "$SCRATCH/wt"); GIT_ALTERNATE_OBJECT_DIRECTORIES=$(as_alternate "$SCRATCH/wt/objects") git cat-file blob "$tree:src/a.js"'

for try in 1 2 3; do
  printf 'v1%s\n' "$try" >"$W/src/a.js"; git -C "$W" add src/a.js; printf 'w1%s\n' "$try" >"$W/src/a.js"
  sleep 1.1
  same "an edit right after the index was written is seen ($try)" "w1$try" "$(in_repo "$W" "$READ_A")"
done
again; git -C "$W" mv "src/old name.js" src/new.js; git -C "$W" commit -qm rename
same "a rename lists both names" "src/new.js src/old name.js " "$(hidden)"
again; git -C "$W" rm -q src/a.js; git -C "$W" commit -qm delete
same "a deleted file is part of the change" "src/a.js " "$(hidden)"
again; git -C "$W/lib/sub" commit -q --allow-empty -m two
git -C "$W" config -f .gitmodules submodule.lib/sub.ignore all; git -C "$W" config diff.ignoreSubmodules all
git -C "$W" update-index --cacheinfo "160000,$(git -C "$W/lib/sub" rev-parse HEAD),lib/sub"
git -C "$W" commit -qm submodule
has "a submodule can't be hidden" "$(hidden)" "lib/sub"
again; printf 'Text\n' | put "$W/docs/GUIDE.MD"; printf 'x\n' >"$W/LICENSE"; git -C "$W" add docs LICENSE; git -C "$W" commit -qm docs
same "documents aren't code, in any case" no "$(hidden)"
again; printf 'documentation: **\n' | put "$W/.agentize/project/settings"; printf 'x\n' >"$W/src/a.js"; git -C "$W" add .agentize/project src; git -C "$W" commit -qm exempt
same "a branch can't exempt itself" "src/a.js " "$(hidden)"
before=$(in_repo "$W" 'code_version HEAD main'); printf 'y\n' >"$W/src/a.js"; git -C "$W" commit -qam more
if [ "$before" != "$(in_repo "$W" 'code_version HEAD main')" ]; then pass "nor hide code from the version"; else fail "nor hide code from the version"; fi

section "Inside a git hook"
again
cat >"$W/.git/hooks/pre-commit" <<'END'
#!/bin/sh
PLATFORM=$PWD/.agentize
. "$PLATFORM/lib/common.sh"
start test
{ git diff --cached --name-only; forget_git_env; echo then; git diff --cached --name-only
  env | grep '^GIT_\(DIR\|INDEX_FILE\|PREFIX\|WORK_TREE\)='; } >"$PWD/.git/seen"
exit 0
END
chmod +x "$W/.git/hooks/pre-commit"
printf 'z\n' >"$W/src/a.js"; git -C "$W" commit -qam hook
same "staged files are read from git's index, then its variables are dropped" "src/a.js then " "$(tr '\n' ' ' <"$W/.git/seen")"
rm "$W/.git/hooks/pre-commit"

section "Odd places and names"
C="$WORK/a:b \"c"
new_repo "$C" && cp -R "$W/.agentize" "$C/" && printf 'x\n' | put "$C/src/a.js" && git -C "$C" add -A && git -C "$C" commit -qm one
printf 'colon\n' >"$C/src/a.js"
same "a colon and a quote in the repo's path" colon "$(in_repo "$C" "$READ_A")"
in_repo "$R" 'check fail bytes "$(printf "b\351t.js")" "é" ""; write_json bytes fail'
same "a name that isn't UTF-8 still gives valid JSON" "b?t.js" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["checks"][0]["where"])' "$R/.git/agentize/results/bytes.json")"
same "unchecked isn't a failure" pass "$(in_repo "$R" 'check unchecked a "" b ""; outcome')"
same "the user's variables aren't changed for other programs" "" "$(export STATE=mine SCRATCH=mine TOOL_LOG=mine; in_repo "$R" 'env | grep "^\(STATE\|SCRATCH\|TOOL_LOG\)="')"

section "Interrupts"
interrupts() {
  local signal pid
  for signal in INT TERM; do
    # A background job ignores INT, so Python turns it on again.
    # shellcheck disable=SC2086
    (cd "$R" && PLATFORM=$R/.agentize exec python3 -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
os.execvp(sys.argv[1], sys.argv[1:])' $SH -c '. "$PLATFORM/lib/common.sh"; start slow; : >"$STATE/began"; while :; do sleep 0.1; done') &
    pid=$!
    while [ ! -e "$R/.git/agentize/began" ]; do sleep 0.05; done
    rm "$R/.git/agentize/began"
    kill -"$signal" "$pid"; wait "$pid" 2>/dev/null
    same "$signal cleans up ($SH, $AWK)" "" "$(ls "$R/.git/agentize/tmp")"
    has "$signal looks like an error ($SH, $AWK)" "$(cat "$R/.git/agentize/results/slow.json")" '"outcome": "error"'
  done
}
each_shell interrupts

section "Failures"
exits "an unknown commit is an error, not \"no code\"" 2 in_repo "$R" 'touches_code main 1111111111111111111111111111111111111111'
exits "so is an unknown name" 2 in_repo "$R" 'touches_code main nosuch'
L=$WORK/missing
new_repo "$L" && cp -R "$W/.agentize" "$L/"
printf -- '---\nprefix: AAA\n---\n' | put "$L/.agentize/project/specs/a/spec.md"; printf 'index-entries: 9\n' >"$L/.agentize/project/settings"
git -C "$L" add -A; git -C "$L" commit -qm specs
lose() { blob=$(git -C "$L" rev-parse "HEAD:$1"); rm -f "$L/.git/objects/$(echo "$blob" | cut -c 1-2)/$(echo "$blob" | cut -c 3-)"; }
lose .agentize/project/specs/a/spec.md
exits "a spec that can't be read is an error" 2 in_repo "$L" 'code_version HEAD main'
lose .agentize/project/settings
exits "settings that can't be read are an error" 2 in_repo "$L" 'need_settings HEAD'
printf 'x' >"$R/src/$(printf 'a\nb').js"; git -C "$R" add -A; git -C "$R" commit -qm newline
exits "a line break in a file name is an error" 2 in_repo "$R" 'code_version HEAD main'
has "and it is named" "$OUT" "line break"
git clone -q --depth 1 "file://$R" "$WORK/shallow" 2>/dev/null
git -C "$WORK/shallow" remote set-branches origin main && git -C "$WORK/shallow" fetch -q --depth 1 origin main
git -C "$WORK/shallow" remote set-head origin -d
exits "a shallow clone without a merge base fails" 2 in_repo "$WORK/shallow" 'change_base HEAD'
has "and suggests a fetch" "$OUT" "git fetch --unshallow"

done_testing
