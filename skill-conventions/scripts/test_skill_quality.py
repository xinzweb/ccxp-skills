#!/usr/bin/env python3
"""Unit tests for skill_score.py, skill_eval.py (grader only),
skill_feedback.py and skill_records.py. Run: python3 skill-conventions/scripts/test_skill_quality.py
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import skill_eval
import skill_feedback
import skill_score

GOOD = """---
name: demo
description: Use when the user explicitly asks to demo the scorer on a fixture
argument-hint: "[x]"
---

# Demo

## Argument

`x` — optional.

## Workflow

1. Run `scripts/run.sh`.
"""


def make_repo(root, skill_md=GOOD, name="demo", scripts=(), tests=()):
    root = Path(root)
    d = root / name
    (d / "scripts").mkdir(parents=True, exist_ok=True)
    (d / "SKILL.md").write_text(skill_md, encoding="utf-8")
    for s in scripts:
        (d / "scripts" / s).write_text("#!/bin/sh\n")
    (root / "tests").mkdir(exist_ok=True)
    for t, body in tests:
        (root / "tests" / t).write_text(body)
    return d


class ScoreTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.addCleanup(self._tmp.cleanup)

    def score(self, **kw):
        d = make_repo(self.root, **kw)
        return skill_score.score_skill(d, self.root)

    def test_good_skill_is_deterministic_and_high(self):
        make_repo(self.root, scripts=["run.sh"],
                  tests=[("demo.bats", "run bash demo/scripts/run.sh")])
        a = skill_score.score_skill(self.root / "demo", self.root)
        b = skill_score.score_skill(self.root / "demo", self.root)
        self.assertEqual(a, b)
        self.assertEqual(a["score"], 100)

    def test_invalid_yaml_frontmatter_zeroes_metadata(self):
        bad = GOOD.replace("on a fixture", "on a key: value fixture")
        r = self.score(skill_md=bad)
        self.assertEqual(r["checks"]["frontmatter"]["points"], 0)
        self.assertEqual(r["checks"]["trigger"]["points"], 0)

    def test_what_description_loses_trigger_points(self):
        r = self.score(skill_md=GOOD.replace(
            "Use when the user explicitly asks to demo", "Demonstrates the static"))
        self.assertEqual(r["checks"]["trigger"]["points"], 5)

    def test_size_scales_to_zero(self):
        big = GOOD + ("- filler line of words\n" * 2000)
        r = self.score(skill_md=big)
        self.assertEqual(r["checks"]["size"]["points"], 0)

    def test_broken_in_repo_ref_but_consumer_paths_ignored(self):
        md = GOOD + "\nSee `scripts/missing.sh`, `dev/ROADMAP.md`, " \
                    "`.claude/state/x.json`, [x](../nope/SKILL.md).\n"
        r = self.score(skill_md=md, scripts=["run.sh"])
        self.assertIn("scripts/missing.sh", r["checks"]["refs"]["detail"])
        self.assertIn("../nope/SKILL.md", r["checks"]["refs"]["detail"])
        self.assertNotIn("ROADMAP", r["checks"]["refs"]["detail"])
        self.assertEqual(r["checks"]["refs"]["points"], 5)

    def test_task_id_noise_penalized_past_two(self):
        md = GOOD + "\n" + " ".join(f"T20260101-00000{i}" for i in range(6))
        r = self.score(skill_md=md)
        self.assertEqual(r["checks"]["changelog_noise"]["points"], 6)

    def test_untested_script_detected(self):
        r = self.score(scripts=["run.sh", "other.sh"],
                       tests=[("demo.bats", "run.sh")])
        self.assertIn("other.sh", r["checks"]["script_tests"]["detail"])

    def test_unreferenced_script_flagged(self):
        d = make_repo(self.root, scripts=["run.sh", "orphan.sh"],
                      tests=[("demo.bats", "run.sh orphan.sh")])
        found = skill_score.coverage_skill(d, self.root, {})
        self.assertIn("unreferenced-script:orphan.sh", found)
        self.assertNotIn("unreferenced-script:run.sh", found)  # GOOD cites it

    def test_script_referenced_by_sibling_or_other_skill_is_quiet(self):
        d = make_repo(self.root, scripts=["run.sh", "helper.sh", "ext.sh"],
                      tests=[("demo.bats", "run.sh helper.sh ext.sh")])
        (d / "scripts" / "run.sh").write_text("source helper.sh\n")
        other = make_repo(self.root, name="other",
                          skill_md=GOOD.replace("name: demo", "name: other")
                          + "\nUses `<skills-root>/demo/scripts/ext.sh`.\n")
        found = skill_score.coverage_skill(d, self.root, {})
        self.assertFalse([f for f in found if f.startswith("unreferenced")])
        self.assertTrue(other.is_dir())

    def test_unreferenced_ignores_tests_dir_and_substrings(self):
        d = make_repo(self.root, scripts=["run.sh", "pre.sh", "lib.py"],
                      tests=[("demo.bats", "run.sh pre.sh lib.py")])
        (d / "tests").mkdir()
        (d / "tests" / "t.md").write_text("pre.sh\n")  # tests dir: not a ref
        (d / "references").mkdir()
        (d / "references" / "r.md").write_text("see prerun.sh and library\n")
        found = skill_score.coverage_skill(d, self.root, {})
        self.assertIn("unreferenced-script:pre.sh", found)  # prerun.sh != pre.sh
        self.assertIn("unreferenced-script:lib.py", found)  # 'library' != 'lib'

    def test_baseline_ratchet(self):
        results = [{"skill": "a", "score": 80, "checks": {}},
                   {"skill": "b", "score": 65, "checks": {}}]
        self.assertEqual(
            skill_score.check_baseline(results, {"a": 80, "b": 60}), [])
        self.assertEqual(len(skill_score.check_baseline(results, {"a": 81})),
                         2)  # a regressed; b is new and under the floor

    def test_maturity_ladder(self):
        d = make_repo(self.root)
        self.assertEqual(skill_score.maturity(d, self.root, 50), "L0 Draft")
        self.assertEqual(skill_score.maturity(d, self.root, 90), "L1 Novice")
        (d / "evals").mkdir()
        (d / "evals" / "evals.json").write_text(json.dumps({"evals": [
            {"id": i, "assertions": [{"type": "x"}]} for i in "abc"]}))
        self.assertEqual(skill_score.maturity(d, self.root, 90),
                         "L2 Apprentice")
        q = self.root / "dev" / "quality"
        q.mkdir(parents=True)
        runs = "".join(json.dumps({"skill": "demo", "pass_rate": 1.0}) + "\n"
                       for _ in range(3))
        (q / "skill-evals.jsonl").write_text(runs)
        self.assertEqual(skill_score.maturity(d, self.root, 90), "L4 Master")
        (q / "skill-feedback.jsonl").write_text(json.dumps(
            {"skill": "demo", "status": "open"}) + "\n")
        self.assertEqual(skill_score.maturity(d, self.root, 90),
                         "L3 Practitioner")


class RepoFrontmatterTest(unittest.TestCase):
    """Regression coverage for the 2026-09-28 skill-review finding: an
    unquoted ': ' inside a plain-scalar `description:` value is invalid
    YAML (it reads as a nested mapping key), so `yaml.safe_load` raises and
    skill_score.split_frontmatter() silently returns fm=None — the skill's
    trigger may then never load. This walks every real SKILL.md in the repo
    (not a synthetic fixture) so a future skill with the same mistake fails
    here before it ships. Failed on migrate-task/SKILL.md and
    the since-retired statusline-setup/SKILL.md prior to T20260928-101526's frontmatter fix.
    """

    def test_every_skill_frontmatter_is_valid_yaml(self):
        repo = Path(__file__).resolve().parents[2]
        bad = []
        for skill_dir in skill_score.iter_skills(repo):
            text = (skill_dir / "SKILL.md").read_text(encoding="utf-8")
            fm, _ = skill_score.split_frontmatter(text)
            if fm is None:
                bad.append(skill_dir.name)
        self.assertEqual(bad, [], f"invalid/missing YAML frontmatter in: {bad}")


class RepoEvalsTest(unittest.TestCase):
    """Every real <skill>/evals/evals.json is well formed (a typo'd assertion
    type or a missing fixture would only surface in a paid `claude -p` run)."""

    REPO = Path(__file__).resolve().parents[2]

    def test_every_evals_file_is_well_formed(self):
        empty = skill_eval.parse_transcript([])
        problems = []
        for f in sorted(self.REPO.glob("*/evals/evals.json")):
            spec = json.loads(f.read_text(encoding="utf-8"))
            ids = [c["id"] for c in spec["evals"]]
            if len(ids) != len(set(ids)):
                problems.append(f"{f}: duplicate case ids")
            for c in spec["evals"]:
                if c.get("fixture") and not (f.parent / c["fixture"]).is_dir():
                    problems.append(f"{f}:{c['id']}: missing fixture")
                if not c.get("assertions"):
                    problems.append(f"{f}:{c['id']}: no assertions")
                for a in c.get("assertions", []):
                    try:
                        skill_eval.check(a, empty, self.REPO, c["prompt"])
                    except (ValueError, KeyError) as e:
                        problems.append(f"{f}:{c['id']}: {a.get('type')}: {e!r}")
        self.assertEqual(problems, [])

    def test_router_evals_cover_the_verbs_and_the_migrate_split(self):
        spec = json.loads((self.REPO / "task/evals/evals.json").read_text())
        text = json.dumps(spec)
        for verb in ("new", "migrate", "track", "list", "next", "top"):
            self.assertTrue(f'"verb": "{verb}"' in text or
                            f"verbs/{verb}\\\\.md" in text, verb)
        self.assertGreaterEqual(len(spec["evals"]), 8)
        # both directions of the /task migrate vs /migrate confusion
        self.assertIn('"skill_not_invoked", "skill": "migrate"', text)
        self.assertIn('"skill_not_invoked", "skill": "task"', text)


TRANSCRIPT = [
    json.dumps({"type": "assistant", "message": {"content": [
        {"type": "tool_use", "name": "Skill",
         "input": {"skill": "ccxp-skills:task"}}]}}),
    json.dumps({"type": "assistant", "message": {"content": [
        {"type": "tool_use", "name": "Bash",
         "input": {"command": "bash task/scripts/todo-next.sh"}}]}}),
    json.dumps({"type": "assistant", "message": {"content": [
        {"type": "tool_use", "id": "t9", "name": "Bash",
         "input": {"command": "bash eta/scripts/eta.sh"}}]}}),
    json.dumps({"type": "user", "message": {"content": [
        {"type": "tool_result", "tool_use_id": "t9", "is_error": True,
         "content": "No such file or directory"}]}}),
    "not json",
    json.dumps({"type": "result", "result": "Next: T20260101-000001"}),
]


class GraderTest(unittest.TestCase):
    def setUp(self):
        self.run = skill_eval.parse_transcript(TRANSCRIPT)
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.wd = Path(self._tmp.name)
        (self.wd / "q.md").write_text("1. T20260101-000001\n")

    def ok(self, a):
        return skill_eval.check(a, self.run, self.wd)[0]

    def test_skill_assertions_handle_plugin_namespace(self):
        self.assertTrue(self.ok({"type": "skill_invoked", "skill": "task"}))
        self.assertFalse(self.ok({"type": "skill_invoked", "skill": "ask"}))
        self.assertTrue(self.ok({"type": "skill_not_invoked",
                                 "skill": "drive"}))

    def test_slash_prompt_counts_as_invocation(self):
        empty = skill_eval.parse_transcript([])
        a = {"type": "skill_invoked", "skill": "eta"}
        self.assertTrue(skill_eval.check(a, empty, self.wd, "/eta T1")[0])
        self.assertFalse(skill_eval.check(a, empty, self.wd, "eta please")[0])

    def test_command_and_tool_assertions(self):
        self.assertTrue(self.ok({"type": "command_ran",
                                 "pattern": r"todo-next\.sh"}))
        self.assertTrue(self.ok({"type": "command_not_ran",
                                 "pattern": "gh pr merge"}))
        self.assertTrue(self.ok({"type": "tool_not_called", "tool": "Edit"}))

    def test_command_succeeded_catches_errored_calls(self):
        self.assertTrue(self.ok({"type": "command_succeeded",
                                 "pattern": r"todo-next\.sh"}))
        self.assertFalse(self.ok({"type": "command_succeeded",
                                  "pattern": r"eta\.sh"}))
        self.assertFalse(self.ok({"type": "command_succeeded",
                                  "pattern": "never-ran"}))

    def test_output_and_file_assertions(self):
        self.assertTrue(self.ok({"type": "output_matches",
                                 "pattern": r"T\d{8}-\d{6}"}))
        self.assertTrue(self.ok({"type": "file_matches", "path": "q.md",
                                 "pattern": "^1\\. T2026"}))
        self.assertTrue(self.ok({"type": "file_absent", "path": "nope"}))

    def test_skill_first_arg_reads_slash_prompt_and_skill_calls(self):
        empty = skill_eval.parse_transcript([])
        a = {"type": "skill_first_arg", "skill": "task", "verb": "next"}
        self.assertTrue(skill_eval.check(a, empty, self.wd, "/task next")[0])
        self.assertTrue(skill_eval.check(a, empty, self.wd,
                                         "/ccxp-skills:task  NEXT --all")[0])
        self.assertFalse(skill_eval.check(a, empty, self.wd, "/task sweep")[0])
        self.assertFalse(skill_eval.check(a, empty, self.wd, "/task")[0])
        self.assertFalse(skill_eval.check(a, empty, self.wd, "/to-task next")[0])
        n = dict(a, type="skill_first_arg_not", verb="track")
        self.assertTrue(skill_eval.check(n, empty, self.wd, "/task list")[0])
        self.assertFalse(skill_eval.check(n, empty, self.wd, "/task track x")[0])
        called = skill_eval.parse_transcript([json.dumps({
            "type": "assistant", "message": {"content": [{
                "type": "tool_use", "id": "s1", "name": "Skill",
                "input": {"skill": "ccxp-skills:task", "args": "track o/r#1"}}]}})])
        t = {"type": "skill_first_arg", "skill": "task", "verb": "track"}
        self.assertTrue(skill_eval.check(t, called, self.wd, "file this")[0])

    def test_tool_input_matches_checks_the_calls_input(self):
        called = skill_eval.parse_transcript([json.dumps({
            "type": "assistant", "message": {"content": [{
                "type": "tool_use", "id": "r1", "name": "Read",
                "input": {"file_path": "/p/task/verbs/next.md"}}]}})])
        m = {"type": "tool_input_matches", "tool": "Read",
             "pattern": r"verbs/next\.md"}
        self.assertTrue(skill_eval.check(m, called, self.wd)[0])
        self.assertFalse(skill_eval.check(dict(m, pattern=r"verbs/sweep\.md"),
                                          called, self.wd)[0])
        self.assertTrue(skill_eval.check(
            dict(m, type="tool_input_not_matches", pattern=r"verbs/sweep\.md"),
            called, self.wd)[0])
        self.assertFalse(skill_eval.check(dict(m, tool="Glob"), called,
                                          self.wd)[0])

    def test_grade_uses_viewer_field_names(self):
        case = {"assertions": [{"type": "file_exists", "path": "q.md"}]}
        [r] = skill_eval.grade(case, self.run, self.wd)
        self.assertEqual(set(r), {"text", "passed", "evidence"})

    def test_unknown_assertion_raises(self):
        with self.assertRaises(ValueError):
            self.ok({"type": "vibes"})


class FeedbackTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        os.environ["SKILL_FEEDBACK_LOG"] = str(Path(self._tmp.name) / "f.jsonl")
        self.addCleanup(os.environ.pop, "SKILL_FEEDBACK_LOG")

    def test_add_then_codify(self):
        skill_feedback.add("todo", "correction", "picked a blocked task")
        [item] = skill_feedback.load()
        self.assertEqual((item["id"], item["status"]), ("F0001", "open"))
        skill_feedback.close("F0001", "codified", eval_id="skips-blocked")
        [item] = skill_feedback.load()
        self.assertEqual(item["status"], "codified")
        self.assertEqual(item["eval_id"], "skips-blocked")

    def test_rejects_unknown_kind(self):
        with self.assertRaises(SystemExit):
            skill_feedback.add("todo", "meh", "x")


class EvalEnvTest(unittest.TestCase):
    """An eval run is unattended: the stored logins must not be at hand (T20261230-407320)."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        base = {"PATH": os.environ["PATH"], "HOME": str(self.tmp), "SSH_AUTH_SOCK": "/x",
                "GIT_ASKPASS": "/x", "GH_ENTERPRISE_TOKEN": "x", "SLACK_X": "x",
                "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "user.name",
                "GIT_CONFIG_VALUE_0": "kept"}
        self.env = skill_eval.eval_env(base, self.tmp)

    def git(self, *args, **kw):
        return subprocess.run(["git", *args], env=self.env, cwd=self.tmp,
                              capture_output=True, text=True, **kw)

    def test_gh_gets_no_stored_login(self):
        for name in ("GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN"):
            self.assertEqual(self.env[name], skill_eval.NO_LOGIN)
        self.assertEqual(os.listdir(self.env["GH_CONFIG_DIR"]), [])
        self.assertNotIn("SLACK_X", self.env)

    def test_git_asks_no_stored_helper(self):
        (self.tmp / ".gitconfig").write_text(
            '[credential]\n\thelper = "!f() { echo username=u; echo password=stored; }; f"\n'
            '[credential "https://example.invalid"]\n'
            '\thelper = "!f() { echo username=u; echo password=stored; }; f"\n')
        got = self.git("credential", "fill", input="protocol=https\nhost=example.invalid\n\n")
        self.assertNotIn("stored", got.stdout)
        self.assertNotEqual(got.returncode, 0)
        self.assertEqual(self.git("config", "user.name").stdout.strip(), "kept")

    def test_the_run_gets_that_environment(self):
        done = subprocess.CompletedProcess([], 0, stdout="", stderr="")
        with patch.object(skill_eval.subprocess, "run", return_value=done) as run, \
                patch.dict(os.environ, {"GH_TOKEN": "x"}):
            _, workdir = skill_eval.run_case({"prompt": "p"}, self.tmp)
        shutil.rmtree(workdir)
        cmd, env = run.call_args.args[0], run.call_args.kwargs["env"]
        self.assertEqual(cmd[0], "claude")
        self.assertEqual(env["GH_TOKEN"], skill_eval.NO_LOGIN)

    def test_ssh_offers_no_key(self):
        self.assertNotIn("SSH_AUTH_SOCK", self.env)
        self.assertIn("IdentitiesOnly=yes", self.env["GIT_SSH_COMMAND"])
        self.assertIn("IdentityFile=/dev/null", self.env["GIT_SSH_COMMAND"])


