import contextlib
import importlib.util
import io
import json
import os
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "tools", pathlib.Path(__file__).parent.parent / ".agentize/container/tools.py")
tools = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tools)

SPEC = "---\ndescription: Orders\nprefix: ABC\nstatus: active\n---\n## Criteria\n- ABC-1: One\n- ABC-2: Two\n"
REVIEW = ("---\nreviewed: v1\ncommit: c1\nverdict: approved\n---\n## Criteria\n- ABC-1: met. test\n- ABC-2: met. test\n\n"
          "## Failures not caused by this change\n")


class Case(unittest.TestCase):
    def run_tool(self, command, files):
        """Runs a subcommand on {name: text}. Returns its checks and the files it generated."""
        with tempfile.TemporaryDirectory() as folder:
            tools.IN = folder
            for name, text in files.items():
                path = os.path.join(folder, name)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "wb") as file:
                    file.write(text if isinstance(text, bytes) else text.encode("utf-8", "surrogateescape"))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                tools.COMMANDS[command]()
        checks, made, lines = [], {}, iter(out.getvalue().split("\n"))
        for line in lines:
            if line.startswith("FILE\t"):
                _, name, count = line.split("\t")
                made[name] = "".join(next(lines) + "\n" for _ in range(int(count)))
            elif line:
                checks.append(line.split("\t"))
        self.assertTrue(all(len(check) == 5 for check in checks))
        return checks, made

    def failures(self, checks):
        return [check for check in checks if check[0] == "fail"]


