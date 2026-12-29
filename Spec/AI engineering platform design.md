# AI engineering platform: design

Dec 28, 2026 · @yo

## Purpose and core idea

This repository gives any AI coding agent the context, tools and guardrails to produce production-grade backend code on its own, in any language and in a codebase at any stage.

The design rests on three rules:

- **Markdown tells the agent what is true and which tool to use.** Everything beyond `AGENTS.md` loads only when needed.
- **Quality lives in checks that run and can fail.** One command, `verify`, decides whether work is done.
- **The agent decides what to test.** The platform gives it the tools and the rules, and a separate session checks its judgement.

### Constraints

- No lock-in to a language, framework, database, message queue or cloud provider.
- Works with any coding agent. The entry point is `AGENTS.md` at the project root.
- No pre-built features and no language-specific skeletons.
- Requires only Linux or macOS, git, Docker with Compose, and internet access to install packages.

### How to read this spec

This spec is the input for an implementation plan. It says what each part must do, and the plan decides how.

- **Plain statements are decisions.** The plan follows them.
- **“Explore” marks an open question.** It needs research or a prototype before that part is planned in detail. Each one says what the answer must settle.
- **A product named in an Explore note is a candidate, not a choice.**
- **“Accepted when” lists what must be demonstrated** before a part counts as built.
- **Limits such as 30 entries are defaults** that a repo can change in one settings file under `.agentize/project/`.

## Repository layout

Everything belongs to one of two owners, so the platform can be updated without touching project work.

```
AGENTS.md                  entry point: which file to start with, and whether the repo is
                           onboarded
CLAUDE.md                  one line: @AGENTS.md
.claude/ .codex/ .cursor/
.gemini/ .agents/
.github/hooks/             guard adapters
opencode.json
.aider.conf.yml            settings used by the git-hook adapters
install                    copies the platform into another repo
README.md, tests/
Spec/, Plan/               only in this repository, never installed

.agentize/                 SAME IN EVERY REPO except project/, put there by install, committed,
                           never edited
  bin/                     setup, doctor, index, verify, fault
  compose.yaml, container/ the platform’s own container
  guard                    the single guard script
  lib/                     code the tools share
  adapters/                the entries install adds to each agent’s config
  git-hooks/               pre-commit and pre-push
  rules/                   one file per concern, and INDEX.md
  templates/               one per file the agent writes
  onboarding.md            where to start in a repo that isn’t onboarded
  coding.md                where to start a coding task
  reviewing.md             where to start a review
  .gitignore               keeps the repo’s own ignore rules from hiding platform files

.agentize/project/         SPECIFIC TO THIS REPO, filled in by the agent, committed except reviews/
  overview.md              what the system does and its main parts
  conventions.md           how this repo names branches and uses tickets
  areas/                   one note per part of the system, and INDEX.md
  decisions/               what was chosen and why, and INDEX.md
  specs/<feature>/         spec and plan; INDEX.md sits in specs/
  reviews/                 one review per feature, ignored by git
  .gitignore               ignores reviews/
  settings                 changed limits
  commands/                setup, run, lint, test, and a note for any that can’t work
```

- **The platform tools add no language to the project.** They behave the same on Linux and macOS.
- **This repository uses the layout itself**, so someone can clone it, run onboarding once and start prompting. The agent runs `setup` itself when `doctor` says it’s needed.

## Context

The agent always loads `AGENTS.md`, which sends it to the file for its role. That file says which indexes to look in, and the agent chooses from them what to open.

| Kind | What it answers | Where it lives | Who writes it |
| --- | --- | --- | --- |
| Platform | How to work, and how to do things well | `.agentize/coding.md`, `reviewing.md`, `onboarding.md`, `rules/` | Shipped with the platform |
| Project | What is true of this system | `.agentize/project/overview.md`, `conventions.md`, `areas/`, `decisions/` | The agent, at onboarding and as it works, with answers from a person |
| Task | What is being built and how far it got | `.agentize/project/specs/<feature>/` | The agent, as it works |

### How the agent finds context

`AGENTS.md` only names the file to start with for each role. That file points to the context the role needs, at the moment it’s needed. `coding.md`, for example, points to the overview, the project’s indexes and the conventions when a task starts, and to the rules index when the agent writes code. `reviewing.md` points to the overview, the notes, the decisions and the rules.

