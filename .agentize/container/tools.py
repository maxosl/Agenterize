"""Reads and judges files for the platform's scripts.

It runs in a container without network. The files arrive as a tar archive on standard
input and are unpacked to /tmp/in. Everything it finds goes to standard output:

  status<TAB>check<TAB>where<TAB>message<TAB>fix     one line per check
  FILE<TAB>path<TAB>number of lines                  followed by that many lines

Exit code 0 means it finished judging, whatever it found. Anything else means it broke.
"""

import json
import os
import posixpath
import re
import subprocess
import sys
import tarfile
import urllib.parse
import xml.etree.ElementTree as ElementTree

IN = "/tmp/in"
RESERVED_PREFIXES = {"HTTP", "UTF", "SHA", "ISO", "RFC", "TLS", "SSL", "AES", "RSA"}
BEGIN, END = "platform:begin", "platform:end"


class Problem(Exception):
    """Something is wrong with a file, not with this program."""


# ---------------------------------------------------------------- input and output


def unpack():
    os.makedirs(IN, exist_ok=True)
    with tarfile.open(fileobj=sys.stdin.buffer, mode="r|") as archive:
        for member in archive:
            try:
                archive.extract(member, IN, filter="data")
            except tarfile.FilterError:
                # A link that leads out of the archive, or a device. Nothing to read there.
                continue


def unpack_blobs():
    """Writes the files of git's index, which arrive as `git ls-files -s` and `git cat-file --batch`."""
    if not exists("blobs.list"):
        return
    with open(path_of("blobs"), "rb") as blobs, open(path_of("blobs.list"), "rb") as entries:
        for entry in entries:
            facts, _, name = entry.rstrip(b"\n").partition(b"\t")
            found = blobs.readline().split()
            if len(found) != 3 or found[0] != facts.split()[1]:
                sys.exit(f"git didn't give the content of {os.fsdecode(name)}")
            content = blobs.read(int(found[2]))
            blobs.readline()
            path = path_of("files/" + os.fsdecode(name))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            if facts.startswith(b"120000"):
                # A link that leads out of the repo has nothing to read here.
                target = os.path.normpath(os.path.join(os.path.dirname(path), os.fsdecode(content)))
                if target.startswith(path_of("files/")) and not content.startswith(b"/"):
                    os.symlink(content, os.fsencode(path))
                continue
            with open(path, "wb") as file:
                file.write(content)
    os.remove(path_of("blobs"))


def path_of(name):
    return os.path.join(IN, name)


def exists(name):
    return os.path.isfile(path_of(name))


def read(name):
    with open(path_of(name), encoding="utf-8", errors="surrogateescape", newline="") as file:
        return file.read()


def lines_of(text):
    return text.removeprefix("\ufeff").replace("\r\n", "\n").split("\n")


def files_under(folder):
    """Every file under a folder, as paths relative to it, in byte order."""
    found = []
    root = path_of(folder)
    for base, _, names in os.walk(root):
        for name in names:
            full = os.path.join(base, name)
            if os.path.isfile(full):
                found.append(os.path.relpath(full, root))
    return sorted(found, key=os.fsencode)


def one_line(text):
    return re.sub(r"[\t\r\n\x00-\x1f]+", " ", str(text)).strip()


def result(status, check, where="", message="", fix=""):
    print("\t".join(one_line(value) for value in (status, check, where, message, fix)))


def generated(name, text):
    lines = text.split("\n")
    if lines[-1] == "":
        lines.pop()
    print(f"FILE\t{name}\t{len(lines)}")
    for line in lines:
        print(line)


# ---------------------------------------------------------------- headers and specs


def header(text):
    """Returns the header as a dict, and the lines after it."""
    lines = lines_of(text)
    if lines[0].rstrip() != "---":
        raise Problem("the header is missing. The first line has to be ---")
    values = {}
    for number, line in enumerate(lines[1:], 2):
        if line.rstrip() == "---":
            return values, lines[number:]
        if not line.strip():
            continue
        key, colon, value = line.partition(":")
        if not colon or (value and not value.startswith(" ")):
            raise Problem(f"line {number} of the header isn't `key: value`")
        values[key.strip()] = value.strip()
    raise Problem("the header has no closing ---")


def need(values, key, allowed=None):
    value = values.get(key, "")
    if not value:
        raise Problem(f"the header has no `{key}`")
    if allowed and value not in allowed:
        raise Problem(f"`{key}` is `{value}`, but has to be {' or '.join(allowed)}")
    return value


def outside_code(lines):
    """Yields (line number, line) for each line that isn't in a fenced code block."""
    fence = None
    for number, line in enumerate(lines, 1):
        # A fence can stand in a list, indented or right after the bullet.
        mark = re.match(r"\s*(?:(?:[-*+]|\d+[.)])\s+)*(`{3,}|~{3,})(.*)", line)
        if fence:
            if mark and mark[1].startswith(fence) and not mark[2].strip():
                fence = None
        elif mark and not (mark[1][0] == "`" and "`" in mark[2]):
            fence = mark[1]
        else:
            yield number, line


