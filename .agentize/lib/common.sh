# Shared by every platform script. Source it, then call `start <tool>`.
# Before sourcing, set PLATFORM to the absolute path of the .agentize folder.
#
# Written for POSIX sh plus `local`, and POSIX awk.

# If the user exported one of these names, programs started from here would inherit the
# script's value. After unset they aren't exported.
unset TAB NL BAD_NEWLINE ROOT_FILES TOOL REPO_ROOT STATE SCRATCH TOOL_LOG CONTAINER CHILD RESULTS PLATFORM_TOOLS_TAG KEEP_LOG

_platform=$PLATFORM
unset PLATFORM
PLATFORM=$_platform

# These would change what cd and git diff do.
unset CDPATH GIT_DIFF_OPTS

TAB=$(printf '\t')
NL='
'
# Stands for a newline inside a path once a NUL-separated list has become lines.
BAD_NEWLINE=$(printf '\001')

# The platform's own files outside .agentize/. They aren't code.
ROOT_FILES='AGENTS.md CLAUDE.md .claude/settings.json .codex/hooks.json .cursor/hooks.json
.gemini/settings.json .agents/hooks.json .github/hooks/platform.json opencode.json .aider.conf.yml'

TOOL=platform
REPO_ROOT=
STATE=
SCRATCH=
TOOL_LOG=/dev/null
CONTAINER=
ONLY=
CHILD=

export GIT_TERMINAL_PROMPT=0

# ---------------------------------------------------------------- start and end

# start <tool>: finds the repo, goes to its root, and prepares results, log and SCRATCH.
start() {
  TOOL=$1
  REPO_ROOT=$(cd "$PLATFORM/.." && pwd -P) || broke "can't find the repo that contains $PLATFORM"
  cd "$REPO_ROOT" || broke "can't open $REPO_ROOT"
  start_state
}

# start_state: the same for the repo in the current folder.
start_state() {
  local dir
  dir=$(git rev-parse --absolute-git-dir 2>/dev/null) ||
    broke "$(pwd) isn't a git repository" "Run this inside the repo"
  use_state "$dir/agentize"
}

# use_state <folder>: prepares results, log and SCRATCH in that folder.
use_state() {
  STATE=$1
  SCRATCH=$STATE/tmp/$TOOL.$$
  trap 'finish_up $?' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 141' PIPE
  rm -rf "$SCRATCH"
  mkdir -p "$SCRATCH" "$STATE/results" "$STATE/logs" || broke "can't write to $STATE"
  TOOL_LOG=$STATE/logs/$TOOL.log
  RESULTS=$SCRATCH/results
  if [ -n "${KEEP_LOG:-}" ]; then
    # guard runs all the time, so its log grows up to 1000 lines instead of starting again.
    if [ -f "$TOOL_LOG" ] && [ "$(wc -l <"$TOOL_LOG")" -gt 1000 ]; then
      tail -n 500 "$TOOL_LOG" >"$SCRATCH/log" && cat "$SCRATCH/log" >"$TOOL_LOG"
    fi
  else
    : >"$TOOL_LOG"
  fi
  : >"$RESULTS"
}

# undo: a script can define its own, for clean-up on every exit.
undo() { :; }

# Runs on every exit.
finish_up() {
  local status=$1
  trap '' HUP INT TERM PIPE
  trap - EXIT
  undo
  [ -z "$ONLY" ] || rm -f "$ONLY"
  if [ -n "$CHILD" ]; then
    kill_tree "$CHILD"
    wait "$CHILD" 2>/dev/null
  fi
  [ -z "$CONTAINER" ] || remove_container "$CONTAINER"
  if [ "$status" -gt 1 ] && [ -n "$SCRATCH" ] && [ -d "$SCRATCH" ]; then
    [ -s "$SCRATCH/error" ] || echo "stopped with exit code $status" >"$SCRATCH/error"
    : >"$RESULTS"
    check unchecked "$TOOL" "" "$(cat "$SCRATCH/error")" ""
    write_json "$TOOL" error
  fi
  [ -z "$SCRATCH" ] || rm -rf "$SCRATCH"
  exit "$status"
}

# kill_tree <pid>: ends a process and everything it started.
kill_tree() {
  { ps -A -o pid= -o ppid= 2>/dev/null || ps -o pid,ppid; } | cawk -v top="$1" '
    { parent[$1] = $2 }
    END { print top; found[top] = 1
      do { more = 0; for (p in parent) if (!(p in found) && (parent[p] in found)) { found[p] = 1; more = 1; print p } } while (more) }' |
    while read -r pid; do kill "$pid" 2>/dev/null; done
}

