#!/usr/bin/env python3
"""The script part of `/check skills`: what a script can find about the whole plugin, and the gate that decides which
findings count. Token-free, network-free; it writes only the file named by --out / --record.

  skills_check.py scan [--repo DIR] [--only NAME,..] [--previous DIR] [--lessons FILE] [--out FILE]
  skills_check.py gate --scan SCAN.json [--findings FILE].. [--verdicts FILE].. [--groups FILE] [--out FILE] [--record FILE]

scan prints one JSON object: units, sizes, scores, findings, open lessons, open and parked tasks, the comparison with the
last review, and the reviewer batches. A finding is {id, check, unit, file, line, what, severity, proof}.
gate takes the scan, the reviewers' findings and the checkers' verdicts. A severe or medium finding counts only when
somebody other than its finder says `proven`; the rest is dropped and counted. With --groups it orders the task groups,
caps the new tasks and lists the rest. Exit 0, 1 when the input of gate is wrong (`problems`), 2 usage.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

PLUGIN = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PLUGIN / "skill-conventions" / "scripts"))
import skill_score  # noqa: E402

SEVERITIES = ["severe", "medium", "low"]
MAX_TASKS = 12
BATCH_UNITS = 12
BATCH_WEIGHT = 150 * 1000        # text bytes + a quarter of the code bytes one reviewer is given
DESCRIPTION_MAX = 1024
TEXT_EXT = (".md",)
CODE_EXT = (".sh", ".py", ".ts", ".tsx", ".js", ".mjs", ".jq", ".json", ".yml", ".yaml", ".go")
PAGE_EXT = (".txt", ".html", ".css")    # reviewed too, but no script: a switch named there is not read
SKIP_PARTS = {".git", "node_modules", "tests", "evals", "fixtures", "__pycache__", "results"}
SWITCH_RE = re.compile(r"\b(?:CCXP|DRIVE|HUD|USAGE_MODE|AUTOPILOT|IDLE)_[A-Z0-9_]*[A-Z0-9]\b(?![_*<{])")
ROOT_VARS = r"(?:<skills-root>|<plugin-dir>|\$\{CLAUDE_PLUGIN_ROOT\}|\$CLAUDE_PLUGIN_ROOT)"
ROOT_PATH_RE = re.compile(ROOT_VARS + r"/([\w./-]+\.[A-Za-z0-9]+)")
OLD_NAME_OK = re.compile(r"alias|deprecat|renamed|formerly|was /|→|->", re.I)
# a line that says a command is gone or not there yet is not a wrong command
GONE_RE = re.compile(r"removed|deprecat|renamed|retired|\bno `/", re.I)


def read(path):
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def read_jsonl(path):
    out = []
    for line in read(path).splitlines():
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        if isinstance(rec, dict):
            out.append(rec)
    return out


def git(repo, *args):
    try:
        p = subprocess.run(["git", "-C", str(repo)] + list(args), capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.SubprocessError):
        return ""
    return p.stdout if p.returncode == 0 else ""


def repo_files(repo):
    """Tracked files (all files when the directory is not a git repo), relative posix paths."""
    top = git(repo, "rev-parse", "--show-toplevel").strip()
    if top and Path(top).resolve() == repo:
        names = git(repo, "ls-files", "-z", "--cached", "--others", "--exclude-standard").split("\0")
        return sorted(n for n in names if n and (repo / n).is_file())
    return sorted(p.relative_to(repo).as_posix() for p in repo.rglob("*")
                  if p.is_file() and ".git" not in p.relative_to(repo).parts)


def is_shipped(rel):
    """Installed with the plugin: not tests, evals, fixtures, lock files or anything under dev/."""
    parts = rel.split("/")
    name = parts[-1]
    if parts[0] in ("dev", ".github") or SKIP_PARTS & set(parts[:-1]):
        return False
    return not (name.startswith("test_") or re.search(r"(\.test\.tsx?|_test\.go|\.bats)$", name)
                or name == "package-lock.json")


def is_product(rel):
    """Our own text and code, by type."""
    return is_shipped(rel) and rel.endswith(TEXT_EXT + CODE_EXT + PAGE_EXT)


class Scan:
    def __init__(self, repo, only=None):
        self.repo = Path(repo).resolve()
        self.only = set(only or [])
        self.files = repo_files(self.repo)
        self.product = [f for f in self.files if is_product(f)]
        self.exempt = skill_score.load_exemptions(self.repo / "dev" / "quality" / "script-exemptions.txt")[0]
        self.skills = [d.name for d in skill_score.iter_skills(self.repo)]
        self.findings = []
        self.feedback_notes = []
        self._seen = set()
        self.classes = {s: self.skill_class(s) for s in self.skills}
        self.routers = {s: sorted(p.stem for p in (self.repo / s / "verbs").glob("*.md"))
                        for s in self.skills if (self.repo / s / "verbs").is_dir()}
        # a router's verbs: its verb files and every word its argument-hint offers (some are run by a script)
        self.verbs = {}
        for s, files in self.routers.items():
            hint = str((skill_score.split_frontmatter(read(self.repo / s / "SKILL.md"))[0] or {}).get("argument-hint"))
            self.verbs[s] = set(files) | set(re.findall(r"[a-z][a-z-]*", hint))
        self.code = "\n".join(read(self.repo / f) for f in self.product if f.endswith(CODE_EXT))
        self.tests = "\n".join(read(self.repo / f) for f in self.files
                               if f.endswith((".bats", ".bash", ".test.ts", ".test.tsx"))
                               or f.split("/")[-1].startswith("test_"))
        self.units = self.build_units()
        self.prose = "\n".join(read(self.repo / f) for f in self.product if f.endswith(TEXT_EXT))

    # --- units -------------------------------------------------------------

    def skill_class(self, name):
        if self.exempt.get(name, ("",))[0] == "vendored":
            return "vendored"
        if "_alias/notice.sh" in read(self.repo / name / "SKILL.md"):
            return "alias"
        return "skill"

    def build_units(self):
        units = {}

        def add(unit, kind, rel):
            units.setdefault(unit, {"name": unit, "kind": kind, "files": []})["files"].append(rel)

        for rel in self.product:
            parts = rel.split("/")
            top = parts[0]
            if len(parts) == 1:
                add("repo-docs", "shared", rel)
            elif top == "agent-pairing" and (parts[1] == "assets" or
                                             (len(parts) == 2 and parts[1] != "SKILL.md")):
                add("persona", "persona", rel)
            elif top in self.classes:
                cls = self.classes[top]
                if cls == "vendored":
                    add("vendored", "vendored", rel) if rel.endswith("/SKILL.md") else None
                elif cls == "alias":
                    # only the SKILL.md is the alias: what else sits beside it is often a router's live code
                    add("aliases", "alias", rel) if rel == top + "/SKILL.md" else add(top, "shared", rel)
                else:
                    add(top, "skill", rel)
            elif top == "hooks":
                add("hooks", "hooks", rel)
            else:                                   # _libs, hud, tools, a folder of scripts with no SKILL.md
                add(top, "shared", rel)
        if self.only:
            units = {k: v for k, v in units.items() if k in self.only}
        return units

    def add(self, check, unit, rel, line, what, severity, proof="", **extra):
        key = (check, rel, extra.get("key") or what)
        if key in self._seen:
            return
        self._seen.add(key)
        self.findings.append(dict({"id": "S%d" % (len(self.findings) + 1), "check": check, "unit": unit, "file": rel,
                                   "line": line, "what": what, "severity": severity,
                                   "proof": " ".join(proof.split())[:200]}, **extra))

    # --- checks ------------------------------------------------------------

    def check_loads(self):
        names = {}
        for skill in self.skills:
            if self.only and skill not in self.only:
                continue
            rel = skill + "/SKILL.md"
            fm = skill_score.split_frontmatter(read(self.repo / rel))[0]
            if fm is None:
                self.add("loads", skill, rel, 1, "frontmatter does not parse: the skill does not load", "severe")
                continue
            name, desc = str(fm.get("name") or ""), str(fm.get("description") or "").strip()
            names.setdefault(name, []).append(skill)
            if name != skill:
                self.add("loads", skill, rel, 1, "name '%s' differs from the directory '%s'" % (name, skill), "medium")
            if not desc:
                self.add("loads", skill, rel, 1, "no description: the skill is never picked", "severe")
            elif len(desc) > DESCRIPTION_MAX:
                self.add("loads", skill, rel, 1, "description over %d characters is cut" % DESCRIPTION_MAX, "medium")
        for name, dirs in sorted(names.items()):
            if len(dirs) > 1:
                self.add("name-clash", dirs[0], dirs[0] + "/SKILL.md", 1,
                         "two skills are named '%s': %s" % (name, ", ".join(dirs)), "severe")

    def check_syntax(self):
        for unit, u in self.units.items():
            if u["kind"] == "vendored":
                continue
            for rel in u["files"]:
                path = self.repo / rel
                if rel.endswith(".sh"):
                    try:
                        p = subprocess.run(["bash", "-n", str(path)], capture_output=True, text=True, timeout=30)
                    except (OSError, subprocess.SubprocessError):
                        continue
                    if p.returncode:
                        self.add("syntax", unit, rel, 1, "bash cannot parse the script", "severe", p.stderr)
                elif rel.endswith(".py"):
                    try:
                        compile(read(path), rel, "exec")
                    except (SyntaxError, ValueError) as exc:
                        self.add("syntax", unit, rel, getattr(exc, "lineno", 1) or 1,
                                 "python cannot parse the script", "severe", str(exc))
                elif rel.endswith(".json") and not rel.split("/")[-1].startswith("tsconfig"):
                    try:
                        data = json.loads(read(path))
                    except ValueError as exc:
                        self.add("syntax", unit, rel, getattr(exc, "lineno", 1), "not valid JSON", "severe", str(exc))
                        continue
                    if rel == "hooks/hooks.json":
                        for ref in sorted(set(ROOT_PATH_RE.findall(json.dumps(data)))):
                            if not (self.repo / ref).exists():
                                self.add("hook-target", unit, rel, 1, "hook command %s does not exist" % ref, "severe")

    def check_scores(self):
        try:
            baseline = json.loads(read(self.repo / "dev" / "quality" / "skill-scores.json") or "{}")
        except ValueError:
            baseline = {}
        scores = {}
        for skill in self.skills:
            if (self.only and skill not in self.only) or \
                    skill_score.split_frontmatter(read(self.repo / skill / "SKILL.md"))[0] is None:
                continue
            r = skill_score.score_skill(self.repo / skill, self.repo)
            floor = baseline.get(skill, skill_score.NEW_SKILL_FLOOR)
            scores[skill] = {"score": r["score"], "baseline": baseline.get(skill), "level": r["level"],
                             "class": self.classes[skill]}
            if r["score"] < floor and self.classes[skill] == "skill":
                self.add("score", skill, skill + "/SKILL.md", 1, "score below its baseline", "medium",
                         "scored %d, baseline %d" % (r["score"], floor))
        return scores

    def texts(self):
        """(unit, rel, lines) of every text of ours that the text checks read."""
        for unit, u in self.units.items():
            if u["kind"] in ("vendored", "alias"):
                continue
            for rel in u["files"]:
                if rel.endswith(TEXT_EXT) and "templates" not in rel.split("/"):
                    yield unit, rel, read(self.repo / rel).splitlines()

    def resolves(self, ref, rel, line=""):
        bases = [(self.repo / rel).parent, self.repo / rel.split("/")[0], self.repo]
        # "the customer-support skill's `scripts/x.sh`": a path inside a skill the same line names
        bases += [self.repo / s for s in self.skills if re.search(r"(?<![\w-])" + re.escape(s) + r"(?![\w-])", line)]
        if ref.startswith("../"):
            bases += [self.repo / s for s in self.skills[:1]]     # written as seen from a skill's directory
        return any((b / ref).exists() for b in bases)

    def check_refs(self, unit, rel, lines):
        fenced = False
        for n, line in enumerate(lines, 1):
            if skill_score.FENCE_RE.match(line):
                fenced = not fenced
                continue
            refs = set(ROOT_PATH_RE.findall(line))
            if not fenced:
                refs |= {r for r in skill_score.LINK_RE.findall(re.sub(r"`[^`]*`", "", line)) if "/" in r or "." in r}
                refs |= {r for r in skill_score.PATH_RE.findall(line)
                         if skill_score.in_repo_path(r, self.repo / rel.split("/")[0], self.repo)}
            for ref in sorted(refs):
                if re.match(r"^[a-z]+:", ref) or re.search(r"[<>{}*$]|YYYY|\.\.\.", ref) \
                        or skill_score.is_placeholder(ref):
                    continue
                if not self.resolves(ref, rel, line):
                    self.add("broken-ref", unit, rel, n, "names %s, which does not exist" % ref, "medium", line)

    def script_corpus(self, script):
        """The script, its directory's other scripts and every script it names."""
        own = read(self.repo / script)
        parts = [own] + [read(p) for p in (self.repo / script).parent.glob("*") if p.suffix in (".sh", ".py", ".jq")]
        named = set(re.findall(r"[\w-]+\.(?:sh|py|jq)\b", own))
        parts += [read(self.repo / f) for f in self.product if f.split("/")[-1] in named]
        return "\n".join(parts)

    def check_commands(self, unit, rel, lines):
        text = "\n".join(lines)
        aliases = dict(re.findall(r"\b([A-Z][A-Z0-9_]*)=[\"']?" + ROOT_VARS + r"/([\w./-]+\.(?:sh|py))", text))
        call = re.compile(r"(?:\b(?:bash|python3|sh|source)\s+(?:-I\s+)?)[\"']?(?:" + ROOT_VARS +
                          r"/([\w./-]+\.(?:sh|py))|\$\{?([A-Z][A-Z0-9_]*)\}?)[\"']?([^`|;&#<>()\n]*(?:<[^>`]*>[^`|;&#<>()\n]*)*)")
        joined, start = "", 0
        for n, line in enumerate(lines, 1):
            start = start or n
            if line.rstrip().endswith("\\"):
                joined += line.rstrip()[:-1] + " "
                continue
            logical, at, joined, start = joined + line, start, "", 0
            for m in call.finditer(logical):
                script = m.group(1) or aliases.get(m.group(2) or "")
                if not script or not (self.repo / script).is_file():
                    continue
                args = m.group(3).split()
                corpus = None
                for i, raw in enumerate(args):
                    token = raw.strip("[]\"',.:")
                    flag = re.match(r"^--[a-z][a-z0-9-]*", token)
                    word = i == 0 and re.fullmatch(r"[a-z][a-z-]+[a-z]", raw) and script.endswith(".sh")
                    if not flag and not word:
                        continue
                    corpus = corpus if corpus is not None else self.script_corpus(script)
                    want = flag.group(0) if flag else raw
                    if not re.search(r"(?<![\w-])" + re.escape(want) + r"(?![\w-])", corpus):
                        self.add("unknown-%s" % ("flag" if flag else "command"), unit, rel, at,
                                 "passes `%s` to %s, which never mentions it" % (want, script), "medium", logical)

    def check_verbs(self, unit, rel, lines):
        for n, line in enumerate(lines, 1):
            if GONE_RE.search(line):
                continue
            for name, verb in re.findall(r"`/(?:ccxp-skills:)?([a-z][a-z-]*) ([a-z][a-z-]*)(?=[` \[<])", line):
                if name in self.verbs and verb not in self.verbs[name]:
                    self.add("unknown-verb", unit, rel, n, "names `/%s %s`, but /%s has no verb '%s'"
                             % (name, verb, name, verb), "medium", line)
            for name in re.findall(r"(?<![\w/])/ccxp-skills:([a-z][a-z0-9-]*)", line):
                if name not in self.classes:
                    self.add("unknown-skill", unit, rel, n, "names /ccxp-skills:%s, which is no skill" % name,
                             "medium", line)

    def check_old_names(self, unit, rel, lines):
        aliases = [s for s, c in self.classes.items() if c == "alias"]
        heading = ""
        for n, line in enumerate(lines, 1):
            if line.startswith("#"):
                heading = line
            # a rename table or a migration note names the old form on purpose
            if OLD_NAME_OK.search(line) or OLD_NAME_OK.search(heading) or re.search(r"(?i)\bmigrat", heading):
                continue
            for old in aliases:
                if re.search(r"(?<![\w./>}-])/" + re.escape(old) + r"(?![\w/.-])", line):
                    self.add("deprecated-name", unit, rel, n, "uses the deprecated name /%s" % old, "low", line)

    def read_by_code(self, name):
        if re.search(r"(?<![A-Za-z0-9])" + name + r"(?![A-Za-z0-9_])", self.code):
            return True
        if re.search(r"\$\{?" + name + r"(?![A-Za-z0-9_])", self.prose):
            return True                  # a command in a skill's text reads it
        suffix = name.split("_", 1)[1].lower()       # "CCXP_" + kind.upper()
        return bool(re.search(r'"%s_" \+' % name.split("_")[0], self.code)
                    and re.search(r'["\']%s["\']' % suffix, self.code))

    def check_switches(self, unit, rel, lines):
        for n, line in enumerate(lines, 1):
            for name in SWITCH_RE.findall(line):
                if not self.read_by_code(name):
                    self.add("unread-switch", unit, rel, n, "names %s, which no code reads" % name, "medium", line)
                    continue
                said = re.search(name + r"`?\s*[(,:]?\s*\bdefaults?(?: is| to)?[ :=]+`?(\d+)\b", line)
                real = set(re.findall(r"\$\{" + name + r":?-(\d+)\}", self.code))
                if said and real and said.group(1) not in real:
                    self.add("wrong-default", unit, rel, n, "says %s defaults to %s; the code says %s"
                             % (name, said.group(1), " or ".join(sorted(real))), "medium", line)

    def check_routers(self):
        for skill, verbs in self.routers.items():
            if skill not in self.units:
                continue
            rel = skill + "/SKILL.md"
            fm, body = skill_score.split_frontmatter(read(self.repo / rel))
            hint = str((fm or {}).get("argument-hint") or "")
            for verb in verbs:
                if "verbs/%s.md" % verb not in body:
                    self.add("router", skill, rel, 1, "verbs/%s.md is not in the router's table" % verb, "medium")
                if hint and not re.search(r"(?<![\w-])" + re.escape(verb) + r"(?![\w-])", hint):
                    self.add("router", skill, rel, 1, "argument-hint does not offer the verb '%s'" % verb, "low")

    def check_sizes(self):
        sizes = []

        def size(unit, rel, cap, unit_of, value, severity):
            sizes.append({"file": rel, "size": value, "cap": cap, "measure": unit_of})
            if value > cap:
                self.add("over-cap", unit, rel, 1, "over its cap of %d %s" % (cap, unit_of), severity,
                         "%d %s" % (value, unit_of))

        for skill in self.skills:
            if self.classes[skill] == "skill" and skill in self.units:
                rel = skill + "/SKILL.md"
                body = skill_score.split_frontmatter(read(self.repo / rel))[1]
                if len(body.encode()) > skill_score.SIZE_FULL_BYTES:
                    size(skill, rel, skill_score.SIZE_ZERO_BYTES, "bytes", len(body.encode()), "low")
        for unit, rel, lines in self.texts():
            declared = re.search(r"\bCap: (\d+) lines\b", "\n".join(lines[:15]))
            if declared:
                size(unit, rel, int(declared.group(1)), "lines", len(lines), "medium")
        persona = "agent-pairing/assets/ccxp-agent.md"
        cap = re.search(r'wc -l < "\$persona"\)" -le (\d+)', read(self.repo / "tests" / "agent_pairing.bats"))
        if cap and persona in self.product and "persona" in self.units:
            size("persona", persona, int(cap.group(1)), "lines", len(read(self.repo / persona).splitlines()), "medium")
        if not self.only:
            for rel, max_lines, max_bytes in ((".claude/CLAUDE.md", 50, 3 * 1024),
                                              ("dev/guidelines.md", 200, 8 * 1024)):
                if (self.repo / rel).is_file():
                    size("repo-docs", rel, max_lines, "lines", len(read(self.repo / rel).splitlines()), "medium")
                    size("repo-docs", rel, max_bytes, "bytes", len(read(self.repo / rel).encode()), "medium")
        return sizes

    def check_tests(self):
        """Skills and shared scripts without tests; returns the skills without evals."""
        coverage = skill_score.coverage_all(self.repo, names=sorted(self.units) or None)[0] if self.units else {}
        for skill, found in coverage.items():
            if skill not in self.units or self.units[skill]["kind"] != "skill":
                continue
            for f in found:
                if f == "no-scripts" or f.startswith(("untested-script:", "unreferenced-script:")):
                    self.add("untested", skill, skill + "/SKILL.md", 1, f, "low")
        for unit, u in self.units.items():
            if u["kind"] not in ("shared", "hooks"):
                continue
            for rel in u["files"]:
                name = rel.split("/")[-1]
                token = name[:-3] if name.endswith(".py") else name
                if name.endswith((".sh", ".py")) and token not in self.tests:
                    self.add("untested", unit, rel, 1, "no test names this script", "low")
        return [s for s in self.skills if s in self.units and self.classes[s] == "skill"
                and not (self.repo / s / "evals" / "evals.json").is_file()]

    def check_feedback(self):
        profile = profile_dir()
        logs = [("dev/quality/skill-feedback.jsonl", self.repo / "dev" / "quality" / "skill-feedback.jsonl")]
        if profile:   # where an installed plugin logs (skill_records.py)
            logs.append(("ccxp-skill-quality/skill-feedback.jsonl",
                         Path(profile) / "ccxp-skill-quality" / "skill-feedback.jsonl"))
        for rel, path in logs:
            for n, item in enumerate(read_jsonl(path), 1):
                unit = str(item.get("skill") or "")
                if item.get("status") == "open" and (not self.only or unit in self.only):
                    proof = str(item.get("note") or "")
                    if not rel.startswith("dev/"):   # the profile's log is private, a task may be public
                        self.feedback_notes.append({"id": item.get("id"), "unit": unit, "note": proof})
                        proof = "a private note: see feedback_notes in the scan"
                    self.add("open-feedback", unit, rel, n, "open feedback %s on /%s" % (item.get("id"), unit), "medium",
                             proof)

    def run(self):
        self.check_loads()
        self.check_syntax()
        scores = self.check_scores()
        for unit, rel, lines in self.texts():
            self.check_refs(unit, rel, lines)
            self.check_commands(unit, rel, lines)
            self.check_verbs(unit, rel, lines)
            self.check_old_names(unit, rel, lines)
            self.check_switches(unit, rel, lines)
        self.check_routers()
        sizes = self.check_sizes()
        no_evals = self.check_tests()
        self.check_feedback()
        return scores, sizes, no_evals

    def left_out(self):
        """Shipped files no reviewer is given, but the pages of vendored and alias skills (of a vendored one a
        reviewer gets the SKILL.md)."""
        return [f for f in self.files if is_shipped(f) and not f.endswith(TEXT_EXT)
                and (not is_product(f) or self.classes.get(f.split("/")[0]) == "vendored")]

    # --- batches -----------------------------------------------------------

    def weight(self, rel):
        size = (self.repo / rel).stat().st_size
        return size if rel.endswith(TEXT_EXT) else size // 4

    def batches(self):
        items = []
        for name, u in self.units.items():
            if u["kind"] == "alias":
                continue
            part, weight, parts = [], 0, []
            for rel in sorted(u["files"], key=lambda f: (not f.endswith(TEXT_EXT), f)):
                w = self.weight(rel)
                if part and weight + w > BATCH_WEIGHT:
                    parts.append((part, weight))
                    part, weight = [], 0
                part.append(rel)
                weight += w
            if part:
                parts.append((part, weight))
            for i, (files, w) in enumerate(parts, 1):
                label = name if len(parts) == 1 else "%s (%d/%d)" % (name, i, len(parts))
                items.append({"unit": label, "name": name, "files": files, "weight": w})
        bins = []
        for item in sorted(items, key=lambda i: (-i["weight"], i["unit"])):
            for b in bins:
                if len(b["units"]) < BATCH_UNITS and b["weight"] + item["weight"] <= BATCH_WEIGHT:
                    break
            else:
                b = {"id": "b%d" % (len(bins) + 1), "units": [], "files": [], "by_unit": {}, "weight": 0}
                bins.append(b)
            b["units"].append(item["unit"])
            b["files"] += item["files"]
            b["by_unit"].setdefault(item["name"], []).extend(item["files"])
            b["weight"] += item["weight"]
        return bins


