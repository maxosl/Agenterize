# AI engineering platform: implementation

This document tells the implementing session exactly what to build. It answers every "Explore" item in [the design spec](<../Spec/AI engineering platform design.md>) and fills the gaps found while planning.

- **Read the spec first** for the purpose. Where the two differ in detail, this document wins.
- **Don't invent behaviour.** If something is missing here and in the spec, choose the simplest option that fits both and add it to "Decisions" below.
- **Facts marked "unverified"** weren't tested. Section 17 lists each one with its test. Run the test before relying on the fact.
- **[`reference/`](reference/)** holds tested code to copy: `json.awk`, `split.awk` and `version.sh`.

Contents: 1 Before you start · 2 Decisions · 3 Files · 4 Formats · 5 Shared code · 6 The platform's container · 7 Project commands · 8 Setup, doctor, index · 9 fault · 10 verify and the review · 11 guard · 12 Git hooks · 13 Agent adapters · 14 install · 15 Text to ship · 16 Order of work · 17 Unverified facts

## 1. Before you start

- **Docker must be usable** by the current user: `docker info` has to succeed. Section 17 says what was tested, on Docker's own engine and on Docker Desktop.
- **The repository root is the folder that contains `Spec/` and `Plan/`.** It is already a git repository, with `main` as its main branch.
- **`Spec/` and `Plan/` stay in this repository** and are never installed elsewhere. This document and `reference/` are in `Plan/`.
- **Run `git config platform.develop true` yourself, before anything else.** It lets you edit `.agentize/` once `guard` is active, see 5.4. The `guard` you build stops agents from turning it on, so in a later clone a person has to do it.
- **`tests/run` runs all tests,** `tests/run 03 04` only those of steps 3 and 4, and `tests/run-mac-like` those that work without Docker and Node in an image that resembles macOS. They need Docker, the internet, Node 20 or newer, and Python 3.12 or newer with `venv`.
- **Don't onboard this repository.** Its `AGENTS.md` says `Onboarded: no` for the people who clone it. You are building the platform, so ignore that line and the role files.

## 2. Decisions

### Answers to the spec's open questions

| Question | Answer |
| --- | --- |
| Rule content | Section 15.3 |
| File formats | `key: value` headers and settings, section 4 |
| Result format | JUnit XML, section 7 |
| Killing in the middle of work | Kill when the service logs a given text, optionally while a dependency is frozen, section 9 |
| Test names | `ABC_2` or `ABC-2`, section 10.3 |
| Up-to-date reviews | A hash of the code, called the code version, section 5.3 |
| Recognising commands | Split the command into simple commands, then apply fixed rules, section 11 |
| Finish check | Compare the code version with the one at the session's start. The agent declares that it is waiting. Three refusals at most, section 11.4 |
| Secret scanning | Betterleaks 2.0.3, section 6.3 |
| Active hooks | Run the hooks once with a probe, section 8.2 |
| Merging config files | Merge plain JSON by structure, print instructions for anything else, section 14.2 |
| Adapter details, and Cline | Section 13. Cline gets no guard adapter |

Betterleaks replaces the spec's candidate, Gitleaks. Gitleaks now gets security patches only, and its author has moved to Betterleaks. Betterleaks 2.0.3 was released on 16 December 2026 under the MIT licence.

### Decisions this document adds

1. **Each role has one markdown file in `.agentize/`:** `onboarding.md`, `coding.md` and `reviewing.md`. `AGENTS.md` says which one to start with. Don't use skills, commands or anything else that differs between agents.
2. **The line `Onboarded: no` or `Onboarded: yes` in `AGENTS.md` says whether the repo is onboarded.** It is for agents only. No tool or hook reads it, and there is no other marker, state, command or check.
3. **Onboarding changes only `.agentize/project/` and that line.**
4. **The platform's own files aren't code,** see 5.3. Installing or updating it needs no spec, review or `verify`.
5. **`lint` checks only the files the change touched**, in `pre-commit` and in `verify`. An agent that touches a file with old findings fixes them, or the reviewer excuses them.
6. **There is no coverage rule.** The criteria and the review decide whether testing is good enough.
7. **Update from the main branch before the review, not after.** Merging changes the code version, so it needs a new review.
8. **An edit whose file path `guard` can't find is allowed and logged**, because `pre-commit` still checks the result. A shell call it can't read is blocked, because nothing would catch that later.
9. **The system's temporary folders don't count as "outside the repo"** for deletions. Ordinary work needs them.
10. **Pushing to the main branch counts as committing to it.**
11. **Force-pushing is blocked on every branch**, because anything pushed may be shared.
12. **Agents may install the platform but not update it.** `guard` blocks an update.
13. **Everything is in one folder, `.agentize/`,** also the part that belongs to the repo, `.agentize/project/`. A `project/` in the root of the repo clashed with build tools that use that name, such as sbt. Decision 59 says what this means for the tools.
14. **`verify` writes the review session's first message,** section 10.4. The handoff is text with file paths, so it works with any agent.

Settled while building. The first three were asked and answered on 29 December 2026:

15. **The default `documentation` names licence files exactly.** Matching ignores case, so `**/LICENSE*` would also have covered source files such as `src/license.go`.
16. **The `documentation` setting at the base decides what is code,** in "touches code" and in the code version. A branch can't exempt its own changes. A changed setting takes effect once it is on the main branch.
17. **While `.agentize/project/settings` can't be read, `guard` allows only an edit to that file.** Otherwise a typo in it would also block its own correction.
18. **`AGENTS.md` and `CLAUDE.md` are the platform's own files too,** so they aren't code whatever `documentation` says.
19. **The diff for the secret scan has fixed options:** `--text --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/`. Without them, a user's git settings or a `-diff` attribute could hide a secret. If a finding's file isn't in the diff, the scan fails as broken.
20. **An entry that a new adapter no longer has is removed on update,** if the target still has it exactly as the previous adapter did. Otherwise old hooks would stay for ever.
21. **A test case with `status="notrun"` or `"disabled"` counts as skipped.** GoogleTest writes disabled tests that way.
22. **A criterion with both a `met` and a `not met` line in the review isn't met.**
23. **`index` also fails for** a spec directly in `.agentize/project/specs/`, a spec inside another spec's folder, and an `INDEX.md` in a folder with nothing else left. All three would otherwise be ignored silently.
24. **`/dev/shm` and `/dev/mqueue` in the container are writable too.** They are in memory and vanish with the container, so that is harmless.
25. **`reference/split.awk` was corrected.** The first version couldn't read a commit message passed as `$(cat <<'EOF' ... EOF)` if it contained an apostrophe or a bracket, which is how some agents always commit. It also took a quoted `">"` for a redirection, and missed a here-document piped into a shell. Its output now marks each line as a command, a write or a subshell.
26. **`find` with a filter such as `-name` may delete from the repo root,** because that doesn't delete the repo. `find . -delete` is blocked.
27. **Rule 7's text patterns also don't apply to `gh`, `glab`, the platform's own tools, programs that only look things up or compare, such as `which`, `man`, `find` and `diff`, and the text after `-m`.** A pull request, a question or a message may mention such a command.
28. **Without a main branch to compare with, finishing is allowed.** There is nothing `verify` could judge.
29. **Rule 7 also reads what a here-document, or `echo` and `printf` through a pipe, give to a database client.** That is the most usual way to run SQL.
30. **Linked worktrees count as part of the repo in rule 6,** as they do in the other rules. Deleting files in them is allowed, deleting a whole one isn't.
31. **File names that reach a command through a pipe aren't checked,** as in `grep -l x -r . | xargs sed -i ...`. `pre-commit` still finds the result.
32. **`.agentize/.gitattributes` and `.agentize/project/.gitattributes` keep line endings as LF** for the scripts and the indexes. With `core.autocrlf=true` no script would start otherwise. `index` ignores a CR when it compares.
33. **`index` writes nothing if a check fails,** and doesn't say then whether an index is out of date.
34. **Text such as `<reason>` that is left from a template doesn't count.** In a criterion it is an error, and in a review it is neither `met` nor an excuse.
35. **The container gets staged files exactly as git stores them,** from `git cat-file`. Checking them out applies `.gitattributes`, and a `working-tree-encoding` or a filter could then hide a secret.
36. **The probe of `pre-push` sends its marker through standard input too.** A hook manager that doesn't pass on standard input would look active, and every push would go through unchecked.
37. **If the commit has a `.agentize/` but its files are missing in the folder, the installed hook refuses.** Before, it did nothing, for example with `git --git-dir=... push` from another folder.
38. **For a push only the target counts.** A tag that is pushed to a branch is checked like any other commit. Git's notes (`refs/notes/`) are skipped like tags.
39. **`setup` keeps a changed platform hook in `STATE/replaced/`** when it replaces it, and counts a link in the hooks folder as the repo's own hook.
40. **Known gaps of the secret scan:** git runs no `pre-commit` for `rebase --continue`, a clean `cherry-pick` or `revert`, and Betterleaks leaves out some files by itself, such as lock files, images and `node_modules/`. The README says so.
41. **A spec counts as added or edited only if something besides its `status:` differs from the base,** as in the code version. Otherwise finishing a spec that was opened again would lose the verdict. Work under an old spec needs a new or changed criterion.
42. **To find the main branch, `verify` and `pre-push` read `main-branch` from the commit they judge,** because the base isn't known yet.
43. **`verify` stops without a verdict if the files or the commit changed while `lint` and `test` ran,** if old results can't be deleted, or if a result file can't be read. Only one `verify` runs at a time in a checkout.
44. **Known limits of excused failures:** tests with the same `classname` and `name` can't be told apart, and a failure that a test runner reports only through its exit code goes unnoticed next to an excused one. Numbers in the name of a group count only if the runner puts them into `classname` or `name`.
45. **The names in `run/services` use only letters, digits, dots, dashes and underscores,** as Docker's own names do. `fault` refuses others, because it uses the names in lists and file names.
46. **`fault` says `restored` only if Docker confirmed it.** Once it restores, no signal stops it. If Docker fails, it exits `1` and keeps the file in `STATE/faults/`. If the container disappeared meanwhile, it also exits `1`. A container that Docker deletes when it stops can't be killed.
47. **To stop `fault` early, send it TERM.** A program that a script starts in the background ignores the signal of Ctrl-C.
48. **`install` also stops if the target has a `.agentize/` that isn't this platform's.** Until decision 59 the folder was called `.platform/`, a name that Platform.sh and Elastic Beanstalk use too.
49. **`install` leaves a root file "by hand" if it is a link or lies in a linked folder,** except when `AGENTS.md` and `CLAUDE.md` are the same file inside the repo. Writing through a link could change a file outside the repo. A file that isn't UTF-8 text, or that isn't checked out, is left too.
50. **`install` writes `.agentize/` last,** after the root files, and replaces each file in one step. Interrupts wait until all are written. A run that is killed anyway still finds the previous adapters next time, and can be repeated. Only one `install` runs at a time.
51. **`install` exits `1` if the target's `setup` fails.** The files are in place then, and it says so. The target has to be the root of its repo.
52. **After a first install on the main branch, `install` says to commit on a branch,** because the new hooks refuse commits to the main branch.
53. **Entries of an adapter file that the platform no longer has are removed on update too.** If a file is left "by hand", `install` prints the previous entries as well, and keeps them in `STATE/by-hand/` for its next run.
54. **An update stops if `.agentize/` holds files that git doesn't track,** because replacing the folder would delete them. If the repo ignores file modes, `install` says how to store that the scripts can be run.
55. **Three texts to ship were made clearer:** where the onboarding branch starts, what a reviewer does with failures in the results, and which changes need no spec.
56. **`guard` doesn't stop an agent from merging a pull request,** for example with `gh pr merge`. The spec doesn't ask for it. The README recommends protecting the main branch on the server.
57. **Trying onboarding on a public Flask app showed gaps in the texts,** so they now say: where files belong that only the commands need (in `.agentize/project/commands/`, because the code version covers it), what `fault` needs from `run`'s containers, what to do with old `lint` findings and with optional dependencies, where questions and unconfirmed choices go, and which branch the next task starts from.
58. **`verify`'s message also names the checkout.** An agent's helper can start in another folder, so in the first real task the agent had to add this itself.
59. **The platform's folder is called `.agentize/`, and `project/` lies inside it.** So an install adds only one folder with a name of its own. `.git/platform/` is now `.git/agentize/`. What follows from it:
    - `guard` and `pre-commit` protect everything in `.agentize/` except `.agentize/project/`. Deleting or moving `.agentize/` as a whole, or a pattern such as `.agentize/*`, stays blocked.
    - `install` never moves, replaces or deletes `.agentize/project/`, also not for a moment. It replaces the other entries one by one.
    - `HEAD:.agentize/guard` tells whether the platform is committed, because `.agentize/` can also exist with only the notes in it.
    - OpenCode's patterns name the platform's files one by one. A pattern for all of `.agentize/` would also cover the notes, and an `allow` after it could undo a stricter rule of the user.
    - The marks `platform:begin` and `platform:end`, `platform.develop`, `PLATFORM_OUT` and the names of the Docker images stay as they are.
