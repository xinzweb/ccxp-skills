#!/usr/bin/env python3
"""Block new uses of deprecated skill names (T20261212-136834, T20261217-108227).

The eight task skills (`/new-task`, `/migrate-task`, `/to-task`, `/todo`, `/top`,
`/bottom`, `/stage`, `/claim`) became verbs of one router, `/task <verb>` (old names
removed in 8.0.0), and `/repo-conventions` became `/repo conventions` (old name removed
in 10.0.0). The skills renamed into two tiers (T20261220-277266: `/address-pr` became
`/pr address`, and so on) stay as deprecated aliases until 12.0.0. This lint fails on any new use of an old name, and the
message names the replacement.

Seven verb words of that router (`stage`, `top`, `bottom`, `track`, `release`, `hub`,
`migrate`) are aliases of the newer verbs until the next major release
(T20270101-134018): the lint fails on a new `/task <old word>` the same way.

- A replacement that ends in `<verb>` keeps the word that followed the old name
  (`/customer-support triage` gives `/support triage`).
- A name that is also a new router (`/slack`) is `ALLOWED_NEXT`: it is fine when the next
  word is one of its verbs, and flagged otherwise.

- Matches the slash-name only as a command: not preceded by a word character,
  `/`, `.`, `-` or `~` (so `/tmp/top`, `a/stage/b`, `dev/TODO/`, `../todo/SKILL.md`
  are paths, not commands) and not followed by a word character, `-`, `/` or a
  file extension (`/topic`, `/todo-next.sh`, `/top.sh`).
- The allowlist is DATA, not logic: `task_aliases_exempt.json` next to this file.
  Each entry carries a `why`; entries that are temporary carry `remove_by` (the
  task that deletes them). Edit that file, never this one, to add or drop an exemption.

Modes: ``--all [root]`` (every tracked file; wired into CI) and
``--changed FILE... [--root DIR]`` (only those files). Exit 1 on any finding.
"""
import argparse
import fnmatch
import json
import re
import subprocess
import sys
from pathlib import Path

EXEMPT_FILE = Path(__file__).with_name("task_aliases_exempt.json")

REPLACEMENTS = {
    "new-task": "/task new",
    "migrate-task": "/task send",
    "to-task": "/task new <link>",
    "todo": "/task list",
    "top": "/task queue <id> top",
    "bottom": "/task queue <id> bottom",
    "stage": "/task queue",
    "claim": "/task claim",
    "repo-conventions": "/repo conventions",
    # two-tier rename (T20261220-277266), one block per family
    "address-pr": "/pr address",
    "gcpr": "/pr land",
    "land": "/pr land",
    "cleanup-branch": "/pr cleanup",
    "labrun-rca": "/ci alert",
    "nightly-rca": "/ci nightly",
    "nightly-check": "/ci check",
    "email-triage": "/mail triage",
    "inbox-clean": "/mail clean",
    "slack": "/slack send",
    "slack-check-reply": "/slack replies",
    "design-score": "/check design",
    "quality-probe": "/check probe",
    "secrets-check": "/check secrets",
    "proof-read": "/check docs",
    "verification-before-completion": "/check done",
    "customer-support": "/support <verb>",
    "verify-site": "/site verify",
    "memory-to-skill": "/memory distill",
    "translate-patent": "/translate patent",
    "1password-env-setup": "/env setup",
    "help-net": "/net help",
    "biz-review": "/biz review",
    "diagnosing-bugs": "/diagnose",
}

# Old names that are also a router now: allowed when the next word is one of the verbs.
ALLOWED_NEXT = {"slack": {"send", "replies"}}

# Old verb words of the `/task` router, aliases until the next major release (T20270101-134018).
VERBS = {
    "stage": "/task queue",
    "top": "/task queue <id> top",
    "bottom": "/task queue <id> bottom",
    "track": "/task new <link>",
    "release": "/task claim release",
    "hub": "/task list --hub",
    "migrate": "/task send",
}

