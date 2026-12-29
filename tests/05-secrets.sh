#!/bin/sh
# Step 5: the secret scan in pre-commit, and merges.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/hooks.inc"

ready repo
section "Secrets, whatever git's settings are"
hidden() {
  printf '%s\n' "$2" >>"$GIT_CONFIG_GLOBAL"
  echo "$(key)" >>app.js; git add -A; refused "$1" "FAIL         secret" "Where: app.js"
  printf '%s\n' "$real" >"$GIT_CONFIG_GLOBAL"
}
hidden "diff.mnemonicPrefix" "[diff]
  mnemonicPrefix = true"
hidden "diff.noprefix" "[diff]
  noprefix = true"
hidden "color.ui=always" "[color]
  ui = always"
hidden "diff.external" "[diff]
  external = true"
hidden "diff.orderFile and wordRegex" "[diff]
  wordRegex = .
  interHunkContext = 10
  context = 9"
printf '*.js -diff\n' >.gitattributes; git add -A; commit >/dev/null
echo "$(key)" >>app.js; git add -A; refused "a -diff attribute" "FAIL         secret" "Where: app.js"
printf '*.js diff=x\n' >.gitattributes; git add -A; commit >/dev/null; git config diff.x.textconv true
echo "$(key)" >>app.js; git add -A; refused "a textconv filter" "FAIL         secret" "Where: app.js"
git config --unset diff.x.textconv
printf '*.ps1 text working-tree-encoding=UTF-16LE-BOM eol=CRLF\n' >.gitattributes; git add -A; commit >/dev/null
{ printf '\377\376'; printf 'x = %s\n' "$(key)" | sed 's/$/\r/' | iconv -f UTF-8 -t UTF-16LE; } >x.ps1; git add -A
refused "a working-tree-encoding" "FAIL         secret" "Where: x.ps1"
printf '*.js filter=hide\n' >.gitattributes; git add -A; commit >/dev/null
git config filter.hide.smudge "sed s/AKIA/xxxx/"; git config filter.hide.clean cat
echo "$(key)" >>app.js; git add -A; refused "a smudge filter" "FAIL         secret" "Where: app.js"
git config --remove-section filter.hide; rm -f .gitattributes; git add -A; commit >/dev/null
seq 1 40 >long.js; git add -A; commit >/dev/null
sed 's/^2$/two/' long.js >"$WORK/l"; { cat "$WORK/l"; key; } >long.js; git add -A
export GIT_DIFF_OPTS=-u3; refused "GIT_DIFF_OPTS" "FAIL         secret" "Where: long.js:41"; unset GIT_DIFF_OPTS
git switch -q main; echo "old $(key)" >old.js; git add -A; git commit -qm old --no-verify; git switch -q work; git merge -q main 2>/dev/null
sed 's/^old/older/' old.js >"$WORK/o"; echo new >>old.js; git add -A
exits "an old secret in a touched file doesn't block" 0 commit
git mv old.js moved.js
exits "nor does moving it" 0 commit
echo "$(key) betterleaks:allow" >>app.js; git add -A
exits "a marked false alarm" 0 commit

section "A merge with conflicts from the main branch"
ready merge
echo work >>app.js; git commit -qam work
git switch -q main
echo main >>app.js; printf 'create table b\n' >db/migrations/002.sql; echo "x BAD" >late.js; echo x >.agentize/update; echo "$(key)" >leak.js
fill area "From main" >.agentize/project/areas/main.md; .agentize/bin/index >/dev/null
git add -A; git commit -qm main --no-verify; git switch -q work
git merge main >/dev/null 2>&1 && fail "the merge should have conflicts"
printf 'both\n' >app.js; git add -A; : >.git/linted
exits "it can be committed" 0 commit merge
same "lint got only what differs from the main branch" "app.js" "$(cat .git/linted)"
git switch -q main; printf 'create table c\n' >db/migrations/003.sql; echo again >>app.js; git add -A; git commit -qm more --no-verify; git switch -q work
git merge main >/dev/null 2>&1; printf 'both\n' >app.js; echo "-- edited" >>db/migrations/003.sql; git add -A
refused "but not with an edit to one of its migrations" "Where: db/migrations/003.sql"


done_testing