# only_one: stops if this tool is already running for this checkout.
only_one() {
  local other lock=$STATE/$TOOL.pid
  if ! (set -C; echo $$ >"$lock") 2>/dev/null; then
    if other=$(cat "$lock") && [ -n "$other" ] && kill -0 "$other" 2>/dev/null; then
      broke "$TOOL is already running here, as process $other" "Wait for it. If that process is something else, delete $lock"
    fi
    echo $$ >"$lock" || broke "can't write to $STATE"
  fi
  ONLY=$lock
}

# remove_container <name>: Docker may still be creating it when its command is already
# gone, so this waits up to 3 seconds for it to appear.
remove_container() {
  local tries=0
  while [ "$tries" -lt 15 ]; do
    if docker container inspect "$1" >/dev/null 2>&1; then
      docker rm -f "$1" >/dev/null 2>&1
      return 0
    fi
    tries=$((tries + 1))
    sleep 0.2
  done
}

# broke <message> [fix]: the tool itself can't go on. This never looks like a pass.
# Inside $(...) it ends only the subshell, so callers add `|| exit 2`.
broke() {
  printf '%s: %s\n' "$TOOL" "$1" >&2
  [ -z "${2:-}" ] || printf 'Fix: %s\n' "$2" >&2
  if [ -n "$SCRATCH" ] && [ -d "$SCRATCH" ]; then
    printf '%s%s\n' "$1" "${2:+. Fix: $2}" >"$SCRATCH/error"
    printf '%s: %s\n' "$TOOL" "$1" >>"$TOOL_LOG"
  fi
  exit 2
}

# awk that treats text as bytes, so that every awk gives the same result.
cawk() { LC_ALL=C awk "$@"; }

# forget_git_env: git sets these for hooks. Call this before running anything that
# should look at the repo as a whole.
forget_git_env() {
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX
}

# version_ge <have> <need>
version_ge() {
  printf '%s\n%s\n' "$1" "$2" | cawk '
    { sub(/^[^0-9]*/, ""); sub(/[^0-9.].*/, ""); n = split($0, p, "."); for (i = 1; i <= 3; i++) v[NR, i] = i <= n ? p[i] + 0 : 0 }
    END { for (i = 1; i <= 3; i++) if (v[1, i] != v[2, i]) exit !(v[1, i] > v[2, i]); exit 0 }'
}

# ---------------------------------------------------------------- results

# check <pass|fail|unchecked> <check> <where> <message> <fix>
check() {
  printf '%s\001%s\001%s\001%s\001%s' "$1" "$2" "$3" "$4" "$5" |
    LC_ALL=C tr '\t\n\001' '  \t' >>"$RESULTS"
  echo >>"$RESULTS"
}

# outcome: prints pass or fail for the checks so far.
outcome() {
  if cawk -F '\t' '$1 == "fail" { f = 1 } END { exit !f }' "$RESULTS"; then
    echo fail
  else
    echo pass
  fi
}

