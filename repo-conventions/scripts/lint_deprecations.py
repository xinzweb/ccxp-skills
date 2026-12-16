#!/usr/bin/env python3
"""Check the deprecations registry `dev/DEPRECATIONS.md` (T20261215-208108).

The registry (rules: `upgrades.md`) is one markdown table, columns in this order:
id, what, kind, use instead, since, remove in, removal task, gate. This lint fails on:

- a malformed table, row or duplicate id; a `kind` outside name/status-value/key/behaviour;
- `since` that is neither `next` nor a version at or below `.claude-plugin/plugin.json`;
- `remove in` that is neither `next MAJOR` nor an `X.0.0` version;
- a `removal task` with no file in `dev/TODO/` or `dev/PARKING/`;
- an alias skill (description `Use when the user types /<name>: deprecated alias ...`)
  that no `name` row names, and a backticked skill name in a `name` row's `what` that is
  no longer a skill directory (tokens with `/`, `.` or `_` are never candidates);
- a removal that is too early: only for a row whose `remove in` is at or below the plugin
  version, it needs at least one release tag strictly between `since` and `remove in`
  (skipped when no tags are available; the general check is the release checklist).

No registry file and no alias skill: nothing to check, exit 0. Modes: ``--all [root]``.
Exit 1 on any finding.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

COLUMNS = ["id", "what", "kind", "use instead", "since", "remove in", "removal task", "gate"]
KINDS = {"name", "status-value", "key", "behaviour"}
REGISTRY = Path("dev") / "DEPRECATIONS.md"
_ID = re.compile(r"^[a-z][a-z0-9-]*$")
_VERSION = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
_TASK = re.compile(r"^T\d{8}-\d{6}$")
_ALIAS_DESC = re.compile(r"""description:\s*["']?Use when the user types /([a-z][a-z0-9-]*): deprecated alias""")
_TICKS = re.compile(r"`([^`]+)`")
_SKILL_TOKEN = re.compile(r"^[a-z][a-z0-9-]*$")


def version_tuple(text):
    m = _VERSION.match(text.strip())
    return tuple(int(x) for x in m.groups()) if m else None


def _cells(line):
    parts = [c.strip() for c in line.strip().strip("|").split("|")]
    return parts


def parse_registry(text):
    """Return (rows, errors). A row is a dict by column name plus `_line`."""
    lines = text.split("\n")
    errors, rows = [], []
    start = None
    for i, line in enumerate(lines):
        if line.lstrip().startswith("|") and _cells(line)[:1] and _cells(line)[0].lower() == "id":
            start = i
            break
    if start is None:
        return [], ["no registry table found (a header row starting with `| id |`)"]
    header = [c.lower() for c in _cells(lines[start])]
    if header != COLUMNS:
        errors.append(f"registry columns must be exactly: {' | '.join(COLUMNS)}")
        return [], errors
    i = start + 2  # skip the separator row
    while i < len(lines) and lines[i].lstrip().startswith("|"):
        cells = _cells(lines[i])
        if len(cells) != len(COLUMNS):
            errors.append(f"line {i + 1}: row has {len(cells)} cells, expected {len(COLUMNS)} (8 cells)")
        else:
            row = dict(zip(COLUMNS, cells))
            row["_line"] = i + 1
            rows.append(row)
        i += 1
    return rows, errors


def plugin_version(root):
    p = Path(root) / ".claude-plugin" / "plugin.json"
    try:
        return version_tuple(json.loads(p.read_text(encoding="utf-8")).get("version", ""))
    except (OSError, ValueError):
        return None


