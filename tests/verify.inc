# Shared by the tests of verify. Source it after lib.sh.

SAMPLES=$SOURCE/tests/samples
SPEC=.agentize/project/specs/order-limits/spec.md
REVIEW=.agentize/project/reviews/order-limits.md
verify() { $SH .agentize/bin/verify "$@" 2>&1; }
save() { git add -A && git commit -qm "${1:-x}" --no-verify; }
command_file() { printf '#!/bin/sh\n%s\n' "$2" >".agentize/project/commands/$1" && chmod +x ".agentize/project/commands/$1"; }
# review <verdict> [<more lines>]: what a review session writes for the version verify named.
review() {
  mkdir -p .agentize/project/reviews
  { printf -- '---\nreviewed: %s\ncommit: %s\nverdict: %s\n---\n## Criteria\n' "$(verify --code-version)" "$(git rev-parse --short HEAD)" "$1"
    printf -- '- ORD-1: met. a\n- ORD-2: met. b\n- ORD-3: met. c\n\n## Failures not caused by this change\n%s\n\n## Problems\n' "${2:-}"; } >"$REVIEW"
}
# ready <language>: a repo with the sample on main, and a finished change on the branch work.
ready() {
  LANG_=$1 R="$WORK/$1 repo"
  new_repo "$R" && add_platform "$R" && cd "$R" || exit 1
  cp -R "$SAMPLES/$1/base/." .
  if [ "$1" = python ]; then
    # pytest is installed once for all tests.
    cache=${TMPDIR:-/tmp}/platform-tests-venv-$(id -u)
    [ -x "$cache/bin/pytest" ] || { python3 -m venv "$cache" && "$cache/bin/pip" install -q pytest; } || exit 1
    ln -s "$cache" .venv
  fi
  save start
  .agentize/bin/setup >"$WORK/setup" 2>&1 || { cat "$WORK/setup"; exit 1; }
  git switch -qc work
  cp -R "$SAMPLES/$1/change/." .
  put $SPEC <"$SAMPLES/spec.md"
  .agentize/bin/index >/dev/null
  save feature
}

# The names that differ between the languages.
names() {
  case $LANG_ in
    node) CODE=src/orders.js TESTS=test/limits.test.js OLD_TEST="adds up the items" COMMENT=// ;;
    python) CODE=orders.py TESTS=test_limits.py OLD_TEST="test_adds_up_the_items" COMMENT="#" ;;
  esac
}
edit() { sed "$1" "$2" >"$WORK/edit" && cat "$WORK/edit" >"$2"; }

back() { git reset -q --hard "$good"; git clean -qfd; review approved; }
# not_done <name> <part>...: commits what was changed, and expects verify to fail with these parts.
not_done() {
  local name=$1 part
  shift
  save change
  exits "$name" 1 verify
  for part in "$@"; do has "$name: $part" "$OUT" "$part"; done
  back
}