# write_json <tool> <pass|fail|error>: writes the machine-readable result.
write_json() {
  # JSON has to be UTF-8, and a file name can be anything.
  if iconv -f UTF-8 -t UTF-8 "$RESULTS" 2>/dev/null | cmp -s - "$RESULTS"; then
    cat "$RESULTS"
  else
    LC_ALL=C tr '\200-\377' '?' <"$RESULTS"
  fi | LC_ALL=C tr '\002-\010\013-\037' ' ' | cawk -F '\t' -v tool="$1" -v outcome="$2" '
    function text(s,  o, i, c) {
      if (s !~ /["\\]/) return "\"" s "\""
      o = ""
      for (i = 1; i <= length(s); i++) { c = substr(s, i, 1); o = o (c == "\"" || c == "\\" ? "\\" : "") c }
      return "\"" o "\""
    }
    BEGIN { printf "{\n  \"tool\": %s,\n  \"outcome\": %s,\n  \"checks\": [", text(tool), text(outcome) }
    NF { printf "%s\n    { \"status\": %s, \"check\": %s, \"where\": %s, \"message\": %s, \"fix\": %s }",
           (n++ ? "," : ""), text($1), text($2), text($3), text($4), text($5) }
    END { printf "%s]\n}\n", (n ? "\n  " : "") }' >"$SCRATCH/json" &&
    mv "$SCRATCH/json" "$STATE/results/$1.json"
}

# show_results: one line for a pass, and what, where and how to fix it for a failure.
show_results() {
  cawk -F '\t' '
    !NF { next }
    $1 == "pass" { print "pass         " $2 ($4 == "" ? "" : ": " $4); next }
    { print ($1 == "fail" ? "FAIL         " : "not checked  ") $2 ": " $4
      if ($3 != "") print "             Where: " $3
      if ($5 != "") print "             Fix:   " $5 }' "$RESULTS"
}

# report <tool>: prints the checks and saves them. Succeeds if none failed.
report() {
  local result
  result=$(outcome)
  show_results | tee -a "$TOOL_LOG"
  write_json "$1" "$result" || broke "can't write $STATE/results/$1.json"
  [ "$result" = pass ]
}

# ---------------------------------------------------------------- paths and patterns

# lines: turns a NUL-separated list into lines. Check the result with `paths_ok`.
lines() { LC_ALL=C tr '\n\0' '\001\n'; }

# paths_ok <file>: stops if a path in the list contains a newline.
paths_ok() {
  if LC_ALL=C grep -q "$BAD_NEWLINE" "$1"; then
    broke "a file name contains a line break: $(LC_ALL=C grep "$BAD_NEWLINE" "$1" | head -n 1 | tr '\001' '?')" "Rename the file"
  fi
}

# pattern <list>: turns comma-separated file patterns into one regular expression for
# lower-case paths. `*` stops at a slash, `**` doesn't, and a leading `**/` is optional.
pattern() {
  printf '%s\n' "$1" | cawk '
    function convert(g,  o, i, c) {
      o = ""; i = 1
      if (substr(g, 1, 3) == "**/") { o = "(.*/)?"; i = 4 }
      for (; i <= length(g); i++) {
        c = substr(g, i, 1)
        if (c == "*") { if (substr(g, i + 1, 1) == "*") { o = o ".*"; i++ } else o = o "[^/]*" }
        else if (c == "^" || c == "\\") o = o "\\" c
        else if (index(".$+?()[]{}|", c)) o = o "[" c "]"
        else o = o c
      }
      return o
    }
    { n = split(tolower($0), p, ",")
      for (i = 1; i <= n; i++) { gsub(/^[ \t]+|[ \t]+$/, "", p[i]); if (p[i] != "") r = r (r == "" ? "" : "|") convert(p[i]) } }
    END { print (r == "" ? "^$" : "^(" r ")$") }'
}

# Reads "<anything><tab><path>" or "<path>" lines and keeps those whose path is code.
# With all=1 it also keeps the commands and settings that a verdict depends on.
keep_code() {
  local re
  re=$(pattern "$S_DOCUMENTATION")
  # Without a pattern everything would count as documentation.
  [ -n "$re" ] || broke "can't read the documentation patterns"
  ROOT_FILES=$ROOT_FILES DOC_RE=$re cawk -v all="${1:-0}" '
    BEGIN { n = split(ENVIRON["ROOT_FILES"], r, /[ \n]+/); for (i = 1; i <= n; i++) own[r[i]] = 1; doc = ENVIRON["DOC_RE"] }
    { path = $0; if (all) sub(/^[^\t]*\t/, "", path) }
    all && (path ~ /^\.agentize\/project\/commands\// || path == ".agentize/project/settings") { print; next }
    path ~ /^\.agentize\// || path in own || tolower(path) ~ doc { next }
    { print }'
}

# only_code: keeps the paths, one per line, that count as code.
only_code() { keep_code 0; }

# ---------------------------------------------------------------- settings

SETTING_KEYS='index-entries agents-lines finish-refusals main-branch migrations documentation'

settings_default() {
  S_INDEX_ENTRIES=30
  S_AGENTS_LINES=200
  S_FINISH_REFUSALS=3
  S_MAIN_BRANCH=
  S_MIGRATIONS='**/migrations/**, **/migration/**, **/migrate/**'
  S_DOCUMENTATION='**/*.md, **/*.mdx, **/*.rst, **/*.adoc, **/LICENSE, **/LICENSE.txt'
}
settings_default

# settings_load <file>: reads the settings over the defaults. A missing file means defaults.
# If something is wrong it returns 1 and puts the reason in SETTINGS_ERROR.
settings_load() {
  local parsed key value
  settings_default
  SETTINGS_ERROR=
  [ -f "$1" ] || return 0
  parsed=$(KEYS=$SETTING_KEYS cawk '
    function bad(m) { print ".agentize/project/settings line " NR ": " m; failed = 1; exit 1 }
    BEGIN { n = split(ENVIRON["KEYS"], k, " "); for (i = 1; i <= n; i++) known[k[i]] = 1 }
    { sub(/\r$/, ""); line = $0; gsub(/^[ \t]+|[ \t]+$/, "", line) }
    line == "" || line ~ /^#/ { next }
    { at = index(line, ":"); if (!at || (substr(line, at + 1, 1) != " " && at < length(line))) bad("expected `key: value`")
      key = substr(line, 1, at - 1); value = substr(line, at + 1); gsub(/^[ \t]+|[ \t]+$/, "", value); gsub(/\t/, " ", value)
      if (!(key in known)) bad("unknown setting `" key "`. Known settings: " ENVIRON["KEYS"])
      if (key ~ /^(index-entries|agents-lines|finish-refusals)$/ && value !~ /^[1-9][0-9]?[0-9]?[0-9]?[0-9]?[0-9]?$/)
        bad("`" key "` needs a whole number above 0, not `" value "`")
      print key "\t" value }' "$1") || {
    SETTINGS_ERROR=${parsed##*"$NL"}
    [ -n "$SETTINGS_ERROR" ] || SETTINGS_ERROR="can't read .agentize/project/settings"
    return 1
  }
  while IFS=$TAB read -r key value; do
    case $key in
      index-entries) S_INDEX_ENTRIES=$value ;;
      agents-lines) S_AGENTS_LINES=$value ;;
      finish-refusals) S_FINISH_REFUSALS=$value ;;
      main-branch) S_MAIN_BRANCH=$value ;;
      migrations) S_MIGRATIONS=$value ;;
      documentation) S_DOCUMENTATION=$value ;;
    esac
  done <<END
