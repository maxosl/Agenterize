# Helpers for the test scripts. Each script sources this file from the repo root.

SH=sh
SOURCE=$(cd "$(dirname "$0")/.." && pwd -P)
WORK=$(mktemp -d "${TEST_ROOT:-${TMPDIR:-/tmp}}/platform-tests.XXXXXX")
WORK=$(cd "$WORK" && pwd -P)
PASSED=0
FAILED=0
TAB=$(printf '\t')

# Tests never use the person's own git settings, and never wait for input.
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
cat >"$GIT_CONFIG_GLOBAL" <<'END'
[user]
  name = Test
  email = test@example.com
[init]
  defaultBranch = main
[advice]
  detachedHead = false
END

clean() { chmod -R u+rwX "$WORK" 2>/dev/null; rm -rf "$WORK"; }
trap 'clean' EXIT
trap 'exit 130' INT TERM

section() { printf '\n== %s\n' "$1"; }
pass() { PASSED=$((PASSED + 1)); [ -z "${VERBOSE:-}" ] || printf 'ok    %s\n' "$1"; }
fail() { FAILED=$((FAILED + 1)); printf 'FAIL  %s\n' "$1"; [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/      /'; }

# same <name> <expected> <actual>
same() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2
actual:   $3"; fi; }
# has <name> <text> <part>, lacks <name> <text> <part>
has() { case $2 in *"$3"*) pass "$1" ;; *) fail "$1" "missing: $3
in: $2" ;; esac; }
lacks() { case $2 in *"$3"*) fail "$1" "unexpected: $3
in: $2" ;; *) pass "$1" ;; esac; }
# succeeds <name> <command>..., exits <name> <code> <command>...
exits() {
  local name=$1 want=$2 got out
  shift 2
  out=$("$@" 2>&1) && got=0 || got=$?
  OUT=$out
  if [ "$got" = "$want" ]; then pass "$name"; else fail "$name" "expected exit $want, got $got
$out"; fi
}
succeeds() { local name=$1; shift; exits "$name" 0 "$@"; }

done_testing() {
  printf '%s: %s passed, %s failed\n' "$(basename "$0")" "$PASSED" "$FAILED"
  [ "$FAILED" -eq 0 ]
}

# Every shell and awk the scripts have to work with, if this machine has them.
# each_shell <function>: calls it with SH set to the shell and PATH leading to the awk.
each_shell() {
  local sh awk old=$PATH
  for awk in mawk busybox gawk original-awk; do
    command -v "$awk" >/dev/null 2>&1 || continue
    mkdir -p "$WORK/awk-$awk"
    ln -sf "$(command -v "$awk")" "$WORK/awk-$awk/awk"
    for sh in ${TEST_SHELLS:-dash "bash --posix" "busybox sh"}; do
      command -v "${sh%% *}" >/dev/null 2>&1 || continue
      SH=$sh AWK=$awk
      PATH=$WORK/awk-$awk:$old
      "$1"
      PATH=$old
    done
  done
}

# new_repo <folder>: an empty repo on main.
new_repo() { mkdir -p "$1" && git -C "$1" init -q; }

# put <file>: writes standard input to a file, creating its folder.
put() { mkdir -p "$(dirname "$1")" && cat >"$1"; }

# add_platform <repo>: copies the platform's files into a repo, without install.
add_platform() {
  cp -R "$SOURCE/.platform" "$1/.platform"
  if [ -d "$SOURCE/.platform/templates/project" ]; then cp -R "$SOURCE/.platform/templates/project" "$1/project"; fi
  if [ -d "$SOURCE/.platform/adapters" ]; then cp -R "$SOURCE/.platform/adapters/." "$1/"; fi
}