Each index lists its files, with one line saying what each contains:

```
<topic>.md   <one line saying what this file contains>
```

### Notes

- **One topic per note:** a part of the system, an external system or a business concept. A note that starts to cover a second topic is split.
- **A description that is enough to choose by.** It says what the note contains, so the agent can decide without opening it.
- **Only what the code can’t show:** what business terms mean, how external systems really behave, which odd-looking code is deliberate, and open questions. Notes contain no folder maps.
- **Links instead of copies.** A note links to the schema or interface definition.
- **A light overview.** It holds only what the system does and its main parts. Everything else goes in a note.

### Updating notes and indexes

Every note, decision and spec starts with a header. In a note about code, `covers` lists the folders it describes:

```
---
description: <one line saying what this file contains>
covers: <folder>, <folder>
---
```

- **Notes:** the agent updates a note in the same change as the code that makes it outdated. It adds a note when it learns something that would have changed its approach, and removes one that no longer applies.
- **Indexes:** the `index` tool rebuilds them from the headers, and nobody edits them by hand. `pre-commit` runs it and stops the commit if a header is missing or an index changed, so the agent commits the updated version.
- **Growing folders:** an index holds at most 30 entries. The agent whose change passes the limit groups the files into subfolders by topic. Each subfolder gets its own index, and the parent index lists the subfolders.
- **Old entries:** replaced decisions and finished specs leave their index. The files stay.

The platform doesn’t use nested `AGENTS.md` files.

### What `AGENTS.md` contains

Every session loads this file, so it holds only two things:

- Which file to start with: `onboarding.md` if the repo isn’t onboarded, `reviewing.md` for a review, `coding.md` for a coding task.
- Whether the repo is onboarded: a line saying `Onboarded: no`, which onboarding changes to `Onboarded: yes`. It sits outside the platform’s block, so an update never resets it.

### Role files to ship

One file per role, directly in `.agentize/`. They are plain markdown, so they work the same in every agent.

| File | Must cover |
| --- | --- |
| `onboarding.md` | Everything under Onboarding |
| `coding.md` | Starting or picking up a task: `doctor`, the overview and the project’s indexes, the branch, the ticket, the spec, the plan. Building: the project commands, `fault`, the rules index, the four safety rules, keeping notes and decisions up to date. Finishing: `verify`, starting the review, the pull request |
| `reviewing.md` | Everything under The review session |

### Rule files to ship

Each file covers one concern in about a page. It holds a header with a description, numbered rules and a reason for each rule. No file names a language or framework.

| File | Must cover |
| --- | --- |
| `external-calls` | Timeouts, limited retries, behaviour while the other system is down |
| `background-work` | Safe repetition, restarts in the middle of a job, jobs that keep failing |
| `data` | Versioned migrations, changes that keep old code working, no data loss without a person’s approval |
| `interfaces` | A machine-readable definition for every new or changed interface, compatibility, input validation, error responses |
| `security` | Secrets, access checks, untrusted input |
| `observability` | Logs, health checks and metrics, with no secrets in them |
| `configuration` | Settings from the environment, a clear error when one is missing |
| `testing` | How to decide what to test from a diff: new behaviour, everything that uses the changed code, breaking changes, failing dependencies. Criterion numbers |
| `performance` | Stated load targets, limits on result size and queue growth |
| `dependencies` | Selection criteria, decision records |

**Explore: rule content.** Settle the exact rules per file, drawing on established engineering guidance.

### Files the agent writes

The platform ships a template for each.

| File | Must contain |
| --- | --- |
| `.agentize/project/overview.md` | What the system does and its main parts |
| `.agentize/project/conventions.md` | How branches are named, whether the repo uses tickets and what their IDs look like, and where each convention was found |
| Area note: `.agentize/project/areas/<topic>.md` | A header with `description`, and `covers` if it is about code. Facts the code can’t show, deliberate oddities, open questions |
| Decision: `.agentize/project/decisions/<topic>.md` | The choice, alternatives, reason, whether it has been replaced |
| `.agentize/project/specs/<feature>/spec.md` | The request word for word, the ticket if there is one, assumptions, out of scope, numbered criteria, status |
| `.agentize/project/specs/<feature>/plan.md` | Ordered steps and which are done |
| `.agentize/project/reviews/<feature>.md` | The review session’s answers, and the version of the code it reviewed. Never committed |

