# AI engineering platform

Gives any AI coding agent the context, tools and guardrails to build backend code on its own, in any language and in a codebase of any age. You install it into a repo, an agent fills in what is specific to that repo, and from then on every session starts from `AGENTS.md`.

- **Context:** `AGENTS.md` points to one short file for each role: onboarding, coding and reviewing. Everything else is opened only when it is needed.
- **Checks:** `.platform/bin/verify` decides whether work is done. The repo's lint and tests have to pass, every criterion of the spec needs a passing test with its number, and a separate session has to approve the change.
- **Guardrails:** `.platform/guard` stops an agent before it does something that is hard to undo, and git hooks check every commit and push.

## Requirements

- Linux or macOS.
- git 2.31 or newer.
- Docker with Compose 2 or newer, usable by the current user. `docker info` has to succeed.
- Internet access while the container is built and packages are installed.

The scripts were tested on Linux with dash, bash and BusyBox, and in an image with bash 3.2 and the awk that macOS uses. **They haven't been run on a Mac yet.**

## Install

Clone this repository, then run this from the clone:

```bash
./install /path/to/your/repo
```

It adds `.platform/`, a blank `project/`, and the platform's entries in `AGENTS.md`, `CLAUDE.md` and the settings of each agent. Your own content in those files stays. It also installs two git hooks, unless the repo has hooks of its own. It commits nothing, and lists last what you have to do by hand.

- **An existing repo:** commit the result on a branch, because the new hooks refuse commits to the main branch. `git status` should list only what `install` added:

  ```bash
  git switch -c add-platform
  ```

  ```bash
  git add -A && git commit -m "Add the AI engineering platform"
  ```

- **A new project:** run `git init` in an empty folder and install into that. You can leave the commit to the onboarding session.

**The name `project/` can't be changed.** Some build tools use that name for a folder of their own, sbt for example. `install` stops if the repo has such a folder, and also if it has another tool's `.platform/`.

## Onboarding

Open a new agent session in the repo and ask it to onboard the repo. It fills in `project/`: the commands to set up, run, lint and test, the conventions, and what the code can't show. It asks you about things it can't find out. Review the result like any other change and merge it.

Until that is merged, every session starts with onboarding, because `AGENTS.md` says `Onboarded: no`. This also applies to a clone of this repository, which you can use as the start of a new project. Point its remote to a repository of your own first, because onboarding ends with a push.

If the repo has its own git hooks, the onboarding session connects the platform's to them. If that needs a change outside `project/`, it tells you what to change.

Everyone who clones the repo later runs this once:

```bash
.platform/bin/setup
```

`.platform/bin/doctor` says at any time whether a clone is ready, and how to fix it if it isn't.

## Working

Ask an agent for a change as usual. It writes a spec with numbered criteria, builds the change on a branch, runs `verify`, has it reviewed by a session of its own, and opens a pull request. You decide about the merge. `guard` doesn't stop an agent from merging a pull request, so protect the main branch on your server if it has to be you.

| Command | What it does |
| --- | --- |
| `.platform/bin/verify` | Says whether the change on this branch is done, and what is missing |
| `.platform/bin/fault` | Makes something the code depends on unreachable or frozen, or kills it, and restores it |
| `.platform/bin/index` | Rebuilds the lists of notes, decisions and specs in `project/` |
| `.platform/bin/doctor` | Says whether this clone is ready |
| `.platform/bin/setup` | Makes it ready |

Limits and names, such as the main branch, the folders with migrations and what counts as documentation, are in `project/settings`.

## Agents

| Agent | Protection | What you must do |
| --- | --- | --- |
| Claude Code | Guard. Needs 2.1.295 or newer to block when `guard` itself fails | Nothing |
| Codex | Guard | Trust the project, then approve the hooks with `/hooks`, again after each platform update |
| Grok Build | Guard. The terminal app's documentation doesn't say that a hook can refuse a finish, so rely on the push hook there | Trust the folder |
| Gemini CLI | Guard. Replaced by Antigravity CLI for free and Google One users since 18 June 2026 | Trust the folder, and accept the warning about new hooks |
| Antigravity | Guard | Trust the folder |
| GitHub Copilot | Guard. A hook that times out lets the action through | Restart the CLI after installing |
| OpenCode | Git hooks and patterns | Run it in a container |
| Amp | Git hooks. Its current public documentation doesn't mention `AGENTS.md`, so check that it loads | Run it in a container |
| Cline | Git hooks | Run it in a container |
| Aider | Git hooks. Its documentation doesn't say that it opens files `AGENTS.md` mentions | Run it in a container, and load the role's file yourself, for example with `/read .platform/coding.md` |

