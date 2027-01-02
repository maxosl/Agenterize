#!/bin/sh
# Verify on the Python sample.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/verify.inc"
ready python; names
flow
questions
done_testing
