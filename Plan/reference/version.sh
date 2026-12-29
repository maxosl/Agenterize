# Tested sketch of the functions behind "the change" and "code version".
# In lib/common.sh, replace the fixed documentation pattern with the `documentation` setting.

# only_code: keeps the paths, one per line, that count as code.
only_code() {
  awk '
    /^\.agentize\/project\// || /^\.agentize\// { next }
    /^(\.claude\/settings\.json|\.codex\/hooks\.json|\.cursor\/hooks\.json|\.gemini\/settings\.json)$/ { next }
    /^(\.agents\/hooks\.json|\.github\/hooks\/platform\.json|opencode\.json|\.aider\.conf\.yml)$/ { next }
    tolower($0) ~ /\.(md|mdx|rst|adoc)$/ { next }
    { print }'
}

# touches_code <base> <commit>: succeeds if the change contains code.
touches_code() {
  [ -n "$(git diff --no-renames --name-only "$1" "$2" | only_code)" ]
}

# code_version <tree-ish>: hash of everything a verdict depends on.
code_version() {
  {
    git ls-tree -r --full-tree "$1" | awk -F '\t' '
      $2 ~ /^\.agentize\/project\/(commands\/|settings$)/ { print; next }
      $2 ~ /^\.agentize\/project\// { next }
      $2 ~ /^\.agentize\// { next }
      $2 ~ /^(\.claude\/settings\.json|\.codex\/hooks\.json|\.cursor\/hooks\.json|\.gemini\/settings\.json|\.agents\/hooks\.json|\.github\/hooks\/platform\.json|opencode\.json|\.aider\.conf\.yml)$/ { next }
      tolower($2) ~ /\.(md|mdx|rst|adoc)$/ { next }
      { print }'
    git ls-tree -r --name-only --full-tree "$1" -- .agentize/project/specs | grep '/spec\.md$' |
      while IFS= read -r f; do
        printf '%s ' "$f"
        git cat-file blob "$1:$f" | awk '
          NR == 1 && /^---$/ { h = 1; print; next }
          h && /^---$/ { h = 0 }
          h && /^status:/ { next }
          { print }' | git hash-object --stdin
      done
  } | git hash-object --stdin
}

# worktree_tree <empty temp dir>: prints a tree for the working files, without touching
# the real index or adding objects to the repository. To read that tree afterwards, set
# GIT_ALTERNATE_OBJECT_DIRECTORIES=<temp dir>/objects.
worktree_tree() {
  mkdir "$1/objects"
  # -p keeps the time of the index, without which git can miss an edit made right after it
  # was written.
  cp -p "$(git rev-parse --absolute-git-dir)/index" "$1/index" 2>/dev/null
  objects=$(git rev-parse --path-format=absolute --git-path objects)
  GIT_INDEX_FILE=$1/index GIT_OBJECT_DIRECTORY=$1/objects \
    GIT_ALTERNATE_OBJECT_DIRECTORIES=$objects sh -c 'git add -A && git write-tree'
}