# --- lessons, tasks, last review -----------------------------------------------

def profile_dir():
    """The profile dir: CCXP_PROFILE_DIR, else what _session/profile-dir.sh (its one definition) says."""
    if os.environ.get("CCXP_PROFILE_DIR"):
        return os.environ["CCXP_PROFILE_DIR"]
    try:
        p = subprocess.run(["bash", "-c", '. "$1" && printf %s "$CCXP_PROFILE_DIR"', "_",
                            str(PLUGIN / "_session" / "profile-dir.sh")], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.SubprocessError):
        return ""
    return p.stdout if p.returncode == 0 else ""


def lesson_files():
    if os.environ.get("CCXP_LESSONS_FILE"):
        return [Path(os.environ["CCXP_LESSONS_FILE"])]
    profile = profile_dir()
    if not profile:
        return []
    profile = Path(profile)
    return sorted(profile.glob("ccxp-lessons.jsonl")) + sorted(profile.glob("ccxp-sessions/*/ccxp-lessons.jsonl"))


def words(text):
    return {w for w in re.findall(r"[a-z0-9_]+", text.lower()) if len(w) > 3}


def lessons(files):
    """(open, came_back): lessons not yet promoted, and those learned twice (counted or nearly the same words)."""
    recs = []
    for f in files:
        recs += read_jsonl(f)
    # oldest first: a later copy, in whatever file, never changes which words a lesson is known by
    recs.sort(key=lambda r: (str(r.get("date") or "9999"), str(r.get("text"))))
    open_ones = [r for r in recs if not r.get("promoted")]
    came_back, used = [], set()
    for i, a in enumerate(recs):
        if i in used:
            continue
        group = [a]
        for j in range(i + 1, len(recs)):
            wa, wb = words(str(a.get("text"))), words(str(recs[j].get("text")))
            if j not in used and wa and wb and len(wa & wb) / len(wa | wb) >= 0.6:
                group.append(recs[j])
                used.add(j)
        times = sum(int(r.get("seen") or 1) for r in group)
        if times > 1:
            came_back.append({"ids": [r.get("id") for r in group], "times": times, "text": a.get("text"),
                              "promoted": [r.get("promoted") for r in group if r.get("promoted")]})
    return len(open_ones), came_back