**Explore: file formats.** Settle one simple format for the file headers and settings that people, agents and the tools can all read.

## Project commands

The platform fixes what each command must achieve, and the agent fills in how for the repo’s stack. The platform tools reach the project only through these commands.

Each starts as a skeleton that states its contract, contains no commands, and fails with “not filled in” until it is completed.

| Command | Must do | Must report or leave behind |
| --- | --- | --- |
| `setup` | Make a fresh clone ready to run and test. Safe to run twice | Success or the missing piece |
| `run` | Start every service, worker and dependency that runs locally, each in its own container, and wait until all are ready. On request, stop them | How to reach each entry point, and which container each service, worker and dependency runs in |
| `lint` | Check formatting and run static checks, on everything or only on named files. Changes nothing | Each finding with its file and line |
| `test` | Run all tests, starting whatever they need | A results file naming every test and its outcome |

Rules for all four:

- They never ask questions, and they report success or failure through their exit status.
- They rely only on git, Docker, whatever `setup` installs, and the services the repo already uses.
- One set covers the whole repo.

**Explore: result format.** Settle which standard format `test` must produce so one tool can read any language. JUnit XML is a candidate.

## Platform tools

The tools ship finished and are plain command-line programs. `verify`, `guard` and `install` have their own sections below.

### Behaviour shared by every tool

- **Results:** each check ends as pass, fail or not checked. If the tool itself breaks, it says so and never looks like a pass.
- **Output:** a short summary in the terminal, plus the full log and a machine-readable result in a folder inside `.git/`, which git never tracks.
- **Failures:** each one says what is wrong, where, and what to do next.
- **No questions:** tools never wait for input.
- **Clean-up:** a tool removes every container, network and temporary file it created, even when interrupted.
- **Tracked files:** only `install` and `index` change them.

**Where the tools run:** anything that starts, stops or blocks something is a shell script on the machine, including `guard`, the git hooks and `fault`. The scripts work with the shells that ship with Linux and macOS. Reading and judging results, such as test results and secrets, happens in one container. `.agentize/compose.yaml` defines it, `setup` builds it on each machine, and it never controls Docker.

### `setup`

- **Used by:** `install`, as its last step, and by the agent in a fresh clone, because git doesn’t copy hooks with a clone.
- **Does:** checks the machine, builds the platform’s container, installs the git hooks if the repo has none, then calls the project’s `setup`.
- **If the repo already has git hooks,** it leaves them alone and says so. `.agentize/project/commands/setup` connects the platform’s hooks, in the way that repo manages its own.
- **Special case:** if the project’s `setup` isn’t filled in, it says so and still succeeds.
- **Accepted when:** running it twice changes nothing the second time, and hooks the repo already had still run.

### `doctor`

- **Used by:** a coding session, when it starts a task or picks one up.
- **Does:** inspects without changing anything.
  - Machine: git, Docker and Compose are present and running.
  - Setup: the platform’s container is built, and the git hooks are active.
- **Reports one state:** “ready” or “broken”, with a fix for each problem.
- **Accepted when:** each listed problem, created on purpose, is reported with the right state and a fix that works.

### `index`

- **Used by:** the agent and the commit hook.
- **Does:** builds `INDEX.md` for areas, decisions and specs from the file headers, as described under Updating notes and indexes. It can also only check, without writing. The index for `.agentize/rules/` ships ready-made.
- **Fails when:** a header is missing or incomplete, a link is broken, a `covers` path doesn’t exist, a folder is over its entry limit, or the platform’s block in `AGENTS.md` is over 200 lines. The repo’s own text in that file doesn’t count.
- **Accepted when:** the same files always give the same index, and each failure names the file to fix.

### `fault`

- **Used by:** the agent, in the tests it writes and while investigating a failure.
- **Takes:** one kind of failure, the service, worker or dependency to break, and how long it lasts.
- **Does:** creates the failure in the environment `run` started, reports when it is in effect, then restores normal operation.