def section(lines, title):
    """The lines under a `## title` heading."""
    inside = False
    for _, line in outside_code(lines):
        if re.match(r"#{1,2}\s", line):
            inside = line.rstrip() == "## " + title
        elif inside:
            yield line


def criteria(prefix, lines):
    """Returns (number, reason why there is no test or None) for each criterion."""
    good = re.compile(rf"- {prefix}-([0-9]+)(?: \(no test: (.+?)\))?: (.+)")
    meant = re.compile(rf"\s*[-*+]\s+{prefix}-[0-9]+\s*(:|\(no test)")
    found, seen = [], set()
    for line in section(lines, "Criteria"):
        line = line.rstrip()
        match = good.fullmatch(line)
        if not match:
            if line.startswith("- ") or meant.match(line):
                raise Problem(f"this criterion isn't written as `- {prefix}-1: text`: {line.strip()}")
            continue
        if template_text(match[2]) or template_text(match[3]):
            raise Problem(f"{prefix}-{match[1]} still has the template's text")
        if int(match[1]) in seen:
            raise Problem(f"{prefix}-{match[1]} is used twice")
        seen.add(int(match[1]))
        found.append((match[1], match[2]))
    if not found:
        raise Problem("there are no criteria under `## Criteria`")
    return found


def template_text(text):
    """Says whether this is still a placeholder such as <reason>."""
    return bool(text and re.fullmatch(r"<[^<>]*>", text.strip()))


def spec_prefix(values):
    prefix = need(values, "prefix")
    if not re.fullmatch(r"[A-Z]{3,6}", prefix):
        raise Problem(f"the prefix `{prefix}` isn't 3 to 6 capital letters")
    if prefix in RESERVED_PREFIXES:
        raise Problem(f"the prefix {prefix} is too common in other names")
    return prefix


# ---------------------------------------------------------------- index


