#!/usr/bin/env python3
"""job-route: the lane of each job class, decided by this table and not by a reminder (T20261226-712038).

  job-route.py classes                                      the table: class, lane, what
  job-route.py gate --ledger <f> <n> [--class <c>] [--no-local]   before a dispatch (ledger.sh start, queue add)
  job-route.py summary                                      the routing lines of the scorecard

The gate is on where the local lane is set up (off: CCXP_ROUTE=0, or "route": false in the lane's config). In AMBER and RED:
  no class        refused
  local class     refused until one local try for this job was made and checked (local-job.py run --for <n>; code-small:
                  local-code.py run --for <n>); a try the lane could not serve (busy, memory, server down) counts, so a
                  job never waits for the lane. code-small passes like a Claude class where local coding is switched off
  script class    refused: a command answers, no model job is needed
  claude class    passes; --no-local says that no part can go local, and is counted
  --no-local with a local or script class is refused: a reason does not open those.
Every dispatch adds one line (class, lane, outcome; no title, no reason) to route.jsonl in the lane's state folder.

Exit: 0 pass, 3 unknown class, 4 refused, 10 the gate is off.
"""
import argparse
import collections
import datetime
import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
LOCAL_JOB = os.path.join(HERE, "local-job.py")
USAGE_MODE = os.path.join(HERE, "usage-mode.sh")
KEEP_DAYS = 14
PRUNE_BYTES = 200_000

# The short fixed list. The words are pick-model.sh's kinds, so the dispatcher uses one word for both.
CLASSES = (
    ("lookup", "local", "find one fact in a folder and name the file and line"),
    ("extract", "local", "the same fields from a few small files, as JSON"),
    ("picture", "local", "closed questions about image files"),
    ("batch", "local", "one extraction over many files or a long text"),
    ("code-small", "local", "a change of at most 3 files that a test failing now can judge; no refused path"),
    ("status-probe", "script", "the state of a PR, run, task or job: a command answers (gh, ledger.sh show)"),
    ("code", "claude", "write or change code, tests or scripts"),
    ("review", "claude", "review a change or a design"),
    ("research", "claude", "the web or many sources"),
    ("design", "claude", "design or planning"),
    ("debug", "claude", "find why something fails"),
    ("rca", "claude", "root cause of a failed run"),
    ("docs", "claude", "write documents, messages, summaries of long text"),
    ("record-answers", "claude", "put answers into files"),
    ("ops", "claude", "release, migration, hooks, secrets, a merge, machine state"),
    ("advice", "claude", "law, money, health"),
)
LANES = {name: lane for name, lane, _ in CLASSES}
# what local-job.py run asks for on top, by kind
NEEDS = {"extract": " --expect <number of items>", "picture": " --file <image>", "batch": " --file <text-file>"}


def local_job():
    spec = importlib.util.spec_from_file_location("local_job", LOCAL_JOB)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def usage_mode():
    try:
        out = subprocess.run(["bash", USAGE_MODE, "--no-write"], capture_output=True, text=True, timeout=20)
        return out.stdout.strip() if out.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""   # no cap without a reading, as for the job cap


def read_try(ledger, job):
    """What local-job.py run --for wrote for this job: {"kind", "state", "by"}, else None."""
    try:
        with open(os.path.join(ledger + ".tries", "%d.json" % job), encoding="utf-8") as fh:
            record = json.load(fh)
        return record if record.get("state") in ("passed", "failed", "unclear", "unavailable") else None
    except (OSError, ValueError, AttributeError):
        return None


def log_path(lane):
    return os.path.join(lane.state_dir(), "route.jsonl")


def read_log(path, days=KEEP_DAYS):
    since = time.time() - days * 86400
    rows = []
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                try:
                    row = json.loads(line)
                    if row["ts"] >= since:
                        rows.append(row)
                except (ValueError, KeyError, TypeError):
                    continue
    except OSError:
        pass
    return rows


def job_key(ledger, job):
    return "%s#%d" % (hashlib.sha256(os.path.realpath(ledger).encode()).hexdigest()[:8], job)


def write_row(lane, row):
    """One line of the route log. Never fails the gate."""
    try:
        path = log_path(lane)
        os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
        if os.path.exists(path) and os.path.getsize(path) > PRUNE_BYTES:
            lane.write_private(path, "".join(json.dumps(r) + "\n" for r in read_log(path)))
        with os.fdopen(os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600), "a", encoding="utf-8") as fh:
            fh.write(json.dumps(row) + "\n")
    except OSError:
        pass


def note(lane, ledger, job, klass, mode, result, tried, no_local):
    write_row(lane, {"ts": int(time.time()), "day": datetime.date.today().isoformat(), "job": job_key(ledger, job),
                     "class": klass or "", "lane": LANES.get(klass, ""), "mode": mode, "result": result,
                     "try": tried["state"] if tried else "", "no_local": bool(no_local)})