| Failure | What happens |
| --- | --- |
| Unreachable | The dependency can’t be reached |
| Frozen | The dependency accepts connections and never answers |
| Killed | A service or worker stops abruptly in the middle of work, then restarts |

- **Never touches** anything `run` didn’t start. It accepts only names from the list of containers `run` reported.
- **Runs on the machine**, so a test that uses it must run where it can reach Docker.
- **Out of scope:** wrong or malformed answers from an external system. Those depend on the protocol, so the project’s own tests cover them.
- **Accepted when:** each failure can be seen from outside, works for HTTP, RPC and event-based services, and leaves the environment healthy afterwards.

`fault` uses only Docker’s own commands: it disconnects, pauses or kills a container. The project’s code and configuration stay unchanged.

**Explore: killing in the middle of work.** Settle how to know a job has started but not finished, for example by freezing one of its dependencies first.

## How a task runs

The agent writes down what “done” means before it codes, then works until `verify` agrees.

![Diagram: Work is done only when verify passes and a reviewer agrees (one task, from prompt to merge)](images/chart-105f8759b7d14403.png)

+ Start the task · Open a branch, then read what it needs
+ Write the spec · Assumptions and numbered criteria
+ Write the plan · Ordered steps; skipped if small
+ Build · Code and tests, lint and test often
+ Run verify (highlighted) · Checks, criteria and the approval
+ Review · A new session checks tests and rules
+ Pull request · Once it is done, the agent opens it
+ Merge · Spec and decisions stay in the repo
+ Start the task → Write the spec
+ Write the spec → Write the plan
+ Write the plan → Build
+ Build → Review: ready
+ Review → Build: fix
+ Run verify → Build: not done
+ Review → Run verify
+ Run verify → Pull request
+ Pull request → Merge

- **The spec** records the agent’s assumptions and ends with numbered criteria. Every code change has a spec, and a small one can hold a single criterion.
- **The plan** is the ordered steps. It can change freely, and a new session can resume from it. Small changes skip it.
- **The spec is judged and the plan is not.** `verify` checks results against the criteria, however the agent got there.

### Starting a task

Every task gets its own branch. Before it writes anything, the agent:

1. Checks the current branch. If it already belongs to this task, the agent stays on it.
2. If `.agentize/project/conventions.md` says the repo uses tickets, asks the user whether there is one for the task, unless the request already names it. A ticket can be an ID, a link or pasted text. If there is none, or nobody answers, the agent continues without it.
3. Opens a branch from the latest main branch, named as `.agentize/project/conventions.md` says.

`guard` blocks commits to the main branch, so a task that skips these steps is stopped at its first commit.

### Deciding what to test

The agent looks at its diff and decides which tests the change needs. The `testing` rules guide it, and the platform gives it the means: `run`, `test`, `lint` and `fault`. It can run existing tests, write new ones, check for breaking changes, and see how the change behaves when something it depends on fails.

### The review session

When the code is ready, the agent runs `verify`. If the review is missing, `verify` prints the exact message for a review session: the instructions to follow, the spec, the `git diff` command, the code version, the test results and where to write the answer. The agent starts a new session with that message, using the first of these that works:

1. its own way of starting a helper with a fresh context;
2. its own command-line program, run without interaction;
3. asking a person to open a session and paste the message.

The review session isn’t given the earlier conversation. It follows `.agentize/reviewing.md`, reads the spec, the diff and the rules that apply, and chooses from the project’s notes and decisions what it needs as context. It changes nothing. It looks outside the diff only to check a specific risk. It answers with evidence:

- Is anything in the spec missing, extra or misunderstood?
- Does each criterion’s test prove it, and would it fail if the code were wrong?
- Was anything that matters for this change left untested?
- Is any rule broken?
- Would any input or failure make the code do the wrong thing?

It reports only problems worth blocking the merge for. It leaves out style, anything `lint` catches, problems that were there before, and guesses. A second review checks the earlier problems and what has changed since.

Keeping notes and decisions up to date isn’t part of the review. The coding agent does that while it builds.

It writes its answers to `.agentize/project/reviews/<feature>.md` and ends with “approved” or a list of problems. The agent fixes the problems and asks for a new review until the change is approved. It then runs `verify` for the final verdict and marks the spec as finished. Once the pull request is open, or the branch is ready if there is nowhere to open one, it deletes the review file.