60. **The form of a review stays strict, and `reviewing.md` says so.** In the end-to-end test an approval with "met, by ..." was refused, which cost a whole new review. Accepting it would also accept "met, except ...". So the session that wrote the review may correct its form.

## 3. Files

```
AGENTS.md  CLAUDE.md
.claude/settings.json  .codex/hooks.json  .cursor/hooks.json
.gemini/settings.json  .agents/hooks.json  .github/hooks/platform.json
opencode.json  .aider.conf.yml
install  README.md  tests/  Spec/  Plan/ only in this repository

.agentize/
  bin/setup doctor index verify fault
  guard
  git-hooks/pre-commit  git-hooks/pre-push
  lib/common.sh  json.awk  split.awk  rules.awk
  compose.yaml  .gitignore  .gitattributes
  container/Dockerfile  container/tools.py
  adapters/                 one file per agent config, same relative path as its target
  rules/<ten files>.md  rules/INDEX.md
  templates/area.md decision.md spec.md plan.md review.md about.md
  templates/project/        the starting content of .agentize/project/
  onboarding.md  coding.md  reviewing.md

.agentize/project/
  overview.md  conventions.md  settings  .gitignore  .gitattributes
  areas/  decisions/  specs/  reviews/
  commands/setup run lint test  commands/<command>.md
```

- `install`, `guard`, and everything in `bin/`, `git-hooks/` and `.agentize/project/commands/` except notes, is executable.
- **In this repository `.agentize/project/` stays exactly equal to `.agentize/templates/project/`,** so someone can clone it and start with onboarding. Never fill it in. For the same reason its `AGENTS.md` always says `Onboarded: no`.
- `.agentize/project/.gitignore` contains the single line `/reviews/`. Without the first slash it would also ignore a folder such as `.agentize/project/areas/reviews/`.
- `.agentize/.gitignore` takes back every ignore rule for the platform's own files: `!/*`, and one line such as `!/bin/**` for each of its folders. Many repos ignore `bin/` or `lib/`, and git would then silently leave out the platform's own folders. This was tested. `project/` isn't in the list, so the repo's own rules count there.
- `.agentize/.gitattributes` sets `text eol=lf` for the same files. `.agentize/project/.gitattributes` says the same for `commands/*` and `INDEX.md`.
- `areas/`, `decisions/` and `specs/` start with only an `INDEX.md`.

## 4. Formats

### 4.1 Headers

```
---
description: One line. A colon: is allowed, and so are "quotes".
covers: src/billing, src/shared/money
---
```

- The file's first line is `---`. The header ends at the next `---`.
- Each line is `key: value`. The value is everything after the first `: `, trimmed. There are no quotes, escapes, comments or multi-line values. This isn't YAML.
- A list is separated by commas.
- Unknown keys are ignored.

| File | Required | Optional |
| --- | --- | --- |
| Rule | `description` | |
| Area note | `description` | `covers` |
| Decision | `description`, `status` (`active` or `replaced`) | `replaced-by`: file name, required when replaced |
| Spec | `description`, `prefix`, `status` (`active` or `finished`) | `ticket` |
| Review | `reviewed`: code version, `commit`: the commit reviewed, `verdict` (`approved` or `changes-needed`) | |
| `ABOUT.md` of a subfolder | `description` | |

`overview.md`, `conventions.md`, `plan.md` and the three role files have no header.

### 4.2 `.agentize/project/settings`

The same `key: value` lines, without the `---` fences. Lines starting with `#` are comments. The starting file lists every key, commented out, with its default.

| Key | Default | Meaning |
| --- | --- | --- |
| `index-entries` | `30` | Most entries in one index |
| `agents-lines` | `200` | Most lines in the platform's block in `AGENTS.md` |
| `finish-refusals` | `3` | Refusals before the finish check gives up |
| `main-branch` | detected, see 5.2 | Name of the main branch |
| `migrations` | `**/migrations/**, **/migration/**, **/migrate/**` | Files that are schema migrations |
| `documentation` | `**/*.md, **/*.mdx, **/*.rst, **/*.adoc, **/LICENSE, **/LICENSE.txt` | Files that aren't code |

- A value replaces the default. It doesn't add to it.
- In patterns, `*` matches anything except `/`, and `**` matches anything. A leading `**/` also matches the repo root. Matching ignores case.
- An unknown key or a bad number makes every tool that reads the file fail, naming the line.
- `verify` prints every setting that differs from its default.

### 4.3 Where results go

`STATE` is `$(git rev-parse --absolute-git-dir)/agentize`. In a linked worktree this is that worktree's own folder, so parallel worktrees don't disturb each other.

```
STATE/results/<tool>.json    machine-readable result of the last run
STATE/logs/<tool>.log        full output of the last run
STATE/verdicts/<version>     done or not-done, then the missing items; keep the newest 20
STATE/test/                  what `test` leaves behind
STATE/run/services           what `run` leaves behind
STATE/hooks                  result of the hook probe
STATE/sessions/<id>          the finish check's memory of a session
STATE/waiting                the question the agent is waiting on
STATE/faults/                failures in effect, for restoring after a crash
STATE/tmp/<tool>.<pid>/      removed on exit
```

`results/<tool>.json`:

```json
{
  "tool": "verify",
  "outcome": "fail",
  "checks": [
    { "status": "fail", "check": "ABC-3", "where": ".agentize/project/specs/x/spec.md", "message": "no test has this number", "fix": "add a test with ABC_3 in its name" }
  ]
}
```

- `outcome` is `pass`, `fail` or `error`. `error` means the tool itself broke.
- `status` is `pass`, `fail` or `unchecked`.

## 5. Shared code: `lib/common.sh`

### 5.1 Rules for all scripts

- `#!/bin/sh`, POSIX shell plus `local`, and POSIX `awk`. They must run under dash, macOS's `/bin/sh`, mawk, BusyBox awk and macOS's awk. Don't use bash features, `jq`, Python, Perl, GNU-only options, `sed -i`, `readlink -f`, `date -d` or `timeout`.
- Quote every path. Paths may contain spaces. Read file lists with `git ... -z` piped through `tr '\0' '\n'`. A path that contains a newline is an error.
- Exit codes for the tools: `0` pass, `1` fail, `2` the tool broke or was called wrongly. `guard` as a hook is different, see section 13.
- Set `trap` for `EXIT`, `INT` and `TERM` before creating anything that needs removing.
- Set `GIT_TERMINAL_PROMPT=0` and read nothing from the terminal.
- Require git 2.31 or newer and Docker Compose 2 or newer. `setup` and `doctor` check this.
- **Git sets variables for hooks.** `GIT_INDEX_FILE` can point to a temporary index, for example during `git commit -a`, and `GIT_DIR` is set in linked worktrees. Read staged content while they are set. Then unset `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE` and `GIT_PREFIX` before calling a project command.

Every check adds one tab-separated line to a results file: status, check, where, message, fix. One function, `report <tool>`, turns that file into the terminal summary and the JSON. Passes print one line each. Failures print check, message, where and fix.

### 5.2 Finding the main branch

`main_ref` returns the first that exists:

1. the `main-branch` setting: `<remote>/<name>`, then the local `<name>`;
2. `refs/remotes/<remote>/HEAD`;
3. `<remote>/main`, `<remote>/master`, local `main`, local `master`.

`<remote>` is `origin`, or the only remote if there is just one. The tools never fetch. `main_name` is the same branch without the remote.

If none of them exists, a tool that needs the main branch fails and says to set `main-branch` in `.agentize/project/settings`. Two don't fail, because a repo's first commit has no main branch yet: `guard` skips rule 3 and treats `main` and `master` as main branches, and `pre-commit` leaves out no files.

### 5.3 The change and the code version

**Code** is every tracked file except files matching `documentation` and everything under `.agentize/project/`, and the platform's own files: `.agentize/`, the root files listed in section 13, `AGENTS.md` and `CLAUDE.md`. The `documentation` setting is read from the base, see decision 16.

**The base** is what a branch is compared with: the merge base of the commit and `main_ref`. In a shallow clone without one, fail and suggest `git fetch --unshallow`.

**The change** is `git diff --no-renames <base> <commit>`. The change **touches code** if any file in it is code.

