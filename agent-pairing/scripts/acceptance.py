#!/usr/bin/env python3
"""acceptance: per-job acceptance checks, written before the job, run after it (T20261223-204860).

  acceptance.py validate <file>                              is the checks file well formed
  acceptance.py bind --ledger <f> <n> (<file>|--stdin) [--why <text>]   bind the file's hash to job <n>; prints the brief
  acceptance.py show --ledger <f> <n>                        the binding as JSON; hidden checks only as a number
  acceptance.py read --ledger <f> <n>                        the whole bound file, hidden checks too: the dispatcher's
  acceptance.py brief <file>                                 the lines a job prompt may carry (hidden checks only counted)
  acceptance.py run --ledger <f> --job <n> [--dir <d>] [--result <f>] [--answer <id>=yes|no|unclear]...
  acceptance.py lane --ledger <f> <n> <lane>                 who does job <n> (local, sonnet, haiku, ...)
  acceptance.py card --ledger <f> <n> --lane <l> --kind <k> --verdict unmarked|redone|good [--reason <word>]
  acceptance.py score                                        the scorecard: good / redone / unmarked, by lane and kind

Hidden checks: `bind --stdin` seals the file in <profile>/state/ccxp-sealed, which no brief or output names, and
everything a job may see gives hidden checks as a number (hidden-1, hidden-2). hooks/checks-guard.sh refuses a
sub-agent's read of it. All agents run as one user, so this stops an accident, not intent (delivery.md).

The scorecard (one small file per job) holds lane, kind, verdict and date: no question, file name or title. good = every
check passed the first time the job was judged; a FAIL makes it redone for good; unchecked shows as unmarked, never good.

Called through `ledger.sh checks ...` and `verify-delivery.sh` (the one entry point for checking a job).

The checks file (JSON): {"kind": "code", "dir": "/abs/folder", "checks": [<check>, ...]}; a check is
{"id", "must", "hidden"?} plus exactly one of
  "run": [program, arg, ...], "exit": 0, "output": "<text stdout must hold>", "timeout": 120
  "quotes": true (the job's result file) or "<relative file>"
  "ask": "<closed question a reader answers yes / no / unclear>"

Commands come from the dispatcher's file only, never from a job or its report: no shell, an allow-list, a time limit, an
environment built from nothing, and on macOS a sandbox-exec fence with no network and no writes outside a scratch folder.
Without the fence only the programs that just read run; git, rg and the test runners (they can start programs that the
repo names) are `unclear`.

`run` prints one line per check (pass / FAIL / unclear) and a total. Unclear is never a pass.
Exit: 0 all passed, 1 a FAIL (a changed checks file included), 3 unclear only, 4 no checks bound, 2 usage.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import time
import sys
import tempfile

SANDBOX = "/usr/bin/sandbox-exec"
READERS = ("grep", "rg", "test", "wc", "diff", "cmp", "jq", "ls", "cat", "head", "tail", "git")
RUNNERS = ("bats", "pytest", "make", "npm", "go", "cargo")   # they run code from the repo
FENCED_ONLY = RUNNERS + ("git", "rg")   # git config and rg options can start programs: fenced or not at all
GIT_READS = ("diff", "log", "show", "grep", "ls-files", "ls-tree", "cat-file", "rev-parse", "rev-list", "status",
             "merge-base", "diff-tree")
# options that write a file or start another program
BAD_OPTIONS = {"git": ("--output", "--ext-diff", "--textconv", "--open-files-in-pager"),
               "rg": ("--pre", "--hostname-bin")}
# programs that hand work to a process outside the fence
UNFENCEABLE = ("/bin/launchctl", "/usr/bin/open", "/usr/bin/osascript", "/usr/bin/defaults")
HOWS = ("run", "quotes", "ask")
KEYS = {"id", "must", "hidden", "exit", "output", "timeout"} | set(HOWS)
MAX_FILE_BYTES = 2_000_000
SECRET = re.compile(r"(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|AKIA|AIza|npm_)[A-Za-z0-9_-]{8,}|sk-[A-Za-z0-9_-]{16,}"
                    r"|bearer +[A-Za-z0-9+/_=.-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY"
                    r"|(token|passw(or)?d|secret|api[_-]?key)\w*[\"']? *[:=] *[\"']?[A-Za-z0-9+/_=.-]{8,}", re.I)
CJK = "\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef"


class Bad(Exception):
    pass


# ---- the checks file ------------------------------------------------------------------------------------------------

def one_line(value, limit=300):
    return isinstance(value, str) and 0 < len(value.strip()) <= limit and not re.search(r"[\x00-\x1f\x7f]", value)


def parse(raw):
    try:
        data = json.loads(raw.decode("utf-8"))
    except (ValueError, RecursionError):
        raise Bad("the checks file is not JSON")
    if not isinstance(data, dict) or set(data) - {"kind", "dir", "checks"}:
        raise Bad("the file is an object with kind, dir and checks")
    if not re.fullmatch(r"[a-z][a-z0-9-]{0,30}", str(data.get("kind", "other"))):
        raise Bad("kind is one short lower-case word")
    if "dir" in data and not (isinstance(data["dir"], str) and os.path.isabs(data["dir"])):
        raise Bad("dir must be an absolute path")
    checks = data.get("checks")
    if not isinstance(checks, list) or not 0 < len(checks) <= 50:
        raise Bad("checks is a list of 1 to 50 checks")
    seen = set()
    for check in checks:
        if not isinstance(check, dict) or set(check) - KEYS:
            raise Bad("a check may only hold " + ", ".join(sorted(KEYS)))
        ident = check.get("id")
        if not isinstance(ident, str) or not re.fullmatch(r"[A-Za-z0-9_.-]{1,40}", ident) or ident in seen:
            raise Bad("every check needs its own id (letters, digits, _ . -)")
        seen.add(ident)
        if not one_line(check.get("must")):
            raise Bad("check %s: must is one line saying what must be true" % ident)
        if sum(how in check for how in HOWS) != 1:
            raise Bad("check %s: exactly one of run, quotes, ask" % ident)
        if "run" in check:
            argv = check["run"]
            if not isinstance(argv, list) or not argv or not all(isinstance(a, str) and a and "\0" not in a for a in argv):
                raise Bad("check %s: run is a list of words, no shell line" % ident)
        if "quotes" in check and not (check["quotes"] is True or one_line(check["quotes"])):
            raise Bad("check %s: quotes is true or a relative file" % ident)
        if "ask" in check and not one_line(check["ask"], 500):
            raise Bad("check %s: ask is one closed question" % ident)
        if type(check.get("exit", 0)) is not int or not isinstance(check.get("output", ""), str):
            raise Bad("check %s: exit is a number, output is text" % ident)
        if type(check.get("timeout", 120)) is not int or not 0 < check.get("timeout", 120) <= 900:
            raise Bad("check %s: timeout is 1 to 900 seconds" % ident)
        if type(check.get("hidden", False)) is not bool:
            raise Bad("check %s: hidden is true or false" % ident)
    return data


def read_checks(path):
    try:
        if path == "-":
            raw = sys.stdin.buffer.read(MAX_FILE_BYTES + 1)
        else:
            with open(path, "rb") as fh:
                raw = fh.read(MAX_FILE_BYTES + 1)
    except OSError:
        raise Bad("the checks file cannot be read: %s" % path)
    if len(raw) > MAX_FILE_BYTES:
        raise Bad("the checks file is too large")
    return raw, parse(raw)


def brief(data):
    shown = [c for c in data["checks"] if not c.get("hidden")]
    hidden = len(data["checks"]) - len(shown)
    lines = ["Acceptance checks (the dispatcher runs them after you finish; running them yourself proves nothing):"]
    lines += ["- %s: %s" % (c["id"], c["must"]) for c in shown]
    if hidden:
        lines.append("- plus %d hidden check(s), not listed here" % hidden)
    return "\n".join(lines)


# ---- the binding ----------------------------------------------------------------------------------------------------

def binding_path(ledger, job):
    return os.path.join(ledger + ".checks", "%d.json" % job)


def load_binding(ledger, job):
    try:
        with open(binding_path(ledger, job), encoding="utf-8") as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except (OSError, ValueError):
        raise Bad("the binding of r%d is unreadable" % job)


def write_private(path, text):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = "%s.%d.tmp" % (path, os.getpid())
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(tmp, path)


def profile_dir():
    helper = os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "..", "_session", "profile-dir.sh")
    out = subprocess.run(["bash", "-c", '. "$1" && ccxp_profile_dir', "_", helper], capture_output=True, text=True,
                         timeout=10)
    if out.returncode or not out.stdout.strip():
        raise Bad("cannot tell which Claude profile this is")
    return out.stdout.strip()


# ---- where hidden checks are kept -----------------------------------------------------------------------------------

SEALED = "sealed:"   # a binding says this and a name, never the folder
CHECKS_NAME = re.compile(r"job\d+-checks-[0-9a-f]+\.json")


def sealed_dir():
    return os.path.join(profile_dir(), "state", "ccxp-sealed")


def bound_path(record):
    stored = record["file"]
    return os.path.join(sealed_dir(), os.path.basename(stored[len(SEALED):])) if stored.startswith(SEALED) else stored


def private(record):
    """True when the file's place must not be told: sealed, an old file beside the briefs, or one with hidden checks."""
    stored = record["file"]
    return bool(record.get("private") or stored.startswith(SEALED) or CHECKS_NAME.fullmatch(os.path.basename(stored)))


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def bind(ledger, job, path, why=None, stored=None):
    """Binds the file as it is now. A different file for a bound job needs a reason, which is kept."""
    raw, data = read_checks(path)
    sha = hashlib.sha256(raw).hexdigest()
    old = load_binding(ledger, job)
    record = {"file": stored or os.path.abspath(path), "sha": sha, "bound_at": now(), "rebound": [], "tries": []}
    if any(c.get("hidden") for c in data["checks"]):
        record["private"] = True
    if old:
        if old["sha"] == sha:
            return old, data
        if not why:
            raise Bad("r%d is bound to another version of its checks; bind again with --why \"<reason>\"" % job)
        record.update(tries=old.get("tries", []), lane=old.get("lane"), rebound=old.get("rebound", []) +
                      [{"at": record["bound_at"], "sha_before": old["sha"], "why": why[:200]}])
    write_private(binding_path(ledger, job), json.dumps(record))
    return record, data