class Index:
    """Builds the INDEX.md files and checks everything they are built from."""

    def __init__(self):
        self.failed = False
        self.output = {}
        self.prefixes = {}
        self.tracked = set(read("tracked").split("\n")) - {""}
        self.folders = {""}
        for name in self.tracked:
            while name:
                name = posixpath.dirname(name)
                if name in self.folders:
                    break
                self.folders.add(name)
        self.limits = dict(line.split("\t") for line in read("limits").splitlines() if line)
        self.files = files_under("files")

    def fail(self, check, where, message, fix):
        self.failed = True
        result("fail", check, where, message, fix)

    def exists(self, name):
        return name in self.tracked or name in self.folders

    def header_of(self, name):
        return header(read("files/" + name))

    def describe(self, name, kind):
        """Checks one file. Returns its description, or None if it isn't listed."""
        try:
            values, lines = self.header_of(name)
            description = need(values, "description")
            if kind == "decisions":
                if need(values, "status", ("active", "replaced")) == "replaced":
                    other = need(values, "replaced-by")
                    beside = posixpath.normpath(posixpath.join(posixpath.dirname(name), other))
                    if name in (beside, ".agentize/project/decisions/" + other):
                        raise Problem("`replaced-by` names this decision itself")
                    if beside not in self.tracked and ".agentize/project/decisions/" + other not in self.tracked:
                        raise Problem(f"`replaced-by` names {other}, which doesn't exist")
                    return None
            elif kind == "specs":
                prefix = spec_prefix(values)
                self.prefixes.setdefault(prefix, []).append(name)
                status = need(values, "status", ("active", "finished"))
                criteria(prefix, lines)
                if status == "finished":
                    return None
            elif kind == "areas":
                for covered in values.get("covers", "").split(","):
                    covered = covered.strip()
                    folder = posixpath.normpath(covered)
                    if covered and not self.exists("" if folder == "." else folder):
                        self.fail("covers", name, f"`covers` names {covered}, which isn't in the repo",
                                  "Correct the path, or remove it if the code is gone")
            return description
        except Problem as problem:
            self.fail("header" if kind != "specs" else "spec", name, str(problem),
                      "See the matching file in .agentize/templates/")
            return None

    def build(self, folder, kind):
        """Indexes one folder. Returns how many entries it has."""
        inside = [name for name in self.files if name.startswith(folder + "/")]
        entries, groups = [], set()
        if kind == "specs" and f"{folder}/spec.md" in inside:
            self.fail("spec", f"{folder}/spec.md", "a spec needs a folder of its own", "Move it to .agentize/project/specs/<feature>/spec.md")
        for name in inside:
            rest = name[len(folder) + 1:]
            first, slash, _ = rest.partition("/")
            if slash:
                groups.add(first)
            elif rest.endswith(".md") and rest not in ("INDEX.md", "ABOUT.md") and kind != "specs":
                description = self.describe(name, kind)
                if description is not None:
                    entries.append((rest, description))
        for group in sorted(groups):
            path = f"{folder}/{group}"
            if kind == "specs" and f"{path}/spec.md" in inside:
                description = self.describe(f"{path}/spec.md", kind)
                if description is not None:
                    entries.append((f"{group}/spec.md", description))
                for name in inside:
                    if name.startswith(path + "/") and name.endswith("/spec.md") and name != f"{path}/spec.md":
                        self.fail("spec", name, "a spec can't be inside another spec's folder", "Move it next to that folder")
                continue
            notes = [name for name in inside if name.startswith(path + "/") and name.endswith(".md")
                     and posixpath.basename(name) != "INDEX.md"]
            if not notes:
                if f"{path}/INDEX.md" in inside:
                    self.fail("header", f"{path}/INDEX.md", "nothing is left in this folder", "Delete this index too")
                continue
            count = self.build(path, kind)
            about = f"{path}/ABOUT.md"
            if about not in inside:
                message = "this folder has no ABOUT.md"
                fix = "Add one from .agentize/templates/about.md"
                if kind == "specs":
                    message = "this folder has neither spec.md nor ABOUT.md"
                    fix = "Add spec.md for a feature, or ABOUT.md for a group of features"
                self.fail("header", path, message, fix)
                continue
            try:
                description = need(self.header_of(about)[0], "description")
            except Problem as problem:
                self.fail("header", about, str(problem), "See .agentize/templates/about.md")
                continue
            if count:
                entries.append((group + "/", description))
        limit = int(self.limits["index-entries"])
        if len(entries) > limit:
            self.fail("entries", folder, f"the index has {len(entries)} entries, and the limit is {limit}",
                      "Group the files into subfolders by topic, each with an ABOUT.md")
        entries.sort(key=lambda entry: os.fsencode(entry[0]))
        width = max((len(name) for name, _ in entries), default=0) + 3
        body = [name.ljust(width) + description for name, description in entries] or ["(none yet)"]
        self.output[folder + "/INDEX.md"] = "\n".join(
            ["<!-- Generated by .agentize/bin/index. Don't edit. -->", "```", *body, "```", ""])
        return len(entries)

    def links(self):
        for name in self.files:
            if not (name.startswith(".agentize/project/") and name.endswith(".md")):
                continue
            for number, target in links_in(read("files/" + name)):
                path = urllib.parse.unquote(re.split(r"[?#]", target)[0])
                if not path:
                    continue
                full = posixpath.normpath(posixpath.join(posixpath.dirname(name), path))
                if not self.exists("" if full == "." else full):
                    self.fail("link", f"{name}:{number}", f"the link to {target} points to nothing",
                              "Correct the link or remove it")

    def agents(self):
        if not exists("files/AGENTS.md"):
            return
        lines = lines_of(read("files/AGENTS.md"))
        try:
            block = find_block(lines)
        except Problem as problem:
            self.fail("agents", "AGENTS.md", str(problem), "Restore them from .agentize/adapters/AGENTS.md")
            return
        limit = int(self.limits["agents-lines"])
        if block and block[1] - block[0] + 1 > limit:
            self.fail("agents", "AGENTS.md", f"the platform's block has {block[1] - block[0] + 1} lines, "
                      f"and the limit is {limit}", "Shorten the block, or raise agents-lines in .agentize/project/settings")

    def run(self):
        for kind in ("areas", "decisions", "specs"):
            self.build(".agentize/project/" + kind, kind)
        for prefix, names in sorted(self.prefixes.items()):
            for name in names[1:]:
                self.fail("spec", name, f"the prefix {prefix} is already used by {names[0]}", "Choose another prefix")
        self.links()
        self.agents()
        if not self.failed:
            result("pass", "notes", "", "headers, links and limits are fine")
        for name, text in sorted(self.output.items()):
            generated(name, text)


def links_in(text):
    """Yields (line number, target) for each relative link outside code."""
    for number, line in outside_code(lines_of(text)):
        line = re.sub(r"(`+)(?!`).*?(?<!`)\1(?!`)", "", line)
        title = r"(?:\s+(?:\"[^\"]*\"|'[^']*'|\([^)]*\)))?\s*"
        targets = re.findall(rf"\]\(\s*(<[^>]*>|(?:[^\s()]|\([^\s()]*\))+){title}\)", line)
        # A label that starts with ^ is a footnote.
        reference = re.fullmatch(rf" {{0,3}}\[[^\]^][^\]]*\]:\s*(<[^>]*>|\S+){title}", line)
        if reference:
            targets.append(reference[1])
        for target in targets:
            target = target.strip("<>")
            if target and not re.match(r"[A-Za-z][A-Za-z0-9+.-]*:|/|#", target):
                yield number, target