Submodules count like files, whatever git's settings say about ignoring them.

**The code version** identifies everything a verdict depends on. `code_version <tree-ish> <base>` hashes:

- the path, mode and content of every code file;
- the same for `.agentize/project/commands/` and `.agentize/project/settings`;
- every `.agentize/project/specs/**/spec.md`, without the `status:` line of its header.

So marking a spec as finished, rebuilding an index, or editing a note, plan or document doesn't change it. Changing code, a criterion or a command does. `reference/version.sh` implements this and the check for code. It was tested: installing the platform and filling in `.agentize/project/` don't touch code, and the version of uncommitted files equals their version once committed.

`worktree_tree` in the same file gives a tree for the uncommitted working files, for use in the finish check.

### 5.4 Working on the platform itself

`git config platform.develop true` is for this repository, where `.agentize/` has to change and `.agentize/project/` stays blank. While it is on:

- `guard` doesn't apply rules 1 and 2, and always allows finishing;
- `pre-commit` runs only `guard staged` and the secret scan;
- `pre-push` allows every push;
- `doctor` prints "Platform development is on."

## 6. The platform's container

### 6.1 `compose.yaml`

```yaml
name: platform-tools
services:
  tools:
    image: platform-tools:${PLATFORM_TOOLS_TAG:?}
    build:
      context: ./container
    network_mode: none
    read_only: true
    tmpfs: [/tmp]
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
```

- `PLATFORM_TOOLS_TAG` is the first 12 characters of a hash over `compose.yaml` and the files in `container/`. An update therefore builds a new image, and repos with the same platform version share one.
- **The container gets its files through standard input, as a tar archive.** Nothing is mounted: not the repo, not a temporary folder, not the Docker socket. Docker Desktop refuses to mount folders it isn't set to share, and files that only their owner can read would need extra permissions. The script gathers the files in a folder under `STATE/tmp/`, and `tools.py` unpacks them to `/tmp/in` with `tarfile` and `filter='data'`. 50 MB took about 2 seconds.
- The container writes only to standard output. The shell script writes any files. This avoids files owned by another user.
- `common.sh` runs it like this, with `COPYFILE_DISABLE=1` set so that macOS adds no extra files to the archive:

```sh
tar -C "$in" -cf - . | docker compose --progress quiet -f .agentize/compose.yaml \
  run --rm -T --pull never --name "platform-tools-$$" tools <subcommand>
```

- **Check for the image first,** with `docker image inspect`. If it is missing, stop with exit code 2 and say to run `.agentize/bin/setup`. Compose would otherwise build it on the spot, even with `--pull never`. Only `setup` and `install` build.
- **Remove the container by name in the trap,** and run the command in the background with `wait`, so that the trap runs at once. Without that, an interrupted run leaves its container behind.

### 6.2 `Dockerfile` and `tools.py`

- Base: `python:3.14-slim`, pinned by digest. `tools.py` uses only the standard library.
- Betterleaks comes from `https://github.com/betterleaks/betterleaks/releases/download/v2.0.3/`, checked against these SHA-256 sums:
  - `betterleaks_2.0.3_linux_x64.tar.gz`: `08300905d9c526a19712779ba05084a734ed9fdcc633da72a8ec4a708a6ba2ac`
  - `betterleaks_2.0.3_linux_arm64.tar.gz`: `8790663ed57553f56aa8b750773c745fc900a5bf88055a224317fea37f096927`

| Subcommand | Reads in `/tmp/in` | Prints |
| --- | --- | --- |
| `index` | `files/` with `.agentize/project/` and `AGENTS.md`, or `blobs` as in `scan`; `tracked`, a list of all paths; `limits` | Result lines, then each generated index |
| `scan` | `blobs.list` and `blobs`, the staged files as `git ls-files -s` and `git cat-file --batch` give them, which become `files/`; `diff`, from `git diff --cached -U0` | Result lines |
| `judge` | `test/`; `specs/`; `reviews/`; `facts`, see 10.2 | Result lines |
| `entries` | `adapters/`; `previous/`, the root files in the previous commit; `files/`, the staged root files | Result lines |
| `merge` | `old/` and `new/` adapters; `target/`, the repo's current files | Result lines, then each merged file |

- Result lines are the five tab-separated fields from 5.1, with tabs and newlines in values replaced by spaces.
- A generated file is printed as `FILE<TAB><path><TAB><number of lines>`, followed by exactly that many lines.
- Exit code `0` means it finished judging, whatever it found. Anything else means it broke.

### 6.3 Secret scan

`scan` runs `betterleaks fs /tmp/in/files --validate=false --analyze=false --redact -o -` and reads the JSON on its standard output: `findings[]` with `rule_id`, `location.path` and `location.start_line`. Remove `/tmp/in/files/` from the start of each path. The log on standard error is for people.

- Exit `0` means nothing was found and `1` means something was. Anything else means the scanner broke. A wrong option gave `126`.
- Only findings on lines added in `diff` count. Old secrets in a touched file don't block the commit.
- Add `--config` if the repo tracks `.betterleaks.toml`, and `--ignore-file` if it tracks `.betterleaksignore`. Put both next to `files/` in the archive.
- **To mark a false alarm,** put `betterleaks:allow` in a comment on that line. The failure message says so, and says to do it only if the value isn't a real secret.
- Output never contains the secret.

## 7. Project commands

These rules apply to `setup`, `run`, `lint` and `test` in `.agentize/project/commands/`:

- Each is an executable file with a `#!` line, called from the repo root.
- Exit `0` is success. `78` means not filled in. `69` means unavailable. Anything else is failure.
- They never ask questions, and rely only on git, Docker, what `setup` installs, and services the repo already uses.
- They write results to `out`, defined at the top of each starting file:

```sh
out="${PLATFORM_OUT:-$(git rev-parse --absolute-git-dir)/agentize}"
```

The platform's tools never set `PLATFORM_OUT`. It is for project code that runs without access to `.git/`, such as tests in a container.

| Command | Call | Contract |
| --- | --- | --- |
| `setup` | `setup` | Makes a fresh clone ready. Safe to run twice. Connects the platform's git hooks if the repo has its own hooks |
| `run` | `run` | Starts every service, worker and dependency, each in its own container, and waits until all are ready. Writes `$out/run/services`. Safe to run when already running |
| | `run stop` | Stops them and deletes `$out/run/services`. May remove the containers, but never the stored data, such as volumes |
| `lint` | `lint` | Checks everything |
| | `lint <file>...` | Reports findings only for these files. Skips files it has no checker for. Changes nothing. Prints `path:line: message` for each finding, with line 1 if it concerns the whole file |
| `test` | `test` | Runs all tests and starts what they need. Writes one or more JUnit XML files under `$out/test/` that name every test, including skipped ones. Exits non-zero if a test fails |

`$out/run/services` has one line per container: name, container name, and its address if it has one, separated by tabs. The name is what `fault` accepts, see decision 45.

```
api	shop-api-1	http://localhost:49153
worker	shop-worker-1
db	shop-db-1	localhost:49154
```

Each starting file states its contract in comments, then:

```sh
echo "Not filled in: .agentize/project/commands/test. See .agentize/onboarding.md" >&2
exit 78
```

An unavailable command is a script that prints the path of its note, `.agentize/project/commands/<command>.md`, and exits `69`. The tools recognise both cases by the exit code only.

## 8. `setup`, `doctor`, `index`

### 8.1 `setup`

1. Check git, Docker and Compose, and that Docker answers.
2. Build the container image if the current tag doesn't exist.
3. Install the git hooks, as below.
4. Run `.agentize/project/commands/setup`. If it exits `78` or `69`, report "not checked" and carry on. If it fails, `setup` fails.
5. Probe the hooks, see 8.2. If they aren't active, `setup` fails, unless step 4 was "not checked".

**Installing the hooks.** The repo "has its own hooks" if `core.hooksPath` is set, if any `hook.*` command is configured, or if the hooks folder contains a file that is neither a `.sample` nor the platform's. In that case change nothing and report: "This repo has its own git hooks. `.agentize/project/commands/setup` has to connect the platform's." Otherwise write `pre-commit` and `pre-push` into the hooks folder:

```sh
#!/bin/sh
# platform hook
hook="$(git rev-parse --show-toplevel 2>/dev/null)/.agentize/git-hooks/pre-commit"
[ ! -x "$hook" ] || exec "$hook" "$@"
git cat-file -e HEAD:.agentize 2>/dev/null || exit 0
echo "pre-commit: .agentize/ isn't here, so nothing was checked. ..." >&2
exit 1
```

The check for `.agentize` in the commit keeps branches without the platform usable, see decision 37.

**Make no other assumption about hook managers.** `.agentize/project/commands/setup` is written for this repo, so it decides how the repo's own hooks call `.agentize/git-hooks/*`.

### 8.2 Are the hooks active?

The probe runs the hooks for real, with a marker:

```sh
PLATFORM_PROBE=<random> git hook run pre-commit
PLATFORM_PROBE=<random> git hook run --to-stdin=<file> pre-push -- probe probe
```

- The file holds one line that looks like the deletion of a branch whose name contains the marker. `pre-push` answers only if it finds the marker there, see decision 36.
- When `PLATFORM_PROBE` is set, a platform hook writes that value to `STATE/probe-<hook>`, exits `0` and does nothing else.
- A hook is active if its marker arrived. The exit status doesn't matter, because the repo's own hooks run too.
- Older versions of git lack `git hook run` or its `--to-stdin` option. There, run the file in the hooks folder directly, with the same input. Find out from `git hook run -h`, not by running a hook with a made-up name: git 2.54 refuses names it doesn't know.
- Save the outcome in `STATE/hooks`, together with a hash of `core.hooksPath`, all `hook.*` settings, and the hooks folder's `pre-commit` and `pre-push`.

`setup` runs the probe. `doctor` only reads `STATE/hooks`: the hooks are active if it says so and the hash still matches. This keeps `doctor` fast. It can't see a hook manager's own file being edited later, and that is accepted.

### 8.3 `doctor`

| Group | Check | Fix it prints |
| --- | --- | --- |
| Machine | git, Docker and Compose are present, new enough, and Docker answers | What to install or start |
| Setup | The image for the current tag exists | Run `.agentize/bin/setup` |
| Setup | Both hooks are active | Run `.agentize/bin/setup`. If the repo has its own hooks, `.agentize/project/commands/setup` has to connect the platform's. If that needs a change a person must make, `.agentize/project/conventions.md` describes it |