# ---- the scorecard --------------------------------------------------------------------------------------------------

def score_dir():
    if os.environ.get("CCXP_SCORECARD_DIR"):
        return os.environ["CCXP_SCORECARD_DIR"]
    local = os.environ.get("CCXP_LOCAL_DIR") or os.path.join(profile_dir(), "state", "ccxp-local")
    return os.path.join(local, "scorecard")


def word(text, fallback):
    return text if isinstance(text, str) and re.fullmatch(r"[a-z][a-z0-9-]{0,30}", text) else fallback


def mark(ledger, job, lane, kind, verdict, keep_good=False, reason=None, auto=None):
    """One card per job. redone stays; a good one can still turn redone; unmarked never replaces a verdict. The lane and
    kind of the first card stay. auto=True: a launcher's own verdict, which a reader's (auto=False) replaces either way;
    auto=None: the check file's run, which only follows the rule."""
    path = os.path.join(score_dir(), hashlib.sha256(("%s#%d" % (os.path.realpath(ledger), job)).encode()).hexdigest()[:16]
                        + ".json")
    try:
        with open(path, encoding="utf-8") as fh:
            card = json.load(fh)
    except (OSError, ValueError):
        card = {"lane": word(lane, "claude"), "kind": word(kind, "other"), "verdict": "unmarked",
                "date": datetime.date.today().isoformat(), "ts": time.time()}
        if auto:
            card["auto"] = True
    spoken = verdict != "unmarked"
    kept = keep_good and card["verdict"] == "good" and not card.get("auto")   # a good that someone checked
    changes = (verdict == "redone" and not kept) or (
        verdict == "good" and card["verdict"] == "unmarked")
    if changes or (auto is False and card.get("auto") and spoken):
        card["verdict"] = verdict
        if reason:
            card["reason"] = word(reason, "other")
    if spoken and (auto is False or auto is None and (changes or verdict == "good" == card["verdict"])):   # checked
        card.pop("auto", None)
    write_private(path, json.dumps(card))


