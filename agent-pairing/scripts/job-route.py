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
  reading class   (docs research record-answers review: claude classes whose work includes reading material) passes
                  with one local step made for this job (local-job.py run --for <n>: extract, picture, batch, lookup;
                  whatever came of it) or with --no-local; refused with neither, and the refusal names the steps
                  (T20261227-136118)
  --no-local with a local or script class is refused: a reason does not open those.
Every dispatch adds one line (class, lane, outcome, cause; no title, no reason) to route.jsonl in the lane's state
folder. The cause is one word of local-job.py's CAUSES.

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
STEPS = ("extract", "picture", "batch", "lookup")   # the local kinds that can be a step of a Claude job
STATES = ("passed", "failed", "unclear", "unavailable", "refused")   # of a try, the best first
# the claude classes whose work includes reading material, and the steps that fit each
READS = {
    "docs": (("extract", "the facts from the source files"),
             ("batch", "a list of captions or entries; a first comparison of quotes with their sources"),
             ("lookup", "the place of one fact"), ("picture", "closed questions about the figures")),
    "research": (("batch", "what each saved page or note says on the question"),
                 ("extract", "the same fields from each source file"), ("lookup", "one fact in the saved material")),
    "record-answers": (("extract", "the answers in the source files as JSON"),
                       ("lookup", "the place each answer goes"), ("batch", "every answer in a long text")),
    "review": (("batch", "every changed name or message in a saved diff"), ("lookup", "one fact the change depends on"),
               ("extract", "the same fields from the changed files"), ("picture", "closed questions about screenshots")),
}
# why an unavailable lane could not serve: busy now, else off or down
BUSY = ("no-slot", "memory", "busy", "context", "other-model")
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
    """What local-job.py run --for wrote for this job: {"kind", "state", "why", "by"} of the last one and "kinds" with
    every kind's, else None."""
    try:
        with open(os.path.join(ledger + ".tries", "%d.json" % job), encoding="utf-8") as fh:
            record = json.load(fh)
        return record if record.get("state") in STATES else None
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


def try_for(tried, klass):
    """The try that counts for a class, or None: the best of its steps for a reading class; for a local class the try of
    its own kind, where a refused file does not count."""
    if not tried:
        return None
    kinds = tried.get("kinds")
    if not isinstance(kinds, dict):
        kinds = {tried.get("kind"): tried}
    kinds = {kind: t for kind, t in kinds.items() if isinstance(t, dict) and t.get("state") in STATES}
    if klass in READS:
        return min((kinds[k] for k in STEPS if k in kinds), key=lambda t: STATES.index(t["state"]), default=None)
    own = kinds.get(klass)
    return own if own and own["state"] != "refused" else None


def cause_of(klass, mode, tried, off):
    """Why a dispatch that passed goes to a Claude model: one word of local-job.py's CAUSES."""
    if mode not in ("AMBER", "RED"):
        return "green"
    if klass in off:
        return "lane-off"
    mine = try_for(tried, klass)
    if mine:
        state = mine["state"]
        if state == "passed":
            return "class" if klass in READS else "local-passed"
        if state == "unavailable":
            return "lane-busy" if mine.get("why") in BUSY else "lane-off"
        return "step-refused" if state == "refused" else "local-failed"
    return "no-local-step" if klass in READS else "class"


def note(lane, ledger, job, klass, mode, result, tried, no_local, cause):
    tried = try_for(tried, klass) or tried
    write_row(lane, {"ts": int(time.time()), "day": datetime.date.today().isoformat(), "job": job_key(ledger, job),
                     "class": klass or "", "lane": LANES.get(klass, ""), "mode": mode, "result": result,
                     "try": tried["state"] if tried else "", "no_local": bool(no_local), "cause": cause})


def started(args):
    """A job that was queued has started: from now on it counts as a Claude job (the HUD's share of local jobs). Nothing
    where its last line is not "queued"."""
    lane = local_job()
    key = job_key(args.ledger, args.job)
    last = next((r for r in reversed(read_log(log_path(lane))) if r.get("job") == key and r.get("result") != "refused"), None)
    if last and last.get("result") == "queued":
        write_row(lane, {**last, "ts": int(time.time()), "day": datetime.date.today().isoformat(), "result": "claude"})
    return 0


def steps_of(job, klass):
    return ("Steps that fit %s:\n%s  Each one: echo \"<question>\" | python3 %s run --for %d --kind <step> --dir <folder> "
            "--title \"<3-5 words>\" --checks <checks-file> (extract: --expect <n>; picture, batch: --file <path>)\n"
            "  Name the result file of a step in the job's brief. A step that fails, is refused or finds the lane busy "
            "or down opens the start too." % (klass, "".join("  %-8s %s\n" % step for step in READS[klass]), LOCAL_JOB, job))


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
    if klass in READS and not no_local and not try_for(tried, klass):
        return ("r%d is class %s in %s: its reading goes local first. Make one local step, or say in one line why "
                "there is none (--no-local \"<why>\"). %s" % (job, klass, mode, steps_of(job, klass)))
    if lane == "local" and not try_for(tried, klass):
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
    why, off = None, ()
    if mode in ("AMBER", "RED"):
        off = ("code-small",) if args.klass == "code-small" and lane.switched_off("code", "local coding", stderr) else ()
        why = refusal(args.job, args.klass, mode, tried, args.no_local, off)
    result = "refused" if why else "queued" if args.queued else "claude"
    note(lane, args.ledger, args.job, args.klass, mode, result, tried, args.no_local,
         "refused" if why else cause_of(args.klass, mode, tried, off))
    if why:
        print("ledger: refused: " + why, file=stderr)
        return 4
    return 0


def summary(stdout):
    lane = local_job()
    rows = read_log(log_path(lane))
    if not rows:
        return 0
    sent = list({r["job"]: r for r in rows if r.get("result") in ("claude", "queued")}.values())
    classes = collections.Counter(r.get("class") or "none" for r in sent)
    tries = collections.Counter(r["try"] for r in sent if r.get("try"))
    print("routing, last %d days: %d job(s) to Claude%s" % (
        KEEP_DAYS, len(sent), " (%s)" % ", ".join("%s %d" % c for c in classes.most_common()) if sent else ""), file=stdout)
    if sent:
        causes = lane.sum_causes(r.get("cause") for r in sent)
        rest = len(sent) - sum(causes.values())   # lines written before causes, or a word not on the list
        print("  why Claude: %s" % ", ".join(["%s %d" % c for c in causes.items()] +
                                              (["not recorded %d" % rest] if rest else [])), file=stdout)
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
