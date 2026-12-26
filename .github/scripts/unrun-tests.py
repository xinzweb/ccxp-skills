#!/usr/bin/env python3
"""Print the test files that no job behind the all-tests check runs. Exit 1 if there is one.

Usage: unrun-tests.py [repo-root]

A test file is known by its name (*.bats, test_*.py, *_test.py, *.test.ts and the like, *_test.go);
tests/fixtures/ holds test data, not tests. It counts as run when a job that all-tests needs:
  bats    calls bats-shard.sh and one of its shards lists the file
  python  runs `python3 <path>`
  ts      runs `claude plugin test .` (it finds *.test.ts and *.test.tsx)
  go      runs `cd <dir> && ... go test ./...` with the file under <dir>
(T20261226-408699)
"""
import os
import re
import subprocess
import sys

import yaml

TEST_NAME = re.compile(r"(\.bats|(^|/)test_[^/]*\.py|_test\.(py|go)|\.(test|spec)\.[cm]?[jt]sx?)$")


def unrun(root):
    with open(os.path.join(root, ".github/workflows/tests.yml"), encoding="utf-8") as handle:
        jobs = yaml.safe_load(handle)["jobs"]
    needed = [jobs[name] for name in jobs["all-tests"]["needs"]]
    commands, shard_files = [], set()
    for job in needed:
        runs = "\n".join(step.get("run", "") for step in job.get("steps", []))
        runs = "\n".join(line for line in runs.splitlines() if not line.lstrip().startswith("#"))
        commands.append(runs)
        if "bats-shard.sh" in runs:
            shards = job["strategy"]["matrix"]["shard"]
            for shard in shards:
                shard_files.update(subprocess.run(
                    ["bash", ".github/scripts/bats-shard.sh", str(shard), str(len(shards))],
                    cwd=root, check=True, capture_output=True, text=True).stdout.split())
    text = "\n".join(commands)
    python = set(re.findall(r"\bpython3?\s+(\S+\.py)\b", text))
    plugin_test = bool(re.search(r"\bclaude plugin test \.", text))
    go_dirs = re.findall(r"\bcd\s+(\S+)\s+&&[^\n]*\bgo test \./\.\.\.", text)

    def is_run(path):
        if path.endswith(".bats"):
            return path in shard_files
        if path.endswith(".py"):
            return path in python
        if path.endswith((".test.ts", ".test.tsx")):
            return plugin_test
        if path.endswith("_test.go"):
            return any(path.startswith(d.rstrip("/") + "/") for d in go_dirs)
        return False

    tracked = subprocess.run(["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard"],
                             check=True, capture_output=True, text=True).stdout.splitlines()
    return [p for p in tracked
            if TEST_NAME.search(p) and not p.startswith("tests/fixtures/") and not is_run(p)]


def main(argv):
    missing = unrun(argv[0] if argv else ".")
    for path in missing:
        print(f"no job runs this test file: {path}")
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