def score(out=sys.stdout):
    counts = {}
    try:
        names = os.listdir(score_dir())
    except FileNotFoundError:
        names = []
    for name in names:
        try:
            with open(os.path.join(score_dir(), name), encoding="utf-8") as fh:
                card = json.load(fh)
            row = counts.setdefault((word(card["lane"], "claude"), word(card["kind"], "other")), [0, 0, 0])
            row[("good", "redone", "unmarked").index(card["verdict"])] += 1
        except (OSError, ValueError, KeyError, TypeError):
            continue
    if not counts:
        print("scorecard: nothing yet", file=out)
        return
    line = "%-8s %-14s %5s %7s %9s"
    print(line % ("lane", "kind", "good", "redone", "unmarked"), file=out)
    for key in sorted(counts):
        print(line % (key + tuple(counts[key])), file=out)


# ---- judging ---------------------------------------------------------------------------------------------------------

def inside(folder, path):
    """The file a relative path names inside folder, else None."""
    if not isinstance(path, str) or not path or "\0" in path or os.path.isabs(path):
        return None
    root = os.path.realpath(folder)
    try:
        real = os.path.realpath(os.path.join(root, path))
    except (OSError, ValueError):
        return None
    return real if real.startswith(root.rstrip("/") + "/") and os.path.isfile(real) else None