flow() {
  section "$LANG_: from a finished change to done"
  git switch -q main
  exits "without a change" 0 verify
  has "there is nothing to do" "$OUT" "No code changed. Nothing to verify"
  git switch -q work
  exits "before the review" 1 verify
  has "criterion 1" "$OUT" "ORD-1  passed"
  has "criterion 2" "$OUT" "ORD-2  passed"
  has "criterion 3 waits for the review" "$OUT" "ORD-3  not checked"
  has "lint" "$OUT" "lint: passed"
  has "tests" "$OUT" "test: 3 passed, 0 skipped"
  version=$(verify --code-version)
  has "the review message" "$OUT" "Review missing for order-limits.
First fix every failure above, unless this change didn't cause it.
Then start a new session with this message:

  Follow .agentize/reviewing.md
  Checkout:     $(pwd -P)
  Spec:         $SPEC
  Changes:      git diff $(git rev-parse --short main) $(git rev-parse --short work)
  Code version: $version
  Results:      $(git rev-parse --absolute-git-dir)/agentize/results/verify.json
  Write to:     $REVIEW"
  same "the verdict is the last line" "Verdict: not done" "$(printf '%s\n' "$OUT" | tail -n 1)"
  same "and is saved" "not-done" "$(head -n 1 ".git/agentize/verdicts/$version")"
  same "the results are JSON" "fail" "$(python3 -c 'import json; print(json.load(open(".git/agentize/results/verify.json"))["outcome"])')"
  review approved
  exits "with an approving review" 0 verify
  has "lint and test don't run again" "$OUT" "already passed on this code"
  has "criterion 3 is met" "$OUT" "ORD-3  passed"
  same "it is done" "Verdict: done" "$(printf '%s\n' "$OUT" | tail -n 1)"
  same "that is saved" "done" "$(head -n 1 ".git/agentize/verdicts/$version")"
  edit 's/^status: active/status: finished/' $SPEC; .agentize/bin/index >/dev/null; save finished
  same "marking the spec finished keeps the code version" "$version" "$(verify --code-version)"
  exits "and the verdict" 0 verify
  rm $REVIEW
  git init -q --bare "$WORK/$LANG_.git"; git remote add origin "$WORK/$LANG_.git"; git push -q --no-verify origin main
  exits "pre-push accepts it without the review file" 0 git push -q origin work
  review approved
}

questions() {
  section "$LANG_: each question fails too"
  good=$(git rev-parse HEAD)
  echo x >new.txt
  exits "uncommitted changes" 2 verify
  has "uncommitted changes are listed" "$OUT" "?? new.txt"
  rm new.txt
  edit 's/An order over/Each order over/' $SPEC
  not_done "a changed criterion" "Review out of date for order-limits" "start a new session"
  echo "$COMMENT more" >>$CODE
  not_done "changed code" "Review out of date for order-limits"
  review changes-needed
  exits "a review that asks for changes" 1 verify
  has "says what to do" "$OUT" "Review asked for changes. Fix the problems listed in $REVIEW, commit, and run verify again."
  lacks "and doesn't ask for a new session" "$OUT" "start a new session"
  back
  review approved; grep -v ORD-2 $REVIEW >"$WORK/r"; cp "$WORK/r" $REVIEW
  exits "a review without one criterion" 1 verify
  has "names it" "$OUT" "ORD-2"
  back
  echo "$COMMENT TODO" >>$CODE; save todo; review approved
  exits "a lint finding" 1 verify
  has "is shown" "$OUT" "finish this TODO"
  has "and fails" "$OUT" "FAILED  lint"
  review approved "- lint: it was there before"
  exits "unless the review excuses it" 0 verify
  back
  edit 's/1000$/900/' $CODE; save broken; review approved
  exits "a failing test of a criterion" 1 verify
  has "names the test" "$OUT" "ORD-2  FAILED"
  has "and it" "$OUT" "Test: "
  test=$(printf '%s\n' "$OUT" | sed -n 's/^ *Test: //p')
  review approved "- test: $test"
  exits "an excuse doesn't satisfy a criterion" 1 verify
  back
  edit 's/=> sum + /=> sum - /; s/return sum(/return -sum(/' $CODE; edit 's/^/ /; s/^ //' $TESTS; save wrong; review approved
  exits "another failing test" 1 verify
  test=$(printf '%s\n' "$OUT" | sed -n "s/^FAILED  test: \\(.*$OLD_TEST\\): .*/\\1/p")
  has "is named" "$test" "$OLD_TEST"
  has "and how to get an excuse, if it needs one" "$OUT" "The review of order-limits doesn't excuse every failure above.
First fix every failure above, unless this change didn't cause it.
Then start a new session with this message:"
  back
  case $LANG_ in
    node) edit 's/ORD-2 //' $TESTS ;;
    python) edit 's/test_ord_2_/test_/' $TESTS ;;
  esac
  not_done "a criterion without a test" "ORD-2  MISSING  no test has this number. Add ORD_2 to the name of the test that proves it"
  case $LANG_ in
    node) edit "s/test('ORD-2/test.skip('ORD-2/" $TESTS ;;
    python) edit 's/^def test_ord_2/@pytest.mark.skip\ndef test_ord_2/; 1s/^/import pytest\n/' $TESTS ;;
  esac
  not_done "a skipped test" "ORD-2  MISSING  every test with this number was skipped"
  rm -r .agentize/project/specs/order-limits; .agentize/bin/index >/dev/null
  not_done "no spec" "this change has no added or edited spec"
  # A test that fails and was there before.
  git switch -q main; case $LANG_ in
    node) printf "import { test } from 'node:test'\ntest('old trouble', () => { throw new Error('no') })\n" >test/old.test.js ;;
    python) printf 'def test_old_trouble():\n    raise ValueError("no")\n' >test_old.py ;;
  esac
  save trouble; git switch -q work; git merge -q main -m merge --no-verify 2>/dev/null; review approved
  exits "a test that failed before" 1 verify
  test=$(printf '%s\n' "$OUT" | sed -n 's/^FAILED  test: \(.*trouble\): .*/\1/p')
  review approved "- test: $test"
  exits "can be excused" 0 verify
  git switch -q main; git reset -q --hard HEAD~1; git switch -q work
  back
}