## `verify`

`verify` decides whether a change is done. It doesn’t decide what to test. The agent does that, and the review session checks its judgement. `verify` answers three questions:

| Question | Yes when |
| --- | --- |
| Do the repo’s checks pass? | `lint` and `test` pass |
| Is the spec met? | Every criterion has a passing test |
| Did the review approve it? | The review file approves the current code |

- **Used by:** the agent before it claims to be finished, and the push hook.
- **Compares** the current branch with the main branch on the remote, or the local one if there is no remote.
- **Checks commits only.** It refuses to run while there are uncommitted changes.
- **Gives one verdict:** “done” or “not done”, with a list of what is missing.
- **Failures the change didn’t cause** don’t count if the reviewer says so in the review file.
- **An unavailable command** is reported as not checked. It doesn’t fail the change.
- **A change to documentation, `.agentize/project/` or the platform’s own files only** doesn’t need `verify`, a spec or a review.

### Matching tests to the spec

- `verify` uses the specs added or changed in this branch.
- Each spec has its own prefix, and each criterion a number, such as `ABC-2`.
- Each test carries its criterion’s number in its name. A skipped test counts as missing.
- A criterion no test can prove is marked as such, and the reviewer judges it.
- A load target is an ordinary criterion, proven by a test that generates the load.

Example output for a spec with the prefix ABC:

```
ABC-1  passed
ABC-2  FAILED   <what the test reported>
ABC-3  MISSING  no test has this number
Verdict: not done
```

**Explore: test names.** Settle a way to write criterion numbers that is legal in the test names of all common languages and survives in their result files.

**Explore: up-to-date reviews.** Settle how `verify` knows that the code hasn’t changed since the review was written. Marking the spec as finished must not count as a change.

### Accepted when

- Each of the three questions has been shown to pass and to fail.
- It works for sample repos in at least two languages.
- An agent that sees only the output can fix each kind of failure.

## Guardrails

### Which rules win in an existing codebase

The repo wins on style and structure. The platform wins on a short list of safety rules:

- Every external call has a timeout.
- Background work is safe to run twice.
- Schema changes are versioned migrations.
- No secrets in code or logs.

New code must follow these even where old code doesn’t.

### `guard`

`guard` holds every rule about what an agent may do, so each rule is written once.

- **Used by:** the guard adapters before an action and when the agent tries to finish, and the commit hook on staged changes.
- **Takes:** a shell command, a file edit, the set of staged changes, or an attempt to finish.
- **Answers:** allow, or block with a reason and an alternative.

It blocks:

- any change to `.agentize/`, or to the platform’s entries in root files, once they are committed;
- committing to the main branch, once it has a first commit;
- edits to a migration that is already on the main branch;
- skipping, removing or redirecting git hooks;
- rewriting shared git history;
- deleting files outside the repo;
- deleting stored data, including Docker volumes the platform didn’t create.

How it behaves:

- **If `guard` breaks, the action is blocked** wherever the agent allows that setting. `guard` must therefore work in a fresh clone before `setup` has run, or it would block `setup` itself.
- **There is no override for the agent.** A person can run the command themselves.
- **It is a safety net, not a security boundary.** A script can hide what it does, so a container that sees only the repo is the real protection. An edit to `.agentize/` that gets past it still shows up in git and is stopped by `pre-commit`.
- **Working on the platform itself** needs edits to `.agentize/`. A person turns on a local development setting that is never committed. `guard` then allows those edits, and `doctor` reports that the setting is on.
- **Accepted when:** each blocked action is refused in different spellings, ordinary work isn’t blocked, and the delay isn’t noticeable.

**Explore: recognising commands.** Settle how to recognise a blocked action inside chained commands, short flags and scripts, and what to accept as undetectable.

### The finish check

- When the agent tries to finish, `guard` looks for the latest `verify` verdict on the current code. It doesn’t run `verify` itself.
- If the verdict is missing or “not done”, the agent is sent back with a list of what is missing.
- Finishing is always allowed when this session changed no code, such as a review session, or when the agent is waiting for a person’s answer.
- Agents without a guard adapter meet the same requirement at the push hook.
- **Accepted when:** an agent that skips `verify` or the review is sent back, and an agent that asks a person a question isn’t.