def plain(text):
    """Word for word, but for line wraps and the kind of double quote (a model is told to write 「」 inside a quote)."""
    text = re.sub(r"[「」『』“”＂]", '"', text)
    text = " ".join(text.split())
    return re.sub(r"(?<=[%s]) (?=[%s])" % (CJK, CJK), "", text)


def find_quotes(node, source=None):
    """(quote, the file it names) from every "quote" / "quotes" key; "file" or "source" is inherited downwards.
    A value of another shape is a quote that cannot be found (None), never one that is skipped."""
    if isinstance(node, list):
        for item in node:
            yield from find_quotes(item, source)
    elif isinstance(node, dict):
        source = node.get("source") or node.get("file") or source
        for key in ("quote", "quotes"):
            value = node.get(key)
            for item in value if isinstance(value, list) else [value]:
                if item is None:
                    continue
                if isinstance(item, str):
                    yield item, source
                elif not (isinstance(item, dict) and ("quote" in item or "quotes" in item)):
                    yield None, source   # a dict that holds quotes is walked below
        for value in node.values():
            if isinstance(value, (dict, list)):
                yield from find_quotes(value, source)


def check_quotes(items, folder):
    """(how many quotes, the positions, from 1, of those not found word for word in their source)."""
    cache, missing, count = {}, [], 0
    for count, (quote, source) in enumerate(find_quotes(items), 1):
        path = inside(folder, source)
        if path and path not in cache:
            try:
                with open(path, "rb") as fh:
                    cache[path] = plain(fh.read(MAX_FILE_BYTES).decode("utf-8", "replace"))
            except OSError:
                cache[path] = ""
        if quote is None or not quote.strip() or not path or plain(quote) not in cache[path]:
            missing.append(count)
    return count, missing


def judge_quotes(path, folder):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            text = fh.read(MAX_FILE_BYTES).strip()
    except (OSError, TypeError):
        return "unclear", "no readable result file"
    fenced = re.fullmatch(r"```[a-z]*\n(.*?)\n?```", text, re.S)
    try:
        count, missing = check_quotes(json.loads(fenced.group(1) if fenced else text), folder)
    except (ValueError, RecursionError):
        return "unclear", "the result is not JSON"
    if not count:
        return "unclear", "no quotes in the result"
    if missing:
        return "FAIL", "%d of %d quotes not found in their source (number %s)" % (
            len(missing), count, ",".join(map(str, missing[:10])))
    return "pass", "%d/%d quotes found" % (count, count)


def fence(scratch):
    """The sandbox-exec prefix, or None where it cannot be had."""
    if os.environ.get("CCXP_ACCEPT_SANDBOX") == "none" or not os.access(SANDBOX, os.X_OK):
        return None
    profile = ('(version 1)(allow default)(deny network*)(deny file-write*)'
               '(allow file-write* (subpath %s) (subpath "/dev"))(deny appleevent-send)(deny process-exec %s)'
               % (json.dumps(os.path.realpath(scratch)), " ".join("(literal %s)" % json.dumps(p) for p in UNFENCEABLE)))
    command = [SANDBOX, "-p", profile]
    try:
        ok = subprocess.run(command + ["/usr/bin/true"], capture_output=True, timeout=30).returncode == 0
    except (OSError, subprocess.SubprocessError):
        ok = False
    return command if ok else None