# ---------------------------------------------------------------- secret scan


def unquote(name):
    """Undoes git's quoting of unusual file names."""
    if not name.startswith('"'):
        return name
    out = bytearray()
    simple = {"a": 7, "b": 8, "t": 9, "n": 10, "v": 11, "f": 12, "r": 13, '"': 34, "\\": 92}
    for match in re.finditer(r"\\([0-7]{3})|\\(.)|([^\\]+)", name[1:-1], re.S):
        if match[1]:
            out.append(int(match[1], 8))
        elif match[2]:
            out.append(simple[match[2]])
        else:
            out += os.fsencode(match[3])
    return os.fsdecode(bytes(out))


def unquote_all(line):
    """The header line of a file with its quoted names undone."""
    return re.sub(r'"(?:[^"\\]|\\.)*"', lambda match: unquote(match[0]), line)


def plain_name(name):
    """A name as the scanner's JSON gives it, where bytes that aren't UTF-8 are replaced."""
    return re.sub("\ufffd+", "\ufffd", os.fsencode(name).decode("utf-8", "replace"))


def added_lines(diff):
    """Reads a diff without context. Returns {path: numbers of the added lines} for the
    files whose content changed, and the header line of every file."""
    added, headers, current = {}, [], None
    lines = iter(diff.split("\n"))
    for line in lines:
        if line.startswith("diff --git "):
            headers.append(line)
        if line.startswith("+++ "):
            name = unquote(line[4:].rstrip("\t\r"))
            current = added.setdefault(plain_name(name.removeprefix("b/")), set())
        hunk = re.match(r"@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", line)
        if hunk:
            old, start, new = int(hunk[1] or 1), int(hunk[2]), int(hunk[3] or 1)
            current.update(range(start, start + new))
            while old + new > 0:
                body = next(lines)
                if body.startswith("-"):
                    old -= 1
                elif body.startswith("+"):
                    new -= 1
    if diff.strip() and not headers:
        sys.exit("the diff can't be read")
    return added, headers


def scan():
    files = IN + "/files/"
    os.makedirs(files, exist_ok=True)
    command = ["betterleaks", "fs", files.rstrip("/"), "--validate=false", "--analyze=false", "--redact", "-o", "-"]
    if exists(".betterleaks.toml"):
        command += ["--config", path_of(".betterleaks.toml")]
    if exists(".betterleaksignore"):
        command += ["--ignore-file", path_of(".betterleaksignore")]
    done = subprocess.run(command, stdout=subprocess.PIPE, cwd="/tmp")
    if done.returncode not in (0, 1):
        sys.exit(f"the secret scanner stopped with exit code {done.returncode}")
    try:
        findings = json.loads(done.stdout)["findings"] or []
    except (ValueError, KeyError, TypeError) as error:
        sys.exit(f"the secret scanner's answer can't be read: {error!r}")
    if done.returncode == 1 and not findings:
        sys.exit("the secret scanner reported secrets but named none")
    added, headers = added_lines(read("diff"))
    found = False
    for finding in findings:
        location = finding["location"]
        name, first = plain_name(location["path"].removeprefix(files)), location["start_line"]
        last = location.get("end_line") or first
        # A file without a "+++" line only got a new name or mode. Any other file must be in the
        # diff, or a secret would go unnoticed.
        if name not in added and not any(header.endswith(" b/" + name) or name in plain_name(unquote_all(header))
                                         for header in headers):
            sys.exit(f"the diff doesn't mention {name}, where the scanner found something")
        if not added.get(name, set()).isdisjoint(range(first, last + 1)):
            found = True
            result("fail", "secrets", f"{name}:{first}", f"this looks like a secret ({finding['rule_id']})",
                   "Remove it, and replace it wherever it is used, because it may have been seen. Only if the value "
                   "isn't a real secret, put betterleaks:allow in a comment on that line")
    if not found:
        result("pass", "secrets", "", "none in the added lines")


# ---------------------------------------------------------------- judging a change