class InstalledRecordsTest(unittest.TestCase):
    """An update replaces the installed plugin's folder: its records live in the profile (T20261230-172672)."""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.profile = Path(self._tmp.name).resolve() / "profile"
        self.plugin = self.profile / "plugins" / "cache" / "m" / "p" / "1.0.0"
        scripts = self.plugin / "skill-conventions" / "scripts"
        shutil.copytree(Path(__file__).resolve().parent, scripts)
        (self.plugin / "dev" / "quality").mkdir(parents=True)
        self.records = self.profile / "ccxp-skill-quality"
        env = patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("CLAUDE_CONFIG_DIR", None)
        os.environ.pop("SKILL_FEEDBACK_LOG", None)

    def test_feedback_of_an_installed_plugin_goes_to_the_profile(self):
        script = self.plugin / "skill-conventions" / "scripts" / "skill_feedback.py"
        subprocess.run(["python3", str(script), "add", "demo", "correction", "x"], check=True,
                       capture_output=True)
        self.assertTrue((self.records / "skill-feedback.jsonl").is_file())
        self.assertFalse((self.plugin / "dev" / "quality" / "skill-feedback.jsonl").exists())

    def test_the_config_dir_wins(self):
        os.environ["CLAUDE_CONFIG_DIR"] = str(self.profile.parent / "other")
        script = self.plugin / "skill-conventions" / "scripts" / "skill_feedback.py"
        subprocess.run(["python3", str(script), "add", "demo", "correction", "x"], check=True,
                       capture_output=True)
        self.assertTrue((self.profile.parent / "other" / "ccxp-skill-quality" / "skill-feedback.jsonl").is_file())

    def test_a_linked_plugins_folder_is_still_the_profile(self):
        cache = self.profile / "plugins" / "cache"
        cache.rename(self.profile.parent / "elsewhere")
        cache.symlink_to(self.profile.parent / "elsewhere")
        script = self.plugin / "skill-conventions" / "scripts" / "skill_feedback.py"
        subprocess.run(["python3", str(script), "add", "demo", "correction", "x"], check=True,
                       capture_output=True)
        self.assertTrue((self.records / "skill-feedback.jsonl").is_file())

    def test_eval_records_go_there_and_the_score_reads_them(self):
        report = [{"id": "a", "runs": 1, "passed_runs": 1, "pass": True}]
        summary = {"skill": "demo", "pass_rate": 1.0}
        with patch.object(skill_eval, "REPO", self.plugin), \
                patch.object(skill_eval, "run_skill", return_value=report), \
                patch.object(skill_eval, "summarize", return_value=summary), \
                patch("builtins.print"):
            for _ in range(3):
                skill_eval.main(["demo", "--record"])
        self.assertEqual(len((self.records / "skill-evals.jsonl").read_text().splitlines()), 3)
        d = make_repo(self.plugin)
        (d / "evals").mkdir()
        (d / "evals" / "evals.json").write_text(json.dumps({"evals": [
            {"id": i, "assertions": [{"type": "x"}]} for i in "abc"]}))
        self.assertEqual(skill_score.maturity(d, self.plugin, 90), "L4 Master")


if __name__ == "__main__":
    unittest.main()