class Judge(Case):
    def judge(self, xml=None, review=REVIEW, spec=SPEC, test="0", lint="0", more=None):
        files = {"specs/orders/spec.md": spec,
                 "facts": f"version\tv1\nlog\tthe log\nlint\t{lint}\ntest\t{test}\nspec\t.agentize/project/specs/orders/spec.md\n"}
        if xml is not None:
            files["test/a.xml"] = xml
        if review is not None:
            files["reviews/orders.md"] = review
        files.update(more or {})
        return self.run_tool("judge", files)[0]

    @staticmethod
    def xml(*cases):
        return "<testsuites><testsuite>" + "".join(cases) + "</testsuite></testsuites>"

    @staticmethod
    def case(name, inside="", extra=""):
        return f'<testcase classname="t" name="{name}" {extra}>{inside}</testcase>'

    def status(self, checks, name):
        return next(check[0] for check in checks if check[1] == name)

    def test_done(self):
        checks = self.judge(self.xml(self.case("ABC_1 x"), self.case("test_abc_2_y")))
        self.assertEqual([], self.failures(checks))

    def test_names(self):
        for name, hit in {"test_abc_1_rejects": 1, "ABC_1_rejects": 1, "TestABC_1_Rejects": 1, "ABC-1 rejects": 1,
                          "ABC-12 rejects": 0, "XABC-1 rejects": 0, "ABC 1": 0, "fooAbc_1": 0, "ABC_1": 1}.items():
            checks = self.judge(self.xml(self.case(name), self.case("ABC-2")))
            self.assertEqual("pass" if hit else "fail", self.status(checks, "ABC-1"), name)

    def test_outcomes(self):
        fail = '<failure message="expected 409, got 200"/>'
        for cases, status, message in (
            ([self.case("ABC-1", fail)], "fail", "expected 409, got 200"),
            ([self.case("ABC-1", "<error>\n\n  boom\n</error>")], "fail", "boom"),
            ([self.case("ABC-1", "<skipped/>")], "fail", "every test with this number was skipped"),
            ([self.case("ABC-1", extra='status="notrun"')], "fail", "every test with this number was skipped"),
            ([self.case("ABC-1 a", "<skipped/>"), self.case("ABC-1 b")], "pass", ""),
            ([self.case("ABC-1 a", fail), self.case("ABC-1 b")], "fail", "expected 409, got 200"),
            ([self.case("ABC-1"), self.case("ABC-1", fail)], "fail", "expected 409, got 200"),
            ([self.case("ABC-1", "<flakyFailure message='x'/>")], "pass", ""),
            ([], "fail", "no test has this number"),
        ):
            checks = self.judge(self.xml(self.case("ABC-2"), *cases))
            found = next(check for check in checks if check[1] == "ABC-1")
            self.assertEqual((status, message), (found[0], found[3]), cases)

    def test_every_failure_is_listed(self):
        checks = self.judge(self.xml(self.case("ABC-1 a", "<failure/>"), self.case("ABC-1 b", "<failure/>"),
                                     self.case("ABC-2"), self.case("other", "<failure/>")), test="1")
        self.assertEqual(["ABC-1", "test: t ABC-1 b", "test: t other"], sorted(c[1] for c in self.failures(checks)))

    def test_excuses(self):
        xml = self.xml(self.case("ABC-1"), self.case("ABC-2"), self.case("old &amp; slow", "<failure/>"))
        self.assertEqual(["test: t old & slow"], [c[1] for c in self.failures(self.judge(xml, test="1"))])
        excused = REVIEW + "- test: t old & slow\n- lint: old findings\n"
        self.assertEqual([], self.failures(self.judge(xml, excused, test="1", lint="1")))
        stale = excused.replace("reviewed: v1", "reviewed: v0")
        self.assertEqual({"test: t old & slow", "lint", "review"},
                         {c[1] for c in self.failures(self.judge(xml, stale, test="1", lint="1"))})
        # What is left of the template doesn't count.
        self.assertIn(["fail", "lint"], [c[:2] for c in self.judge(xml, REVIEW + "- lint: <reason>\n", lint="1", test="1")])
        blank = self.judge(xml, REVIEW.replace("ABC-1: met. test", "ABC-1: met. <evidence: the test and what it asserts>"), test="1")
        self.assertTrue(any("no line `- ABC-1: met. <evidence>`" in check[3] for check in blank))
        # Only the word "met" itself counts.
        for line, fine in (("met", True), ("Met. x", True), ("met: x", True), ("met? no", False), ("met only for some", False), ("metal", False)):
            found = self.judge(xml, excused.replace("ABC-1: met. test", f"ABC-1: {line}"), test="1", lint="1")
            self.assertEqual(fine, self.failures(found) == [], line)
        found = self.judge(xml, excused.replace("- ABC-1: met", "- ABC-1 (no test: hard): met"), test="1", lint="1")
        self.assertEqual([], self.failures(found))
        # An excused failure doesn't prove a criterion.
        xml = self.xml(self.case("ABC-1", "<failure/>"), self.case("ABC-2"))
        self.assertEqual(["ABC-1"], [c[1] for c in self.failures(self.judge(xml, REVIEW + "- test: t ABC-1\n", test="1"))])

    def test_result_files(self):
        good = self.xml(self.case("ABC-1"), self.case("ABC-2"))
        self.assertIn("no readable result file", self.failures(self.judge(None))[-1][3])
        for bad in ("<testsuites>", "", '<?xml version="1.0" encoding="shift_jis"?><testsuites/>',
                    '<?xml version="1.0" encoding="foo"?><testsuites/>'):
            checks = self.judge(good, more={"test/bad.xml": bad})
            self.assertEqual(["bad.xml"], [c[2] for c in self.failures(checks)], bad)
        self.assertEqual([], self.failures(self.judge(good, more={"test/coverage.xml": "<coverage/>"})))
        spaced = f'<x:testsuite xmlns:x="urn:x">{good}</x:testsuite>'.replace("<testcase", "<x:testcase").replace("</testcase", "</x:testcase")
        self.assertEqual([], self.failures(self.judge(spaced)))
        self.assertIn("no failing test was reported", self.failures(self.judge(good, test="3"))[0][3])

    def test_commands(self):
        good = self.xml(self.case("ABC-1"), self.case("ABC-2"))
        self.assertIn("isn't filled in", self.failures(self.judge(good, lint="78"))[0][3])
        self.assertTrue(any("isn't filled in" in c[3] for c in self.failures(self.judge(None, test="78"))))
        checks = self.judge(None, test="69", lint="69")
        self.assertEqual([], self.failures(checks))
        self.assertEqual("unchecked", self.status(checks, "ABC-1"))
        self.assertEqual(["review"], [c[1] for c in self.failures(self.judge(None, None, test="69"))])

    def test_untestable(self):
        spec = SPEC.replace("- ABC-2: Two", "- ABC-2 (no test: needs a (real) network): Two")
        xml = self.xml(self.case("ABC-1"))
        self.assertEqual([], self.failures(self.judge(xml, spec=spec)))
        checks = self.judge(xml, None, spec)
        self.assertEqual("unchecked", self.status(checks, "ABC-2"))
        self.assertEqual(["review"], [c[1] for c in self.failures(checks)])

    def test_reviews(self):
        xml = self.xml(self.case("ABC-1"), self.case("ABC-2"))
        for review, message in (
            (None, "Review missing for orders."),
            (REVIEW.replace("v1", "v0"), "Review out of date for orders"),
            (REVIEW.replace("approved", "changes-needed"), "Review asked for changes for orders."),
            (REVIEW.replace("ABC-2: met", "ABC-2: not met"), "no line `- ABC-2: met. <evidence>`"),
            (REVIEW.replace("- ABC-2: met", "- ABC-2: met\n- ABC-2: not met"), "no line `- ABC-2: met. <evidence>`"),
            (REVIEW.replace("commit: c1\n", ""), "Review unreadable for orders: the header has no `commit`"),
            ("approved", "Review unreadable for orders"),
        ):
            failed = self.failures(self.judge(xml, review))
            self.assertEqual(["review"], [c[1] for c in failed])
            self.assertIn(message, failed[0][3])
        self.assertEqual([], self.failures(self.judge(xml, REVIEW.replace("\n", "\r\n"))))

    def test_no_spec(self):
        checks, _ = self.run_tool("judge", {"facts": "version\tv1\nlog\tl\nlint\tnone\ntest\t0\n", "test/a.xml": self.xml()})
        self.assertEqual(["spec"], [c[1] for c in self.failures(checks)])