def tasks(repo):
    out = []
    for folder in ("TODO", "PARKING"):
        for p in sorted((Path(repo) / "dev" / folder).glob("T*.md")):
            text = read(p)
            fm = skill_score.split_frontmatter(text)[0] or {}
            title = re.search(r"^# (.+)$", text, re.M)
            out.append({"id": p.name[:16], "where": folder, "file": p.relative_to(repo).as_posix(),
                        "title": title.group(1) if title else p.stem,
                        "description": str(fm.get("description") or "")})
    return out


def digest(text):
    return hashlib.sha1(text.encode("utf-8")).hexdigest()[:8]


def key_of(f):
    return "%s|%s|%s|%s" % (f.get("check"), f.get("unit"), f.get("file"), f.get("key") or f.get("what"))


def partial(report_dir):
    """A record of an `--only` run: it says nothing about the other units."""
    try:
        return bool(json.loads(read(report_dir / "findings.json")).get("only"))
    except (ValueError, AttributeError):
        return False


def previous_review(repo, given, today):
    if given:
        return Path(given)
    dirs = [d for d in sorted((Path(repo) / "dev" / "quality").glob("skill-review-*"))
            if d.is_dir() and d.name < "skill-review-" + today and not partial(d)]
    return dirs[-1] if dirs else None