**Explore: finish check.** Settle how to recognise a session that changed no code or is waiting for an answer, and what happens when an agent stops obeying repeated refusals.

### Git hooks

| Hook | Runs |
| --- | --- |
| `pre-commit` | `guard` on staged changes, a secret scan, `lint` on the changed files only, `index`. Leaves out files that a merge brought in unchanged from the main branch |
| `pre-push` | Uses the saved `verify` verdict for the branch being pushed. Runs `verify` if the code has changed since. Skips it when the change doesn’t need one |

- They are installed for every agent and run whichever agent makes the commit.
- They run next to hooks the repo already has and never replace them. `.agentize/project/commands/setup` connects them in every fresh clone.
- **Accepted when:** both work in a repo with no hooks, with its own hooks, and with a hook manager.

**Explore: secret scanning.** Settle a free, offline scanner and how a repo marks a false alarm. Gitleaks is a candidate.

**Explore: active hooks.** Settle how `doctor` can tell that both hooks run, however they were connected.

### Agent adapters

An adapter connects one agent to the platform. It must make sure that the agent:

1. loads `AGENTS.md`;
2. runs `guard` before commands and edits, if it can call a script from a config file;
3. runs `guard` when it tries to finish, if it has a hook for that;
4. doesn’t skip git hooks by default.

Adapters contain no rules of their own, with one exception: OpenCode can’t call `guard` from its config, so its file repeats the block rules it can express as patterns.