class Index(Case):
    def index(self, files, tracked=(), entries=30):
        given = {"files/" + name: text for name, text in files.items()}
        given["tracked"] = "\n".join([*files, *tracked]) + "\n"
        given["limits"] = f"index-entries\t{entries}\nagents-lines\t20\n"
        return self.run_tool("index", given)

    def only(self, files, part, where=None, **more):
        checks, _ = self.index(files, **more)
        failed = self.failures(checks)
        self.assertEqual(1, len(failed), failed)
        self.assertIn(part, failed[0][3])
        if where:
            self.assertEqual(where, failed[0][2])

    NOTE = "---\ndescription: How: \"quoted\"\n---\n"

    def test_format(self):
        checks, made = self.index({
            ".agentize/project/areas/billing.md": self.NOTE, ".agentize/project/areas/B.md": self.NOTE,
            ".agentize/project/areas/payments/ABOUT.md": self.NOTE, ".agentize/project/areas/payments/x.md": self.NOTE,
            ".agentize/project/areas/done/ABOUT.md": self.NOTE,
            ".agentize/project/specs/orders/spec.md": SPEC, ".agentize/project/specs/orders/plan.md": "x",
            ".agentize/project/specs/old/spec.md": SPEC.replace("ABC", "OLD").replace("active", "finished"),
            ".agentize/project/decisions/a.md": "---\ndescription: A\nstatus: replaced\nreplaced-by: b.md\n---\n",
            ".agentize/project/decisions/b.md": "---\ndescription: B\nstatus: active\n---\n"})
        self.assertEqual([], self.failures(checks))
        top = "<!-- Generated by .agentize/bin/index. Don't edit. -->\n```\n"
        self.assertEqual(top + 'B.md         How: "quoted"\nbilling.md   How: "quoted"\npayments/    How: "quoted"\n```\n',
                         made[".agentize/project/areas/INDEX.md"])
        self.assertEqual(top + "orders/spec.md   Orders\n```\n", made[".agentize/project/specs/INDEX.md"])
        self.assertEqual(top + "b.md   B\n```\n", made[".agentize/project/decisions/INDEX.md"])
        self.assertEqual(top + "(none yet)\n```\n", made[".agentize/project/areas/done/INDEX.md"])

    def test_headers(self):
        path = ".agentize/project/areas/a.md"
        self.only({path: "text"}, "header is missing", path)
        self.only({path: ""}, "header is missing", path)
        self.only({path: "---\ndescription: x\n"}, "no closing", path)
        self.only({path: "---\ndescription:\n---\n"}, "no `description`", path)
        self.only({path: "---\ndescription:x\n---\n"}, "line 2", path)
        self.only({path: "---\ndescription: x\ncovers: src, lib\n---\n"}, "lib", path, tracked=["src/a.js"])
        self.assertEqual([], self.failures(self.index({path: "\ufeff---\r\ndescription: x\r\ncovers: ., src/\r\n---\r\n"}, ["src/a.js"])[0]))
        path = ".agentize/project/decisions/a.md"
        self.only({path: self.NOTE}, "no `status`", path)
        self.only({path: "---\ndescription: x\nstatus: old\n---\n"}, "active or replaced", path)
        self.only({path: "---\ndescription: x\nstatus: replaced\n---\n"}, "no `replaced-by`", path)
        self.only({path: "---\ndescription: x\nstatus: replaced\nreplaced-by: no.md\n---\n"}, "doesn't exist", path)

    def test_specs(self):
        path = ".agentize/project/specs/a/spec.md"
        for old, new, part in (
            ("ABC\n", "AB\n", "3 to 6"), ("ABC\n", "abc\n", "3 to 6"), ("ABC", "HTTP", "too common"),
            ("active", "open", "active or finished"), ("- ABC-2: Two", "- ABC-1: Two", "used twice"),
            ("- ABC-2: Two", "- Two", "isn't written as"), ("- ABC-2: Two", "* ABC-2: Two", "isn't written as"),
            ("- ABC-2: Two", "- XYZ-2: Two", "isn't written as"), ("## Criteria", "## Other", "no criteria"),
        ):
            self.only({path: SPEC.replace(old, new)}, part, path)
        fine = SPEC.replace("- ABC-2", "  - ABC-1 also covers y\n```sh\n# comment\n- not one\n```\n- ABC-2")
        self.assertEqual([], self.failures(self.index({path: fine})[0]))
        self.only({path: fine.replace("- ABC-2: Two", "- wrong")}, "isn't written as", path)
        finished = SPEC.replace("active", "finished")
        self.only({path: SPEC, ".agentize/project/specs/b/spec.md": finished}, "already used by .agentize/project/specs/a/spec.md", ".agentize/project/specs/b/spec.md")
        self.only({".agentize/project/specs/spec.md": SPEC}, "folder of its own")
        self.only({path: SPEC, ".agentize/project/specs/a/b/spec.md": SPEC}, "inside another")
        self.only({".agentize/project/specs/a/plan.md": "x"}, "neither spec.md nor ABOUT.md")

    def test_groups_and_limits(self):
        many = {f".agentize/project/areas/{n}.md": self.NOTE for n in range(4)}
        self.only(many, "4 entries", ".agentize/project/areas", entries=3)
        self.only({".agentize/project/areas/x/a.md": self.NOTE}, "no ABOUT.md", ".agentize/project/areas/x")
        self.only({".agentize/project/areas/x/INDEX.md": "x"}, "nothing is left", ".agentize/project/areas/x/INDEX.md")
        block = "<!-- platform:begin -->\n" + "x\n" * 19 + "<!-- platform:end -->\n"
        self.only({"AGENTS.md": block + "y\n" * 50}, "21 lines", "AGENTS.md")
        self.only({"AGENTS.md": "<!-- platform:begin -->\n"}, "don't form one pair", "AGENTS.md")
        self.assertEqual([], self.failures(self.index({"AGENTS.md": "y\n" * 500})[0]))

    def test_links(self):
        path = ".agentize/project/overview.md"
        good = ("[a](../../src/a.js) [b](<../../src/with space.js>) [c](../../src/with%20space.js#L1) [d](https://x.y/z) [e](#top) "
                "[f](mailto:a@b.c) [g](/x) [h](../../src/) [i](../../src/a(1).js 'title') `[j](no)` ``[k](`no)``\n"
                "[l]: ../../src/a.js \"title\"\n[^1]: See the vendor docs.\n[^2]: word\n"
                "```\n[m](no)\n```\n~~~sh\n[n](no)\n```\n[o](no)\n~~~\n"
                "- ```sh\n  handlers[i](event)\n  ```\n1. x\n\n    ```js\n    handlers[i](event)\n    ```\n")
        tracked = ["src/a.js", "src/with space.js", "src/a(1).js"]
        self.assertEqual([], self.failures(self.index({path: good}, tracked)[0]))
        for bad in ("[a](no.md)", "[a](<no way.md>)", "![a](no.png)", "[a]: no.md", "[a](../../../../x)", "[a](no.md 't')"):
            self.only({path: good + bad + "\n"}, "points to nothing", f"{path}:{good.count(chr(10)) + 1}", tracked=tracked)


