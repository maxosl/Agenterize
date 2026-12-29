# Shared by the tests of the git hooks. Source it after lib.sh.
real=$(cat "$GIT_CONFIG_GLOBAL")

fill() { sed "s|^description:.*|description: $2|; s|^prefix:.*|prefix: ${3:-ORD}|; s|^- ABC-|- ${3:-ORD}-|; /^- [A-Z]*-[0-9]/s|<[^<>]*>|some text|g" ".agentize/templates/$1.md"; }
command_file() { printf '#!/bin/sh\n%s\n' "$2" >".agentize/project/commands/$1" && chmod +x ".agentize/project/commands/$1"; }
# A repo with the platform, a finished onboarding, and hooks on. lint complains about "BAD".
ready() {
  R=$WORK/$1
  new_repo "$R" && add_platform "$R" && cd "$R" || exit 1
  printf '\nOnboarded: no\n' >>AGENTS.md
  command_file setup 'exit 0'
  command_file lint 'printf "%s\n" "$@" >>.git/linted; bad=0; for f; do grep -n BAD "$f" | sed "s|^|$f:|" && bad=1; done; exit $bad'
  sed -i.bak 's/&& bad=1/| grep . \&\& bad=1/' .agentize/project/commands/lint && rm .agentize/project/commands/lint.bak
  printf 'one\ntwo\nthree\nfour\nfive\n' >app.js
  printf 'create table a\n' | put db/migrations/001.sql
  git add -A && git commit -qm start && .agentize/bin/setup >"$WORK/setup.log" 2>&1 || { cat "$WORK/setup.log"; exit 1; }
  git switch -qc work
}
commit() { git commit -m "${1:-x}" 2>&1; }
# refused <name> <parts of the message>...: the commit is refused. Then everything is undone.
refused() {
  local name=$1; shift
  exits "$name: refused" 1 commit
  for part in "$@"; do has "$name: says $part" "$OUT" "$part"; done
  git reset -q --hard; git clean -qfd
}
key() { printf 'AKIA%s\n' "Z7QHTX2MWK4LPN5V"; }