def tests():
    """Reads every result file. Returns {name: (outcome, message)}, readable files, problems."""
    rank = {"skipped": 0, "passed": 1, "failed": 2}
    outcomes, readable, problems = {}, 0, []
    for name in files_under("test"):
        if not name.endswith(".xml"):
            continue
        try:
            root = ElementTree.parse(path_of("test/" + name)).getroot()
        except (ElementTree.ParseError, ValueError, LookupError) as error:
            problems.append((name, str(error)))
            continue
        for element in root.iter():
            if isinstance(element.tag, str):
                element.tag = element.tag.rpartition("}")[2]
        if root.tag not in ("testsuite", "testsuites"):
            continue
        readable += 1
        for case in root.iter("testcase"):
            title = one_line(f"{case.get('classname') or ''} {case.get('name') or ''}")
            outcome, message = "passed", ""
            # GoogleTest marks a disabled test this way, without a `skipped` element.
            if (case.get("status") or "").lower() in ("notrun", "disabled", "skipped"):
                outcome = "skipped"
            for child in case:
                if child.tag in ("failure", "error"):
                    text = one_line(child.get("message") or "")
                    if not text:
                        text = next((one_line(line) for line in (child.text or "").splitlines() if line.strip()), "")
                    outcome, message = "failed", text[:300] or "no message"
                    break
                if child.tag == "skipped":
                    outcome = "skipped"
            if title not in outcomes or rank[outcome] > rank[outcomes[title][0]]:
                outcomes[title] = (outcome, message)
    return outcomes, readable, problems


class Review:
    """What a review file says. It counts only if it is about this version of the code."""

    def __init__(self, feature, version):
        self.name = f".agentize/project/reviews/{feature}.md"
        self.met, self.tests, self.lint, self.verdict = set(), set(), False, None
        self.problem = None
        if not exists(f"reviews/{feature}.md"):
            self.problem = f"Review missing for {feature}."
            return
        try:
            values, lines = header(read(f"reviews/{feature}.md"))
            if need(values, "reviewed") != version:
                self.problem = f"Review out of date for {feature}: it is about another code version."
                return
            need(values, "commit")
            self.verdict = need(values, "verdict", ("approved", "changes-needed"))
        except Problem as problem:
            self.problem = f"Review unreadable for {feature}: {problem}."
            return
        unmet = set()
        for line in section(lines, "Criteria"):
            match = re.match(r"- ([A-Z]{3,6}-[0-9]+)(?: \(no test: .+?\))?: ([Mm]et(?:[.:]|\s*$)\s*)?(.*)", line)
            if match:
                (self.met if match[2] and not template_text(match[3]) else unmet).add(match[1])
        self.met -= unmet
        for line in section(lines, "Failures not caused by this change"):
            if line.startswith("- test: "):
                self.tests.add(one_line(line[len("- test: "):]))
            elif re.match(r"- lint: \S", line) and not template_text(line[len("- lint: "):]):
                self.lint = True