def refusal(argv, folder):
    """Why a command is not allowed, else None."""
    name, args = argv[0], argv[1:]
    if name not in READERS + RUNNERS:
        return "program not allowed (%s)" % ", ".join(READERS + RUNNERS)
    root = os.path.realpath(folder).rstrip("/")
    for arg in args:   # every one, past a `--` too: that word can be the value of an option before it
        option = arg.startswith("-")
        values = [arg]
        if option:
            # what may be stuck to an option: --file=x, -fx, -qfx
            values = [arg.partition("=")[2]] if arg[1:2] == "-" else [arg[i:] for i in range(2, len(arg))]
        for value in values:
            if ".." in value.split("/") or (value.startswith("/") and os.path.exists(value)):
                return "absolute paths and .. are not allowed"
            if value and "{result}" not in value and os.path.exists(os.path.join(root, value)):
                if not (os.path.realpath(os.path.join(root, value)) + "/").startswith(root + "/"):
                    return "a path that leads out of the folder"
        if option and arg != "--":
            flag = arg.split("=", 1)[0]
            # long options may be shortened; git grep's -O (open in a program) may sit in a bundle
            if any(flag.startswith(bad) or (flag.startswith("--") and len(flag) > 3 and bad.startswith(flag))
                   for bad in BAD_OPTIONS.get(name, ())) or (
                       name == "git" and args[0] == "grep" and re.match(r"-[^-efABC]*O", arg)):
                return "an option that writes or starts a program"
    if name == "git" and (not args or args[0] not in GIT_READS):
        return "git reads only (%s)" % ", ".join(GIT_READS)
    if name in RUNNERS:
        if any(arg.startswith("-") for arg in args):
            return "a test runner takes no option flags"
        if name in ("npm", "go", "cargo") and args[:1] != ["test"]:
            return "only `%s test`" % name
        if name == "make" and len(args) != 1:
            return "only `make <target>`"
    return None


def hardened(argv):
    """git with the settings of the repo that start programs switched off."""
    if argv[0] != "git":
        return argv
    off = ["--no-ext-diff", "--no-textconv"] if argv[1] in ("diff", "log", "show", "diff-tree") else []
    return ["git", "-c", "core.fsmonitor=false", argv[1]] + off + argv[2:]


def clean(text):
    lines = [line for line in re.sub(r"[\x00-\x09\x0b-\x1f\x7f-\x9f]", " ", text).split("\n") if line.strip()]
    last = lines[-1].strip() if lines else ""
    return "(output withheld: it looks like it holds a credential)" if SECRET.search(last) else last[:120]


def judge_run(check, folder, result):
    argv = check["run"]
    why = refusal(argv, folder)
    if why:
        return "unclear", "not run: " + why
    if any("{result}" in arg for arg in argv) and not result:
        return "unclear", "not run: no result file for {result}"
    argv = hardened([arg.replace("{result}", os.path.abspath(result or "")) for arg in argv])
    with tempfile.TemporaryDirectory(prefix="acceptance-") as scratch:
        prefix = fence(scratch)
        if prefix is None and argv[0] in FENCED_ONLY:
            return "unclear", "not run: %s can start other programs and there is no sandbox here" % argv[0]
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": scratch, "TMPDIR": scratch,
               "LANG": "en_US.UTF-8", "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_LAZY_FETCH": "1", "PYTHONDONTWRITEBYTECODE": "1"}
        program = shutil.which(argv[0], path=env["PATH"])
        if not program:
            return "unclear", "not run: %s is not installed" % argv[0]
        with open(os.path.join(scratch, "out"), "w+b") as out, open(os.path.join(scratch, "err"), "w+b") as err:
            child = subprocess.Popen((prefix or []) + [program] + argv[1:], cwd=folder, env=env,
                                     stdin=subprocess.DEVNULL, stdout=out, stderr=err, start_new_session=True)
            try:
                code = child.wait(timeout=check.get("timeout", 120))
            except subprocess.TimeoutExpired:
                return "unclear", "timed out after %ds" % check.get("timeout", 120)
            finally:
                try:
                    os.killpg(child.pid, signal.SIGKILL)   # nothing a check started outlives it
                except OSError:
                    pass
                child.wait()
            out.seek(0)
            err.seek(0)
            stdout = out.read(MAX_FILE_BYTES).decode("utf-8", "replace")
            stderr = err.read(MAX_FILE_BYTES).decode("utf-8", "replace")
    wanted = check.get("exit", 0)
    if code != wanted:
        status = "unclear" if code in (126, 127) else "FAIL"
        return status, "exit %d, wanted %d: %s" % (code, wanted, clean(stdout + "\n" + stderr))
    if check.get("output", "") not in stdout:
        return "FAIL", "exit %d, but the output lacks the expected text: %s" % (code, clean(stdout))
    return "pass", ""