$parsed
END
}

settings_list() {
  printf '%s: %s\n' index-entries "$S_INDEX_ENTRIES" agents-lines "$S_AGENTS_LINES" \
    finish-refusals "$S_FINISH_REFUSALS" main-branch "$S_MAIN_BRANCH" \
    migrations "$S_MIGRATIONS" documentation "$S_DOCUMENTATION"
}

# settings_changed: prints the settings that differ from their default.
settings_changed() {
  settings_list >"$SCRATCH/settings.now"
  (settings_default; settings_list) | cawk 'NR == FNR { standard[$0] = 1; next } !($0 in standard)' - "$SCRATCH/settings.now"
}

# settings_from <tree-ish>: the settings as they are in that tree. Empty means the index.
settings_from() {
  rm -f "$SCRATCH/settings"
  if [ -n "$1" ]; then
    git ls-tree --full-tree "$1" -- .agentize/project/settings
  else
    git ls-files -s -- ":/.agentize/project/settings"
  fi >"$SCRATCH/settings.entry" || broke "can't read the files of ${1:-the index}"
  if [ -s "$SCRATCH/settings.entry" ]; then
    git cat-file blob "$1:.agentize/project/settings" >"$SCRATCH/settings" ||
      broke "can't read .agentize/project/settings of ${1:-the index}"
  fi
  settings_load "$SCRATCH/settings"
}