commands() {
  section "What the commands can answer"
  command_file lint 'exit 78'; not_done "lint isn't filled in" "FAILED  lint: lint isn't filled in"
  command_file test 'exit 78'; not_done "test isn't filled in" "FAILED  test: test isn't filled in"
  command_file test 'exit 0'; not_done "no result file" "no readable result file (exit code 0)"
  command_file test 'mkdir -p .git/agentize/test; echo "<testsuite" >.git/agentize/test/a.xml; exit 0'; not_done "a broken result file" "can't be read"
  command_file test 'cp .git/a.xml .git/agentize/test/; exit 0'; save prepared; review approved
  echo '<testsuite><testcase name="ORD_1"/><testcase name="ORD_2"><failure/></testcase></testsuite>' >.git/a.xml
  exits "a failing test although the command exits with 0" 1 verify
  echo '<testsuite><testcase name="ORD_1"/><testcase name="ORD_2"/></testsuite>' >.git/a.xml
  exits "results that weren't fine aren't used again" 0 verify
  exits "good ones are" 0 verify
  has "it says so" "$OUT" "already passed on this code"
  echo '<testsuite/>' >.git/agentize/test/a.xml
  exits "unless the files changed" 0 verify
  lacks "then the tests run again" "$OUT" "already passed on this code"
  mkdir .git/agentize/test/sub; echo '<testsuite><testcase name="t"><failure/></testcase></testsuite>' >.git/agentize/test/sub/b.xml; chmod 555 .git/agentize/test/sub
  if [ "$(id -u)" != 0 ]; then
    exits "results that can't be deleted" 2 verify
    has "it names the folder" "$OUT" "agentize/test yourself"
  fi
  chmod 755 .git/agentize/test/sub
  back
  command_file test 'cp .git/a.xml .git/agentize/test/; cp .git/bad.xml ".git/agentize/test/line
break.xml"'; save odd; review approved
  echo '<testsuite><testcase name="t"><failure message="hidden"/></testcase></testsuite>' >.git/bad.xml
  exits "a failure in a file with a strange name" 1 verify
  has "is found" "$OUT" "hidden"
  if [ "$(id -u)" != 0 ]; then
    command_file test 'cp .git/a.xml .git/agentize/test/; cp .git/bad.xml .git/agentize/test/b.xml; chmod 000 .git/agentize/test/b.xml'; save closed; review approved
    exits "a result file that can't be read" 2 verify
    has "isn't left out silently" "$OUT" "can't read all result files"
  fi
  back
  command_file test 'cp .git/a.xml .git/agentize/test/; echo x >>'"$CODE"; save edits; review approved
  exits "files that change while the tests run" 2 verify
  has "are listed" "$OUT" " M $CODE"
  has "and explained" "$OUT" "the files changed while lint and test ran"
  same "there is no verdict" "" "$(ls ".git/agentize/verdicts/$(git checkout -q . && verify --code-version)" 2>/dev/null)"
  back
  command_file test 'cp .git/a.xml .git/agentize/test/; git commit -q --allow-empty --no-verify -m other'; save commits; review approved
  exits "so does another commit" 2 verify
  back
  command_file test 'env >.git/env; cp .git/a.xml .git/agentize/test/'; save env; review approved
  exits "with git's variables around" 0 sh -c "GIT_INDEX_FILE=/nowhere GIT_PREFIX=x .agentize/bin/verify"
  same "test gets none of them" "" "$(grep '^GIT_INDEX_FILE=' .git/env)"
  back
  command_file test 'mkdir -p .git/agentize/test; echo "<testsuite><testcase name=\"ORD_1\"/><testcase name=\"ORD_2\"/></testsuite>" >.git/agentize/test/a.xml; echo why; exit 5'
  not_done "test fails without a failing test" "test failed with exit code 5 but no failing test was reported"
  command_file lint 'exit 69'; save unavailable; review approved
  exits "lint is unavailable" 0 verify
  has "it isn't checked" "$OUT" "not checked  lint: lint is unavailable in this repo"
  back
  command_file test 'exit 69'; save unavailable; review approved
  exits "test is unavailable, and the review approves" 0 verify
  has "criteria aren't checked" "$OUT" "ORD-1  not checked"
  review changes-needed
  exits "test is unavailable, and it doesn't" 1 verify
  back
  command_file lint 'printf "%s\n" "$@" >>.git/linted'; git rm -q "$TESTS"; save deleted; rm -f .git/linted
  verify >/dev/null
  lacks "deleted files aren't linted" "$(cat .git/linted)" "$TESTS"
  back

  section "Settings"
  # What is documentation is decided on the main branch.
  echo 'documentation: **' >>.agentize/project/settings; echo "$COMMENT TODO" >>$CODE
  not_done "documentation = everything" "finish this TODO" "documentation: **" "Settings that differ from their defaults"
  git branch -q develop main; git switch -q develop; echo 'main-branch: develop' >>.agentize/project/settings; echo x >late.txt; save settings
  git switch -q work; git merge -q develop -m merge 2>/dev/null; review approved
  exits "main-branch is another branch" 0 verify
  git branch -q -m main old; rm $REVIEW
  exits "without a main" 1 verify
  has "the change is compared with it" "$OUT" "Changes:      git diff $(git rev-parse --short develop) "
  git branch -q -m old main; back

  section "Verdicts"
  rm -f .git/agentize/verdicts/*
  i=0; while [ $i -lt 22 ]; do echo done >".git/agentize/verdicts/old$i"; touch -t "2001010101$(printf %02d $i)" ".git/agentize/verdicts/old$i"; i=$((i + 1)); done
  verify >/dev/null
  same "20 are kept" 20 "$(ls .git/agentize/verdicts | wc -l | tr -d ' ')"
  [ -f ".git/agentize/verdicts/$(verify --code-version)" ] && pass "the newest among them" || fail "the newest among them"
  [ -f .git/agentize/verdicts/old0 ] && fail "the oldest is gone" || pass "the oldest is gone"
  rm -f .git/agentize/verdicts/*
  verify | head -n 1 >/dev/null
  same "the verdict is saved even if nobody reads the output" "done" "$(head -n 1 ".git/agentize/verdicts/$(verify --code-version)" 2>/dev/null)"

  section "A spec that was finished before"
  git switch -q main; put $SPEC <"$SAMPLES/spec.md"; edit 's/^status: active/status: finished/' $SPEC; .agentize/bin/index >/dev/null; save spec
  git switch -q work; git merge -q main -m merge 2>/dev/null || { git checkout -q --ours . ; .agentize/bin/index >/dev/null; save merged; }
  review approved
  exits "opening it again without changing it" 1 verify
  has "isn't enough" "$OUT" "this change has no added or edited spec"
  git rm -q $SPEC; .agentize/bin/index >/dev/null; save removed
  exits "nor is deleting it" 1 verify
  has "which counts as no spec" "$OUT" "this change has no added or edited spec"
  git reset -q --hard HEAD~1
  edit 's/An order over/Each order over/' $SPEC; save criterion; review approved
  exits "with a changed criterion" 0 verify
  edit 's/^status: active/status: finished/' $SPEC; .agentize/bin/index >/dev/null; save finished; rm -f .git/agentize/verdicts/*
  exits "it can be finished" 0 verify
  git switch -q main; git reset -q --hard HEAD~1; git switch -q work; back
  git switch -q main; git switch -qc removal; git rm -q "$CODE"; save removal
  exits "a change that only deletes" 1 verify
  has "skips lint" "$OUT" "lint: no added or edited code files"
  git switch -q work

  section "Two specs, another shell, a worktree, an interrupt"
  mkdir -p .agentize/project/specs/pay/refunds; printf -- '---\ndescription: Payments\n---\n' >.agentize/project/specs/pay/ABOUT.md
  sed 's/ORD/PAY/' $SPEC >.agentize/project/specs/pay/refunds/spec.md; .agentize/bin/index >/dev/null; save two; review approved
  exits "a second spec" 1 verify
  has "needs a review of its own" "$OUT" "Write to:     .agentize/project/reviews/pay/refunds.md"
  [ -d .agentize/project/reviews/pay ] && pass "whose folder is there" || fail "whose folder is there"
  has "and tests of its own" "$OUT" "PAY-1  MISSING"
  command_file test 'echo "<testsuite><testcase name=\"ORD_1\"/><testcase name=\"ORD_2\"/><testcase name=\"PAY_1\"/><testcase name=\"PAY_2\"/></testsuite>" >.git/agentize/test/a.xml'
  save tests; review approved; sed 's/ORD/PAY/' $REVIEW >.agentize/project/reviews/pay/refunds.md
  exits "with both it is done" 0 verify
  has "and names both reviews" "$OUT" "review: approved for pay/refunds"
  command_file lint 'exit 1'; save lint; review approved; sed 's/ORD/PAY/' $REVIEW >.agentize/project/reviews/pay/refunds.md
  exits "lint fails" 1 verify
  sed 's/^## Problems/- lint: it was there before/' .agentize/project/reviews/pay/refunds.md >"$WORK/r"; cp "$WORK/r" .agentize/project/reviews/pay/refunds.md
  exits "either review can excuse that" 0 verify
  rm -r .agentize/project/reviews/pay
  back
  for SH in ${TEST_SHELLS:-dash "bash --posix" "busybox sh"}; do
    command -v "${SH%% *}" >/dev/null || continue
    rm -f .git/agentize/checked
    exits "the whole run ($SH)" 0 verify
  done
  SH=sh
  git worktree add -q "$WORK/side" work~0 2>/dev/null; cd "$WORK/side" || exit 1
  [ "$LANG_" = node ] || ln -s "$R/.venv" .venv
  exits "in a linked worktree" 1 verify
  has "the review is its own" "$OUT" "Review missing for order-limits."
  cd "$R" || exit 1
  command_file test 'echo $$ >.git/pid; exec sleep 60'; save slow
  verify >/dev/null 2>&1 &
  while [ ! -s .git/pid ]; do sleep 0.1; done
  exits "a second run at the same time" 2 verify
  has "is refused" "$OUT" "verify is already running here"
  # verify is the parent of the test command.
  kill -TERM "$(ps -o ppid= -p "$(cat .git/pid)" | tr -d ' ')"; sleep 1
  if kill -0 "$(cat .git/pid)" 2>/dev/null; then fail "an interrupt stops the test command"; kill "$(cat .git/pid)"; else pass "an interrupt stops the test command"; fi
  same "and leaves no files" "" "$(ls .git/agentize/tmp)"
  same "or its lock" "" "$(ls .git/agentize/verify.pid 2>/dev/null)"
  same "or a verdict" "" "$(ls ".git/agentize/verdicts/$(verify --code-version)" 2>/dev/null)"
  wait 2>/dev/null
}
