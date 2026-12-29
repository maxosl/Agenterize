#!/bin/sh
# Step 3: guard's rules for commands and edits. guard/*.txt hold the commands. They are only
# ever given to guard as text, and never run.
# The repo can't be in /tmp, because guard allows deleting anything there.
TEST_ROOT=${XDG_CACHE_HOME:-$HOME/.cache}
mkdir -p "$TEST_ROOT"
. "$(dirname "$0")/lib.sh"

R="$WORK/my repo"
new_repo "$R"
printf 'x\n' | put "$R/src/app.js"
printf 'create table a\n' | put "$R/db/migrations/001.sql"
printf 'x\n' | put "$R/db/Migrations/002.SQL"
git -C "$R" add -A && git -C "$R" commit -qm start
add_platform "$R"
git -C "$R" add -A && git -C "$R" commit -qm platform
git clone -q --bare "$R" "$WORK/origin.git"
git -C "$WORK/origin.git" branch remote-only
git -C "$R" remote add origin "$WORK/origin.git" && git -C "$R" fetch -q origin
git -C "$R" branch -q --track feature main 2>/dev/null
git -C "$R" worktree add -q "$WORK/linked" -b linked
# The platform's own repository, from which install could run again.
mkdir "$WORK/clone" && add_platform "$WORK/clone" && mkdir -p "$WORK/clone/.platform/bin" && : >"$WORK/clone/install"

python3 tests/guard/check.py "$R" "$WORK/clone" "$WORK" || FAILED=1
PASSED=1

done_testing
