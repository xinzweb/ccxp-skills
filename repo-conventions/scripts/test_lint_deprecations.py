#!/usr/bin/env python3
"""Self-tests for lint_deprecations.py (T20261215-208108)."""
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import lint_deprecations as ld

HEADER = ("| id | what | kind | use instead | since | remove in | removal task | gate |\n"
          "|---|---|---|---|---|---|---|---|\n")


def row(id="old-name", what="`old-name`", kind="name", use="`/new`", since="7.1.0",
        remove="8.0.0", task="T20260101-000001", gate=""):
    return f"| {id} | {what} | {kind} | {use} | {since} | {remove} | {task} | {gate} |\n"


class Repo:
    """A throwaway repo root: registry text, task files, alias skills, plugin version."""

    def __init__(self, rows="", plugin="7.5.0", tasks=("T20260101-000001",), parked=(), aliases=(),
                 skill_dirs=("old-name",), registry=True):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "dev" / "TODO").mkdir(parents=True)
        (self.root / "dev" / "PARKING").mkdir()
        if registry:
            (self.root / "dev" / "DEPRECATIONS.md").write_text("# Deprecations\n\n" + HEADER + rows)
        if plugin:
            (self.root / ".claude-plugin").mkdir()
            (self.root / ".claude-plugin" / "plugin.json").write_text(json.dumps({"version": plugin}))
        for t in tasks:
            (self.root / "dev" / "TODO" / f"{t}-x.md").write_text("---\nstatus: Open\n---\n")
        for t in parked:
            (self.root / "dev" / "PARKING" / f"{t}-x.md").write_text("---\nstatus: Open\n---\n")
        for d in skill_dirs:
            (self.root / d).mkdir()
            (self.root / d / "SKILL.md").write_text(f'---\nname: {d}\ndescription: "Use when X"\n---\n')
        for a in aliases:
            (self.root / a).mkdir(exist_ok=True)
            (self.root / a / "SKILL.md").write_text(
                f'---\nname: {a}\ndescription: "Use when the user types /{a}: deprecated alias for /task x, use /task x instead"\n---\n')

    def lint(self, tags=None):
        return ld.lint_root(self.root, tags=tags)

    def close(self):
        self.tmp.cleanup()


def msgs(findings):
    return [f for f in findings]


class ParseTest(unittest.TestCase):
    def test_parses_rows_by_column(self):
        rows, errs = ld.parse_registry("intro\n\n" + HEADER + row() + "\ntrailing text\n")
        self.assertEqual(errs, [])
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["id"], "old-name")
        self.assertEqual(rows[0]["remove in"], "8.0.0")

    def test_no_table_is_an_error(self):
        rows, errs = ld.parse_registry("# Deprecations\n\nnothing here\n")
        self.assertEqual(rows, [])
        self.assertTrue(any("table" in e for e in errs))

    def test_wrong_header_is_an_error(self):
        _, errs = ld.parse_registry("| id | what |\n|---|---|\n| a | b |\n")
        self.assertTrue(any("columns" in e for e in errs), errs)

    def test_short_row_is_an_error(self):
        _, errs = ld.parse_registry(HEADER + "| only | three | cells |\n")
        self.assertTrue(any("8 cells" in e for e in errs), errs)


class RowChecksTest(unittest.TestCase):
    def check(self, **kw):
        r = Repo(rows=row(**kw.pop("row_kw", {})), **kw)
        self.addCleanup(r.close)
        return r.lint()

    def test_good_registry_passes(self):
        self.assertEqual(self.check(), [])

    def test_duplicate_id(self):
        r = Repo(rows=row() + row())
        self.addCleanup(r.close)
        self.assertTrue(any("duplicate id" in f for f in r.lint()))

    def test_bad_id(self):
        self.assertTrue(any("id" in f for f in self.check(row_kw={"id": "Old Name"})))

    def test_bad_kind(self):
        self.assertTrue(any("kind" in f for f in self.check(row_kw={"kind": "thing"})))

    def test_since_next_passes(self):
        self.assertEqual(self.check(row_kw={"since": "next"}), [])

    def test_since_above_plugin_version_fails(self):
        self.assertTrue(any("since" in f for f in self.check(row_kw={"since": "7.9.0"})))

    def test_since_not_a_version_fails(self):
        self.assertTrue(any("since" in f for f in self.check(row_kw={"since": "soon"})))

    def test_remove_in_next_major_passes(self):
        self.assertEqual(self.check(row_kw={"remove": "next MAJOR"}), [])

    def test_remove_in_must_be_a_major(self):
        self.assertTrue(any("remove in" in f for f in self.check(row_kw={"remove": "8.1.0"})))
        self.assertTrue(any("remove in" in f for f in self.check(row_kw={"remove": "later"})))

    def test_removal_task_must_exist(self):
        self.assertTrue(any("removal task" in f for f in self.check(row_kw={"task": "T20260101-999999"})))

    def test_parked_removal_task_passes(self):
        self.assertEqual(self.check(tasks=(), parked=("T20260101-000001",)), [])

    def test_removal_task_must_look_like_an_id(self):
        self.assertTrue(any("removal task" in f for f in self.check(row_kw={"task": "someday"})))

    def test_missing_plugin_json_skips_version_checks(self):
        self.assertEqual(self.check(plugin=None, row_kw={"since": "9.9.9"}), [])