def judge(check, folder, result, answers):
    if "ask" in check:
        answer = answers.get(check["id"])
        if answer == "yes":
            return "pass", ""
        if answer == "no":
            return "FAIL", "answered no"
        return "unclear", "answer with --answer %s=yes|no: %s" % (check["id"], check["ask"])
    if folder is None or not os.path.isdir(folder):
        return "unclear", "no folder to check in (dir in the file, or --dir)"
    try:
        if "quotes" in check:
            target = result if check["quotes"] is True else inside(folder, check["quotes"])
            return judge_quotes(target, folder)
        return judge_run(check, folder, result)
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        return "unclear", "could not be checked (%s)" % exc.__class__.__name__


def lane_of(text):
    return word(str(text).rsplit("/", 1)[-1].lower(), "claude")


def run(ledger, job, folder, result, answers, out=sys.stdout):
    record = load_binding(ledger, job)
    if record is None:
        print("acceptance: no acceptance checks for r%d" % job, file=out)
        return 4
    try:
        with open(bound_path(record), "rb") as fh:
            raw = fh.read(MAX_FILE_BYTES + 1)
    except OSError:
        raw = None
    if raw is None or hashlib.sha256(raw).hexdigest() != record["sha"]:
        print("check file: FAIL the checks file %s since it was bound%s; bind it again only if you changed it" %
              ("is gone" if raw is None else "changed", "" if private(record) else " (%s)" % record["file"]), file=out)
        print("acceptance: not accepted", file=out)
        mark(ledger, job, record.get("lane"), None, "redone", keep_good=True)   # a tidied file is no new failure
        return 1
    data = parse(raw)
    folder = data.get("dir") or folder
    totals = {"pass": 0, "FAIL": 0, "unclear": 0}
    if record.get("rebound"):
        print("note: these checks were bound again %d time(s), last reason: %s" %
              (len(record["rebound"]), clean(record["rebound"][-1]["why"])), file=out)
    hidden, asked = 0, set()
    for check in data["checks"]:
        label, ident = check["id"], check["id"]
        if check.get("hidden"):
            hidden += 1
            label = "hidden-%d" % hidden
        given = answers
        if "ask" in check:
            asked.update((ident, label))
            if ident not in answers and label in answers:
                given = {ident: answers[label]}
        status, evidence = judge(check, folder, result, given)
        totals[status] += 1
        if check.get("hidden") and status != "pass":
            evidence = "(hidden check)" if status == "FAIL" else \
                "(hidden check; the dispatcher reads it with `checks read` and answers %s=yes|no)" % label
        print("check %s: %s%s" % (label, status, " " + evidence if evidence and status != "pass" else ""), file=out)
    unknown = set(answers) - asked
    for ident in sorted(unknown):
        print("note: --answer %s names no ask check" % ident[:40], file=out)
    record.setdefault("tries", []).append({"at": now(), "pass": totals["pass"], "fail": totals["FAIL"],
                                           "unclear": totals["unclear"]})
    write_private(binding_path(ledger, job), json.dumps(record))
    accepted = totals["pass"] == len(data["checks"])
    # unclear alone decides nothing yet: the reader may still have a question to answer
    mark(ledger, job, record.get("lane"), data.get("kind"),
         "good" if accepted else "redone" if totals["FAIL"] else "unmarked")
    print("acceptance: %d/%d passed, FAIL=%d unclear=%d, run %d: %s" %
          (totals["pass"], len(data["checks"]), totals["FAIL"], totals["unclear"], len(record["tries"]),
           "accepted" if accepted else "not accepted"), file=out)
    return 0 if accepted else 1 if totals["FAIL"] else 3


# ---- commands --------------------------------------------------------------------------------------------------------

def job_number(text):
    if not re.fullmatch(r"r?\d{1,9}", text):
        raise argparse.ArgumentTypeError("a job number")
    return int(text.lstrip("r"))


