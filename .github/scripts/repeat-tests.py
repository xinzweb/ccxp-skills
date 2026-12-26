#!/usr/bin/env python3
"""Run new and changed bats files again and again under load, to catch an unreliable test before the merge.

Usage: repeat-tests.py [--base REF] [--budget SECONDS] [--min-passes N] [--max-passes N] [--jobs N] [file...]

Run from the repo root. With no file, the files come from what HEAD changes against REF (default
HEAD^1, the base of a PR's merge commit): first the bats files that are new or changed, then the
bats files that name a changed script.

Each pass runs one file with `bats --jobs N`; a file with fewer than N tests gets busy loops for
the rest, so a small file runs on a loaded machine too. The changed tests come first; the time budget
is shared by time, not by pass count, until each file has --min-passes, then up to --max-passes. A
changed test gets at least one pass even when the budget is used up.

One failing pass ends the run with exit 1. Nothing is retried. (T20261226-408699)
"""
import argparse
import os
import re
import subprocess
import sys
import time

SUITE = re.compile(r"^(tests|_docs|_slack)/[^/]+\.bats$")
PASS_LIMIT = 900  # seconds; a pass that takes longer hangs


def git(*args):
    return subprocess.run(["git", "-c", "core.quotePath=false", *args],
                          check=True, capture_output=True, text=True).stdout.splitlines()


def is_script(path):
    if path.endswith((".md", ".bats")) or path.startswith("dev/"):
        return False
    return path.endswith((".sh", ".py")) or "/scripts/" in "/" + path


def names(text, script):
    """Does a test file name this script: by its path, or by its file name next to its top folder
    (tests often write "$SCRIPTS/name.sh")?"""
    if script in text:
        return True
    top, name = script.split("/", 1)[0], os.path.basename(script)
    return top != name and top in text and re.search(rf"(?<![\w.-]){re.escape(name)}(?![\w-])", text) is not None


def pick(base):
    """[(tier, file)]: tier 1 = changed bats files, tier 2 = bats files that name a changed script."""
    changed = git("diff", "--name-only", "--no-renames", "--diff-filter=d", base, "HEAD", "--")
    direct = [p for p in changed if SUITE.match(p)]
    scripts = [p for p in changed if is_script(p)]
    related = []
    for path in git("ls-files", "--", "tests/*.bats", "_docs/*.bats", "_slack/*.bats") if scripts else []:
        if path in direct:
            continue
        with open(path, encoding="utf-8", errors="replace") as handle:
            text = handle.read()
        if any(names(text, script) for script in scripts):
            related.append(path)
    return [(1, p) for p in direct] + [(2, p) for p in related]


def count_tests(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return sum(1 for line in handle if line.startswith("@test"))


def run_pass(path, jobs):
    """One run of one file under load. Returns (ok, output, seconds)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("BATS_", "BASH_FUNC_bats"))}
    env.update(CI="true", BATS_JOBS=str(jobs), BATS_JOBS_FORCE="1")
    runner = os.path.join(os.path.dirname(os.path.abspath(__file__)), "run-bats.sh")
    hogs = []
    start = time.monotonic()
    try:
        for _ in range(max(0, jobs - count_tests(path))):
            hogs.append(subprocess.Popen([sys.executable, "-c", "while True: pass"]))
        done = subprocess.run(["bash", runner, path], env=env, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=PASS_LIMIT, errors="replace", text=True)
        ok, output = done.returncode == 0, done.stdout
    except subprocess.TimeoutExpired as hung:
        out = hung.stdout or b""
        ok, output = False, (out.decode(errors="replace") if isinstance(out, bytes) else out) + \
            f"\nrepeat-tests: the pass did not end within {PASS_LIMIT} s\n"
    finally:
        for hog in hogs:
            hog.kill()
            hog.wait()
    return ok, output, time.monotonic() - start


def choose(files, passes, spent, last, left, min_passes, max_passes):
    """The file for the next pass, or None at the end. A changed test with no pass yet always runs;
    another pass needs time left for it. Files still under min_passes come first (changed tests
    before the rest), and among equals the one that has used the least time: so the budget is shared
    by time, and a quick file gets many passes while a slow one gets few."""
    ready = [(tier, i, path) for i, (tier, path) in enumerate(files)
             if passes[path] < max_passes
             and ((tier == 1 and not passes[path]) or (left > 0 and last[path] <= left))]
    if not ready:
        return None
    return min(ready, key=lambda item: (
        2 if passes[item[2]] >= min_passes else item[0] - 1, spent[item[2]], item[1]))[2]


def repeat(files, args):
    passes = {path: 0 for _, path in files}
    spent = dict.fromkeys(passes, 0.0)
    last = dict.fromkeys(passes, 0.0)
    start = time.monotonic()
    while True:
        left = args.budget - (time.monotonic() - start)
        path = choose(files, passes, spent, last, left, args.min_passes, args.max_passes)
        if path is None:
            break
        ok, output, last[path] = run_pass(path, args.jobs)
        passes[path] += 1
        spent[path] += last[path]
        if not ok:
            lines = output.splitlines()
            print(f"repeat-tests: FAILED on pass {passes[path]} of {path} (--jobs {args.jobs}). "
                  "One failure is a failure: fix the test or the program, do not rerun.")
            print("\n".join(lines if len(lines) <= 300 else [line for line in lines[:-200]
                  if line.startswith("not ok")] + ["..."] + lines[-200:]))
            print(f"::error file={path}::failed on pass {passes[path]} of the repeat run")
            return 1
        if passes[path] == 1 or passes[path] % 10 == 0:
            print(f"repeat-tests: {path}: pass {passes[path]} ok ({last[path]:.1f} s)", flush=True)
    print(f"repeat-tests: no failure in {time.monotonic() - start:.0f} s")
    for tier, path in files:
        short = "" if passes[path] >= args.min_passes else f"  (under {args.min_passes}: time budget)"
        kind = "changed test" if tier == 1 else "names a changed script"
        print(f"  {passes[path]:3d} passes  {path}  [{kind}]{short}")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", default="HEAD^1")
    parser.add_argument("--budget", type=float, default=300)
    parser.add_argument("--min-passes", type=int, default=20)
    parser.add_argument("--max-passes", type=int, default=200)
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("files", nargs="*")
    args = parser.parse_args(argv)
    files = [(1, path) for path in args.files] or pick(args.base)
    if not files:
        print("repeat-tests: no new or changed bats file, and no bats file names a changed script")
        return 0
    return repeat(files, args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