def started(args):
    """A job that was queued has started: from now on it counts as a Claude job (the HUD's share of local jobs). Nothing
    where its last line is not "queued"."""
    lane = local_job()
    key = job_key(args.ledger, args.job)
    last = next((r for r in reversed(read_log(log_path(lane))) if r.get("job") == key and r.get("result") != "refused"), None)
    if last and last.get("result") == "queued":
        write_row(lane, {**last, "ts": int(time.time()), "day": datetime.date.today().isoformat(), "result": "claude"})
    return 0


def how_to_try(job, klass):
    if klass == "code-small":
        return ("  python3 %s run --for %d --dir <repo> --task <task-file> --file <file-to-change> --test \"<runner and "
                "a test failing now>\"\n" % (os.path.join(HERE, "local-code.py"), job))
    return ("  echo \"<question>\" | python3 %s run --for %d --kind %s --dir <folder> --title \"<3-5 words>\" "
            "--checks <checks-file>%s\n" % (LOCAL_JOB, job, klass, NEEDS.get(klass, "")))


def refusal(job, klass, mode, tried, no_local, off=()):
    """Why this dispatch may not start yet, or None. off: local classes that are switched off and so pass."""
    if not klass:
        groups = [" ".join(name for name, lane, _ in CLASSES if lane == wanted) for wanted in ("local", "script", "claude")]
        return ("r%d needs a job class in %s; the script picks the lane. Add --class <c>: local first: %s; script: %s; "
                "Claude: %s" % (job, mode, *groups))
    lane = "claude" if klass in off else LANES[klass]
    if no_local and lane != "claude":
        return "r%d is class %s (%s lane): --no-local opens only a Claude class" % (job, klass, lane)
    if lane == "script":
        return ("r%d is class %s, which is script work: run the command yourself (gh pr checks, ledger.sh show), no "
                "model job. A job that has to judge the answer has the class of that judgment" % (job, klass))
    if lane == "local" and not (tried and tried.get("kind") == klass):
        return ("r%d is class %s, which goes to the local lane first in %s. Make one try, then dispatch again:\n%s"
                "  A try that passes or fails opens the start, and so does a lane that is busy or down."
                % (job, klass, mode, how_to_try(job, klass)))
    return None


def gate(args, stderr):
    if args.klass and args.klass not in LANES:
        print("ledger: unknown job class: %s (one of: %s)" % (args.klass[:40], " ".join(LANES)), file=stderr)
        return 3
    lane = local_job()
    if lane.switched_off("route", "the routing gate", stderr):
        return 10
    mode = usage_mode()
    tried = read_try(args.ledger, args.job)
    why = None
    if mode in ("AMBER", "RED"):
        off = ("code-small",) if args.klass == "code-small" and lane.switched_off("code", "local coding", stderr) else ()
        why = refusal(args.job, args.klass, mode, tried, args.no_local, off)
    result = "refused" if why else "queued" if args.queued else "claude"
    note(lane, args.ledger, args.job, args.klass, mode, result, tried, args.no_local)
    if why:
        print("ledger: refused: " + why, file=stderr)
        return 4
    return 0


def summary(stdout):
    rows = read_log(log_path(local_job()))
    if not rows:
        return 0
    sent = list({r["job"]: r for r in rows if r.get("result") in ("claude", "queued")}.values())
    classes = collections.Counter(r.get("class") or "none" for r in sent)
    tries = collections.Counter(r["try"] for r in sent if r.get("try"))
    print("routing, last %d days: %d job(s) to Claude%s" % (
        KEEP_DAYS, len(sent), " (%s)" % ", ".join("%s %d" % c for c in classes.most_common()) if sent else ""), file=stdout)
    print("  local try first: %d%s; overrides with --no-local: %d; refused: %d" % (
        sum(tries.values()), " (%s)" % ", ".join("%s %d" % t for t in sorted(tries.items())) if tries else "",
        sum(bool(r.get("no_local")) for r in sent), sum(r.get("result") == "refused" for r in rows)), file=stdout)
    return 0


def main(argv=None, stdout=None, stderr=None):
    stdout, stderr = stdout or sys.stdout, stderr or sys.stderr
    p = argparse.ArgumentParser(prog="job-route")
    sub = p.add_subparsers(dest="command", required=True)
    sub.add_parser("classes")
    sub.add_parser("summary")
    g = sub.add_parser("gate")
    g.add_argument("--ledger", required=True)
    g.add_argument("job", type=int)
    g.add_argument("--class", dest="klass", default="")
    g.add_argument("--no-local", action="store_true")
    g.add_argument("--queued", action="store_true")
    s = sub.add_parser("started")
    s.add_argument("--ledger", required=True)
    s.add_argument("job", type=int)
    args = p.parse_args(argv)
    if args.command == "classes":
        for row in CLASSES:
            print("%-15s %-7s %s" % row, file=stdout)
        return 0
    if args.command == "summary":
        return summary(stdout)
    if args.command == "started":
        return started(args)
    return gate(args, stderr)


if __name__ == "__main__":
    sys.exit(main())