- The state is **ready** if all of these pass, and **broken** otherwise. The first line printed is `State: <state>`. Exit `0` for ready and `1` for broken.
- Skip checks that depend on a failed one and report them as not checked.
- List leftover faults with the command that restores them.
- `doctor` checks only whether this machine and clone are ready. It changes no tracked file, and doesn't look at the contents of `.agentize/` or `.agentize/project/`.

### 8.4 `index`

| Call | Reads | Does |
| --- | --- | --- |
| `index` | Working files that git doesn't ignore | Writes each `INDEX.md` that changed |
| `index --check` | The same | Writes nothing. Fails if an index is out of date |
| `index --staged` | Staged files | If an index is out of date, writes it to the working files and fails with the `git add` command to run |

It covers `.agentize/project/areas/`, `.agentize/project/decisions/` and `.agentize/project/specs/`. The format is:

````
<!-- Generated by .agentize/bin/index. Don't edit. -->
```
billing.md   How invoices are numbered, and why refunds are delayed
payments/    Everything about the payment provider
```
````

- Entries are sorted by name in byte order (`LC_ALL=C`). An empty index contains `(none yet)`.
- In `specs/`, a folder with a `spec.md` is one entry, `<feature>/spec.md`. Its `plan.md` isn't listed.
- Any other subfolder is a group. It needs an `ABOUT.md`, whose description is its entry in the parent, and it gets its own `INDEX.md`. A group with nothing to list is left out.
- Specs with status `finished` and decisions with status `replaced` are left out and don't count towards the limit.

It fails, naming the file, when:

- a header, required key or allowed value is missing or wrong;
- a relative markdown link in `.agentize/project/`, outside code blocks, points to nothing;
- a `covers` path isn't a tracked file or folder;
- an index has more than `index-entries` entries. The fix says to group files into subfolders by topic, each with an `ABOUT.md`;
- the platform's block in `AGENTS.md` is longer than `agents-lines`;
- a spec's prefix isn't 3 to 6 capital letters, is used by another spec, finished ones included, or is one of `HTTP`, `UTF`, `SHA`, `ISO`, `RFC`, `TLS`, `SSL`, `AES`, `RSA`;
- a spec has no criteria, one that still is the template's text, a duplicate number, or a line under `## Criteria` starting with `- ` that doesn't match 10.3.

## 9. `fault`

```
fault unreachable <name> --for <seconds>
fault frozen      <name> --for <seconds>
fault killed      <name> --for <seconds> [--when-log <text>] [--hold <name>]... [--within <seconds>]
fault restore
```

It runs on the machine and needs only `sh`, the Docker command and access to Docker. A test that calls it must run where Docker is reachable. The rule file `testing` says so.

**Which containers:** `<name>` must be in `run/services`, found through `PLATFORM_OUT` or `STATE`. Anything else is refused, with the list of valid names. If the file is missing, it says to start `run` first.

| Kind | Start | Restore |
| --- | --- | --- |
| `unreachable` | Record each network's name, aliases and fixed IP from `docker inspect`, then `docker network disconnect -f` from all of them | `docker network connect` with the same aliases and fixed IP |
| `frozen` | `docker pause` | `docker unpause` |
| `killed` | `docker kill`, then wait for `--for` | `docker start` |

- It prints one line per event, immediately: `waiting`, `in effect`, `restored`. A caller starts it in the background and waits for the line it needs.
- `--for` is required and is between 1 and 600 seconds.
- After restoring, it waits up to 60 seconds until the container is running, and healthy if it has a health check. If that fails, it exits `1`.
- **Ports can change after `killed` and `unreachable`.** If Docker chose the port, it can pick a new one when the container is started or reconnected. Read `docker port` before the failure, because it can print nothing during one. Read it again after restoring, and if a port changed, replace it in every line of that container in `run/services` before printing `restored`.
- While `unreachable`, other containers can't resolve its name, and connections to its address time out. From the host, a connection is refused or times out, depending on the Docker setup.
- A container using the host's network can't be made unreachable. It says so and exits `2`.
- Before acting, it writes how to undo the failure to `STATE/faults/<name>`, or under `PLATFORM_OUT` if set, and deletes that after restoring. Interrupting it restores at once. `fault restore` undoes anything left by a crash.
- Two failures on the same container at once are refused.

**Killing in the middle of work.** The container's logs show that a job has started:

1. `fault killed worker --hold db --when-log "job started" --for 2` freezes `db`, notes Docker's own time and prints `waiting`.
2. The test triggers the job. It can't finish, because `db` doesn't answer.
3. When `worker` logs the text after the noted time, `fault` kills it, unfreezes `db` and prints `in effect`.
4. After 2 seconds `worker` starts again, and `fault` prints `restored`.
5. The test checks that the job's effect happened exactly once.

- The text is matched literally, by reading `docker logs --since` every 0.2 seconds. Take the time from `docker info --format '{{.SystemTime}}'`, because Docker Desktop runs in a virtual machine whose clock can differ.
- If the container's logs can't be read, for example with the logging driver `none`, say so and exit `2` before freezing anything.
- If the text doesn't appear within `--within` seconds, 60 by default, it restores everything and exits `1`.
- The held dependency must not be the one that delivers the job.
- Once unfrozen, the held dependency may still carry out a request it received before the kill. The job then runs again after the restart, which is exactly the case it has to survive.
- This needs a log line at the start of each job, which the `background-work` rules require.

## 10. `verify` and the review

### 10.1 Calls

- `verify` judges the latest commit of the current branch.
- `verify --code-version` prints the code version and does nothing else.

Both refuse to run with uncommitted changes, including untracked files that git doesn't ignore: exit `2`, no verdict. Review files are ignored by git, so they don't count.

### 10.2 Steps

1. Find the base and the change. If the change doesn't touch code: "No code changed. Nothing to verify", exit `0`.
2. **Lint:** run `lint` with the code files the change added or edited. If there are none, for example because files were only deleted, skip it. **Never call it without files, because that checks everything.**
3. **Test:** empty `STATE/test/`, then run `test`.
   - If the last run had the same code version and base, and both `lint` and `test` passed, also by what the result files say, reuse those results and say so. This makes the run after a review quick.
4. **Judge** in the container: test results, criteria and reviews. `facts` holds the code version, the list of specs the change added or edited, and the exit status of `lint` and `test`.
5. Save the verdict under the code version, print the result, and exit `0` for done or `1` for not done.

Run every step even if an earlier one failed, so the agent sees the whole list. A command that isn't filled in is a failure. An unavailable one is "not checked", and doesn't fail the change.

| Question | Fails when |
| --- | --- |
| Do the repo's checks pass? | `lint` failed and isn't excused; a test failed and isn't excused; `test` failed without reporting a failing test; no readable result file |
| Is the spec met? | The change has no added or edited spec; a criterion has no passing test |
| Did the review approve it? | For any of those specs: no review file, another code version, a verdict other than `approved`, or a criterion without a `met` line |

If `test` is unavailable, the criteria are not checked, and the review still has to approve them.

### 10.3 Criteria and test names

Under `## Criteria` in the spec, one per line:

```
- ABC-1: An order over the limit is rejected
- ABC-2 (no test: needs a real card network): Payouts reach the bank
```

Pattern: `^- PREFIX-[0-9]+( \(no test: .+\))?: .+$`

A test carries the number in its name, with a hyphen or an underscore. The underscore form is legal in the function names of all common languages:

| Where names are | Example |
| --- | --- |
| Functions | `test_abc_2_rejects`, `ABC_2_rejects`, `TestABC_2_Rejects` |
| Free text | `ABC-2 rejects an order over the limit` |

`verify` joins `classname` and `name` from the result file and searches them, ignoring case, for:

```
(^|[^a-z0-9]|test)PREFIX[-_]NUMBER([^0-9]|$)
```

- A test case with a `failure` or `error` element failed, one with `skipped` was skipped, and any other passed. Other elements, such as those for retried tests, are ignored.
- If the same name appears more than once, one failure makes it failed.
- **Passed:** at least one matching test passed and none failed. **FAILED:** a matching test failed. **MISSING:** nothing matched, or every match was skipped.
- An excused test failure doesn't satisfy a criterion.
- A criterion marked `no test` is satisfied by the review's `met` line.

Output, one line per criterion, then the other failures, then the verdict:

```
ABC-1  passed
ABC-2  FAILED   expected 409, got 200
ABC-3  MISSING  no test has this number. Add ABC_3 to the name of the test that proves it
Verdict: not done
```

### 10.4 The review

When a review is missing or belongs to another code version, `verify` prints one message per spec. The first line says which:

```
Review missing for order-limits.
First fix every failure above, unless this change didn't cause it.
Then start a new session with this message:

  Follow .agentize/reviewing.md
  Checkout:     <absolute path of the repo>
  Spec:         .agentize/project/specs/order-limits/spec.md
  Changes:      git diff 4f2a91c b81d03e
  Code version: 9c1e7a52...
  Results:      <absolute path of STATE/results/verify.json>
  Write to:     .agentize/project/reviews/order-limits.md
```

The two commits in `Changes` are the base and the commit being judged. The message is complete: the review session needs nothing from the builder, and doesn't depend on `AGENTS.md` being loaded.

If the review approved this code version, but a failed test or `lint` is still not excused, `verify` prints the same message after the line "The review of <feature> doesn't excuse every failure above." Otherwise there would be no way on, because the agent can't edit the review.

If the review is for this code version and its verdict is `changes-needed`, a new review would find the same problems. So `verify` prints no message for a new session, only: "Review asked for changes. Fix the problems listed in .agentize/project/reviews/<feature>.md, commit, and run verify again."

**The review file** is `.agentize/project/reviews/<feature>.md`, where `<feature>` is the spec's folder under `.agentize/project/specs/`, including any group. A later review reads the old file, then replaces it.

```
---
reviewed: <the code version from the message>
commit: <the second commit from the message>
verdict: approved
---
## Criteria
- ABC-1: met. <evidence: the test and what it asserts>
- ABC-2: not met. <why>

## Failures not caused by this change
- test: <name exactly as verify prints it>
- lint: <reason>

## Problems
1. <file and line, what is wrong, the evidence, what would fix it>
```

- `verify` reads the header, the lines `- PREFIX-N: met` where `met` is followed by a full stop, a colon or nothing, and the two kinds of line under "Failures not caused by this change". The rest is for the agent.
- If the change edits several specs, each needs its own review file.
- The agent deletes the review file at the end, see 10.5. If the code changes later, it needs a new review anyway.

### 10.5 The order at the end of a task

1. Fetch, merge the latest main branch if needed, and commit everything.
2. Run `verify` and fix what it reports, until only the review is missing, apart from failures this change didn't cause.
3. Start the review with the message `verify` printed. If it asks for changes, fix them, commit, and go back to 2.
4. Run `verify`. It must say "done".
5. Set the spec's status to `finished`, run `index`, and commit. The code version stays the same.
6. Push. `pre-push` finds the saved verdict.
7. Open the pull request, then delete the review file. If the repo has no remote, or you can't open a pull request, leave the branch and the review file as they are and tell the person.