# need_settings [<tree-ish>]: the same, or from the working files, and stops if they are wrong.
need_settings() {
  if [ $# -gt 0 ]; then settings_from "$1"; else settings_load .agentize/project/settings; fi ||
    broke "$SETTINGS_ERROR" "Correct that line in .agentize/project/settings"
}

# ---------------------------------------------------------------- the main branch and the change

# remote_name: origin, or the only remote.
remote_name() {
  git remote | cawk '$0 == "origin" { o = 1 } { r = $0 } END { if (o) print "origin"; else if (NR == 1) print r }'
}

# main_ref: prints the full ref of the main branch, or returns 1.
main_ref() {
  local remote ref
  remote=$(remote_name)
  if [ -n "$S_MAIN_BRANCH" ]; then
    for ref in ${remote:+"refs/remotes/$remote/$S_MAIN_BRANCH"} "refs/heads/$S_MAIN_BRANCH"; do
      if ref_exists "$ref"; then echo "$ref"; return 0; fi
    done
  fi
  if [ -n "$remote" ]; then
    ref=$(git symbolic-ref -q "refs/remotes/$remote/HEAD")
    if [ -n "$ref" ] && ref_exists "$ref"; then echo "$ref"; return 0; fi
  fi
  for ref in ${remote:+"refs/remotes/$remote/main" "refs/remotes/$remote/master"} refs/heads/main refs/heads/master; do
    if ref_exists "$ref"; then echo "$ref"; return 0; fi
  done
  return 1
}

ref_exists() { git rev-parse -q --verify "$1^{commit}" >/dev/null 2>&1; }

# main_name <main ref>: the branch's name without the remote.
main_name() {
  case $1 in
    refs/remotes/*) set -- "${1#refs/remotes/}"; echo "${1#"$(remote_name)"/}" ;;
    *) echo "${1#refs/heads/}" ;;
  esac
}

need_main_ref() {
  main_ref || broke "can't find the main branch" "Set main-branch in .agentize/project/settings"
}

# change_base <commit>: the merge base of the commit and the main branch. The base isn't known
# yet, so the commit's own settings say which branch that is.
change_base() {
  local ref
  need_settings "$1"
  ref=$(need_main_ref) || exit 2
  git merge-base "$1" "$ref" && return 0
  if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
    broke "this shallow clone doesn't reach the point where the branch left $ref" "git fetch --unshallow"
  fi
  broke "$1 and $ref have no common commit" "Check main-branch in .agentize/project/settings"
}

# changed_files <base> <commit> [<diff option>...]: puts the changed paths, one per line,
# in $SCRATCH/changed.
changed_files() {
  local base=$1 commit=$2
  shift 2
  git diff --no-ext-diff --no-renames --ignore-submodules=none --name-only -z "$@" "$base" "$commit" -- \
    >"$SCRATCH/changed.z" || broke "can't compare $base with $commit"
  lines <"$SCRATCH/changed.z" >"$SCRATCH/changed" || broke "can't read the list of changed files"
  paths_ok "$SCRATCH/changed"
}

# staged_files: puts the staged paths in $SCRATCH/staged, without those that are the same
# on the main branch. After a merge with conflicts git stages everything that came from there.
staged_files() {
  local ref
  git diff --cached --no-ext-diff --no-renames --ignore-submodules=none --name-only -z >"$SCRATCH/staged.z" ||
    broke "can't list the staged files"
  lines <"$SCRATCH/staged.z" >"$SCRATCH/staged" || broke "can't list the staged files"
  paths_ok "$SCRATCH/staged"
  if ref=$(main_ref); then
    git diff --cached --no-ext-diff --no-renames --ignore-submodules=none --name-only -z "$ref" -- >"$SCRATCH/differ.z" ||
      broke "can't compare the staged files with $ref"
    lines <"$SCRATCH/differ.z" >"$SCRATCH/differ" || broke "can't list the staged files"
    mv "$SCRATCH/staged" "$SCRATCH/staged.all"
    DIFFER=$SCRATCH/differ cawk 'BEGIN { while ((getline line <ENVIRON["DIFFER"]) > 0) differ[line] = 1 } $0 in differ' \
      "$SCRATCH/staged.all" >"$SCRATCH/staged" || broke "can't list the staged files"
  fi
}

# touches_code <base> <commit>: succeeds if the change contains code, and puts those paths
# in $SCRATCH/changed.code. The settings at the base decide what documentation is, so that a
# branch can't exempt itself.
touches_code() {
  need_settings "$1"
  changed_files "$1" "$2"
  only_code <"$SCRATCH/changed" >"$SCRATCH/changed.code" || broke "can't tell which files are code"
  [ -s "$SCRATCH/changed.code" ]
}

# code_version <tree-ish> <base>: hash of everything a verdict depends on. As in
# touches_code, the settings at the base decide what documentation is.
code_version() {
  need_settings "$2"
  git ls-tree -r -z --full-tree "$1" >"$SCRATCH/cv.z" || broke "can't read the files of $1"
  lines <"$SCRATCH/cv.z" >"$SCRATCH/cv.all" || broke "can't read the files of $1"
  paths_ok "$SCRATCH/cv.all"
  keep_code 1 <"$SCRATCH/cv.all" >"$SCRATCH/cv.out" || broke "can't list the code of $1"
  # Every spec, without the status line of its header.
  cawk '{ path = $0; sub(/^[^\t]*\t/, "", path) }
    path ~ /^\.agentize\/project\/specs\/(.*\/)?spec\.md$/ { split($1 " " $2 " " $3, f, " "); print f[3] "\t" path }' "$SCRATCH/cv.all" >"$SCRATCH/cv.specs" ||
    broke "can't list the specs of $1"
  if [ -s "$SCRATCH/cv.specs" ]; then
    cut -f 1 "$SCRATCH/cv.specs" | git cat-file --batch >"$SCRATCH/cv.text" || broke "can't read the specs of $1"
    cawk '
      NR == FNR { at = index($0, "\t"); sha[NR] = substr($0, 1, at - 1); path[NR] = substr($0, at + 1); n = NR; next }
      i < n && index($0, sha[i + 1] " blob ") == 1 { i++; line = 0; header = 0; print "spec\t" path[i]; next }
      { line++ }
      line == 1 && /^---\r?$/ { header = 1; print; next }
      header && /^---\r?$/ { header = 0 }
      header && /^status:/ { next }
      { print }
      END { if (i < n) exit 1 }' "$SCRATCH/cv.specs" "$SCRATCH/cv.text" >>"$SCRATCH/cv.out" || broke "can't read the specs of $1"
  fi
  git hash-object --stdin <"$SCRATCH/cv.out"
}

# as_alternate <folder>: how GIT_ALTERNATE_OBJECT_DIRECTORIES names a folder, whatever is in its path.
as_alternate() { printf '"%s"' "$(printf '%s' "$1" | sed 's/[\\"]/\\&/g')"; }

# worktree_tree <empty folder>: prints a tree for the working files, without touching the
# real index or adding objects to the repository. To read that tree afterwards, set
# GIT_ALTERNATE_OBJECT_DIRECTORIES to `as_alternate <folder>/objects`.
worktree_tree() {
  local objects
  mkdir -p "$1/objects" || return 1
  # -p keeps the time of the index. Git needs it to notice a file that was edited right
  # after the index was written and kept its size.
  cp -p "$(git rev-parse --absolute-git-dir)/index" "$1/index" 2>/dev/null
  objects=$(git rev-parse --path-format=absolute --git-path objects) || return 1
  GIT_INDEX_FILE=$1/index GIT_OBJECT_DIRECTORY=$1/objects GIT_ALTERNATE_OBJECT_DIRECTORIES=$(as_alternate "$objects") \
    sh -c 'git add -A && git write-tree' 2>>"$TOOL_LOG"
}

# ---------------------------------------------------------------- the platform's container

# tools_tag: names the image after everything it is built from.
tools_tag() {
  [ -n "${PLATFORM_TOOLS_TAG:-}" ] || {
    local hashes
    # Outside of any repo, because a repo can use another kind of hash.
    hashes=$(cd / && git hash-object --no-filters "$PLATFORM/compose.yaml" "$PLATFORM/container/Dockerfile" "$PLATFORM/container/tools.py") ||
      broke "can't read the files in $PLATFORM/container"
    PLATFORM_TOOLS_TAG=$(printf '%s\n' "$hashes" | (cd / && git hash-object --stdin) | cut -c 1-12)
    export PLATFORM_TOOLS_TAG
  }
}

tools_image_exists() {
  tools_tag
  docker image inspect "platform-tools:$PLATFORM_TOOLS_TAG" >/dev/null 2>&1
}

tools_compose() {
  docker compose --progress quiet -f "$PLATFORM/compose.yaml" "$@"
}

# need_tools: stops if the container can't run. Compose would build a missing image itself.
need_tools() {
  tools_image_exists && return 0
  docker info >/dev/null 2>&1 ||
    broke "Docker doesn't answer" "Start Docker, and check that you may use it: docker info"
  broke "the platform's container image is missing" "Run .agentize/bin/setup"
}

# tools <subcommand> <folder>: runs the container on the files in a folder. Its answer goes
# to $SCRATCH/answer: the checks are added to the results, and generated files are left to
# `generated_files`.
tools() {
  local status
  need_tools
  COPYFILE_DISABLE=1 tar -C "$2" -cf "$SCRATCH/in.tar" . || broke "can't pack the files for the container"
  CONTAINER=platform-tools-$$
  # In the background with `wait`, so that an interrupt is handled at once.
  tools_compose run --rm -T --pull never --name "$CONTAINER" tools "$1" \
    <"$SCRATCH/in.tar" >"$SCRATCH/answer" 2>"$SCRATCH/tools.log" &
  CHILD=$!
  wait "$CHILD"
  status=$?
  CHILD=
  CONTAINER=
  cat "$SCRATCH/tools.log" >>"$TOOL_LOG"
  rm -f "$SCRATCH/in.tar"
  if [ "$status" -ne 0 ]; then
    tail -n 5 "$SCRATCH/tools.log" >&2
    broke "the platform's container failed while running $1 (exit code $status)" "See $TOOL_LOG"
  fi
  # Generated files come after the checks.
  cawk -F '\t' '$1 == "FILE" { exit } { print }' "$SCRATCH/answer" >>"$RESULTS"
}

# generated_files <folder>: writes the files in the container's last answer into a folder,
# and their names, one per line, to $SCRATCH/generated.
generated_files() {
  local name
  cawk -F '\t' '
    left > 0 { left--; next }
    $1 == "FILE" { print $2; left = $3 }' "$SCRATCH/answer" >"$SCRATCH/generated"
  while IFS= read -r name; do
    mkdir -p "$1/$(dirname "$name")" && : >"$1/$name" || broke "can't write $1/$name"
  done <"$SCRATCH/generated"
  OUT=$1 cawk -F '\t' '
    left > 0 { print >>file; if (!--left) close(file); next }
    $1 == "FILE" { file = ENVIRON["OUT"] "/" $2; left = $3 }' "$SCRATCH/answer" || broke "can't write the generated files"
}

# ---------------------------------------------------------------- parts that several tools share

# finish_checks <tool>: ends a tool that pre-commit can also run as one of its steps. Then
# PLATFORM_CHECKS names the file that collects the checks for one report.
finish_checks() {
  if [ -n "${PLATFORM_CHECKS:-}" ]; then
    cat "$RESULTS" >>"$PLATFORM_CHECKS"
    [ "$(outcome)" = pass ]
  else
    report "$1"
  fi
}

# export_index <folder>: gives the container the files of git's index whose paths, one per
# line, are on standard input. tools.py unpacks them into files/. They are exactly what git
# stores: checking them out could change them, as .gitattributes says.
export_index() {
  cat >"$SCRATCH/wanted"
  git ls-files -s -z >"$SCRATCH/entries.z" || return 1
  lines <"$SCRATCH/entries.z" | WANTED=$SCRATCH/wanted cawk '
    BEGIN { while ((getline line <ENVIRON["WANTED"]) > 0) wanted[line] = 1 }
    { path = $0; sub(/^[^\t]*\t/, "", path) }
    path in wanted && $1 != 160000 && !(path in seen) { seen[path] = 1; print }' >"$1/blobs.list" || return 1
  cawk '{ print $2 }' "$1/blobs.list" | git cat-file --batch >"$1/blobs"
}

# export_blobs <tree-ish> <folder>: writes a few files of a tree to a folder. Their paths, one
# per line, are on standard input. An empty tree means the index.
export_blobs() {
  local path
  while IFS= read -r path; do
    mkdir -p "$2/$(dirname "$path")" && git cat-file blob "$1:$path" >"$2/$path" || return 1
  done
}

develop() { [ "$(git config --type=bool --get platform.develop 2>/dev/null)" = true ]; }

# need_git: without git nothing else can be checked, or even written down.
need_git() {
  command -v git >/dev/null 2>&1 && return 0
  printf 'FAIL         git: git is not installed\n             Fix:   Install git 2.31 or newer\n'
  exit 1
}

# check_machine: git, Docker and Compose are there, new enough, and Docker answers.
# Succeeds if all of that is true.
check_machine() {
  local version fine=0
  version=$(git version 2>/dev/null)
  if version_ge "$version" 2.31; then
    check pass git "" "${version#git version }" ""
  else
    check fail git "" "git ${version#git version } is too old" "Install git 2.31 or newer"
    fine=1
  fi
  if ! command -v docker >/dev/null 2>&1; then
    check fail docker "" "Docker isn't installed" "Install Docker with Compose 2 or newer"
    check unchecked "docker compose" "" "needs Docker" ""
    return 1
  fi
  if ! version=$(docker compose version --short 2>/dev/null); then
    check fail "docker compose" "" "Docker Compose isn't installed" "Install Docker Compose 2 or newer"
    fine=1
  elif ! version_ge "$version" 2; then
    check fail "docker compose" "" "Docker Compose $version is too old" "Install Docker Compose 2 or newer"
    fine=1
  else
    check pass "docker compose" "" "$version" ""
  fi
  if docker info >/dev/null 2>"$SCRATCH/docker"; then
    check pass docker "" "it answers" ""
  else
    check fail docker "" "Docker doesn't answer: $(tail -n 1 "$SCRATCH/docker")" \
      "Start Docker, and check that you may use it: docker info"
    fine=1
  fi
  return $fine
}

# project_command <name> [<argument>...]: runs a command of the project as it would run from
# a terminal in the repo's root. Its output goes to the log and to $SCRATCH/output.
project_command() {
  local name=$1 status
  shift
  (forget_git_env; exec ".agentize/project/commands/$name" "$@") </dev/null >"$SCRATCH/output" 2>&1 &
  CHILD=$!
  wait "$CHILD"
  status=$?
  CHILD=
  { printf '== .agentize/project/commands/%s (exit code %s)\n' "$name" "$status"; cat "$SCRATCH/output"; } >>"$TOOL_LOG"
  return $status
}

# spec_text <commit> <path>: a spec without the status in its header, or nothing if the commit
# doesn't have it.
spec_text() {
  git cat-file blob "$1:$2" 2>/dev/null | cawk '
    NR == 1 && /^---\r?$/ { header = 1; print; next }
    header && /^---\r?$/ { header = 0 }
    header && /^status:/ { next }
    { print }'
}

# in_both <file> <file>: the lines that are in both.
in_both() {
  LC_ALL=C sort "$1" >"$SCRATCH/first"
  LC_ALL=C sort "$2" | LC_ALL=C comm -12 "$SCRATCH/first" - || broke "can't compare two lists"
}

# run_lint <file with paths>: runs lint on those files, 500 at a time. The output goes to
# $SCRATCH/lint. Returns 0, 78 (not filled in), 69 (unavailable), or lint's own failure.
run_lint() {
  local path list=$1 result=0 count=0 status
  : >"$SCRATCH/lint"
  set --
  while IFS= read -r path || [ $# -gt 0 ]; do
    if [ -n "$path" ]; then set -- "$@" "$path"; count=$((count + 1)); fi
    if [ $# -ge 500 ] || [ -z "$path" ]; then
      project_command lint "$@"
      status=$?
      case $status in
        0) ;;
        # What an earlier part found still counts.
        78 | 69) [ "$result" != 0 ] || return "$status" ;;
        *) result=1 ;;
      esac
      cat "$SCRATCH/output" >>"$SCRATCH/lint"
      set --
    fi
  done <"$list"
  # Never call lint a pass if the list wasn't read to its end.
  [ "$count" -eq "$(grep -c . "$list")" ] || broke "can't read the list of files for lint"
  return $result
}

# ---------------------------------------------------------------- are the git hooks active?

HOOKS_FIX="Run .agentize/bin/setup. If the repo has its own hooks, .agentize/project/commands/setup has to connect the platform's and pass on their arguments and standard input. If that needs a change a person must make, .agentize/project/conventions.md describes it"

# hooks_hash: changes when the hooks that git would run may have changed.
hooks_hash() {
  local folder
  folder=$(git rev-parse --path-format=absolute --git-path hooks)
  {
    git config --get-all core.hooksPath
    git config --get-regexp '^hook\.'
    for file in pre-commit pre-push; do
      echo "== $file"
      if [ -x "$folder/$file" ]; then echo executable; fi
      cat "$folder/$file" 2>/dev/null
    done
  } | git hash-object --stdin
}

# probe_hooks: runs both hooks for real, with a marker that makes the platform's hooks only
# say that they were called. Saves the outcome in $STATE/hooks.
# pre-push also has to get its standard input, so the marker is in that too. It looks like the
# deletion of a branch, which other hooks ignore.
probe_hooks() {
  local marker name none=0000000000000000000000000000000000000000
  marker=$$-$(date +%s)
  echo "(delete) $none refs/heads/platform-probe-$marker $none" >"$SCRATCH/pushed"
  rm -f "$STATE/probe-pre-commit" "$STATE/probe-pre-push"
  if git hook run -h 2>&1 | grep -q -e --to-stdin; then
    PLATFORM_PROBE=$marker git hook run --ignore-missing pre-commit </dev/null >>"$TOOL_LOG" 2>&1
    PLATFORM_PROBE=$marker git hook run --ignore-missing --to-stdin="$SCRATCH/pushed" pre-push -- probe probe </dev/null >>"$TOOL_LOG" 2>&1
  else
    # An older git can't run hooks on request.
    for name in pre-commit pre-push; do
      set -- "$(git rev-parse --path-format=absolute --git-path hooks)/$name"
      [ -x "$1" ] || continue
      if [ "$name" = pre-push ]; then
        PLATFORM_PROBE=$marker "$1" probe probe <"$SCRATCH/pushed" >>"$TOOL_LOG" 2>&1
      else
        PLATFORM_PROBE=$marker "$1" </dev/null >>"$TOOL_LOG" 2>&1
      fi
    done
  fi
  {
    for name in pre-commit pre-push; do
      if [ "$(cat "$STATE/probe-$name" 2>/dev/null)" = "$marker" ]; then echo "$name active"; else echo "$name inactive"; fi
    done
    echo "hash $(hooks_hash)"
  } >"$SCRATCH/hooks"
  rm -f "$STATE/probe-pre-commit" "$STATE/probe-pre-push"
  mv "$SCRATCH/hooks" "$STATE/hooks"
}

# hook_active <name>: what the last probe found, if nothing changed since.
hook_active() {
  [ -f "$STATE/hooks" ] && grep -q "^$1 active$" "$STATE/hooks" && grep -q "^hash $(hooks_hash)$" "$STATE/hooks"
}

# answer_probe: ends a git hook that probe_hooks called.
answer_probe() {
  [ -n "${PLATFORM_PROBE:-}" ] || return 0
  if [ "$TOOL" = pre-push ] && ! grep -q "platform-probe-$PLATFORM_PROBE"; then
    echo "pre-push got no standard input"
    exit 0
  fi
  printf '%s\n' "$PLATFORM_PROBE" >"$STATE/probe-$TOOL"
  exit 0
}

# fault_running <file>: succeeds if the `fault` that wrote this file is still running.
fault_running() {
  local pid
  pid=$(sed -n 's/^pid //p' "$1")
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
  # Another program can have that number by now. Some versions of ps can't tell.
  case $(ps -o args= -p "$pid" 2>/dev/null) in '' | *fault*) ;; *) return 1 ;; esac
}