"Guard" means that `.platform/guard` sees every command and edit before it happens, and is asked before the agent finishes. Other agents that read `AGENTS.md` work too, protected by the git hooks.

**The adapters were built from each agent's documentation.** Only Claude Code was tried so far, version 2.1.358, on Linux: it called `guard`, which stopped a commit that skips the hooks. Whether `guard` stops it from finishing too early hasn't been tried. Claude subagents also onboarded a public Flask app, did one coding task in it with a review by another subagent, and reviewed a sample in which they found the planted bug and the planted broken rule. They followed the instructions by reading them, and that app's own hooks weren't active in their session. The other agents haven't been tried at all.

## What the guard blocks, and what it can't see

It blocks an agent from changing `.platform/`, committing or pushing to the main branch, editing a migration that is already there, skipping or redirecting the git hooks, rewriting shared history, deleting files outside the repo, and deleting stored data such as a database, a table or a volume. It doesn't judge changes to single rows. Each refusal says what to do instead.

It judges the text of a command, so it can't see:

- what a script or program does internally, or files that other languages change;
- variables other than `$HOME`, `$PWD` and `$TMPDIR`, aliases, encoded text, and file names that come through a pipe;
- edits by a tool that the agent's settings don't hand to it;
- settings that switch the hooks off. An agent's own `disableAllHooks`, or a rule added later that allows more, isn't noticed.

The git hooks catch much of that at the next commit or push. They don't protect files outside the repo or stored data. **For full protection, run the agent in a container without access to anything it must not change.**

An agent can stop early by claiming that it waits for an answer, or after being sent back three times. Its work still can't be pushed until `verify` says "done". A person can always skip a hook with `--no-verify`.

The secret scan sees what `git commit` adds. Git runs no hook for `rebase --continue`, a clean `cherry-pick` or `revert`, and the scanner leaves out some files by itself, such as lock files, images and `node_modules/`.

If the secret scan reports something that isn't a secret, put `betterleaks:allow` in a comment on that line.

## Update

Pull the latest version of this repository and run `install` again. It replaces `.platform/`, updates the platform's entries, and leaves `project/` and your own content alone. Then commit in your repo without the hook, because it refuses changes to `.platform/`. The hook's other checks don't run either, so make sure first that `git status` lists only the update:

```bash
git add -A && git commit --no-verify -m "Update the AI engineering platform"
```

Pushing needs nothing special. Everyone else runs `.platform/bin/setup` after they pull. Agents can't update the platform, `guard` stops them.

## Remove

There is no command for this:

1. Every file in `.platform/adapters/` shows what the platform added to the file of the same name in the root of the repo. Delete those entries there, and the whole file if nothing of your own is left: `AGENTS.md`, `CLAUDE.md`, `.claude/settings.json`, `.codex/hooks.json`, `.cursor/hooks.json`, `.gemini/settings.json`, `.agents/hooks.json`, `.github/hooks/platform.json`, `opencode.json` and `.aider.conf.yml`.
2. Delete the line `Onboarded: yes` in `AGENTS.md`.
3. Delete `.git/hooks/pre-commit` and `.git/hooks/pre-push` if they contain `# platform hook`. If the repo has its own hooks, remove the calls of `.platform/git-hooks/` from them and from `project/commands/setup`.
4. Delete `.platform/` and `.git/platform/`.
5. Delete `project/` only if you don't want to keep the notes.

Every other clone needs step 3 too, and its own `.git/platform/` deleted.

## Changing the platform itself

`Spec/` says what each part must do, and `Plan/` how it is built and why. In a clone where you work on `.platform/`, switch off its protection against that:

```bash
git config platform.develop true
```

Agents can't do this themselves. For a commit, only the secret scan and `guard`'s remaining rules then run, and pushes aren't checked. `project/` has to stay equal to `.platform/templates/project/`, and the root files to `.platform/adapters/`.

```bash
tests/run
```

runs all tests, and `tests/run 03 04` only those of steps 3 and 4. They need Docker, the internet, Node 20 or newer, and Python 3.12 or newer with `venv`.