def judge():
    facts, changed = {}, []
    for line in read("facts").splitlines():
        key, _, value = line.partition("\t")
        if key == "spec":
            changed.append(value)
        else:
            facts[key] = value

    specs = []
    for name in changed:
        feature = posixpath.dirname(name.removeprefix(".agentize/project/specs/"))
        review = Review(feature, facts["version"])
        try:
            values, lines = header(read("specs/" + name.removeprefix(".agentize/project/specs/")))
            prefix = spec_prefix(values)
            specs.append((name, feature, review, prefix, criteria(prefix, lines)))
        except Problem as problem:
            result("fail", "spec", name, str(problem), "Correct the spec, then run .agentize/bin/index")
            specs.append((name, feature, review, None, []))

    outcomes, readable, problems = tests()
    test_status, lint_status = facts["test"], facts["lint"]
    excused_tests = set().union(*(spec[2].tests for spec in specs))
    excused_lint = any(spec[2].lint for spec in specs)

    # Is the spec met?
    claimed = set()
    for name, _, review, prefix, wanted in specs:
        for number, untestable in wanted:
            criterion = f"{prefix}-{number}"
            pattern = re.compile(rf"(^|[^a-z0-9]|test){prefix}[-_]{number}([^0-9]|$)", re.I)
            matching = {title: outcomes[title] for title in outcomes if pattern.search(title)}
            failed = [title for title in matching if matching[title][0] == "failed"]
            claimed.update(failed[:1])
            if failed:
                result("fail", criterion, failed[0], matching[failed[0]][1], "Fix the code, or the test if the test is wrong")
            elif untestable:
                if criterion in review.met:
                    result("pass", criterion, name, "the review says it is met")
                else:
                    result("unchecked", criterion, name, "no test can prove it, so the review has to", "")
            elif test_status == "69":
                result("unchecked", criterion, name, "tests can't run here, so the review has to judge it", "")
            elif any(outcome == "passed" for outcome, _ in matching.values()):
                result("pass", criterion, name, "")
            elif matching:
                result("fail", criterion, name, "every test with this number was skipped",
                       f"Make the test with {prefix}_{number} in its name run")
            else:
                result("fail", criterion, name, "no test has this number",
                       f"Add {prefix}_{number} to the name of the test that proves it")
    if not specs:
        result("fail", "spec", ".agentize/project/specs/", "this change has no added or edited spec",
               "Copy .agentize/templates/spec.md to .agentize/project/specs/<feature>/spec.md and fill it in, "
               "or add a criterion to an existing spec. Changing only its status doesn't count")

    # Do the repo's checks pass?
    if lint_status == "0":
        result("pass", "lint")
    elif lint_status == "none":
        result("pass", "lint", "", "no added or edited code files")
    elif lint_status == "69":
        result("unchecked", "lint", ".agentize/project/commands/lint.md", "lint is unavailable in this repo")
    elif lint_status == "78":
        result("fail", "lint", ".agentize/project/commands/lint", "lint isn't filled in", "Fill it in as its comments say")
    elif excused_lint:
        result("pass", "lint", "", "failed, but the review says this change didn't cause it")
    else:
        result("fail", "lint", "", f"lint found problems (exit code {lint_status})", f"Fix what it lists in {facts['log']}")

    if test_status == "69":
        result("unchecked", "test", ".agentize/project/commands/test.md", "test is unavailable in this repo")
    elif test_status == "78":
        result("fail", "test", ".agentize/project/commands/test", "test isn't filled in", "Fill it in as its comments say")
    else:
        fine = True
        for file, problem in problems:
            fine = False
            result("fail", "test", file, f"this result file can't be read: {problem}",
                   "Make .agentize/project/commands/test write valid JUnit XML")
        if not readable:
            fine = False
            result("fail", "test", ".agentize/project/commands/test", f"no readable result file (exit code {test_status})",
                   f"Make it write JUnit XML as its comments say. Its output is in {facts['log']}")
        failing = sorted(title for title in outcomes if outcomes[title][0] == "failed")
        for title in failing:
            if title in excused_tests:
                result("pass", f"test: {title}", "", "failed, but the review says this change didn't cause it")
            elif title in claimed:
                fine = False
            else:
                fine = False
                result("fail", f"test: {title}", "", outcomes[title][1], "Fix the code, or the test if the test is wrong")
        if readable and test_status != "0" and not failing:
            fine = False
            result("fail", "test", ".agentize/project/commands/test",
                   f"test failed with exit code {test_status} but no failing test was reported",
                   f"See its output in {facts['log']}")
        if fine and not failing:
            passed = sum(outcome == "passed" for outcome, _ in outcomes.values())
            skipped = sum(outcome == "skipped" for outcome, _ in outcomes.values())
            result("pass", "test", "", f"{passed} passed, {skipped} skipped")

    # Did the review approve it?
    for name, feature, review, prefix, wanted in specs:
        if review.problem:
            result("fail", "review", review.name, review.problem, "Start a review with the message verify prints")
        elif review.verdict != "approved":
            result("fail", "review", review.name, f"Review asked for changes for {feature}.",
                   f"Fix the problems listed in {review.name}, commit, and run verify again")
        else:
            missing = [f"{prefix}-{number}" for number, _ in wanted if f"{prefix}-{number}" not in review.met]
            if missing:
                result("fail", "review", review.name,
                       f"Review incomplete for {feature}: no line `- {missing[0]}: met. <evidence>`"
                       + (f", and none for {', '.join(missing[1:])}." if missing[1:] else "."),
                       "Start a review with the message verify prints")
            else:
                result("pass", "review", review.name, f"approved for {feature}")


# ---------------------------------------------------------------- the platform's entries in root files


def find_block(lines):
    """Returns the first and last line of the platform's block, or None if there is none."""
    # An example in a code block isn't the platform's.
    begins = [number - 1 for number, line in outside_code(lines) if is_marker(line, BEGIN)]
    ends = [number - 1 for number, line in outside_code(lines) if is_marker(line, END)]
    if not begins and not ends:
        return None
    if len(begins) != 1 or len(ends) != 1 or begins[0] > ends[0]:
        raise Problem("its platform:begin and platform:end markers don't form one pair")
    return begins[0], ends[0]


def is_marker(line, marker):
    return line.lstrip("\ufeff").strip() in (f"<!-- {marker} -->", f"# {marker}")


def plain_json(text, rewrite=False):
    """Reads a JSON object. With `rewrite`, only if writing it back can't lose anything."""

    def pairs(items):
        keys = [key for key, _ in items]
        if len(keys) != len(set(keys)):
            raise Problem("it repeats a key")
        return dict(items)

    def number(text):
        if rewrite and repr(float(text)) != text:
            raise Problem(f"rewriting it would change the number {text}")
        return float(text)

    def whole(text):
        if rewrite and str(int(text)) != text:
            raise Problem(f"rewriting it would change the number {text}")
        return int(text)

    def constant(text):
        raise Problem(f"{text} isn't plain JSON")

    try:
        value = json.loads(text, object_pairs_hook=pairs, parse_float=number, parse_int=whole, parse_constant=constant)
    except (ValueError, RecursionError):
        raise Problem("it isn't plain JSON, for example because it has comments") from None
    if not isinstance(value, dict):
        raise Problem("it isn't a JSON object")
    if rewrite:
        try:
            json.dumps(value, ensure_ascii=False).encode("utf-8")
        except UnicodeEncodeError:
            raise Problem("it isn't UTF-8 text, or contains half a character") from None
    return value


