#!/usr/bin/env python3
"""Self-tests for lint_task_aliases.py (T20261212-136834)."""
import io
import json
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import lint_task_aliases as lta

REPO_ROOT = Path(__file__).resolve().parents[2]
NAMES = ["new-task", "migrate-task", "to-task", "todo", "top", "bottom", "stage", "claim"]


def names_in(text):
    return [f.name for f in lta.find_old_names(text)]


class MatchTest(unittest.TestCase):
    def test_each_old_name_is_found(self):
        for n in NAMES:
            with self.subTest(name=n):
                self.assertEqual(names_in(f"run /{n} now\n"), [n])

    def test_contexts_that_are_commands(self):
        for text in ("`/top T1`", "(/stage)", '"/todo list"', "/claim", "use /top.", "a /todo, b",
                     "x\n/bottom T2\n", "/stage\tT1", "- /new-task"):
            with self.subTest(text=text):
                self.assertEqual(len(names_in(text)), 1)

    def test_path_is_not_a_command(self):
        for text in ("/tmp/top", "a/stage/b", "dev/TODO/x.md", "../todo/SKILL.md", "./top/scripts",
                     "~/.bin/claim", "https://x.io/stage", "//todo", "/todo/SKILL.md",
                     "/top.sh", "/stage.md"):
            with self.subTest(text=text):
                self.assertEqual(names_in(text), [])

    def test_longer_words_are_not_matches(self):
        for text in ("/topic", "/claims", "/stage-2", "/todo-next.sh", "/bottoms", "/to-tasks"):
            with self.subTest(text=text):
                self.assertEqual(names_in(text), [])

    def test_new_forms_are_not_flagged(self):
        self.assertEqual(names_in("use /task queue T1 top, /task claim release T2, /task list --hub and /task new\n"), [])

    def test_line_numbers(self):
        fs = lta.find_old_names("ok\n\nuse /top here\n")
        self.assertEqual([f.line for f in fs], [3])

    def test_replacement_is_named(self):
        want = {"new-task": "/task new", "migrate-task": "/task send", "to-task": "/task new <link>",
                "todo": "/task list", "top": "/task queue <id> top", "bottom": "/task queue <id> bottom",
                "stage": "/task queue", "claim": "/task claim",
                "repo-conventions": "/repo conventions"}
        for k, v in want.items():
            self.assertEqual(lta.REPLACEMENTS[k], v)
        # two-tier rename (T20261220-277266): one line per family PR
        renamed = {"address-pr": "/pr address", "gcpr": "/pr land", "land": "/pr land",
                   "cleanup-branch": "/pr cleanup"}
        renamed.update({"labrun-rca": "/ci alert", "nightly-rca": "/ci nightly", "nightly-check": "/ci check"})
        renamed.update({"email-triage": "/mail triage", "inbox-clean": "/mail clean"})
        renamed.update({"slack": "/slack send", "slack-check-reply": "/slack replies"})
        renamed.update({"design-score": "/check design", "quality-probe": "/check probe", "secrets-check": "/check secrets", "proof-read": "/check docs", "verification-before-completion": "/check done"})
        renamed.update({"customer-support": "/support <verb>"})
        renamed.update({"verify-site": "/site verify"})
        renamed.update({"memory-to-skill": "/memory distill"})
        renamed.update({"translate-patent": "/translate patent"})
        renamed.update({"1password-env-setup": "/env setup"})
        renamed.update({"help-net": "/net help"})
        renamed.update({"biz-review": "/biz review"})
        renamed.update({"diagnosing-bugs": "/diagnose"})
        for k, v in renamed.items():
            self.assertEqual(lta.REPLACEMENTS[k], v)
        self.assertEqual(set(lta.REPLACEMENTS), set(want) | set(renamed))
        f = lta.find_old_names("/todo sweep")[0]
        self.assertIn("use /task", f.message())
        self.assertIn("/todo", f.message())

    def test_repo_conventions_alias_is_flagged_as_a_command_only(self):
        self.assertIn("/repo conventions", lta.find_old_names("run /repo-conventions check")[0].message())
        for text in ("<skills-root>/repo-conventions/scripts/lint.sh", "repo-conventions/templates/x.md",
                     "/repo-conventions-x", "see /repo conventions check", "the repo-conventions skill"):
            with self.subTest(text=text):
                self.assertEqual(names_in(text), [])

    def test_todo_and_claim_verbs_are_refined(self):
        self.assertIn("/task sweep", lta.find_old_names("/todo sweep")[0].message())
        self.assertIn("/task claim release", lta.find_old_names("/claim release T1")[0].message())
        self.assertIn("/task list --hub", lta.find_old_names("/todo hub")[0].message())

    def test_each_old_verb_word_is_found_and_the_new_form_named(self):
        want = {"stage": "/task queue", "top": "/task queue <id> top", "bottom": "/task queue <id> bottom",
                "track": "/task new <link>", "release": "/task claim release", "hub": "/task list --hub",
                "migrate": "/task send"}
        self.assertEqual(lta.VERBS, want)
        for old, new in want.items():
            for text in (f"run `/task {old} T1`", f"/task {old}", f"/ccxp-skills:task  {old} x"):
                with self.subTest(text=text):
                    found = lta.find_old_names(text)
                    self.assertEqual([f.name for f in found], [f"task {old}"])
                    self.assertIn("old /task verb", found[0].message())
                    self.assertIn(new, found[0].message())

    def test_words_that_only_look_like_an_old_verb_pass(self):
        for text in ("/task claim release T1", "/task hubs", "/task stage-2", "task stage (bare, as the registry writes it)",
                     "dev/task stage", "/task/top.sh", "the `/task` verbs `stage` and `top`", "/tasks top"):
            with self.subTest(text=text):
                self.assertEqual(names_in(text), [])