class TooEarlyTest(unittest.TestCase):
    def check(self, tags, since="7.1.0", remove="8.0.0", plugin="8.0.0"):
        r = Repo(rows=row(since=since, remove=remove), plugin=plugin)
        self.addCleanup(r.close)
        return r.lint(tags=tags)

    def test_a_tag_between_passes(self):
        self.assertEqual(self.check(["7.1.0", "7.2.0", "8.0.0"]), [])

    def test_no_tag_between_is_too_early(self):
        self.assertTrue(any("too early" in f for f in self.check(["7.1.0", "8.0.0"])))

    def test_row_not_yet_due_is_not_checked(self):
        self.assertEqual(self.check(["7.1.0"], plugin="7.1.0"), [])

    def test_next_major_is_not_checked(self):
        self.assertEqual(self.check(["7.1.0"], remove="next MAJOR"), [])

    def test_no_tags_skips_the_check(self):
        self.assertEqual(self.check(None), [])
        self.assertEqual(self.check([]), [])


class SkillCheckTest(unittest.TestCase):
    def test_alias_skill_without_row_fails(self):
        r = Repo(rows=row(), aliases=("gone-alias",))
        self.addCleanup(r.close)
        self.assertTrue(any("gone-alias" in f for f in r.lint()))

    def test_alias_skill_named_in_a_name_row_passes(self):
        r = Repo(rows=row(what="aliases `old-name` and `other-alias`"), aliases=("other-alias",))
        self.addCleanup(r.close)
        self.assertEqual(r.lint(), [])

    def test_row_naming_a_skill_that_is_gone_fails(self):
        r = Repo(rows=row(what="`old-name` and `vanished`"))
        self.addCleanup(r.close)
        self.assertTrue(any("vanished" in f for f in r.lint()))

    def test_paths_and_files_in_what_are_not_skill_candidates(self):
        r = Repo(rows=row(what="`old-name` and helper `_task/deprecated.sh` and `file.md` and `a_b`"))
        self.addCleanup(r.close)
        self.assertEqual(r.lint(), [])

    def test_only_name_rows_are_checked_for_vanished_skills(self):
        r = Repo(rows=row(kind="key", what="the `needs` key"))
        self.addCleanup(r.close)
        self.assertEqual(r.lint(), [])

    def test_missing_registry_with_alias_fails(self):
        r = Repo(registry=False, aliases=("x-alias",))
        self.addCleanup(r.close)
        self.assertTrue(any("x-alias" in f for f in r.lint()))

    def test_missing_registry_without_alias_is_fine(self):
        r = Repo(registry=False)
        self.addCleanup(r.close)
        self.assertEqual(r.lint(), [])


class RealRepoTest(unittest.TestCase):
    def test_the_real_registry_passes(self):
        root = Path(__file__).resolve().parents[2]
        self.assertEqual(ld.lint_root(root, tags=None), [])


class CliTest(unittest.TestCase):
    def run_cli(self, root):
        out = io.StringIO()
        with redirect_stdout(out):
            code = ld.main(["--all", str(root)])
        return code, out.getvalue()

    def test_exit_codes(self):
        good = Repo(rows=row())
        self.addCleanup(good.close)
        code, out = self.run_cli(good.root)
        self.assertEqual(code, 0)
        self.assertIn("✅", out)
        bad = Repo(rows=row(kind="thing"))
        self.addCleanup(bad.close)
        code, out = self.run_cli(bad.root)
        self.assertEqual(code, 1)
        self.assertIn("❌", out)


if __name__ == "__main__":
    unittest.main()