**Guard adapters** stop a bad action before it happens and stop the agent from finishing too early. [All six agents have a finish hook](https://github.com/abranchesia/doneguard). Some also read the Claude Code file, so running `guard` twice for one action must be harmless.

| Agent | Config file | Known facts |
| --- | --- | --- |
| Claude Code | `.claude/settings.json` | Reads `CLAUDE.md`, which imports `AGENTS.md`. [Lets the action through if a hook crashes, unless set to block](https://openchamber.dev/blog/claude-code-hooks-permissions-sandbox/) [Allows finishing after eight refusals in a row by default](https://dbggr.dev/articles/catching-agent-false-completions/) |
| Codex | `.codex/hooks.json` | [Skips new hooks until the user approves them](https://aq.dev/guides/coding-agent-hooks-explained/) |
| Grok Build ([formerly Cursor](https://grok.com/news/cursor-is-now-grok-build)) | `.cursor/hooks.json` | Its terminal app also reads the Claude Code file |
| Gemini CLI | `.gemini/settings.json` | [Doesn’t read `AGENTS.md` unless told to](https://noteheld.com/guides/gemini-cli-agents-md) |
| Antigravity CLI | `.agents/hooks.json` | Reads `AGENTS.md`. Runs project hooks only in a trusted folder. [Lets the action through if a hook fails](https://antigravity.google/docs/hooks/) |
| GitHub Copilot | `.github/hooks/` | [Its CLI also reads the Claude Code file](https://docs.github.com/en/copilot/reference/hooks-reference) |

**Git-hook adapters** rely on the git hooks to catch problems at commit and push.

| Agent | Config file | Known facts |
| --- | --- | --- |
| OpenCode | `opencode.json` | [Can deny commands and edits by pattern](https://opencode.ai/docs/config/) |
| Amp | None | Reads `AGENTS.md`. Its hooks need a code plugin |
| Cline | None | [Reads `AGENTS.md`](https://docs.cline.bot/customization/cline-rules). [Its documentation now covers only hooks in a code plugin](https://docs.cline.bot/sdk/plugins). [Its older hook scripts still run, and the extension needs them turned on](https://docs.cline.bot/customization/clineignore) |
| Aider | `.aider.conf.yml` | Must be told to load `AGENTS.md`. [Skips git hooks by default](https://aider.chat/docs/git.html) |

An agent that isn’t listed still gets the git hooks. These hooks can’t undo a destructive command, so every agent in the second table should run in a container that sees only the repo.

**Explore: adapter details.** These agents change often. For each one, check the current documentation for its config format, how a hook answers “block”, and what the user must approve. Settle whether Cline’s hook scripts are dependable enough for a guard adapter.

## Technology choices

The platform never names a database, cache or message queue. It gives criteria, and the agent chooses and records the reason in `.agentize/project/decisions/`.

A new dependency qualifies when it:

- is actively maintained and pinned to a version;
- fits the spec and what the repo already uses.

## Installing into a repository

### `install`

`install` puts the platform into a target repo. It does the same thing for a first install and an update.

- **Used by:** a person, or an agent for a first install, from a clone of this repository.
- **Takes:** the path of the target repo.
- **Refuses** a target that isn’t a git repo, or a run that would have to change a committed file with unsaved edits.
- **Finishes** by running `setup`.
- **Never commits.** It ends with a list of what it added, extended and couldn’t do, and how to start onboarding.

| In the target repo | Committed | What `install` does |
| --- | --- | --- |
| `.agentize/`, except `project/` | Yes | Replaces it completely |
| `.agentize/project/` | Yes | Creates it with skeletons if it’s missing. Otherwise never touches it |
| `AGENTS.md`, `CLAUDE.md` | Yes | Creates or refreshes the platform’s marked block. On a first install, adds `Onboarded: no` below the one in `AGENTS.md` |
| Agent config files | Yes | Creates or refreshes the platform’s entries |
| `.git/hooks/` | No | Leaves it to `setup` |

If a file can’t be extended safely, `install` leaves it unchanged and prints what to add by hand.

**Accepted when:** it works on an empty repo, on a repo with its own `AGENTS.md`, agent configs and hooks, and as an update. No existing content is lost in any of them.

**Explore: merging config files.** Settle how to add and later find the platform’s entries in each config format, including files with comments.

**Only a person updates the platform.** They run `install` and commit the result with the git hooks skipped.

### Onboarding

Onboarding fills in `.agentize/project/` for the first time. It happens once, in its own session. `AGENTS.md` sends any session to `.agentize/onboarding.md` while it says `Onboarded: no`. If that session was asked for a coding task, it onboards the repo and then says that the task can start in a new session.

It is self-contained:

- **It changes only `.agentize/project/` and the `Onboarded` line in `AGENTS.md`.** It never changes existing code or configuration.
- **It has no tools or checks of its own.** Only agents read the `Onboarded` line. No tool or hook does.

The instructions:

1. Check that no unmerged branch is onboarded already. Then open a branch and commit the files that installing the platform added.
2. Read the code, README and CI configuration, and any nested `AGENTS.md` files.
3. Fill in the four project commands using what the repo already has, and run each one to show that it works. If the repo has its own git hooks, `setup` also connects the platform’s. If that needs a change outside `.agentize/project/`, the agent writes it down for a person to make.
4. Look for the repo’s conventions for branch names and tickets in its documentation, existing branches, commits and pull request templates. Write them to `.agentize/project/conventions.md` and ask a person to confirm them. If there are none, propose simple ones.
5. Ask a person about what the code can’t show. If nobody answers, record the question in the note it concerns and continue.
6. Write the overview. Write area notes and decisions only for what the person or the existing documentation made clear.
7. Change the line in `AGENTS.md` to `Onboarded: yes`, and open the pull request.

A branch made from an onboarded branch is onboarded too, because the line comes with it. Until onboarding is merged, new tasks branch from there.

If a command can’t meet its contract without a change outside `.agentize/project/`, the agent marks it as unavailable and writes a note next to it, such as `.agentize/project/commands/run.md`. The note says what doesn’t work, why, and what would have to change. Running the command prints the path of its note.

**In an empty repo,** the agent chooses the stack from the person’s answers and what is available, records it in `.agentize/project/decisions/`, and fills in the four commands to suit. They succeed while there is nothing yet to run, lint or test.

**Accepted when:** on an unfamiliar open-source backend, only `.agentize/project/`, the `Onboarded` line and the installed files have changed, and each command works or has a note that says why not.

### What the README must cover

- Requirements on the machine.
- Installing into an existing repo and into a new project, and what to commit afterwards.
- Running onboarding.
- How to approve hooks in agents that ask for it.
- Updating the platform.
- Removing the platform by hand.
- Which agents are supported, how each is protected, whether each is tested, and which ones should run in a container.