_OLD = re.compile(
    r"(?<![\w/.\-~])/(" + "|".join(REPLACEMENTS) + r")(?![\w/\-])(?!\.\w)"
)
_OLD_VERB = re.compile(
    r"(?<![\w/.\-~])/(?:ccxp-skills:)?task[ \t]+(" + "|".join(VERBS) + r")(?![\w/\-])(?!\.\w)"
)
_TODO_VERBS = {"list", "next", "sweep"}


class Finding:
    def __init__(self, name, line, rest=""):
        self.name = name
        self.line = line
        self.rest = rest

    def replacement(self):
        if self.name.startswith("task "):
            return VERBS[self.name[len("task "):]]
        word = self.rest.split()[0].strip("`.,;:)\"'") if self.rest.split() else ""
        if REPLACEMENTS[self.name].endswith("<verb>") and word:
            return REPLACEMENTS[self.name][:-len("<verb>")] + word
        if self.name == "todo" and word in _TODO_VERBS:
            return f"/task {word}"
        if self.name == "todo" and word == "hub":
            return "/task list --hub"
        if self.name == "claim" and word == "release":
            return "/task claim release"
        return REPLACEMENTS[self.name]

    def message(self):
        kind = "old /task verb" if self.name.startswith("task ") else "old skill name"
        return f"/{self.name} is an {kind}, use {self.replacement()}"


class Exemptions:
    def __init__(self, data):
        self.paths = list(data.get("paths", []))
        self.line_markers = list(data.get("line_markers", []))
        for kind, key, entries in (("paths", "glob", self.paths),
                                   ("line_markers", "text", self.line_markers)):
            for e in entries:
                if not e.get(key) or not str(e.get("why", "")).strip():
                    raise ValueError(f"{kind} entry needs '{key}' and a non-empty 'why': {e!r}")

    def path_exempt(self, rel):
        return any(glob_match(e["glob"], rel) for e in self.paths)

    def line_exempt(self, line):
        return any(e["text"] in line for e in self.line_markers)


def glob_match(pattern, rel):
    if pattern.endswith("/**"):
        return rel.startswith(pattern[:-2])
    return fnmatch.fnmatchcase(rel, pattern)


def load_exemptions(path=EXEMPT_FILE):
    return Exemptions(json.loads(Path(path).read_text(encoding="utf-8")))


def find_old_names(text):
    found = []
    for n, line in enumerate(text.split("\n"), 1):
        for m in _OLD.finditer(line):
            rest = line[m.end():]
            nm = re.match(r"\s+([a-z][a-z-]*)(?![\w.])", rest)
            if nm and nm.group(1) in ALLOWED_NEXT.get(m.group(1), ()):
                continue
            found.append(Finding(m.group(1), n, rest))
        for m in _OLD_VERB.finditer(line):
            found.append(Finding(f"task {m.group(1)}", n, line[m.end():]))
    return found


def lint_text(text, exemptions):
    lines = text.split("\n")
    return [f for f in find_old_names(text)
            if not exemptions.line_exempt(lines[f.line - 1])]


def tracked_files(root):
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-z"],
                         capture_output=True, text=True, check=True).stdout
    return [r for r in out.split("\0") if r]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--all", action="store_true", help="scan every tracked file under root")
    g.add_argument("--changed", nargs="*", metavar="FILE", help="scan only these files")
    ap.add_argument("--root", default=None, help="repo root for --changed (default .)")
    ap.add_argument("root_pos", nargs="?", default=None, help="repo root for --all (default .)")
    args = ap.parse_args(argv)

    root = Path(args.root or args.root_pos or ".")
    exemptions = load_exemptions()
    rels = [r for r in args.changed] if args.changed is not None else tracked_files(root)

    total = scanned = 0
    for rel in rels:
        rel = Path(rel).as_posix()
        f = root / rel
        if exemptions.path_exempt(rel) or not f.is_file():
            continue
        try:
            text = f.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        scanned += 1
        for finding in lint_text(text, exemptions):
            print(f"❌ {rel}:{finding.line}: {finding.message()}")
            total += 1
    if total:
        print(f"\n❌ {total} old skill name(s); allowlist: {EXEMPT_FILE.name}")
        return 1
    print(f"✅ no old skill names — {scanned} file(s) scanned, "
          f"{len(exemptions.paths)} path exemption(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