def same(a, b):
    """Equality that keeps true and 1 apart."""
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)


def holds(items, item):
    return any(same(other, item) for other in items)


def entries_of(value, path=()):
    """Yields every entry of an adapter: a list item, or a value that isn't a container."""
    if isinstance(value, dict):
        for key, inner in value.items():
            yield from entries_of(inner, path + (key,))
    elif isinstance(value, list):
        for item in value:
            yield path, True, item
    else:
        yield path, False, value


def has_entry(value, path, in_list, wanted):
    for key in path:
        if not isinstance(value, dict) or key not in value:
            return False
        value = value[key]
    if in_list:
        return holds(value, wanted) if isinstance(value, list) else same(value, wanted)
    return same(value, wanted)


def entries():
    """Checks that the platform's entries from the previous commit are still there."""
    fine = True

    def gone(name, what):
        nonlocal fine
        fine = False
        result("fail", "platform entries", name, what,
               "Put it back as it is in .agentize/adapters/" + name + ", or restore the file with git")

    for name in files_under("adapters"):
        if not exists("previous/" + name):
            continue
        adapter, before = read("adapters/" + name), read("previous/" + name)
        now = read("files/" + name) if exists("files/" + name) else None
        if name.endswith(".json"):
            try:
                old = plain_json(before)
            except Problem as problem:
                result("unchecked", "platform entries", name, f"can't check this file: {problem}")
                continue
            had = [entry for entry in entries_of(plain_json(adapter)) if has_entry(old, *entry)]
            if not had:
                continue
            if now is None:
                gone(name, "the file with the platform's entries was removed")
                continue
            try:
                new = plain_json(now)
            except Problem as problem:
                gone(name, f"the platform's entries can't be found any more: {problem}")
                continue
            for entry in had:
                if not has_entry(new, *entry):
                    gone(name, f"the platform's entry in {'.'.join(entry[0])} was changed or removed: "
                         + json.dumps(entry[2])[:200])
        else:
            block = "\n".join(lines_of(adapter)).strip("\n")
            if block in "\n".join(lines_of(before)) and (now is None or block not in "\n".join(lines_of(now))):
                gone(name, "the platform's block was changed or removed")
    if fine:
        result("pass", "platform entries")


# ---------------------------------------------------------------- merging for install


def without(target, old):
    """What is left of a value once the platform's previous entries are taken out, or None."""
    if isinstance(target, dict) and isinstance(old, dict):
        kept = {key: without(value, old[key]) if key in old else value for key, value in target.items()}
        return {key: value for key, value in kept.items() if value is not None or key not in old} or None
    if isinstance(target, list) and isinstance(old, list):
        return [item for item in target if not holds(old, item)] or None
    return None if same(target, old) else target


def merge_values(target, new, old, path=""):
    """Merges the adapter value `new` into `target`. `old` is the adapter's previous value."""
    if isinstance(new, dict) and isinstance(target, dict):
        merged = dict(target)
        old = old if isinstance(old, dict) else {}
        for key, value in new.items():
            merged[key] = merge_values(target[key], value, old.get(key), f"{path}.{key}") if key in target else value
        for key, value in old.items():
            if key not in new and key in target:
                left = without(target[key], value)
                if left is None:
                    del merged[key]
                else:
                    merged[key] = left
        return merged
    if isinstance(new, list) and isinstance(target, (list, str)):
        items = [target] if isinstance(target, str) else target
        previous = old if isinstance(old, list) else []
        stale = [item for item in previous if not holds(new, item)]
        if isinstance(target, list) and all(holds(target, item) for item in new) and not any(
                holds(stale, item) for item in target):
            return target
        kept = [item for item in items if not holds(previous, item)]
        return kept + [item for item in new if not holds(kept, item)]
    if same(target, new):
        return target
    if old is not None and same(target, old):
        return new
    raise Problem(f"it has another value for {path.lstrip('.')}")


def indentation(text):
    match = re.search(r"^([ \t]+)\S", text, re.M)
    if not match:
        return 2
    return "\t" if match[1][0] == "\t" else len(match[1])


def merge_json(name, target, new, old):
    values = plain_json(target, rewrite=True)
    merged = merge_values(values, plain_json(new), plain_json(old) if old else None)
    if same_order(values, merged):
        return target
    newline = "\r\n" if "\r\n" in target else "\n"
    text = json.dumps(merged, indent=indentation(target), ensure_ascii=False)
    return text.replace("\n", newline) + (newline if target.endswith("\n") else "")