class Entries(Case):
    ADAPTER = json.dumps({"context": {"files": ["AGENTS.md"]}, "hooks": {"Stop": [{"command": "guard"}]}, "version": 1})
    BLOCK = "<!-- platform:begin -->\ntext\n<!-- platform:end -->\n"

    def entries(self, before, now, name="a.json", adapter=None):
        files = {"adapters/" + name: adapter or self.ADAPTER}
        if before is not None:
            files["previous/" + name] = before
        if now is not None:
            files["files/" + name] = now
        return self.run_tool("entries", files)[0]

    def test_json(self):
        same = self.ADAPTER
        more = json.dumps({"hooks": {"Stop": [{"command": "mine"}, {"command": "guard"}], "Start": []}, "version": 1,
                           "context": {"files": ["X", "AGENTS.md"]}})
        self.assertEqual([], self.failures(self.entries(same, more.replace('"version": 1', '"t": 1.50, "u": 1e3, "version": 1'))))
        self.assertEqual([], self.failures(self.entries(None, None)))
        self.assertEqual([], self.failures(self.entries('{"mine": 1}', '{"mine": 2}')))
        for now in (None, "{}", more.replace("guard", "true"), more.replace('"version": 1', '"version": true'), same + "// x"):
            self.assertTrue(self.failures(self.entries(same, now)), now)
        # An entry that was never added doesn't count.
        self.assertEqual([], self.failures(self.entries('{"version": 1}', '{"version": 1, "x": 2}')))
        self.assertTrue(self.failures(self.entries(same.replace('"version"', '"t": 1.50, "version"'), "{}")))
        self.assertEqual("unchecked", self.entries("{} // x", "{}")[0][0])

    def test_block(self):
        whole = "mine\n" + self.BLOCK + "\nOnboarded: no\n"
        self.assertEqual([], self.failures(self.entries(whole, whole.replace("no", "yes").replace("mine", "ours"), "AGENTS.md", self.BLOCK)))
        self.assertTrue(self.failures(self.entries(whole, whole.replace("text", "other"), "AGENTS.md", self.BLOCK)))
        self.assertTrue(self.failures(self.entries(whole, None, "AGENTS.md", self.BLOCK)))


