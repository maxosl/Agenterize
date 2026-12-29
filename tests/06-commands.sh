#!/bin/sh
# Step 6: what lint and test can answer, several specs, shells, worktrees and interrupts.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/verify.inc"
ready node; names
review approved
good=$(git rev-parse HEAD)
commands
done_testing
