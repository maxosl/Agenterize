This repo isn't onboarded yet. Your only task is to fill in `.agentize/project/` for it. Outside
that folder, change only the "Onboarded" line in AGENTS.md: no code, no configuration. Commit the files
that `install` added as they are.
If you were asked for something else, do this first. Then say that the repo is onboarded
and that the task can start in a new session, on this branch or after the merge.

1. Fetch, then check that nobody has onboarded the repo on a branch that isn't merged yet:
   git for-each-ref --format='%(refname)' refs/heads refs/remotes | while read -r ref; do
     git grep -l '^Onboarded: yes' "$ref" -- AGENTS.md; done
   If that prints a branch, stop, and tell the person to merge it or start from it.
   If the repo has no commits yet, commit the installed files on the main branch and, if
   there is a remote, push it. Then open a branch, for example `onboarding`. If the files
   `install` added are already committed, start it from the branch that has them. If not,
   commit them on the new branch first.
2. Read the code, README and CI configuration, and any nested AGENTS.md files.
3. Fill in the four commands in `.agentize/project/commands/`. Each file states its contract. Use
   what the repo already has, and run each one to show that it works. Let two checkouts
   run at once: Docker chooses the ports, and each checkout has its own project name.
   If `lint` finds problems in existing code, make narrow exceptions for them in the
   checker's settings. `run` also starts dependencies the code can do without. Write no
   passwords into these files, also not for local use, because the commit hook refuses them.
4. If the repo has its own git hooks, find out how it manages them. Make
   `.agentize/project/commands/setup` connect `.agentize/git-hooks/pre-commit` and `pre-push` in
   every clone, next to the existing hooks, passing on arguments and standard input. If
   that needs a change to a tracked file outside `.agentize/project/`, write what to change in
   `.agentize/project/conventions.md` and tell the person.
5. If a command can't meet its contract without a change outside `.agentize/project/`, make it
   print the path of a note and exit 69. In the note, `.agentize/project/commands/<command>.md`,
   write what doesn't work, why, and what would have to change.
6. Fill in `.agentize/project/conventions.md` from the documentation, branches, commits and pull
   request templates. Ask a person to confirm it. If there are no conventions, propose
   simple ones.
7. Check the defaults in `.agentize/project/settings`, above all `main-branch`, `migrations` and
   `documentation`. Set the ones that don't match this repo.
8. Ask a person about what the code can't show. If nobody answers, record the question
   under "Open questions" in the note it concerns and carry on.
9. Write `.agentize/project/overview.md`. Write area notes and decisions only for what a person or
   the documentation made clear. Choices of your own, such as the checker `lint` uses, go
   into `.agentize/project/conventions.md`, marked as not confirmed. Use `.agentize/templates/`,
   then run `.agentize/bin/index`.
10. Run `.agentize/bin/setup`. It must pass, unless all that is left is the change from
    step 4 that a person has to make. Check that nothing in `.agentize/project/` still says "Not
    filled in". In AGENTS.md, change "Onboarded: no" to "Onboarded: yes". Commit, push and
    open the pull request. If you can't open one, leave the branch ready and tell the
    person.

If the repo is empty, ask the person what they want to build and which stack they
prefer. Choose from their answers and what is available, or by yourself if nobody
answers, and record it in `.agentize/project/decisions/`. Fill in all four commands now. They must
succeed while there is nothing to run, lint or test, so `test` writes a valid result
file with no tests. A repo is empty if it holds only the platform, a README and a
licence. In a clone of the platform's own repository, ignore `install`, `tests/`,
`Spec/` and `Plan/`.
