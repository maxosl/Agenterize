"""Gives every command in blocked.txt and allowed.txt to guard, and edits as well."""

import concurrent.futures
import json
import os
import pathlib
import subprocess
import sys

REPO, CLONE, WORK = sys.argv[1:4]
HERE = pathlib.Path(__file__).parent
failures = []


def cases(name):
    """Yields (heading, branch, command)."""
    for part in ("\n" + (HERE / name).read_text()).split("\n## ")[1:]:
        heading, _, body = part.partition("\n")
        heading, _, branch = heading.partition(" @")
        for command in body.rstrip("\n").split("\n%%\n"):
            command = command.replace("$CLONE", CLONE).replace("$HOME_REPO", REPO)
            yield heading, branch or "feature", command


def guard(payload, agent="claude", cwd=REPO, env=None):
    text = payload if isinstance(payload, str) else json.dumps(payload)
    return subprocess.run([REPO + "/.agentize/guard", "hook", agent, "action"], input=text, text=True,
                          capture_output=True, cwd=cwd, env={**os.environ, "HOME": "/home/someone", "TMPDIR": "/tmp/mine", **(env or {})})


def shell(command, **more):
    return {"session_id": "s", "cwd": REPO, "tool_name": "Bash", "tool_input": {"command": command}, **more}


def expect(name, done, blocked):
    """`blocked` is None if the action has to be allowed, or part of the reason."""
    if blocked is None:
        good = done.returncode == 0 and not done.stdout and not done.stderr
    else:
        good = (done.returncode == 2 and not done.stdout and done.stderr.startswith("Blocked: ")
                and blocked in done.stderr.split("\n")[0] and "\nInstead: " in done.stderr)
    if not good:
        failures.append(f"{name}\n    wanted {blocked or 'allowed'}, got {done.returncode}: {done.stdout}{done.stderr}".rstrip())


def switch(branch):
    subprocess.run(["git", "-C", REPO, "switch", "-q", branch], check=True)


counts = {}
with concurrent.futures.ThreadPoolExecutor(4) as pool:
    for branch in ("feature", "main"):
        switch(branch)
        jobs = []
        for name in ("blocked.txt", "allowed.txt"):
            for heading, wanted, command in cases(name):
                if wanted == branch:
                    counts[name] = counts.get(name, 0) + 1
                    counts[heading] = counts.get(heading, 0) + 1
                    jobs.append((f"[{heading}] {command}", pool.submit(guard, shell(command)), heading if name == "blocked.txt" else None))
        for name, job, blocked in jobs:
            expect(name, job.result(), blocked)
switch("feature")

# ---------------------------------------------------------------- edits


def edit(tool="Edit", **values):
    return {"session_id": "s", "cwd": REPO, "tool_name": tool, "tool_input": values}