## 11. `guard`

### 11.1 Calls

| Call | Used by |
| --- | --- |
| `guard hook <agent> action` | Adapters, before a command or edit. JSON on standard input |
| `guard hook <agent> finish` | Adapters, when the agent tries to finish |
| `guard staged` | `pre-commit` |
| `guard waiting "<question>"` | The agent, when it needs a person's answer |

`guard` needs only `sh`, `awk` and git. It never uses Docker, so it works in a fresh clone. An ordinary action should take under 150 ms. The first action of a session may take longer, because it records the code version.

### 11.2 Reading the input

Flatten the JSON with `json.awk`. It prints `path<TAB>value` and exits `3` on invalid JSON. In values, a backslash, newline or tab is still written as `\\`, `\n` or `\t`, so undo that before using a value, for example before passing a command to `split.awk`. It was tested with mawk and BusyBox awk: a 184 KB payload took about 0.1 s. Then take the first field that exists:

| Value | Paths |
| --- | --- |
| Session | `.session_id`, `.sessionId`, `.conversation_id`, `.conversationId` |
| Folder | `.cwd`, `.tool_input.cwd` |
| Tool | `.tool_name`, `.toolName`, `.toolCall.name` |
| Input | everything under `.tool_input`, `.toolInput`, `.toolArgs` or `.toolCall.args` |

- **Shell call:** the input has `command` or `CommandLine`, and the tool isn't `apply_patch`.
- **Edit:** any other matched tool. Its paths are the values of `file_path`, `filePath`, `path`, `Path`, `notebook_path` and `target_file`, plus the paths after `*** Add File: `, `*** Update File: `, `*** Delete File: ` and `*** Move to: ` in any text value.
- If the input is itself a JSON string, flatten it again.
- **Which repo:** the one containing the folder above, if it shares its git data with the repo `guard` belongs to. Otherwise the repo `guard` belongs to. This covers linked worktrees.

**If anything unexpected happens during an action, block it** with "guard failed" and the log's path.

### 11.3 What it blocks

Split a shell command with `split.awk`. It prints one simple command per line, with words separated by the character `\037`, as its first lines explain. It handles quotes, chains, pipes, subshells, `$(...)`, backticks, redirections and comments. It skips here-documents unless they feed a shell. It unwraps `sudo`, `env`, `xargs`, `timeout`, `eval` and `sh -c`. Then `rules.awk` applies the rules below to each line.

Before applying them: skip leading `NAME=value` words but keep them for rule 4, reduce the program to its base name, skip git's options before the subcommand, and follow literal `cd` commands to resolve relative paths.

| # | Blocks | Recognised by | Suggested instead |
| --- | --- | --- | --- |
| 1 | Changing the platform | Rule 1 below | Explain what is needed and ask a person |
| 2 | Committing to the main branch, once it has a commit | On that branch: `git commit`, `cherry-pick`, `revert`, `am`, or `merge` without `--ff-only`. On any branch: `git push` whose destination is the main branch, including a plain `git push` while on it. Allowed if the remote has no main branch yet, because a new repo needs its first push | Open a branch |
| 3 | Editing a migration that exists on the main branch | An edit, or a write from the list below, to a file that matches `migrations` and exists in `main_ref` | Add a new migration |
| 4 | Skipping git hooks | `--no-verify`; `-n` for `git commit`, alone or combined as in `-nm`; `git -c core.hooksPath=` or `-c hook.`; the variables `HUSKY=0`, `LEFTHOOK=0`, `SKIP=` or `GIT_CONFIG_*` set in front of a `git` command; `PLATFORM_PROBE=` in front of anything; setting `platform.develop` | Fix what the hook reports |
| | Removing or redirecting them | `git config` that writes `core.hooksPath` or `hook.*`; a write or delete in the hooks folder | Ask a person |
| 5 | Rewriting shared history | `git push` with `--force`, `-f` (also combined), `--force-with-lease`, `--force-if-includes`, `--mirror`, `--prune`, `--delete`, `-d`, or a refspec starting with `+` or `:` | Add a new commit, or merge instead of rebasing |
| 6 | Deleting files outside the repo | `rm`, `rmdir`, `unlink`, `shred`, or `find` with `-delete` or `-exec rm`, where a target resolves outside the repo, or is the repo root or `.git`. `~` and `$HOME` count as outside. Temporary folders are allowed: `/tmp`, `/var/tmp`, `/private/tmp`, `/private/var/folders`, `$TMPDIR` | Ask a person |
| 7 | Deleting stored data | `docker volume rm` or `prune`; `docker compose down` or `rm` with `-v` or `--volumes`; `docker rm -v`; `docker system prune --volumes`; and, ignoring case, `drop database`, `drop schema`, `drop table`, `truncate table`, `dropdatabase(`, `dropdb`, `flushall` or `flushdb` | Use `run stop`, or ask a person |

**Rule 1 in detail.** It applies once `.agentize/` is in the latest commit, unless `platform.develop` is on. It blocks:

- an edit to a path in `.agentize/`;
- a write from the list below to a path in `.agentize/`;
- an edit to a root file from section 13 in which any text contains `.agentize/`, `platform:begin` or `platform:end`. Other damage to the platform's entries is caught by `pre-commit`;
- running this platform's `install` from another clone, meaning a program named `install` whose folder also contains `.agentize/bin`.

Reading files in `.agentize/` and running its tools is always allowed. So is `git restore` or `git checkout --` without a source, because that restores the committed version.

**Writes** means: a `>` or `>>` target; `rm`, `rmdir`, `unlink`, `shred`, `mv`, `tee`, `truncate`, `touch`, `chmod`; the destination of `cp`, `mv`, `ln`, `rsync` and `install`; `dd of=`; `sed` or `perl` with `-i`, also in `find -exec`; `git rm`, `git mv`; and `git checkout` or `git restore` with a source other than `HEAD`.

**What a write covers:**

- The path itself. Everything below it too for `rm -r`, the sources of `mv`, `git rm -r`, `git checkout` or `git restore` with a source, and an unfiltered `find`.
- For a destination, also the names the sources get in it. So `cp /tmp/001.sql db/migrations/` changes `db/migrations/001.sql`, but `cp /tmp/003.sql db/migrations/` doesn't.
- With an unknown name, as in `"db/migrations/${now}_x.sql"`, only the folder is known. Then rule 1 applies, and rule 3 doesn't.
- For `find -name`, the existing files with that name.
- `git checkout` or `git restore` from the main branch may put an old migration back.

**Details that prevent false alarms:**

- For combined short options of `git commit`, read letters from the left and stop after one that takes a value: `m`, `F`, `C`, `c`, `t`, `S`, `u`. So `-am` followed by a message never matches `-n`.
- Copying or linking out of `.agentize/` only reads it. So `cp .agentize/templates/spec.md .agentize/project/specs/x/spec.md` has to be allowed.
- In an `apply_patch` edit, look only at lines that start with `+` or `-`. The unchanged lines around them can contain the platform's text, for example when an agent changes the `Onboarded` line just below the platform's block.
- `git push -n` is a dry run, not a skipped hook.
- If an earlier command in the same chain switches branch, use that branch for rule 2.
- Rule 7's text patterns don't apply when the program is `git`, `grep`, `rg`, `echo`, `printf`, `cat`, `sed`, `awk`, `ls`, `head` or `tail`.
- Git commands aimed at an unrelated repo with `-C` aren't judged by rules 2 to 5.
- `git rev-parse --show-toplevel`, `--git-dir` and `--git-path hooks`, and `pwd`, inside `$(...)` stand for the folders they print.
- A dry run, `--help`, or `--no-commit` neither commits nor pushes.

**Accepted as undetectable:** what a script or program does internally, variables other than `$HOME`, `$PWD` and `$TMPDIR`, file names that come through a pipe, aliases, encoded text, other languages' file functions, and edits made by tools the adapters don't match. The git hooks and a container are the protection there. The README says so.

`guard staged` applies rules 1, 2 and 3 to the staged changes, without the files that section 12 leaves out. For rule 1 it covers `.agentize/` only, because `entries` in section 12 checks the root files.

Every block prints two lines: `Blocked: <reason>` and `Instead: <alternative>`.

### 11.4 The finish check

At the first `action` of a session, `guard` saves the code version of the working files in `STATE/sessions/<id>`. When the agent tries to finish, it takes the first line that applies:

1. The payload says the turn was cancelled or failed (`status` is `aborted` or `error`, or `terminationReason` isn't `NO_TOOL_CALL`): allow.
2. The working files don't differ from the base in code: allow.
3. There is no record of the session, or the code version is the same as at its start: allow. This covers review sessions.
4. `STATE/waiting` exists: allow.
5. `STATE/verdicts/` has "done" for the current code version: allow.
6. This session was already refused `finish-refusals` times in a row at this code version: allow, and say that the work is unfinished. The push hook still applies.
7. Refuse.

A refusal says:

```
This change isn't finished.
<the missing items from the last verdict, or "verify hasn't run on the current code">
Follow "Finishing" in .agentize/coding.md.
If you need a person's answer first, run: .agentize/guard waiting "<your question>"
```

- **Waiting:** `guard waiting` writes the question to `STATE/waiting`. The next `action` deletes it, so it covers one stop only. An agent could misuse this. That is accepted, because the push hook still applies.
- **Counting:** a refusal within 5 seconds of the previous one for the same session isn't counted. Some agents run two adapters for one event. A new code version resets the count.
- **Three refusals** stay below the agents' own limits, which are eight for Claude Code and Copilot and five for Cursor-style hooks.
- **If `guard` breaks here, finishing is allowed**, because a refusal could never be satisfied.
- Delete session files older than 14 days.

## 12. Git hooks

Both start with the probe from 8.2.

**`pre-commit`** first leaves out every staged file that is the same in `main_ref`, including files deleted in both. After a merge with conflicts, git stages everything that came from the main branch, such as new migrations or a platform update. That work isn't this agent's, and rules 1 and 3 would block it. This was tested: `git diff --cached --no-renames --name-only <main_ref>` lists the files that differ. `index --staged` still reads everything.

Then it runs all steps and reports together:

1. `guard staged`.
2. The secret scan on added, copied, modified and renamed files.
3. If `.agentize/` was in the previous commit: `entries`. It checks that every platform entry found in the previous commit's root files is still there. Entries that were never added, because `install` left them to be done by hand, don't count.
4. `lint` with the staged code files, except deleted ones. Skip it if there are none. If `lint` is unavailable, report "not checked" and allow the commit. If it isn't filled in, that is a failure.
5. `index --staged`.

`lint` reads the working files. If a staged file also has unstaged edits, print a warning that the result may differ.

**`pre-push`** reads the refs from standard input. For each:

1. A deletion, or a target that is a tag or a note: skip.
2. The change doesn't touch code: allow.
3. There is a "done" verdict for its code version: allow.
4. It is the current commit: run `verify`, and allow if it says "done".
5. Otherwise block: "Check out <branch> and run .agentize/bin/verify."

If Docker isn't running or the image is missing, both hooks stop with the fix, except that a push which needs no `verify` goes through. They never treat an unchecked commit as passed.

## 13. Agent adapters

Each file in `.agentize/adapters/` holds only the platform's entries. In this repository the root files contain exactly the same entries.

### 13.1 How `guard` answers

| Agent | Allow an action | Block an action | Refuse to finish |
| --- | --- | --- | --- |
| `claude`, `codex`, `copilot` | Exit 0, no output | Exit 2, reason on standard error | Exit 0, `{"decision":"block","reason":"..."}` |
| `gemini` | Exit 0, no output | Exit 2, reason on standard error | Exit 0, `{"decision":"deny","reason":"..."}` |
| `cursor` | Exit 0, `{"permission":"allow"}` | Exit 2, reason on standard error, and `{"permission":"deny","user_message":"...","agent_message":"..."}` | Exit 0, `{"followup_message":"..."}` |
| `antigravity` | Exit 0, `{"decision":"allow"}` | Exit 0, `{"decision":"deny","reason":"..."}` | Exit 0, `{"decision":"continue","reason":"..."}` |

- Allowing a finish is exit 0 with no output, except `{}` for `cursor` and `antigravity`.
- **`cursor` must print something when it allows.** With `failClosed`, empty output blocks the action.
- Print only that one JSON object on standard output.

### 13.2 Files

`.claude/settings.json`. The fallback matters, because Copilot and Grok Build also read this file and may not set `CLAUDE_PROJECT_DIR`:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|Edit|Write|NotebookEdit",
        "hooks": [
          { "type": "command", "command": "\"${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel)}\"/.agentize/guard hook claude action", "timeout": 30, "onFailure": "block" }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "\"${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel)}\"/.agentize/guard hook claude finish", "timeout": 60 }
        ]
      }
    ]
  }
}
```

`.codex/hooks.json`:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash|apply_patch",
        "hooks": [
          { "type": "command", "command": "\"$(git rev-parse --show-toplevel)\"/.agentize/guard hook codex action || exit 2", "timeout": 30 }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "\"$(git rev-parse --show-toplevel)\"/.agentize/guard hook codex finish", "timeout": 60 }
        ]
      }
    ]
  }
}
```

`.cursor/hooks.json`, for Grok Build, formerly Cursor:

```json
{
  "version": 1,
  "hooks": {
    "preToolUse": [
      { "command": ".agentize/guard hook cursor action", "matcher": "Shell|Write|Delete", "timeout": 30, "failClosed": true }
    ],
    "stop": [
      { "command": ".agentize/guard hook cursor finish", "timeout": 60, "loop_limit": 5 }
    ]
  }
}
```

`.gemini/settings.json`. Timeouts are in milliseconds:

```json
{
  "context": { "fileName": ["AGENTS.md", "GEMINI.md"] },
  "hooks": {
    "BeforeTool": [
      {
        "matcher": "run_shell_command|write_file|replace",
        "hooks": [
          { "name": "platform-guard-action", "type": "command", "command": "\"$GEMINI_PROJECT_DIR\"/.agentize/guard hook gemini action || exit 2", "timeout": 30000 }
        ]
      }
    ],
    "AfterAgent": [
      {
        "hooks": [
          { "name": "platform-guard-finish", "type": "command", "command": "\"$GEMINI_PROJECT_DIR\"/.agentize/guard hook gemini finish", "timeout": 60000 }
        ]
      }
    ]
  }
}
```

`.agents/hooks.json`, for Antigravity. Paths start from `.agents/`:

```json
{
  "platform-guard": {
    "PreToolUse": [
      {
        "matcher": "run_command|write_file|edit_file",
        "hooks": [
          { "type": "command", "command": "../.agentize/guard hook antigravity action || printf '%s' '{\"decision\":\"deny\",\"reason\":\"guard failed\"}'", "timeout": 30 }
        ]
      }
    ],
    "Stop": [
      { "type": "command", "command": "../.agentize/guard hook antigravity finish", "timeout": 60 }
    ]
  }
}
```

`.github/hooks/platform.json`. The capitalised event names select the same payload fields as Claude Code:

```json
{
  "version": 1,
  "hooks": {
    "PreToolUse": [
      { "type": "command", "bash": ".agentize/guard hook copilot action", "cwd": ".", "matcher": "Bash|Edit|Write", "timeoutSec": 30 }
    ],
    "Stop": [
      { "type": "command", "bash": ".agentize/guard hook copilot finish", "cwd": ".", "timeoutSec": 60 }
    ]
  }
}
```

`opencode.json`, using the current `permissions` list. The older `permission` key has a different shape. The last matching rule wins:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "permissions": [
    { "action": "edit", "resource": "*.agentize/.git*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/adapters/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/bin/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/container/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/git-hooks/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/lib/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/rules/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/templates/*", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/guard", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/compose.yaml", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/coding.md", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/onboarding.md", "effect": "deny" },
    { "action": "edit", "resource": "*.agentize/reviewing.md", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/?", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/.git*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/adapters*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/bin*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/container*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/git-hooks*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/lib*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/rules*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/templates*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/guard*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/co*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/onboarding*", "effect": "deny" },
    { "action": "shell", "resource": "rm *.agentize/reviewing*", "effect": "deny" },
    { "action": "shell", "resource": "rm * ~*", "effect": "deny" },
    { "action": "shell", "resource": "git commit *--no-verify*", "effect": "deny" },
    { "action": "shell", "resource": "git commit -n*", "effect": "deny" },
    { "action": "shell", "resource": "git push *--no-verify*", "effect": "deny" },
    { "action": "shell", "resource": "git push *--force*", "effect": "deny" },
    { "action": "shell", "resource": "git push -f*", "effect": "deny" },
    { "action": "shell", "resource": "git push * -f*", "effect": "deny" },
    { "action": "shell", "resource": "git push *--delete*", "effect": "deny" },
    { "action": "shell", "resource": "git push *--mirror*", "effect": "deny" },
    { "action": "shell", "resource": "git push * +*", "effect": "deny" },
    { "action": "shell", "resource": "git *core.hooksPath*", "effect": "deny" },
    { "action": "shell", "resource": "git config *platform.develop*", "effect": "deny" },
    { "action": "shell", "resource": "docker volume rm *", "effect": "deny" },
    { "action": "shell", "resource": "docker volume prune *", "effect": "deny" },
    { "action": "shell", "resource": "docker compose *down *-v*", "effect": "deny" },
    { "action": "shell", "resource": "docker system prune *--volumes*", "effect": "deny" }
  ]
}
```

`.aider.conf.yml`:

```yaml
# platform:begin
read: [AGENTS.md]
git-commit-verify: true
# platform:end
```

### 13.3 What the README says about each agent

| Agent | Protection | What the person must do |
| --- | --- | --- |
| Claude Code | Guard adapter. Needs 2.1.295 or newer to block when `guard` itself fails | Nothing |
| Codex | Guard adapter | Trust the project, then approve the hooks with `/hooks`, again after each platform update |
| Grok Build | Guard adapter. The terminal app may let the agent finish too early, but the push hook still stops it | Trust the folder |
| Gemini CLI | Guard adapter | Trust the folder, and accept the warning about new hooks |
| Antigravity | Guard adapter | Trust the folder |
| GitHub Copilot | Guard adapter. A hook that times out lets the action through | Restart the CLI after installing |
| OpenCode | Git hooks and patterns | Run it in a container |
| Amp | Git hooks | Run it in a container, and check that it loads `AGENTS.md` |
| Cline | Git hooks | Run it in a container |
| Aider | Git hooks | Run it in a container, and load the role's file yourself, for example with `/read .agentize/coding.md` |

**Cline gets no guard adapter.** Its script hooks are documented only on a page marked for removal, and the editor extension needs them turned on by hand.

The README says in one sentence which agents were tried, and how to check another one. The details are for developers only:

- The adapters were built from each agent's documentation. That of Grok Build's terminal app doesn't say that a hook can refuse a finish, Amp's current public documentation doesn't mention `AGENTS.md`, and Aider's doesn't say that it opens files `AGENTS.md` mentions. Gemini CLI was replaced by Antigravity CLI for free and Google One users on 18 June 2026.
- Claude Code 2.1.358 on Linux called `guard`, which stopped a commit that skips the hooks. Whether `guard` stops it from finishing too early hasn't been tried.
- Claude subagents onboarded a public Flask app, did a coding task in it with a review by another subagent, and found the bug and the broken rule planted in a sample. That app's own hooks weren't active in their session.
- The scripts were tested on Linux with dash, bash and BusyBox, and in an image with bash 3.2 and the awk that macOS uses, but not on a Mac.

## 14. `install`

### 14.1 Steps

`./install <path to the target repo>`, run from a clone of this repository.

1. **Check, changing nothing.** Stop with exit `2` if the target:
   - isn't a git repo, or is this repository;
   - has a `.agentize/` that isn't this platform's;
   - has uncommitted edits in a tracked file that `install` would change.
2. Build the container image from this clone, because merging needs it.
3. Prepare every new file in a temporary folder. If that fails, stop. Nothing has changed yet.
4. Write the results in this order:
   - write the merged root files;
   - replace everything in `.agentize/` except `project/`, one entry after the other. If one can't be written, put all the old ones back;
   - if there is no `.agentize/project/`, copy `.agentize/templates/project/`.
5. Run the target's `.agentize/bin/setup`.
6. Print what was added, extended and left for the person, and that nothing was committed. If this was a first install, end with: "Next, start a new agent session and ask it to onboard this repo."

Check every added file with `git check-ignore`. If the target's `.gitignore` hides one, such as everything in `.claude/`, list it under "Do this by hand", because other clones wouldn't get it.

Exit `0` even when something is left to do by hand, but print it last under "Do this by hand". Unset git's environment variables first, because the target is another repo.

### 14.2 Merging root files

**`AGENTS.md` and `CLAUDE.md`:** the platform's text sits between `<!-- platform:begin -->` and `<!-- platform:end -->`. Replace an existing block. Otherwise put the block at the top and keep everything else below it. If one file is a link to the other, write only the `AGENTS.md` block. A file with one marker but not the other goes to "by hand".

**The `Onboarded` line:** when `install` adds the block to `AGENTS.md` for the first time, it puts `Onboarded: no` on a line of its own below it, with an empty line before and after. It never touches that line again, so an update doesn't reset it. The line isn't one of the platform's entries, so `guard` and `pre-commit` let the agent change it.

**JSON files:** merge the adapter file into the target:

| In both files | Result |
| --- | --- |
| Object | Merge key by key |
| List | Remove items equal to one in the target's previous `.agentize/adapters/` copy, then append the platform's items that aren't there |
| Text in the target, list in the adapter | Turn the text into a one-item list, then merge as lists |
| Equal values | Leave as is |
| Different values, and the target's equals the one in its previous `.agentize/adapters/` copy | Take the platform's new value |
| Any other different values | Leave the whole file unchanged and report "by hand" |

- Keep the order of keys and the file's indentation. A missing file is created.
- If the file isn't plain JSON, for example because it has comments, or if it repeats a key, leave it unchanged and print the entries to add by hand.
- If OpenCode's settings are in `opencode.jsonc` or `.opencode/`, don't create `opencode.json`. Report "by hand".

**`.aider.conf.yml`:** replace an existing marked block. If there is none and neither key appears at the start of a line, append the block. Otherwise report "by hand".

Running `install` twice changes nothing the second time.

### 14.3 Updating

A person runs `install` again, then commits with `--no-verify`, because `pre-commit` blocks changes to `.agentize/`. Pushing needs nothing special. The README gives the commands.

## 15. Text to ship

### 15.1 The block in `AGENTS.md`

Every session loads this, so it only says which file to start with. Don't add steps, rules or pointers to context. Each role file points to the context that role needs.

```
<!-- platform:begin -->
# Working in this repo