def main(argv=None):
    p = argparse.ArgumentParser(prog="acceptance")
    sub = p.add_subparsers(dest="command", required=True)
    for name in ("validate", "brief"):
        sub.add_parser(name).add_argument("file")
    b = sub.add_parser("bind")
    b.add_argument("--ledger", required=True)
    b.add_argument("job", type=job_number)
    b.add_argument("file", nargs="?")
    b.add_argument("--stdin", action="store_true")
    b.add_argument("--why")
    for name in ("show", "read"):
        s = sub.add_parser(name)
        s.add_argument("--ledger", required=True)
        s.add_argument("job", type=job_number)
    r = sub.add_parser("run")
    r.add_argument("--ledger", required=True)
    r.add_argument("--job", type=job_number, required=True)
    r.add_argument("--dir")
    r.add_argument("--result")
    r.add_argument("--answer", action="append", default=[])
    lane = sub.add_parser("lane")
    lane.add_argument("--ledger", required=True)
    lane.add_argument("job", type=job_number)
    lane.add_argument("lane")
    c = sub.add_parser("card")
    c.add_argument("--ledger", required=True)
    c.add_argument("job", type=job_number)
    c.add_argument("--lane", required=True)
    c.add_argument("--kind", required=True)
    c.add_argument("--verdict", choices=("unmarked", "redone", "good"), required=True)
    c.add_argument("--reason", help="one word: invented, missing, meaning, form")
    c.add_argument("--auto", action="store_true", help="a launcher's own verdict: a reader's later one replaces it")
    sub.add_parser("score").add_argument("--ledger", help=argparse.SUPPRESS)
    args = p.parse_args(argv)
    try:
        if args.command == "validate":
            read_checks(args.file)
            print("ok")
        elif args.command == "brief":
            print(brief(read_checks(args.file)[1]))
        elif args.command == "bind":
            if bool(args.file) == args.stdin:
                raise Bad("give one of <file> or --stdin")
            path, stored = args.file, None
            if args.stdin:
                # sealed, apart from the briefs; a changed one is saved apart, so the bound file stays as it was
                raw = sys.stdin.buffer.read(MAX_FILE_BYTES + 1)
                parse(raw)
                name = "job%d-checks-%s.json" % (args.job, hashlib.sha256(raw).hexdigest()[:8])
                path, stored = os.path.join(sealed_dir(), name), SEALED + name
                write_private(path, raw.decode("utf-8"))
            record, data = bind(args.ledger, args.job, path, args.why, stored)
            print("bound r%d sha=%s checks=%d%s" % (args.job, record["sha"][:12], len(data["checks"]),
                                                    "" if private(record) else " file=%s" % record["file"]))
            print(brief(data))
        elif args.command in ("show", "read"):
            record = load_binding(args.ledger, args.job)
            if record is None:
                print("acceptance: no acceptance checks for r%d" % args.job, file=sys.stderr)
                return 4
            try:
                raw, data = read_checks(bound_path(record))
            except Bad:
                raw = data = None
            if args.command == "read":
                if raw is None:
                    raise Bad("the bound checks file of r%d cannot be read" % args.job)
                if hashlib.sha256(raw).hexdigest() != record["sha"]:
                    print("acceptance: note: the file changed since it was bound", file=sys.stderr)
                sys.stdout.write(raw.decode("utf-8"))
            else:
                if data is not None:
                    record["checks"] = len(data["checks"])
                    record["hidden"] = sum(bool(c.get("hidden")) for c in data["checks"])
                if private(record):
                    del record["file"]
                record.pop("private", None)
                print(json.dumps(record))
        elif args.command == "lane":
            record = load_binding(args.ledger, args.job)
            if record is not None:
                record["lane"] = lane_of(args.lane)
                write_private(binding_path(args.ledger, args.job), json.dumps(record))
                if record["lane"] != "local":   # local-job writes its own card, with its kind
                    try:
                        kind = read_checks(bound_path(record))[1].get("kind")
                    except Bad:
                        kind = None
                    mark(args.ledger, args.job, record["lane"], kind, "unmarked")   # shows until it is judged
        elif args.command == "card":
            mark(args.ledger, args.job, args.lane, args.kind, args.verdict, reason=args.reason, auto=args.auto)
        elif args.command == "score":
            score()
        else:
            answers = {}
            for item in args.answer:
                ident, eq, value = item.partition("=")
                if not eq or value not in ("yes", "no", "unclear"):
                    raise Bad("--answer is <id>=yes|no|unclear")
                answers[ident] = value
            return run(args.ledger, args.job, args.dir, args.result, answers)
    except Bad as exc:
        print("acceptance: %s" % exc, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