def compare(scan, prev, scores):
    if prev is None:
        return None
    out = {"dir": prev.name, "record": False}
    old_scores = {}
    try:
        record = json.loads(read(prev / "findings.json"))
        old_keys = set(record.get("script_keys") or [])
        units = {key.split("|")[1] for key in old_keys}
        in_scope = {k for k in old_keys if not scan.only or k.split("|")[1] in scan.only & units}
        now = {key_of(f) for f in scan.findings}
        out.update(record=True, mended=sorted(in_scope - now), still_open=sorted(in_scope & now),
                   new=sorted(now - old_keys),
                   recheck=[f for f in record.get("reviewed") or [] if not scan.only or f.get("unit") in scan.only])
        old_scores = record.get("scores") or {}
    except ValueError:
        date = re.search(r"\d{4}-\d{2}-\d{2}", prev.name)
        rel = "dev/quality/skill-scores.json"
        sha = date and git(scan.repo, "log", "-1", "--format=%H", "--until=%sT23:59:59" % date.group(0), "--",
                           rel).strip()
        try:
            old_scores = json.loads(git(scan.repo, "show", "%s:%s" % (sha, rel)) or "{}") if sha else {}
        except ValueError:
            old_scores = {}
    both = [s for s in scores if s in old_scores]
    if both:
        out["trend"] = {
            "skills_in_both": len(both),
            "mean_before": round(sum(old_scores[s] for s in both) / len(both), 1),
            "mean_now": round(sum(scores[s]["score"] for s in both) / len(both), 1),
            "fallen": {s: [old_scores[s], scores[s]["score"]] for s in both if scores[s]["score"] < old_scores[s]},
            "risen": sum(1 for s in both if scores[s]["score"] > old_scores[s])}
    return out