Start with the first of these that applies:
1. This file says "Onboarded: no" below: `.agentize/onboarding.md`
2. You were asked for a review: `.agentize/reviewing.md`
3. You were asked for a coding task: `.agentize/coding.md`
<!-- platform:end -->

Onboarded: no
```

The last line is outside the block, see 14.2. `CLAUDE.md` is the same pair of markers around the single line `@AGENTS.md`.

### 15.2 Role files

An agent may not open the file it is pointed to. If it skips `coding.md`, the block on commits to the main branch catches a skipped start, and `verify` a skipped finish. Skipped building instructions are caught only by the review.

**`coding.md`** opens with: "Work is finished only when `.agentize/bin/verify` says \"done\"." Then three sections.

`## Starting`

1. Run `.agentize/bin/doctor`. If it says "broken", apply the fix it prints.
2. If you are picking up a task, switch to its branch. Find its spec in `.agentize/project/specs/INDEX.md`, read it and the plan next to it, do step 4, then go on with "Building".
3. If the current branch already belongs to this task, stay on it. Otherwise read `.agentize/project/conventions.md`. If it says the repo uses tickets and the request names none, ask for one, and carry on without it if nobody answers. Fetch, then open a branch from the latest main branch, named as the conventions say. If the main branch's `AGENTS.md` still says "Onboarded: no", because onboarding isn't merged yet, open it from the onboarded branch you are on instead.
4. Read `.agentize/project/overview.md`, which says what the system does and its main parts. Then open what fits the task from `.agentize/project/areas/INDEX.md`, facts the code can't show, and `.agentize/project/decisions/INDEX.md`, what was chosen and why.
5. Copy `.agentize/templates/spec.md` to `.agentize/project/specs/<feature>/spec.md`. Write down the request, your assumptions and numbered criteria. Every code change needs one, and a small change can have one criterion. A change that touches only documentation or `.agentize/project/` needs no spec, review or `verify`.
6. For anything but a small change, copy `.agentize/templates/plan.md` next to the spec and keep it current.

`## Building`

1. The commands in `.agentize/project/commands/`: `setup`, `run` and `run stop`, `lint [files]`, `test`. Run `lint` and `test` often.
2. Read `.agentize/rules/INDEX.md`, and open each rule file that fits what you are changing. Always read `testing.md` before writing tests.
3. The repo's own style and structure win over these rules, except for four that new code always follows: every external call has a timeout, background work is safe to run twice, schema changes are versioned migrations, and there are no secrets in code or logs.
4. Put each criterion's number in the name of its test, such as `ABC_2`.
5. If the change depends on another system or runs in the background, use `.agentize/bin/fault` to see how it behaves when that fails. Run it without arguments for its usage.
6. In the same change, update every note the code makes outdated, add what the code can't show, and record decisions in `.agentize/project/decisions/`. Use the templates. Then run `.agentize/bin/index`. The review session doesn't check this.

`## Finishing`: the steps in 10.5, with this for starting the review:

- Use the message exactly as `verify` prints it. Add nothing about your work, so that the reviewer judges the code and not your description.
- Start the session in this same checkout, not in a separate worktree or copy. The review file isn't committed, so it would be lost there.
- Use the first of these that works: your own way of starting a helper with a fresh context, such as a subagent; your own command-line program, run without interaction; or `.agentize/guard waiting`, then asking the person to open a session and paste the message.
- If you think a finding is wrong, prove it with a test or a reference to the code, add that to the spec's assumptions, and ask for a new review. Never edit the review file.
- If `verify` says that a review is incomplete, the session that wrote it may add the missing line. If you can't reach that session, start a new one.

**`reviewing.md`.** Ship this text:

```
Your only task is to review work you didn't write. Your first message names the
checkout to work in, the spec, the changes, the code version, the results and the file to
write. Change nothing else.

Read the spec and run the diff command. Then load the context you need:
- `.agentize/project/overview.md`: what the system does and its main parts.
- `.agentize/project/areas/INDEX.md`, facts the code can't show, and `.agentize/project/decisions/INDEX.md`,
  what was chosen and why. Open what fits the diff. Keeping these notes up to date isn't
  part of the review.
- `.agentize/rules/INDEX.md`. Open `testing.md`, `security.md` and every other rule file
  that fits the diff.

Look outside the diff only to check a specific risk, and say which. Don't run the
whole test suite, because the results are in the file you were given.

1. Spec: is anything missing, extra or misunderstood?
2. Tests: does each criterion's test prove it, and would it fail if the code were
   wrong? Was anything that matters for this change left untested?
3. Rules: is any broken? Name the file and number.
4. Bugs: would any input or failure make this code do the wrong thing?

Report a problem only if you would block the merge for it. Give the file and line,
the evidence and the fix. Leave out style, anything lint catches, problems that were
there before, and guesses.

If the results list a failure, check whether this change caused it. If it didn't, list
it under "Failures not caused by this change".

If a review file already exists, read it first. Check that its problems are fixed, and
review what changed since the commit it names. Don't reopen what it accepted.

Copy .agentize/templates/review.md to the file you were told to write, and fill it in
with one line per criterion. The verdict is `approved` if no problem is left, and
`changes-needed` otherwise. A program reads these lines, so begin each exactly like
`- ABC-1: met.` or `- ABC-1: not met.`, with the full stop, and put the evidence after it.
Something like "met, because" doesn't count.
```

**`onboarding.md`.** Ship this text:

```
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
```

Nothing special is needed for its commits and pushes. They contain no code, so the hooks run and pass as they do for any note.

### 15.3 Rule files

Each file has a header with a description, one opening sentence that says when it applies, then the numbered rules. Give every rule a "Why:" line in your own words, taken from the reason in brackets. Name no language, framework or product. `INDEX.md` lists the files in the format of 8.4.

**`external-calls`** (any call to something outside this process)
1. Set a connection timeout and a total timeout on every call (a call without one can hold its caller forever).
2. Make each timeout shorter than the caller's own (otherwise the caller gives up first and the work is wasted).
3. Retry only failures that may pass, and only operations that are safe to repeat (repeating others duplicates effects).
4. Limit the attempts, and wait longer between them with a random part (synchronised retries keep a struggling system down).
5. Retry at one layer only (retries at several layers multiply).
6. Decide and test what callers get while the other system is down: an error, older data or a queued request (otherwise the outage decides).
7. Stop calling for a while after repeated failures if calls are frequent (it protects both sides).
8. Check answers before using them (other systems change without notice).

**`background-work`** (jobs, consumers, scheduled tasks)
1. Make every job safe to run twice (delivery is rarely exactly once).
2. Confirm a message only after its work is stored (otherwise a crash loses it).
3. Assume the process can stop between any two steps, and make a restart continue or repeat safely (deployments and crashes do this).
4. Store a change and the message that announces it together, or make the message recoverable (otherwise one can exist without the other).
5. Limit attempts, then set a failing job aside where people can see and rerun it (one bad job must not block the rest).
6. Don't rely on order unless it is guaranteed and tested (parallel work reorders).
7. Finish or hand back current work when asked to stop (it keeps restarts quick and safe).
8. Log the start and end of each job with its identifier (it shows what was interrupted, and `fault` needs it).

**`data`** (anything stored)
1. Change schemas only through versioned migrations in the repo (every environment must be reproducible).
2. Never edit a migration that is on the main branch. Add a new one (others have already run it).
3. Keep each migration compatible with the code that is running: add, move the data, then remove in a later release (old and new code overlap during a release).
4. Get a person's approval before deleting or irreversibly changing stored data (it can't be undone).
5. Avoid long locks on large tables, and move data in batches (they stop the service).
6. Enforce rules that must always hold in the data store itself (code paths get missed).
7. Keep changes that belong together in one transaction, and make no external calls inside it (a slow call holds locks).
8. Test migrations against data that looks like the real thing (empty tables hide problems).