def same_order(a, b):
    return json.dumps(a) == json.dumps(b)


def merge_block(name, target, new):
    """Replaces the platform's block, or returns None if there is none yet."""
    lines = target.split("\n")
    block = find_block(lines)
    if not block:
        return None
    first, last = lines[block[0]], lines[block[1]]
    # Only the block changes, and it keeps its own line endings.
    fresh = [line + ("\r" if first.endswith("\r") else "") for line in lines_of(new.rstrip("\n"))]
    if not last.endswith("\r"):
        fresh[-1] = fresh[-1].rstrip("\r")
    if first.startswith("\ufeff"):
        fresh[0] = "\ufeff" + fresh[0]
    return "\n".join(lines[:block[0]] + fresh + lines[block[1] + 1:])


def merge_text(name, target, new):
    merged = merge_block(name, target, new)
    if merged is not None:
        return merged
    newline = "\r\n" if "\r\n" in target else "\n"
    top = lines_of(new.rstrip("\n"))
    rest = target.removeprefix("\ufeff").lstrip("\r\n")
    if name == "AGENTS.md" and not re.search(r"^Onboarded: (yes|no)\s*$", target, re.M):
        top += ["", "Onboarded: no"]
    if rest:
        top += ["", ""]
    else:
        top += [""]
    return ("\ufeff" if target.startswith("\ufeff") else "") + newline.join(top) + rest


def merge_aider(name, target, new):
    merged = merge_block(name, target, new)
    if merged is not None:
        return merged
    # Lines at the end only work after plain `key: value` lines at the start of a line.
    settings = [line for line in lines_of(target) if line.strip() and not line.lstrip().startswith("#")]
    if settings[:1] == ["---"]:
        settings.pop(0)
    if settings and (settings[0][0] in " \t{[" or any(re.match(r"(---|\.\.\.)(\s|$)", line) for line in settings)):
        raise Problem("it isn't a plain list of settings")
    for key in re.findall(r"^([a-z-]+):", new, re.M):
        if re.search(rf"^[\"']?{key}[\"']?\s*:", target, re.M):
            raise Problem(f"it already sets {key}")
    newline = "\r\n" if "\r\n" in target else "\n"
    start = target if not target or target.endswith("\n") else target + newline
    return start + new.replace("\n", newline)


def drop(name, target, old):
    """Takes out the entries of a file that the platform no longer has."""
    if name.endswith(".json"):
        return merge_json(name, target, "{}", old)
    lines = target.split("\n")
    block = find_block(lines)
    return "\n".join(lines[:block[0]] + lines[block[1] + 1:]) if block else target


def merge():
    linked = exists("linked")
    merged_files = []
    left = set(read("by-hand").split("\n")) if exists("by-hand") else set()
    for name in sorted({*files_under("new"), *files_under("old")} - left):
        new = read("new/" + name) if exists("new/" + name) else None
        old = read("old/" + name) if exists("old/" + name) else None
        target = read("target/" + name) if exists("target/" + name) else None
        if name == "CLAUDE.md" and linked:
            result("pass", "unchanged", name, "it is the same file as AGENTS.md")
            continue
        if new is None and target is None:
            continue
        try:
            if target is not None and ("\0" in target or target.startswith(("\udcff\udcfe", "\udcfe\udcff"))):
                raise Problem("it isn't UTF-8 text")
            if name == "opencode.json" and target is None:
                for other in ("opencode.jsonc", ".opencode/opencode.json", ".opencode/opencode.jsonc"):
                    if exists("target/" + other):
                        raise Problem(f"this repo's OpenCode settings are in {other}")
            if new is None:
                merged = drop(name, target, old)
            elif name.endswith(".json"):
                merged = new if target is None else target
                if exists("older/" + name):
                    merged = merge_json(name, merged, new, read("older/" + name))
                merged = merge_json(name, merged, new, old)
            elif name == ".aider.conf.yml":
                merged = merge_aider(name, target or "", new)
            else:
                merged = merge_text(name, target or "", new)
        except Problem as problem:
            result("unchecked", "by hand", name, str(problem), f"Add the entries of .agentize/adapters/{name} yourself"
                   if new is not None else "Remove the platform's entries yourself. They mention .agentize/")
            continue
        if merged == target:
            result("pass", "unchanged", name)
            continue
        result("pass", "added" if target is None else "extended", name)
        merged_files.append((name, merged))
    # The results come first, then all files.
    for name, text in merged_files:
        generated(name, text)


# ----------------------------------------------------------------


COMMANDS = {"index": lambda: Index().run(), "scan": scan, "judge": judge, "entries": entries, "merge": merge}


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit("usage: tools.py " + "|".join(COMMANDS))
    sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="\n")
    unpack()
    unpack_blobs()
    COMMANDS[sys.argv[1]]()


if __name__ == "__main__":
    main()