def git_tags(root):
    """Release versions from `git tag` (`...v<X.Y.Z>` tags), or None when git has none."""
    try:
        out = subprocess.run(["git", "-C", str(root), "tag", "--list"], capture_output=True,
                             text=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    versions = []
    for t in out.split():
        m = re.search(r"v?(\d+\.\d+\.\d+)$", t)
        if m:
            versions.append(m.group(1))
    return versions or None


def task_exists(root, task_id):
    for d in ("TODO", "PARKING"):
        if list((Path(root) / "dev" / d).glob(f"{task_id}-*.md")):
            return True
    return False


def alias_skills(root):
    names = set()
    for skill in sorted(Path(root).glob("*/SKILL.md")):
        try:
            head = skill.read_text(encoding="utf-8").split("\n---", 2)[0]
        except OSError:
            continue
        m = _ALIAS_DESC.search(head)
        if m and m.group(1) == skill.parent.name:
            names.add(m.group(1))
    return names


def _word_in(name, text):
    return re.search(rf"(?<![\w-]){re.escape(name)}(?![\w-])", text) is not None


def lint_root(root, tags=None):
    """Return the findings (strings) for the repo at `root`; `tags` is a list of version strings."""
    root = Path(root)
    findings = []
    aliases = alias_skills(root)
    reg = root / REGISTRY
    if not reg.is_file():
        return [f"alias skill '{a}' has no registry row ({REGISTRY} is missing)" for a in sorted(aliases)]
    rows, errors = parse_registry(reg.read_text(encoding="utf-8"))
    findings += errors
    plugin = plugin_version(root)
    tag_versions = sorted(v for v in (version_tuple(t) for t in (tags or [])) if v)
    seen = set()
    for r in rows:
        rid, where = r["id"], f"row '{r['id']}'"
        if not _ID.match(rid):
            findings.append(f"{where}: id must be a lowercase slug")
        if rid in seen:
            findings.append(f"{where}: duplicate id")
        seen.add(rid)
        if r["kind"] not in KINDS:
            findings.append(f"{where}: kind '{r['kind']}' must be one of {', '.join(sorted(KINDS))}")
        since = version_tuple(r["since"])
        if r["since"] != "next":
            if since is None:
                findings.append(f"{where}: since '{r['since']}' must be `next` or a version")
            elif plugin and since > plugin:
                findings.append(f"{where}: since {r['since']} is newer than the plugin version")
        rem = version_tuple(r["remove in"])
        if r["remove in"] != "next MAJOR":
            if rem is None or rem[1] != 0 or rem[2] != 0:
                findings.append(f"{where}: remove in '{r['remove in']}' must be `next MAJOR` or an X.0.0 version")
        if not _TASK.match(r["removal task"]) or not task_exists(root, r["removal task"]):
            findings.append(f"{where}: removal task '{r['removal task']}' not found in dev/TODO or dev/PARKING")
        if rem and since and plugin and rem <= plugin and tag_versions:
            if not any(since < t < rem for t in tag_versions):
                findings.append(f"{where}: removal in {r['remove in']} is too early: "
                                f"no release between {r['since']} and it")
        if r["kind"] == "name":
            for tok in _TICKS.findall(r["what"]):
                if _SKILL_TOKEN.match(tok) and not (root / tok / "SKILL.md").is_file():
                    findings.append(f"{where}: names skill '{tok}', which is no longer a skill directory")
    name_text = " ".join(r["what"] for r in rows if r["kind"] == "name")
    for a in sorted(aliases):
        if not _word_in(a, name_text):
            findings.append(f"alias skill '{a}' is in no `name` row of {REGISTRY}")
    return findings


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--all", action="store_true", help="check the whole repo (the only mode)")
    ap.add_argument("root", nargs="?", default=".", help="repo root (default .)")
    args = ap.parse_args(argv)
    root = Path(args.root)
    tags = git_tags(root)
    findings = lint_root(root, tags=tags)
    note = "" if tags else " (no release tags: too-early check skipped)"
    if findings:
        for f in findings:
            print(f"❌ {f}")
        print(f"\n❌ {len(findings)} registry finding(s); rules: upgrades.md")
        return 1
    print(f"✅ deprecations registry ok{note}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