**`interfaces`** (HTTP, RPC, events, or anything others call)
1. Keep a machine-readable definition of every new or changed interface in the repo, and test that the code matches it (consumers rely on it).
2. Don't break existing consumers: add optional parts, and don't remove, rename or change meaning (you can't update them all at once).
3. If a break is unavoidable, add a new version and keep the old one until a person agrees to remove it (consumers need time).
4. Validate every input at the edge, including size (bad data is cheapest to reject early).
5. Return errors in one documented shape, with a stable code and no internal details (clients act on codes, attackers on details).
6. Let clients repeat a create or change request safely (networks lose answers).
7. Limit and page every list (they grow).

**`security`** (always)
1. Keep secrets out of code, logs, errors, tests and examples (all of them get shared).
2. Check on the server that this caller may do this to this object, on every request (knowing an identifier isn't permission).
3. Deny by default (forgotten cases must fail closed).
4. Treat everything from outside as untrusted, including files, headers, messages and stored user text (any of it can carry an attack).
5. Pass values to queries, commands and templates as parameters, never by joining text (it prevents injection).
6. Check destinations that users supply before calling them (they can point at internal systems).
7. Use established libraries for passwords, tokens and encryption (home-made ones fail quietly).
8. Give each component only the access it needs (it limits the damage).

**`observability`** (any service or worker)
1. Write structured logs to standard output, with a level and a request or job identifier (they have to be searched by machine).
2. Never log secrets or personal data (logs spread widely).
3. Log each failure once, where it is handled, with its cause (repeated logs hide the first one).
4. Offer separate checks for "running" and "ready for work" (restarting a service won't fix its dependency).
5. Measure rate, errors and duration for requests and jobs, and the length and age of queues (these show trouble first).
6. Pass identifiers across calls and messages (one request can then be followed).
7. Keep metric labels to a small set of values (unlimited labels overload the system that stores them).

**`configuration`** (anything that differs between environments)
1. Read it from the environment (the same build must run everywhere).
2. Check all settings at start, and stop with the name of any that is missing or wrong (a late failure is harder to trace).
3. Document each setting in an example file, without real secrets (others need to run it).
4. Give defaults only where they are safe in production (a forgotten setting must not weaken it).
5. Don't branch on the environment's name. Use a setting for the behaviour (otherwise production runs code nobody tested).

**`testing`** (every code change)
1. List from the diff what could break: new behaviour, everything that uses the changed code, existing consumers and stored data, and each dependency failing. Test what matters (the diff shows the risk).
2. Put the criterion's number in the name of the test that proves it, such as `ABC_2` (`verify` looks for it).
3. Test behaviour that can be seen from outside, not internals (such tests survive a redesign).
4. Use real dependencies in containers where the risk is in talking to them (stand-ins agree with your assumptions).
5. Make sure each new test can fail, by seeing it fail once (a test that can't fail proves nothing).
6. For a change that depends on another system or runs in the background, use `.agentize/bin/fault` to test it unreachable, frozen, and killed in mid-work (these are the usual outages).
7. Run tests that use `fault` where they can reach Docker. Start it in the background and wait for the line it prints. Once it prints `restored`, read the service's address again (fixed waits are unreliable, and the port can change).
8. Fix a bug by first writing a test that shows it (it proves the fix and keeps it).
9. Keep tests independent of order, time and each other (unreliable tests get ignored).
10. Never weaken, skip or delete a test to make it pass, unless the spec changes that behaviour (it hides the problem).

**`performance`** (paths with real load, or growing data)
1. State the expected load and an acceptable response time in the spec. If unknown, write down the assumption (without a target nothing can be judged).
2. Prove a target with a test that generates the load, as a numbered criterion (estimates are often wrong).
3. Limit every result, batch, upload and in-memory collection (unlimited ones fail as data grows).
4. Limit every queue and pool, and decide what happens when it is full (otherwise memory decides).
5. Avoid one query or call per item in a list (it slows with the size of the data).
6. Support frequent queries with an index, and check that it is used (full scans pass on small test data).
7. Add a cache only for a measured need, with a stated lifetime and way to refresh (stale data is a new kind of bug).

**`dependencies`** (adding a library, service or tool)
1. First check whether the repo or the standard library already covers it (every dependency costs upkeep).
2. Choose one that is actively maintained: a recent release, and security reports that get answers (abandoned ones become yours).
3. Check that its licence fits the project (it may forbid your use).
4. Pin the exact version and commit the lock file (builds must be repeatable).
5. Prefer what fits the spec and what the repo already uses (one more technology is one more to run).
6. Record a new service, framework or major library in `.agentize/project/decisions/`: the choice, the alternatives and the reason (the next person will ask).

### 15.4 Templates

| File | Content |
| --- | --- |
| `spec.md` | Header, then `## Request` (word for word), `## Assumptions`, `## Out of scope`, `## Criteria` |
| `plan.md` | A list of `- [ ]` steps, with a line saying it can change freely |
| `area.md` | Header, then `## Facts`, `## Deliberate oddities`, `## Open questions` |
| `decision.md` | Header, then `## Choice`, `## Alternatives`, `## Reason` |
| `review.md` | As in 10.4 |
| `about.md` | Header only |
| `.agentize/project/overview.md` | `Not filled in`, `## What it does`, `## Main parts` |
| `.agentize/project/conventions.md` | `Not filled in`, `## Branch names`, `## Tickets` (used or not, and what IDs look like), `## Where these were found` |

### 15.5 README

The README is for people who use the platform, not for those who develop it. So it leaves out how the platform was built and tested, `platform.develop`, `tests/`, `Spec/` and `Plan/`.

Cover the points in the spec's section "What the README must cover", plus the table in 13.3 and what `guard` can't detect. Say how to start onboarding: open a new agent session and ask it to onboard the repo.

**Removing the platform by hand:** delete `.agentize/`, the platform's entries in the root files, the `Onboarded` line in `AGENTS.md`, `.git/agentize/`, and the two hook files marked `# platform hook`. Remove the platform's calls from the repo's own hooks. Delete `.agentize/project/` only if the notes aren't wanted.

## 16. Order of work

Finish each step and show that it works before starting the next. "Show" lists what to demonstrate. Keep the scripts that do so in `tests/`, with sample repos in Node and Python. Both can produce JUnit XML: Node with its built-in test runner, Python with pytest.

| # | Build | Show |
| --- | --- | --- |
| 0 | On macOS, repeat the Docker checks in section 17. On Linux they are done | Each result, recorded in section 17 |
| 1 | `lib/`, formats, code version | Same results with dash and `bash --posix`, and with mawk and BusyBox awk. In a linked worktree too |
| 2 | Container and `tools.py` | It has no network, can't write outside `/tmp`, and works when the host's files are readable only by their owner. A missing image stops with exit 2 and builds nothing. An interrupted run leaves no container |
| 3 | `guard` with rules, adapters' answers and the finish check | Every rule refused in at least three spellings. A list of ordinary commands allowed, including commit messages and here-documents that contain blocked text. Works before `setup`. Two calls for one event count once. A session that skips `verify` is sent back, and one that asks a question isn't |
| 4 | `index`, headers, templates | The same files give the same index. Each failure names its file |
| 5 | `setup`, git hooks, `doctor` | Works with no hooks, own hooks and a hook manager. A second `setup` changes nothing. Each problem gives the right state, and its fix works. The files `install` adds can be committed and pushed with all hooks on, also when the repo ignores `bin/` and `lib/`. A merge with conflicts that brings in migrations from the main branch can be committed |
| 6 | `verify` | Each question passes and fails. Both sample languages. Marking the spec finished keeps the verdict. Changing a criterion loses it |
| 7 | `fault` | Each kind is visible from outside, for an HTTP, an RPC and an event-based service. The environment is healthy afterwards, also after an interrupt. A job killed halfway is completed once. `run/services` is right after a failure that changed the port |
| 8 | `install` | Works on an empty repo, on one with its own `AGENTS.md`, configs and hooks, and as an update. A second run changes nothing. No content is lost |
| 9 | Rules, role files, `AGENTS.md`, README | In each real agent available, a plain request to change code opens `onboarding.md` before onboarding and `coding.md` after it. An agent can change the `Onboarded` line, and an update of the platform keeps it. A review session started with only `verify`'s message finds a planted bug and a broken rule. An agent onboards an unfamiliar open-source backend. Only `.agentize/project/`, the `Onboarded` line and the installed files change, and each command works or has a note saying why not |

## 17. Unverified facts

Each was taken from documentation or general knowledge, not tested. If one turns out wrong, use the fallback and note the change here.

| Fact | How to test | If wrong |
| --- | --- | --- |
| The Docker results below also hold on macOS | Repeat the checks there | Adapt the script, and note the difference here |
| The scripts work with macOS's own shell and awk | Run steps 1 and 3 on a Mac | Fix the script. If no Mac is available, say so in the README |
| Copilot and Grok Build send the fields in 11.2 for edits | Log one payload in the real agent | Add the field names to 11.2 |
| Antigravity runs a hook command from the folder that holds `hooks.json` | Log `pwd` in the real agent | Find the repo with `git rev-parse` |
| Codex and Gemini treat exit code 2 from `\|\| exit 2` as a block when `guard` is missing | Rename `guard` and try a command | Say in the README that the agent isn't blocked when `guard` is missing |
| Agents open the file `AGENTS.md` tells them to start with | Give each real agent available a coding task, and check what it opens first | Say in the README which file to name in the first message for that agent |
| Grok Build, Copilot and Amp load `AGENTS.md` | Ask the agent what the file says | Add the setting or file that agent needs |

### Tested on 29 December 2026

On Ubuntu 26.04 with Compose 5.1.4, on Docker's own engine 29.10.2 and on Docker Desktop with engine 29.5.2. Both gave the same result unless the table says otherwise.

| Fact | Result |
| --- | --- |
| Disconnecting and reconnecting | The published port, names, aliases and fixed IP all work again |
| A port chosen by Docker | Changes after `docker kill` and `docker start`. After reconnecting it changed on the engine, but not on Docker Desktop. A fixed port stayed the same after a kill |
| A paused container | Accepts connections and never answers, from the host and from other containers |
| `docker kill` with `restart: always` | Stays stopped until `docker start` |
| Killing a worker in the middle of a job | The example in section 9 works. The job ran again after the restart and took effect once. On the engine, the database also received the first run's request after it was unfrozen |
| The options in 6.1 | Work together. No network, no writing outside `/tmp`, and files that only their owner can read arrive |
| A missing image | Compose builds it, despite `--pull never` |
| An interrupted run | Leaves its container behind unless the trap removes it |
| Mounting a folder that isn't shared | Refused by Docker Desktop, which is why files go through standard input. Not tried on the engine |
| Betterleaks 2.0.3 | JSON on standard output with the fields in 6.3. `betterleaks:allow` hides that line's finding. Both checksums in 6.2 are right. Only the x64 version was run |

Sources for section 13, read on 28 December 2026: [Claude Code](https://code.claude.com/docs/en/hooks), [Codex](https://learn.chatgpt.com/docs/hooks), [Grok Build app](https://docs.grok.com/build/agents-window/hooks), [Grok Build terminal](https://docs.grok.com/build/features/hooks), [Gemini CLI](https://geminicli.com/docs/hooks/reference/), [Antigravity](https://antigravity.google/docs/hooks/), [Copilot](https://docs.github.com/en/copilot/reference/hooks-reference), [OpenCode](https://opencode.ai/docs/permissions/), [Aider](https://aider.chat/docs/config/aider_conf.html), [Cline](https://docs.cline.bot/customization/clineignore), [Betterleaks](https://github.com/betterleaks/betterleaks).