class ExemptionTest(unittest.TestCase):
    def setUp(self):
        self.ex = lta.Exemptions({
            "paths": [{"glob": "dev/JOURNAL/**", "why": "history"},
                      {"glob": "todo/SKILL.md", "why": "alias"},
                      {"glob": "a/*.md", "why": "star", "remove_by": "T1"}],
            "line_markers": [{"text": "/support -> /to-task", "why": "rename note"}],
        })

    def test_tree_glob(self):
        self.assertTrue(self.ex.path_exempt("dev/JOURNAL/2026-x.md"))
        self.assertFalse(self.ex.path_exempt("dev/JOURNAL"))
        self.assertFalse(self.ex.path_exempt("dev/JOURNALS/x.md"))

    def test_exact_and_star(self):
        self.assertTrue(self.ex.path_exempt("todo/SKILL.md"))
        self.assertFalse(self.ex.path_exempt("todo/scripts/x.sh"))
        self.assertTrue(self.ex.path_exempt("a/b.md"))

    def test_line_marker(self):
        text = "/to-task here\nrenamed from /support -> /to-task earlier\n/top x\n"
        found = lta.lint_text(text, self.ex)
        self.assertEqual([f.line for f in found], [1, 3])

    def test_entries_need_a_why(self):
        with self.assertRaises(ValueError):
            lta.Exemptions({"paths": [{"glob": "x"}], "line_markers": []})
        with self.assertRaises(ValueError):
            lta.Exemptions({"paths": [], "line_markers": [{"text": "x", "why": ""}]})

    def test_shipped_data_is_valid_and_not_stale(self):
        ex = lta.load_exemptions()
        tracked = subprocess.run(["git", "-C", str(REPO_ROOT), "ls-files"], capture_output=True,
                                 text=True, check=True).stdout.split("\n")
        tracked = [t for t in tracked if t]
        for entry in ex.paths:
            with self.subTest(glob=entry["glob"]):
                self.assertTrue(any(lta.glob_match(entry["glob"], t) for t in tracked),
                                "exemption matches no tracked file (remove it)")
        for entry in ex.line_markers:
            self.assertTrue(entry["why"])

    def test_sub_task_7_exemptions_are_gone(self):
        ex = lta.load_exemptions()
        self.assertEqual([e["glob"] for e in ex.paths if e.get("remove_by") == "T20261212-197892"], [])
        persona = [e for e in ex.paths if e["glob"] == "agent-pairing/assets/ccxp-agent.md"]
        self.assertEqual(persona, [], "the persona is scanned now: its call sites use the new names")