def scan_report(a):
    repo = Path(a.repo).resolve()
    only = [n for n in (a.only or "").split(",") if n]
    today = a.date or datetime.date.today().isoformat()
    scan = Scan(repo, only)
    unknown = sorted(set(only) - set(scan.units))
    if unknown:
        print("skills_check: no unit named %s" % ", ".join(unknown), file=sys.stderr)
        return 2
    scores, sizes, no_evals = scan.run()
    n_open, came_back = lessons([Path(a.lessons)] if a.lessons else lesson_files())
    for item in came_back:
        # the lesson's words are private: the finding names ids only, the text stays in `lessons`
        scan.add("lesson-came-back", "lessons", "ccxp-lessons.jsonl", 0,
                 "lesson %s learned %d times" % (",".join(str(i) for i in item["ids"]), item["times"]), "medium",
                 key=digest(item["text"]))
    report = {
        "date": today, "repo": str(repo), "commit": git(repo, "rev-parse", "HEAD").strip(), "only": only,
        "units": [{"name": u["name"], "kind": u["kind"], "files": len(u["files"])} for u in scan.units.values()],
        "findings": scan.findings,
        "counts": {s: sum(1 for f in scan.findings if f["severity"] == s) for s in SEVERITIES},
        "scores": scores, "sizes": sizes, "no_evals": no_evals,
        "lessons": {"open": n_open, "came_back": came_back},
        "feedback_notes": scan.feedback_notes,
        "tasks": tasks(repo),
        "previous": compare(scan, previous_review(repo, a.previous, today), scores),
        "batches": scan.batches(),
        "left_out": scan.left_out(),
    }
    emit(report, a.out)
    return 0