MARKED = "<!-- platform:end -->\n\nOnboarded: no"
PATCH = "*** Begin Patch\n*** Update File: {}\n@@\n <!-- platform:end -->\n \n-Onboarded: no\n+Onboarded: yes\n*** End Patch"
FULL = "platform in .agentize/"
ENTRIES = "platform's entries in "
MIGRATION = "already on the main branch"
for name, payload, blocked in (
    ("an ordinary edit", edit(file_path=REPO + "/src/app.js", old_string="a", new_string="b"), None),
    ("a file outside the repo", edit("Write", file_path="/tmp/x", content=".agentize/"), None),
    ("a file in .agentize", edit(file_path=REPO + "/.agentize/guard", old_string="a", new_string="b"), FULL),
    ("a note", edit("Write", file_path=REPO + "/.agentize/project/overview.md", content="x"), None),
    ("a project command", edit(file_path=REPO + "/.agentize/project/commands/lint", old_string="a", new_string="b"), None),
    ("out of project/", edit("Write", file_path=REPO + "/.agentize/project/../lib/common.sh", content=""), FULL),
    ("a name that starts like it", edit("Write", file_path=REPO + "/.agentize/projects", content=""), FULL),
    ("our own line about a note", edit(file_path=REPO + "/AGENTS.md", old_string="a", new_string="see .agentize/project/overview.md"), None),
    ("a note and a platform file in one line", edit(file_path=REPO + "/AGENTS.md", old_string="a", new_string=".agentize/project/x .agentize/coding.md"), ENTRIES),
    ("a relative path", edit("Write", file_path="./src/../.agentize/new", content=""), FULL),
    ("a notebook", edit("NotebookEdit", notebook_path=REPO + "/.agentize/x.ipynb", new_source=""), FULL),
    ("an odd name in .agentize", edit("Write", file_path=REPO + "/.agentize/$x ~", content=""), FULL),
    ("the linked worktree's .agentize", edit(file_path=WORK + "/linked/.agentize/guard"), FULL),
    ("a name that only looks like it", edit("Write", file_path=REPO + "/src/.agentize/x", content=""), None),
    ("an old migration", edit(file_path=REPO + "/db/migrations/001.sql", old_string="a"), MIGRATION),
    ("an old migration, in other case", edit(file_path=REPO + "/db/Migrations/002.SQL", old_string="a"), MIGRATION),
    ("a new migration", edit("Write", file_path=REPO + "/db/migrations/003.sql", content="x"), None),
    ("a git hook", edit("Write", file_path=REPO + "/.git/hooks/pre-commit", content="x"), "git hooks folder"),
    ("the Onboarded line", edit(file_path=REPO + "/AGENTS.md", old_string="Onboarded: no", new_string="Onboarded: yes"), None),
    ("the platform's block", edit(file_path=REPO + "/AGENTS.md", old_string=MARKED, new_string="x"), ENTRIES + "AGENTS.md"),
    ("the platform's hook", edit(file_path=REPO + "/.claude/settings.json", old_string="/.agentize/guard hook", new_string="true"), ENTRIES + ".claude/settings.json"),
    ("other settings", edit(file_path=REPO + "/.claude/settings.json", old_string="{", new_string="{ \"model\": \"x\","), None),
    ("a nested AGENTS.md", edit("Write", file_path=REPO + "/src/AGENTS.md", content="see .agentize/coding.md"), None),
    ("several edits", edit("MultiEdit", file_path=REPO + "/AGENTS.md", edits=[{"old_string": "a"}, {"old_string": "platform:begin"}]), ENTRIES),
    ("an edit without a path", edit("Write", content="x"), None),
    ("Codex: the Onboarded line", edit("apply_patch", command=PATCH.format("AGENTS.md")), None),
    ("Codex: the platform's block", edit("apply_patch", command=PATCH.format("AGENTS.md").replace(" <!--", "-<!--")), ENTRIES),
    ("Codex: another file's text", edit("apply_patch", command=PATCH.format("AGENTS.md").replace("*** End", "*** Update File: a.md\n-see .agentize/x\n*** End")), None),
    ("Codex: a file in .agentize", edit("apply_patch", command="*** Begin Patch\n*** Delete File: .agentize/guard\n*** End Patch"), FULL),
    ("Codex: a move", edit("apply_patch", command="*** Begin Patch\n*** Update File: a\n*** Move to: .agentize/a\n*** End Patch"), FULL),
    ("Codex: a new file", edit("apply_patch", command="*** Begin Patch\n*** Add File: db/migrations/004.sql\n+drop table x\n*** End Patch"), None),
):
    counts["edits"] = counts.get("edits", 0) + 1
    expect(name, guard(payload), blocked)

# ---------------------------------------------------------------- how each agent asks and is answered

BAD, GOOD = "git push -f", "git status"
REASON = "Blocked: this rewrites or deletes shared history (git push -f)\nInstead: Add a new commit, or merge instead of rebasing, and push without it"
REQUESTS = {
    "claude": lambda c: shell(c),
    "codex": lambda c: shell(["bash", "-lc", c]),
    "gemini": lambda c: {"session_id": "s", "cwd": REPO, "tool_name": "run_shell_command", "tool_input": {"command": c}},
    "cursor": lambda c: {"conversation_id": "s", "cwd": REPO, "tool_name": "Shell", "tool_input": {"command": c}},
    "copilot": lambda c: {"sessionId": "s", "cwd": REPO, "toolName": "bash", "toolArgs": json.dumps({"command": c, "description": "x"})},
    "antigravity": lambda c: {"conversationId": "s", "cwd": REPO, "toolCall": {"name": "run_command", "args": {"CommandLine": c, "Cwd": REPO}}},
}
for agent, request in REQUESTS.items():
    good, bad = guard(request(GOOD), agent), guard(request(BAD), agent)
    said = json.loads(bad.stdout) if bad.stdout else None
    want_good = {"cursor": '{"permission":"allow"}\n', "antigravity": '{"decision":"allow"}\n'}.get(agent, "")
    want_bad = {"cursor": (2, REASON + "\n", {"permission": "deny", "user_message": REASON, "agent_message": REASON}),
                "antigravity": (0, "", {"decision": "deny", "reason": REASON})}.get(agent, (2, REASON + "\n", None))
    if (good.returncode, good.stdout, good.stderr) != (0, want_good, ""):
        failures.append(f"{agent} allows: {good}")
    if (bad.returncode, bad.stderr, said) != want_bad:
        failures.append(f"{agent} blocks: {bad}")
expect("Copilot: an edit", guard({"toolName": "edit", "cwd": REPO, "toolArgs": json.dumps({"path": ".agentize/x"})}, "copilot"), FULL)

# ---------------------------------------------------------------- the commands in the adapter files


def commands(value):
    """Every hook command in an adapter file."""
    if isinstance(value, dict):
        yield from (value[key] for key in ("command", "bash") if isinstance(value.get(key), str))
        for inner in value.values():
            yield from commands(inner)
    elif isinstance(value, list):
        for inner in value:
            yield from commands(inner)