class CliTest(unittest.TestCase):
    def repo(self, files):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        root = Path(d.name)
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        for rel, text in files.items():
            p = root / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text, encoding="utf-8")
        subprocess.run(["git", "add", "-A"], cwd=root, check=True)
        return root

    def run_main(self, argv):
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = lta.main(argv)
        return rc, buf.getvalue()

    def test_clean_repo_passes(self):
        root = self.repo({"README.md": "use /task new\n"})
        rc, out = self.run_main(["--all", str(root)])
        self.assertEqual(rc, 0, out)

    def test_old_name_fails_with_replacement(self):
        root = self.repo({"docs/x.md": "run /new-task to file\n"})
        rc, out = self.run_main(["--all", str(root)])
        self.assertEqual(rc, 1)
        self.assertIn("docs/x.md:1", out)
        self.assertIn("use /task new", out)

    def test_exempt_path_passes(self):
        root = self.repo({"dev/JOURNAL/a.md": "/todo list\n"})
        rc, out = self.run_main(["--all", str(root)])
        self.assertEqual(rc, 0, out)

    def test_alias_skill_files_have_no_exemption_left(self):
        root = self.repo({"todo/SKILL.md": "/todo\n"})
        rc, out = self.run_main(["--all", str(root)])
        self.assertEqual(rc, 1, out)

    def test_changed_mode_scans_only_given_files(self):
        root = self.repo({"a.md": "/top\n", "b.md": "fine\n"})
        rc, _ = self.run_main(["--changed", "b.md", "--root", str(root)])
        self.assertEqual(rc, 0)
        rc, out = self.run_main(["--changed", "a.md", "--root", str(root)])
        self.assertEqual(rc, 1)

    def test_repository_is_green(self):
        rc, out = self.run_main(["--all", str(REPO_ROOT)])
        self.assertEqual(rc, 0, out)


class RouterNameTest(unittest.TestCase):
    """The ALLOWED_NEXT and `<verb>` mechanisms the two-tier rename uses (T20261220-850180)."""

    def setUp(self):
        self._r, self._a = dict(lta.REPLACEMENTS), dict(lta.ALLOWED_NEXT)
        lta.REPLACEMENTS.update({"customer-support": "/support <verb>", "slack": "/slack send"})
        lta.ALLOWED_NEXT["slack"] = {"send", "replies"}
        lta._OLD = lta.re.compile(
            r"(?<![\w/.\-~])/(" + "|".join(lta.REPLACEMENTS) + r")(?![\w/\-])(?!\.\w)")

    def tearDown(self):
        lta.REPLACEMENTS.clear(); lta.REPLACEMENTS.update(self._r)
        lta.ALLOWED_NEXT.clear(); lta.ALLOWED_NEXT.update(self._a)
        lta._OLD = lta.re.compile(
            r"(?<![\w/.\-~])/(" + "|".join(lta.REPLACEMENTS) + r")(?![\w/\-])(?!\.\w)")

    def test_verb_is_carried_into_the_replacement(self):
        f = lta.find_old_names("run /customer-support triage now")[0]
        self.assertEqual(f.replacement(), "/support triage")

    def test_router_name_with_a_verb_is_allowed_and_without_is_flagged(self):
        self.assertEqual(names_in("/slack send hello and /slack replies all"), [])
        self.assertEqual(names_in("/slack hello"), ["slack"])
        self.assertEqual(names_in("use /slack."), ["slack"])


class SlackRouterTest(unittest.TestCase):
    """The shipped ALLOWED_NEXT for the slack router (T20261220-162828)."""

    def test_verbs_are_allowed_also_in_table_cells(self):
        for text in ("/slack send hi", "/slack replies all", "`/slack send\\|replies`: x",
                     "the `/slack replies`'s live", "/slack send --channel dev x"):
            with self.subTest(text=text):
                self.assertEqual(names_in(text), [])

    def test_other_words_and_lookalikes_are_flagged(self):
        for text in ("/slack hello", "use /slack.", "/slack send_x", "/slack send.md", "/slack send2",
                     "/slack-check-reply all"):
            with self.subTest(text=text):
                self.assertEqual(len(names_in(text)), 1, text)


if __name__ == "__main__":
    unittest.main()
