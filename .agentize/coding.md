Work is finished only when `.agentize/bin/verify` says "done".

## Starting

1. Run `.agentize/bin/doctor`. If it says "broken", apply the fix it prints.
2. If you are picking up a task, switch to its branch. Find its spec in
   `.agentize/project/specs/INDEX.md`, read it and the plan next to it, do step 4, then go on with
   "Building".
3. If the current branch already belongs to this task, stay on it. Otherwise read
   `.agentize/project/conventions.md`. If it says the repo uses tickets and the request names none, ask
   for one, and carry on without it if nobody answers. Fetch, then open a branch from the
   latest main branch, named as the conventions say. If the main branch's `AGENTS.md` still
   says "Onboarded: no", because onboarding isn't merged yet, open it from the onboarded
   branch you are on instead.
4. Read `.agentize/project/overview.md`, which says what the system does and its main parts. Then open
   what fits the task from `.agentize/project/areas/INDEX.md`, facts the code can't show, and
   `.agentize/project/decisions/INDEX.md`, what was chosen and why.
5. Copy `.agentize/templates/spec.md` to `.agentize/project/specs/<feature>/spec.md`. Write down the
   request, your assumptions and numbered criteria. Every code change needs one, and a small
   change can have one criterion. A change that touches only documentation or `.agentize/project/`
   needs no spec, review or `verify`.
6. For anything but a small change, copy `.agentize/templates/plan.md` next to the spec and
   keep it current.

## Building

1. The commands in `.agentize/project/commands/` are `setup`, `run` and `run stop`, `lint [files]` and
   `test`. Run `lint` and `test` often.
2. Read `.agentize/rules/INDEX.md`, and open each rule file that fits what you are changing.
   Always read `testing.md` before writing tests.
3. The repo's own style and structure win over these rules, except for four that new code
   always follows: every external call has a timeout, background work is safe to run twice,
   schema changes are versioned migrations, and there are no secrets in code or logs.
4. Put each criterion's number in the name of its test, such as `ABC_2`.
5. If the change depends on another system or runs in the background, use
   `.agentize/bin/fault` to see how it behaves when that fails. Run it without arguments for
   its usage.
6. In the same change, update every note the code makes outdated, add what the code can't
   show, and record decisions in `.agentize/project/decisions/`. Use the templates. Then run
   `.agentize/bin/index`. The review session doesn't check this.

## Finishing

1. Fetch, merge the latest main branch if needed, and commit everything.
2. Run `.agentize/bin/verify` and fix what it reports, until only the review is missing, apart
   from failures this change didn't cause.
3. Start the review with the message `verify` printed, as described below. If it asks for
   changes, fix them, commit, and go back to 2.
4. Run `verify`. It must say "done".
5. Set the spec's status to `finished`, run `.agentize/bin/index`, and commit. The code
   version stays the same, so `verify` still says "done".
6. Push. The push hook finds the saved result.
7. Open the pull request, then delete the review file. If the repo has no remote, or you can't
   open a pull request, leave the branch and the review file as they are and tell the person.

Starting the review:

- Use the message exactly as `verify` prints it. Add nothing about your work, so that the
  reviewer judges the code and not your description.
- Start the session in this same checkout, not in a separate worktree or copy. The review
  file isn't committed, so it would be lost there.
- Use the first of these that works:
  1. Your own way of starting a helper with a fresh context, such as a subagent.
  2. Your own command-line program, run without interaction.
  3. `.agentize/guard waiting "<question>"`, then asking the person to open a session and
     paste the message.
- If you think a finding is wrong, prove it with a test or a reference to the code, add that
  to the spec's assumptions, and ask for a new review. Never edit the review file.
- If `verify` says that a review is incomplete, the session that wrote it may add the missing
  line. If you can't reach that session, start a new one.