def emit(data, out):
    text = json.dumps(data, indent=1, ensure_ascii=False) + "\n"
    if out:
        Path(out).write_text(text, encoding="utf-8")
        print("wrote %s" % out)
    else:
        sys.stdout.write(text)


# --- gate ----------------------------------------------------------------------

def load_list(path, problems):
    try:
        data = json.loads(read(path))
    except ValueError:
        data = None
    if not isinstance(data, list) or not all(isinstance(x, dict) for x in data):
        problems.append("%s: not a JSON list of objects" % path)
        return []
    return data


def bad_location(repo, finding):
    rel, line = str(finding.get("file") or ""), finding.get("line")
    path = (repo / rel).resolve()
    if not rel or repo not in path.parents or not path.is_file():
        return "no such file"
    if not isinstance(line, int) or line < 0 or line > len(read(path).splitlines()) + 1:
        return "no such line"
    return ""


def gate(a):
    problems = []
    try:
        scan = json.loads(read(a.scan))
        repo = Path(scan["repo"]).resolve()
        found = [dict(f, finder="script") for f in scan["findings"]]
        # one finding recorded twice is one recheck
        recheck = list({f.get("id"): f for f in (scan.get("previous") or {}).get("recheck") or []}.values())
        found += [dict(f, finder="last-review") for f in recheck]
    except (ValueError, KeyError, TypeError):
        print("skills_check: %s is not the output of scan" % a.scan, file=sys.stderr)
        return 2
    unit_of = {rel: u for b in scan.get("batches") or [] for u, files in (b.get("by_unit") or {}).items()
               for rel in files}
    for path in a.findings or []:
        for f in load_list(path, problems):
            rel = str(f.get("file") or "")
            if rel:                               # the repo's own spelling: it is the record's and may be public
                rel = os.path.relpath(os.path.realpath(os.path.join(str(repo), rel)), str(repo))
                f["file"] = rel
            f["unit"] = unit_of.get(rel) or f.get("unit") or rel.split("/")[0]
            missing = [k for k in ("id", "file", "what", "proof", "severity", "finder") if not f.get(k)]
            if missing or f.get("severity") not in SEVERITIES or str(f.get("finder")) == "script":
                problems.append("%s: finding %s: %s" % (path, f.get("id"), "missing " + ", ".join(missing) if missing
                                                        else "bad severity or finder"))
                continue
            found.append(f)
    ids = [f["id"] for f in found]
    problems += ["finding id %s is used twice" % i for i in sorted({i for i in ids if ids.count(i) > 1})]
    verdicts = {}
    for path in a.verdicts or []:
        for v in load_list(path, problems):
            if v.get("id") not in ids or v.get("verdict") not in ("proven", "refuted", "unclear") or not v.get("by"):
                problems.append("%s: bad verdict for %s" % (path, v.get("id")))
                continue
            verdicts.setdefault(v["id"], []).append(v)
    kept, low, dropped, mended, open_still = {}, [], [], [], []
    for f in found:
        said = [v for v in verdicts.get(f["id"], []) if v["by"] != f["finder"]]
        old = f["finder"] == "last-review"
        if old and not said:
            problems.append("recheck finding %s has no verdict: proven (still open), refuted (mended) or unclear"
                            % f["id"])
            continue
        why = "" if f["finder"] in ("script", "last-review") else bad_location(repo, f)
        if not why and any(v["verdict"] == "refuted" for v in said):
            if old:
                mended.append(f)
                continue
            why = "refuted"
        if old and not why and not any(v["verdict"] == "proven" for v in said):
            open_still.append(f)                  # nobody could tell: it stays on the record, not in a task
            continue
        if not why and f["severity"] != "low":
            if not said:
                why = "checked only by its finder" if f["id"] in verdicts else "not checked"
            elif not any(v["verdict"] == "proven" for v in said):
                why = "not proven"
        if why:
            dropped.append({"id": f["id"], "what": f["what"], "why": why, "severity": f["severity"]})
            continue
        # a checker who proves it may also say it matters less than the finder claimed
        lower = [SEVERITIES.index(v["severity"]) for v in said
                 if v["verdict"] == "proven" and v.get("severity") in SEVERITIES]
        if lower:
            f = dict(f, severity=SEVERITIES[max(lower + [SEVERITIES.index(f["severity"])])])
        kept[f["id"]] = f
        if f["severity"] == "low":
            low.append(f["id"])
    tasks_out, existing, rest = [], [], []
    if a.groups:
        grouped = []
        groups = []
        for i, g in enumerate(load_list(a.groups, problems), 1):
            members = g.get("findings") or []
            need = ("title", "findings") if g.get("existing_task") else ("title", "cause", "findings", "wanted", "test")
            missing = [k for k in need if not g.get(k)]
            bad = [m for m in members if m not in kept]
            if missing or bad:
                problems.append("group %d: %s" % (i, "missing " + ", ".join(missing) if missing
                                                  else "not a kept finding: " + ", ".join(map(str, bad))))
                continue
            if all(kept[m]["severity"] == "low" and not any(
                    v["verdict"] == "proven" and v["by"] != kept[m]["finder"] for v in verdicts.get(m, []))
                   for m in members):
                continue                          # nothing in it is proven: listed, never a task
            grouped += members
            rank = min(SEVERITIES.index(kept[m]["severity"]) for m in members)
            groups.append(dict(g, severity=SEVERITIES[rank]))
        problems += ["finding %s is in two groups" % m for m in sorted({m for m in grouped if grouped.count(m) > 1})]
        problems += ["finding %s (%s) is in no group" % (i, f["severity"]) for i, f in kept.items()
                     if f["severity"] != "low" and i not in grouped]
        groups.sort(key=lambda g: SEVERITIES.index(g["severity"]))   # within one severity: the file's order
        for g in groups:
            if g.get("existing_task"):
                existing.append(g)
            elif len(tasks_out) < MAX_TASKS:
                tasks_out.append(g)
            else:
                rest.append(g)
        listed = [i for i in low if i not in grouped]
    else:
        listed = low
    counts = {"found": len(found), "proven": len(kept) - len(low), "low": len(low), "dropped": len(dropped),
              "mended": len(mended), "unsettled": len(open_still),
              "tasks": len(tasks_out), "lines_to_existing": len(existing), "listed_groups": len(rest),
              "listed_low": len(listed)}
    for s in SEVERITIES:
        counts[s] = sum(1 for f in kept.values() if f["severity"] == s)
    record = Path(a.record) if a.record else None
    if record and scan.get("only") and record.is_file() and not partial(record.parent):
        problems.append("%s is the record of a full run: an --only run writes its own directory" % a.record)
    emit({"counts": counts, "problems": problems, "tasks": tasks_out, "existing": existing, "rest": rest,
          "low_not_grouped": [kept[i] for i in listed], "proven": [f for f in kept.values() if f["severity"] != "low"],
          "dropped": dropped, "mended": mended, "unsettled": open_still}, a.out)
    if record and not problems:
        # no proof text in the record (it may quote this machine); the id is the same for the same finding
        def keys(items):
            rows = [dict({k: f.get(k) for k in ("unit", "file", "line", "what", "severity")},
                         id="r" + digest("%s|%s|%s" % (f.get("unit"), f.get("file"), f.get("what")))) for f in items]
            rows.sort(key=lambda r: -SEVERITIES.index(r["severity"]))     # the worst of a repeat is the one kept
            return list({r["id"]: r for r in rows}.values())

        emit({"date": scan.get("date"), "commit": scan.get("commit"), "only": scan.get("only"), "counts": counts,
              "scores": {s: v["score"] for s, v in scan.get("scores", {}).items()},
              "script_keys": sorted(key_of(f) for f in scan["findings"]),
              "reviewed": keys([f for f in kept.values() if f["finder"] != "script"] + open_still)}, a.record)
    return 1 if problems else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("scan")
    s.add_argument("--repo", default=".")
    s.add_argument("--only", help="comma-separated unit names")
    s.add_argument("--previous", help="report directory of the last review (default: the newest one)")
    s.add_argument("--lessons", help="one lessons file (default: every one under the profile dir)")
    s.add_argument("--date", help="run date YYYY-MM-DD (default: today)")
    s.add_argument("--out")
    g = sub.add_parser("gate")
    g.add_argument("--scan", required=True)
    g.add_argument("--findings", action="append")
    g.add_argument("--verdicts", action="append")
    g.add_argument("--groups")
    g.add_argument("--out")
    g.add_argument("--record", help="write the machine-readable record of this run")
    a = ap.parse_args(argv)
    return scan_report(a) if a.cmd == "scan" else gate(a)


if __name__ == "__main__":
    sys.exit(main())