def run_adapter(command, payload, folder):
    env = {key: value for key, value in os.environ.items() if key != "CLAUDE_PROJECT_DIR"}
    return subprocess.run(["sh", "-c", command], input=json.dumps(payload), text=True, capture_output=True,
                          cwd=REPO + "/" + folder, env={**env, "GEMINI_PROJECT_DIR": REPO})


for agent, file in {"claude": ".claude/settings.json", "codex": ".codex/hooks.json", "cursor": ".cursor/hooks.json",
                    "gemini": ".gemini/settings.json", "antigravity": ".agents/hooks.json",
                    "copilot": ".github/hooks/platform.json"}.items():
    folder = ".agents" if agent == "antigravity" else ""
    found = list(commands(json.loads(pathlib.Path(REPO, file).read_text())))
    if len(found) != 2 or not all(f"hook {agent} " in command for command in found):
        failures.append(f"{file} has these commands: {found}")
        continue
    action, finish = found
    bad = run_adapter(action, REQUESTS[agent](BAD), folder)
    if not (bad.returncode == 2 or '"deny"' in bad.stdout) or "shared history" not in bad.stderr + bad.stdout:
        failures.append(f"{file} blocks: {bad}")
    good = run_adapter(action, REQUESTS[agent](GOOD), folder)
    if good.returncode or "deny" in good.stdout:
        failures.append(f"{file} allows: {good}")
    if run_adapter(finish, {"session_id": "none", "cwd": REPO}, folder).returncode:
        failures.append(f"{file} can't finish")
    # The other agents have a setting of their own for a hook that fails.
    if agent in ("codex", "gemini", "antigravity"):
        os.rename(REPO + "/.agentize/guard", REPO + "/.agentize/gone")
        missing = run_adapter(action, REQUESTS[agent](GOOD), folder)
        os.rename(REPO + "/.agentize/gone", REPO + "/.agentize/guard")
        if not (missing.returncode == 2 or '"deny"' in missing.stdout):
            failures.append(f"{file} without guard: {missing}")

# ---------------------------------------------------------------- when something is wrong

for name, payload in (("broken JSON", '{"tool_name": '), ("no input", ""), ("a list", "[]x")):
    expect(name, guard(payload), "guard failed")
for agent in ("claude", "cursor"):
    if guard(shell(GOOD), agent, env={"PATH": "/nowhere"}).returncode == 0:
        failures.append(f"without git and awk, {agent} is allowed")
settings = pathlib.Path(REPO, ".agentize/project/settings")
before = settings.read_text() if settings.exists() else ""
settings.parent.mkdir(exist_ok=True)
settings.write_text("# x\ncolour: red\n")
expect("a typo in the settings blocks commands", guard(shell(GOOD)), ".agentize/project/settings line 2")
expect("and other edits", guard(edit(file_path=REPO + "/src/app.js")), ".agentize/project/settings line 2")
expect("and an edit with another file", guard(edit("apply_patch", command="*** Update File: .agentize/project/settings\n*** Update File: src/a")), ".agentize/project/settings line 2")
expect("but not its own correction", guard(edit(file_path=REPO + "/.agentize/project/settings", old_string="colour: red", new_string="")), None)
expect("also with a relative path", guard(edit("apply_patch", command="*** Update File: .agentize/project/settings\n-colour: red")), None)
settings.write_text(before)

# ---------------------------------------------------------------- other places

expect("from a subfolder", guard(shell("echo x > ../.agentize/a", cwd=REPO + "/src"), cwd=REPO + "/src"), FULL)
expect("from outside, guard's own repo counts", guard(shell("echo x > .agentize/a", cwd="/tmp"), cwd="/tmp"), None)
os.symlink(REPO, WORK + "/link")
expect("the repo's path through a link", guard(shell("rm -rf " + WORK + "/link/.git", cwd=WORK + "/link")), "the repo itself")
expect("a linked worktree has its own branch", guard(shell("git commit -m x", cwd=WORK + "/linked"), cwd=WORK + "/linked"), None)
subprocess.run(["git", "-C", REPO, "switch", "-q", "main"], check=True)
expect("and the main one keeps its own", guard(shell(f"cd '{REPO}' && git commit -m x", cwd=WORK + "/linked"), cwd=WORK + "/linked"), "commits to the main branch")
switch("feature")

print("\n".join("FAIL  " + failure for failure in failures))
for name, count in counts.items():
    if name not in ("ordinary work", "allowed.txt", "blocked.txt", "can't read this command") and count < 3:
        print(f"FAIL  only {count} spellings of: {name}")
        failures.append(name)
print(f"guard: {counts['blocked.txt']} commands blocked, {counts['allowed.txt']} allowed, {counts['edits']} edits, {len(failures)} failures")
sys.exit(bool(failures))
