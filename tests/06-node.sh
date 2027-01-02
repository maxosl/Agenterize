#!/bin/sh
# Verify on the Node sample.
. "$(dirname "$0")/lib.sh"
. "$SOURCE/tests/verify.inc"
ready node; names
flow
questions
done_testing