class Merge(Case):
    def merge(self, name, target, new, old=None, more=None):
        files = {"new/" + name: new, **(more or {})}
        if target is not None:
            files["target/" + name] = target
        if old is not None:
            files["old/" + name] = old
        checks, made = self.run_tool("merge", files)
        return checks[0][1], made.get(name)

    def merged(self, name, target, new, old=None):
        """Merges, and shows that a second run changes nothing."""
        what, text = self.merge(name, target, new, old)
        self.assertIn(what, ("added", "extended"))
        self.assertEqual(("unchanged", None), self.merge(name, text, new, new))
        return text

    def test_json(self):
        new = '{\n  "context": { "fileName": ["AGENTS.md", "GEMINI.md"] },\n  "hooks": { "Stop": [{ "c": "guard" }] }\n}\n'
        self.assertEqual(new, self.merged("a.json", None, new))
        text = self.merged("a.json", '{\n\t"z": 1,\n\t"hooks": {"Stop": [{"c": "mine"}], "A": []},\n\t"context": {"fileName": "é.md"}\n}', new)
        self.assertTrue(text.startswith('{\n\t"z": 1,\n\t"hooks"'))
        self.assertEqual({"z": 1, "hooks": {"Stop": [{"c": "mine"}, {"c": "guard"}], "A": []},
                          "context": {"fileName": ["é.md", "AGENTS.md", "GEMINI.md"]}}, json.loads(text))
        self.merged("a.json", '{"context": {"fileName": "GEMINI.md"}}', new)

    def test_json_update(self):
        old = '{"v": 1, "keep": 1, "gone": 1, "hooks": {"Stop": [{"c": "old"}, {"c": "same"}], "Old": [{"c": "old"}]}}'
        new = '{"v": 2, "keep": 1, "hooks": {"Stop": [{"c": "same"}, {"c": "new"}]}}'
        target = '{"v": 1, "keep": 1, "gone": 1, "mine": 3, "hooks": {"Stop": [{"c": "old"}, {"c": "mine"}, {"c": "same"}], "Old": [{"c": "old"}]}}'
        self.assertEqual({"v": 2, "keep": 1, "mine": 3, "hooks": {"Stop": [{"c": "mine"}, {"c": "same"}, {"c": "new"}]}},
                         json.loads(self.merged("a.json", target, new, old)))
        kept = target.replace('"Old": [', '"Old": [{"c": "mine"}, ').replace('"gone": 1', '"gone": 2')
        result = json.loads(self.merged("a.json", kept, new, old))
        self.assertEqual(([{"c": "mine"}], 2), (result["hooks"]["Old"], result["gone"]))

    def test_json_by_hand(self):
        for target in ('{"v": 3}', '{"v": 1} // x', '{"a": 1, "a": 1}', "[]", "", '{"n": 1.50}', '{"n": NaN}', '{"a": "\\ud83d"}', '{"v": true}',
                       '{"a": "\\udcc3\\udca9"}', '{"n": -0}', '{"a": ' + "[" * 200000 + "]" * 200000 + "}", '{"a": "\udce9"}', "\udcff\udcfe{\0}\0"):
            self.assertEqual(("by hand", None), self.merge("a.json", target, '{"v": 1, "w": 1}'), target)
        for other in ("opencode.jsonc", ".opencode/opencode.json", ".opencode/opencode.jsonc"):
            self.assertEqual(("by hand", None), self.merge("opencode.json", None, "{}", more={"target/" + other: "{}"}))

    def test_json_style(self):
        text = self.merged("a.json", '{\r\n  "a": "é"\r\n}\r\n', '{"v": 1}')
        self.assertEqual('{\r\n  "a": "é",\r\n  "v": 1\r\n}\r\n', text)

    def test_json_dropped(self):
        # The new entries are there already, and so is an old one.
        text = self.merge("a.json", '{"S": [{"c": "new"}, {"c": "old"}]}', '{"S": [{"c": "new"}]}', '{"S": [{"c": "old"}]}')[1]
        self.assertEqual({"S": [{"c": "new"}]}, json.loads(text))
        # The platform has no such file any more.
        files = {"old/a.json": '{"S": [{"c": "old"}]}', "target/a.json": '{"mine": 1, "S": [{"c": "old"}]}',
                 "old/b.yml": self.BLOCK, "target/b.yml": "a\n" + self.BLOCK + "b\n", "old/c.json": "{}"}
        checks, made = self.run_tool("merge", files)
        self.assertEqual({"mine": 1}, json.loads(made["a.json"]))
        self.assertEqual("a\nb\n", made["b.yml"])
        self.assertEqual(2, len(checks))
        # An update in between was left to the person.
        files = {"new/a.json": '{"S": [3]}', "old/a.json": '{"S": [2]}', "older/a.json": '{"S": [1]}', "target/a.json": '{"S": [0, 1, 2]}'}
        self.assertEqual({"S": [0, 3]}, json.loads(self.run_tool("merge", files)[1]["a.json"]))
        files["by-hand"] = "a.json\n"
        self.assertEqual(([], {}), self.run_tool("merge", files))

    BLOCK = "<!-- platform:begin -->\nnew\n<!-- platform:end -->\n"

    def test_agents(self):
        self.assertEqual(self.BLOCK + "\nOnboarded: no\n", self.merged("AGENTS.md", None, self.BLOCK))
        self.assertEqual(self.BLOCK + "\nOnboarded: no\n\n# Mine\ntext\n", self.merged("AGENTS.md", "# Mine\ntext\n", self.BLOCK))
        self.assertEqual(self.BLOCK + "\n# Mine\n", self.merged("CLAUDE.md", "# Mine\n", self.BLOCK))
        older = "top\n" + self.BLOCK.replace("new", "old\nolder") + "\nOnboarded: yes\nrest"
        self.assertEqual("top\n" + self.BLOCK + "\nOnboarded: yes\nrest\n", self.merged("AGENTS.md", older, self.BLOCK))
        for bad in ("<!-- platform:begin -->\n", "<!-- platform:end -->\n<!-- platform:begin -->\n", self.BLOCK * 2):
            self.assertEqual(("by hand", None), self.merge("AGENTS.md", bad, self.BLOCK))
        for other in ("\udcff\udcfe#\0", "ab\0cd"):
            self.assertEqual(("by hand", None), self.merge("AGENTS.md", other, self.BLOCK))
        fenced = "# How\n```\n" + self.BLOCK + "```\n"
        self.assertEqual(self.BLOCK + "\nOnboarded: no\n\n" + fenced, self.merged("AGENTS.md", fenced, self.BLOCK))
        done = "Onboarded: yes\n"
        self.assertEqual(self.BLOCK + "\n" + done, self.merged("AGENTS.md", done, self.BLOCK))
        self.assertEqual(("unchanged", None), self.merge("CLAUDE.md", "x", self.BLOCK, more={"linked": "1"}))

    def test_line_endings(self):
        mixed = "one\r\ntwo\nthree\n"
        text = self.merged("AGENTS.md", mixed, self.BLOCK)
        self.assertTrue(text.endswith("\r\n\r\n" + mixed), repr(text))
        text = self.merged("AGENTS.md", "\ufeff# Mine\r\n", self.BLOCK)
        self.assertTrue(text.startswith("\ufeff<!-- platform:begin -->\r\n") and text.count("\ufeff") == 1)

    def test_aider(self):
        new = "# platform:begin\nread: [AGENTS.md]\ngit-commit-verify: true\n# platform:end\n"
        self.assertEqual("model: x\n" + new, self.merged(".aider.conf.yml", "model: x", new))
        self.assertEqual("a: 1\n" + new + "b: 2\n", self.merged(".aider.conf.yml", "a: 1\n" + new.replace("true", "false") + "b: 2\n", new))
        self.merged(".aider.conf.yml", "a: 1\r\nb: 2\n", new)
        self.merged(".aider.conf.yml", "#read: x\n", new)
        self.merged(".aider.conf.yml", "# x\n---\nmodel: x\nlist:\n  - a\n", new)
        for bad in ("{model: x}\n", "  model: x\n", "model: x\n...\n", "a: 1\n--- \nb: 1\n", "read: x\n", '"read": x\n', "git-commit-verify : false\n"):
            self.assertEqual(("by hand", None), self.merge(".aider.conf.yml", bad, new))


if __name__ == "__main__":
    unittest.main()
