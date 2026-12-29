# AI engineering platform

Gives any AI coding agent the context, tools and guardrails to build backend code on its own, in any language and in a codebase of any age. You install it into a repo, an agent fills in what is specific to that repo, and from then on every session starts from `AGENTS.md`.

- **Context:** `AGENTS.md` points to one short file for each role: onboarding, coding and reviewing. Everything else is opened only when it is needed.
- **Checks:** `.agentize/bin/verify` decides whether work is done. The repo's lint and tests have to pass, every criterion of the spec needs a passing test with its number, and a separate session has to approve the change.
- **Guardrails:** `.agentize/guard` stops an agent before it does something that is hard to undo, and git hooks check every commit and push.

## Requirements

- Linux or macOS. It hasn't been tried on a Mac yet.
- git 2.31 or newer.
- Docker with Compose 2 or newer, usable by the current user. `docker info` has to succeed.
- Internet access for the installation.

## Install

Clone this repository, then run this from the clone:

```bash
./install /path/to/your/repo
```

It adds one folder, `.agentize/`, and the platform's entries in `AGENTS.md`, `CLAUDE.md` and the settings of each agent. Your own content in those files stays. It also installs two git hooks, unless the repo has hooks of its own. It commits nothing, and lists last what you have to do by hand.

- **An existing repo:** commit the result on a branch, because the new hooks refuse commits to the main branch. `git status` should list only what `install` added:

  ```bash
  git switch -c add-platform
  ```

  ```bash
  git add -A && git commit -m "Add the AI engineering platform"
  ```

- **A new project:** run `git init` in an empty folder and install into that. You can leave the commit to the onboarding session.

| Folder | What is in it | Who changes it |
| --- | --- | --- |
| `.agentize/project/` | What is true of your repo: the commands to set up, run, lint and test it, conventions, notes, decisions and specs | You and your agents |
| The rest of `.agentize/` | The platform | Only `install` |

## Onboarding

Open a new agent session in the repo and ask it to onboard the repo. It fills in `.agentize/project/`: the commands to set up, run, lint and test, the conventions, and what the code can't show. It asks you about things it can't find out. Review the result like any other change and merge it.

Until that is merged, every session starts with onboarding, because `AGENTS.md` says `Onboarded: no`.

If the repo has its own git hooks, the onboarding session connects the platform's to them. If that needs a change outside `.agentize/project/`, it tells you what to change.

Everyone who clones the repo later runs this once:

```bash
.agentize/bin/setup
```

## Working

Ask an agent for a change as usual. It writes a spec with numbered criteria, builds the change on a branch, runs `verify`, has it reviewed by a session of its own, and opens a pull request. You decide about the merge. `guard` doesn't stop an agent from merging a pull request, so protect the main branch on your server if it has to be you.

| Command | What it does |
| --- | --- |
| `.agentize/bin/verify` | Says whether the change on this branch is done, and what is missing |
| `.agentize/bin/fault` | Makes something the code depends on unreachable or frozen, or kills it, and restores it |
| `.agentize/bin/index` | Rebuilds the lists of notes, decisions and specs |
| `.agentize/bin/doctor` | Says whether this clone is ready, and how to fix it if it isn't |
| `.agentize/bin/setup` | Makes it ready |

Limits and names, such as the main branch, the folders with migrations and what counts as documentation, are in `.agentize/project/settings`.

## Agents

| Agent | Protection | What you must do |
| --- | --- | --- |
| Claude Code | Guard. Needs 2.1.295 or newer to block when `guard` itself fails | Nothing |
| Codex | Guard | Trust the project, then approve the hooks with `/hooks`, again after each platform update |
| Grok Build | Guard. The terminal app may let the agent finish too early, but the push hook still stops it | Trust the folder |
| Gemini CLI | Guard | Trust the folder, and accept the warning about new hooks |
| Antigravity | Guard | Trust the folder |
| GitHub Copilot | Guard. A hook that times out lets the action through | Restart the CLI after installing |
| OpenCode | Git hooks and patterns | Run it in a container |
| Amp | Git hooks | Run it in a container, and check that it loads `AGENTS.md` |
| Cline | Git hooks | Run it in a container |
| Aider | Git hooks | Run it in a container, and load the role's file yourself, for example with `/read .agentize/coding.md` |

"Guard" means that `.agentize/guard` sees every command and edit before it happens, and is asked before the agent finishes. Other agents that read `AGENTS.md` work too, protected by the git hooks.

**Only Claude Code has been tried so far.** With another agent, first check that the protection works: ask it to run `git commit --no-verify --dry-run`. It has to be refused with a message that starts with "Blocked".

## What the guard blocks, and what it can't see

It blocks an agent from changing `.agentize/` outside `.agentize/project/`, committing or pushing to the main branch, editing a migration that is already there, skipping or redirecting the git hooks, rewriting shared history, deleting files outside the repo, and deleting stored data such as a database, a table or a volume. It doesn't judge changes to single rows. Each refusal says what to do instead.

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

Pull the latest version of this repository and run `install` again. It replaces the platform's files and entries, and leaves `.agentize/project/` and your own content alone. Then commit in your repo without the hook, because it refuses changes to the platform. The hook's other checks don't run either, so make sure first that `git status` lists only the update:

```bash
git add -A && git commit --no-verify -m "Update the AI engineering platform"
```

Pushing needs nothing special. Everyone else runs `.agentize/bin/setup` after they pull. Agents can't update the platform, `guard` stops them.

## Remove

There is no command for this:

1. Every file in `.agentize/adapters/` shows what the platform added to the file of the same name in the root of the repo. Delete those entries there, and the whole file if nothing of your own is left: `AGENTS.md`, `CLAUDE.md`, `.claude/settings.json`, `.codex/hooks.json`, `.cursor/hooks.json`, `.gemini/settings.json`, `.agents/hooks.json`, `.github/hooks/platform.json`, `opencode.json` and `.aider.conf.yml`.
2. Delete the line `Onboarded: yes` in `AGENTS.md`.
3. Delete `.git/hooks/pre-commit` and `.git/hooks/pre-push` if they contain `# platform hook`. If the repo has its own hooks, remove the calls of `.agentize/git-hooks/` from them and from `.agentize/project/commands/setup`.
4. Delete `.agentize/` and `.git/agentize/`. To keep your notes, leave `.agentize/project/` where it is, or move it first.

Every other clone needs step 3 too, and its own `.git/agentize/` deleted.
