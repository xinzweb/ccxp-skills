#!/usr/bin/env python3
"""The first pass over long output inside a job (T20261226-121247): a script, then the local model, then Claude.

  first-pass.py run [--ask <question>] [--pick <regex>] -- <command> [args]   run it, keep the whole output in a file
  first-pass.py file <path> [--ask <question>] [--pick <regex>]               the same for a file that is there
  first-pass.py brief                                                        the standing part of a job brief

Printed: the exit code, the file with the whole output, the lines a script picks (failing tests, errors) and the end,
each as a reader sees it (no colours, no GitHub Actions prefix); the line numbers are those of the file;
with --ask, what the local model answers, each answer with a line that was found in the output (the line is checked, the
answer is not). No model, a busy lane or a bad answer: the file is what is left to read. The exit code is the command's;
125 when this script itself refuses. The command goes through the plugin's own Bash guards first, and commands that
publish or merge are refused: run those directly, where the permission rules see them.
"""

import argparse
import importlib.util
import json
import os
import pwd
import re
import shlex
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
PLUGIN = os.path.dirname(os.path.dirname(HERE))
LOCAL_JOB = os.path.join(HERE, "local-job.py")
KIND = "firstpass"        # the switch, the scorecard and the job records
REFUSED = 125
WHOLE_LINES, WHOLE_BYTES = 40, 4000     # an output this small is printed as it is: nothing to save
EXCERPT_BYTES = 48_000    # what the model is given at most: two or three requests
PICK_MAX, TAIL_LINES, LINE_CHARS, ANSWERS_MAX = 30, 8, 200, 12
PICK = (r"^not ok |^# |\bFAIL(ED|URE)?\b|^E\s|(?i:\berror(\[\w+\])?:)|\b\w+Error\b|^Traceback |\bfatal:|^panic:"
        r"|^\s*(✗|❌)|\(fail\)")
PASSED = re.compile(r"ok \d+ |\s*(✓|✔|\(pass\))")   # a passing test whose name speaks of failures
# GitHub Actions: "job TAB step TAB time " from `gh run view --log*`, the time alone in a downloaded log
STAMP = re.compile(r"^(?:[^\t]+\t[^\t]+\t\ufeff?\d{4}-\d\d-\d\dT[\d:]{8}(?:\.\d+)?Z ?|\ufeff?\d{4}-\d\d-\d\dT[\d:]{8}\.\d{7}Z ?)")
REDRAW = re.compile(r"\r|\x1b\[1?G")    # back to the first column: what follows is written over the line
ANSI = re.compile(r"\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)|[ -/]+[0-~]|.|$)")
CARET = re.compile(r"\^\[\[[0-9;]*[mKGJ]")    # `gh run view --log*` writes an escape as the two characters ^[
ECHOED = re.compile(r"(?:\x1b|\^\[)\[36;1m")    # the runner echoes a `run:` script in cyan: nothing there has happened
PUBLISH = re.compile(r"\b(git|gh|npm|wrangler|cf)\b[^|;&\n]*\s(push|merge|release|publish|deploy)(?![\w-])"
                     r"|\bgh\s+api\b(?s:.*)(/merges?\b|mergePullRequest|enablePullRequestAutoMerge)")


def sibling(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    module = importlib.util.module_from_spec(spec)
    sys.dont_write_bytecode = True
    spec.loader.exec_module(module)
    return module


sys.path.insert(0, HERE)


# ---- the guards -----------------------------------------------------------------------------------------------------

def guard_env():
    """The guards must not see what was typed in front of this script (CCXP_ALLOW_RM=1 first-pass.py ...): typed in
    front of a command it does not reach a hook. An owner's real override then means: run it directly."""
    env = {key: value for key, value in os.environ.items()
           if not key.startswith(("CCXP_ALLOW_", "PYTHON")) and key not in ("TMPDIR", "BASH_ENV", "ENV")}
    env["HOME"] = pwd.getpwuid(os.getuid()).pw_dir
    # a guard that finds no python3 or jq lets the call through
    env["PATH"] = os.pathsep.join([os.path.dirname(sys.executable), "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                                   "/bin", env.get("PATH", "")])
    return env


def refusal(command):
    """Why the command may not run behind this script, or None. A wrapper hides its command from the PreToolUse hooks,
    so the plugin's Bash guards are asked about it here; publishing and merging stay with the permission rules."""
    line = shlex.join(command)
    if PUBLISH.search(line):
        return "it publishes or merges: run it directly"
    try:
        with open(os.path.join(PLUGIN, "hooks", "hooks.json"), encoding="utf-8") as fh:
            hooks = [hook["command"] for entry in json.load(fh)["hooks"]["PreToolUse"] if entry.get("matcher") == "Bash"
                     for hook in entry["hooks"]]
    except (OSError, ValueError, KeyError, TypeError):
        return "the plugin's guards cannot be read: run it directly"
    payload = json.dumps({"tool_name": "Bash", "tool_input": {"command": line}, "cwd": os.getcwd(),
                          "session_id": os.environ.get("CLAUDE_CODE_SESSION_ID", "")})
    for hook in hooks:
        path = shlex.split(hook.replace("${CLAUDE_PLUGIN_ROOT}", PLUGIN))
        try:
            run = subprocess.run(["bash"] + path, input=payload, capture_output=True, text=True, timeout=30,
                                 env=guard_env())
            out = json.loads(run.stdout)["hookSpecificOutput"] if run.stdout.strip() else {}
        except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
            return "a guard gave no verdict: run it directly"
        if run.returncode == 2 or out.get("permissionDecision") in ("deny", "ask"):
            why = out.get("permissionDecisionReason") or run.stderr.strip() or "blocked by a guard"
            return "%s (a safety check: do not reword it or work around it)" % why[:600]
    return None


# ---- the script's own reading ---------------------------------------------------------------------------------------

def bare(line):
    """The line as a reader sees it: no CI prefix, no colours, and of a redrawn line only what was written last."""
    stamp = STAMP.match(line)
    if stamp:
        line = CARET.sub("", line[stamp.end():])
    written = [ANSI.sub("", part) for part in REDRAW.split(line)]
    return next((part for part in reversed(written) if part.strip()), "")

def shown(line, secret):
    line = secret.sub("[masked]", line)
    return line if len(line) <= LINE_CHARS else line[:LINE_CHARS] + " ..."


def echoed(line):
    stamp = STAMP.match(line)
    return bool(stamp and ECHOED.match(line, stamp.end()))


def picked(lines, pattern, raw):
    return [number for number, line in enumerate(lines)
            if pattern.search(line) and not PASSED.match(line) and not echoed(raw[number])]


def excerpt(lines, hits):
    """What the model reads: all of it when it fits, else the start, the lines around the picks, and the end."""
    whole = "\n".join(lines)
    if len(whole.encode()) <= EXCERPT_BYTES:
        return whole
    taken, size = set(), 0

    def take(numbers, budget):
        nonlocal size
        for number in numbers:
            if number in taken or not 0 <= number < len(lines):
                continue
            cost = len(lines[number][:2000].encode()) + 1
            if size + cost > budget:
                return
            taken.add(number)
            size += cost

    take(range(len(lines)), 4000)
    take(range(len(lines) - 1, -1, -1), 20_000)
    take((near for hit in hits for near in range(hit - 3, hit + 4)), EXCERPT_BYTES)
    out, last = [], -1
    for number in sorted(taken):
        if number != last + 1:
            out.append("[... lines left out ...]")
        out.append(lines[number][:2000])
        last = number
    return "\n".join(out)


# ---- the local model ------------------------------------------------------------------------------------------------

def find_line(quote, plain_lines, plain):
    """The number, from 1, of the first line that holds the quote word for word, or None."""
    wanted = plain(quote)
    if len(wanted) < 4:   # "}" or "ok" stands everywhere: it proves nothing
        return None
    return next((number for number, line in enumerate(plain_lines, 1) if wanted in line), None)


def ask(question, lines, hits, folder, args, launcher, secret):
    """Prints the model's answers with their checked lines. Every other end says why and leaves the file."""
    lane = sibling("local-job")

    def none(why):
        print("model: none (%s): read the file where the lines above do not answer" % why)

    if secret.search("\n".join(lines)) or secret.search(question):
        return none("a credential-shaped string; it stays out of the model")
    why = lane.switched_off(KIND, "the first pass", sys.stdout)
    if why:
        return none("off: " + why)
    text = excerpt(lines, hits)
    lane.write_private(os.path.join(folder, "excerpt.txt"), text + "\n")
    asked = ("%s\nOne object for each thing found, with the key \"answer\" (one short sentence) and the key \"quote\" "
             "(one whole line copied from the text that shows it)." % question)
    words = launcher + ["run", "--kind", "batch", "--card-kind", KIND, "--dir", folder, "--file", "excerpt.txt",
                        "--title", "first pass", "--wait", str(args.wait), "--timeout", str(args.timeout),
                        "--no-checks", "each quoted line is checked against the output"]
    proc = None
    try:
        proc = subprocess.Popen(words, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        out = proc.communicate(asked.encode(), timeout=args.wait + args.timeout + 30)[0].decode("utf-8", "replace")
    except (OSError, subprocess.SubprocessError):
        if proc:
            proc.terminate()   # local-job closes its record on the signal
            proc.wait()
        return none("too slow")
    found = re.search(r"^r(\d+) (?:done|failed) result=(.+?) seconds=", out, re.M)
    if not found:
        reason = re.search(r"reason=([\w:,-]+)", out)
        return none(reason.group(1) if reason else "lane exit %d" % proc.returncode)
    try:
        with open(found.group(2), encoding="utf-8") as fh:
            items = [item for item in json.load(fh) if isinstance(item, dict)]
        aside = re.search(r" rejected=(.+?)(?: reason=.*)?$", out, re.M)   # what the lane set aside: dropped here too
        if aside:
            with open(aside.group(1), encoding="utf-8") as fh:
                items += [item for item in json.load(fh) if isinstance(item, dict)]
    except (OSError, ValueError, TypeError):
        return none("no usable answer")
    plain_lines = [lane.acceptance.plain(line) for line in lines]
    good, dropped, seen = [], 0, set()
    for item in items:
        quote = item.get("quote")
        number = find_line(quote, plain_lines, lane.acceptance.plain) if isinstance(quote, str) else None
        if number is None:
            dropped += 1
        elif (number, str(item.get("answer"))) not in seen:
            seen.add((number, str(item.get("answer"))))
            good.append((number, str(item.get("answer") or "")))
    size, saw = len("\n".join(lines).encode()), len(text.encode())
    part = "" if saw >= size else ", saw %d of %d KB" % (saw // 1024, size // 1024)
    print("model r%s%s:" % (found.group(1), part))
    for number, answer in good[:ANSWERS_MAX]:
        print("  line %d: %s" % (number, shown(" ".join(answer.split()), secret)))
        print("    > %s" % shown(lines[number - 1].strip(), secret))
    if len(good) > ANSWERS_MAX:
        print("  and %d more in %s" % (len(good) - ANSWERS_MAX, found.group(2)))
    if dropped:
        print("  %d answer(s) dropped: the quoted line is not in the output. Read the file." % dropped)
    elif not good:
        print("  nothing found in what it read (this does not mean nothing failed): read the file")
    if good and dropped * 10 <= len(items):   # the line of a batch; local-job already marked a failed one redone
        lane.score_card(int(found.group(1)), KIND, "good")


# ---- commands -------------------------------------------------------------------------------------------------------

def report(path, args, launcher, code=0):
    secret = sibling("scout").SECRET
    with open(path, "rb") as fh:
        data = fh.read()
    raw = data.decode("utf-8", "replace").split("\n")   # as grep and sed count: a \r starts no new line
    raw = raw[:-1] if raw[-1] == "" else raw
    lines = [bare(line) for line in raw]
    print("full: %s (%d lines, %d KB)" % (path, len(lines), (len(data) + 1023) // 1024))
    if len(lines) <= WHOLE_LINES and len(data) <= WHOLE_BYTES:
        for line in lines:
            print("  " + secret.sub("[masked]", line))
        return
    try:
        pattern = re.compile(args.pick or PICK)
    except re.error:
        print("first-pass: --pick is no regular expression; the usual lines are picked")
        pattern = re.compile(PICK)
    hits = picked(lines, pattern, raw)
    if hits:
        print("picked %d lines%s:" % (len(hits), ", the first %d" % PICK_MAX if len(hits) > PICK_MAX else ""))
        for number in hits[:PICK_MAX]:
            print("  %d: %s" % (number + 1, shown(lines[number], secret)))
    elif code or any(STAMP.match(line) for line in raw):
        print("picked no line: this does not mean nothing failed%s. Read the end below and the file."
              % (" (exit %d)" % code if code else ""))
    print("end:")
    for number in range(max(0, len(lines) - TAIL_LINES), len(lines)):
        print("  %d: %s" % (number + 1, shown(lines[number], secret)))
    if args.ask:
        sys.stdout.flush()
        ask(args.ask, lines, hits, tempfile.mkdtemp(prefix="first-pass-"), args, launcher, secret)


def run(args, launcher):
    command = args.words[1:] if args.words[:1] == ["--"] else args.words
    if not command:
        print("first-pass: run needs a command after --", file=sys.stderr)
        return REFUSED
    why = refusal(command)
    if why:
        print("first-pass: refused, nothing ran: %s" % why, file=sys.stderr)
        return REFUSED
    path = os.path.join(tempfile.mkdtemp(prefix="first-pass-"), "output.txt")
    print("output goes to: %s" % path, flush=True)   # there also when the call is cut off
    with open(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as fh:
        try:
            code = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=fh, stderr=subprocess.STDOUT).returncode
        except OSError as exc:
            fh.write(("first-pass: cannot run: %s\n" % exc).encode())
            code = 127
    code = code if code >= 0 else 128 - code
    print("exit: %d" % code)
    report(path, args, launcher, code)
    return code


def read(args, launcher):
    path = os.path.realpath(args.path)
    why = "no such file" if not os.path.isfile(path) else refusal(["cat", path])
    if not why and sibling("local_direct").PRIVATE_FILE.search(os.path.basename(path)):
        why = "a private file by its name"
    if why:
        print("first-pass: refused: %s" % why, file=sys.stderr)
        return REFUSED
    report(path, args, launcher)
    return 0


def brief():
    """Nothing where the lane is not set up or the switch is off: then a job reads as before."""
    lane = sibling("local-job")
    if not lane.lane_is_set_up() or lane.switched_off(KIND, "the first pass", sys.stdout):
        return 10

    def on(kind):
        return not lane.switched_off(kind, lane.DIRECT.get(kind, "the reading list"), sys.stdout)

    here = shlex.quote(HERE)
    print("Local first pass (part of your brief; give these Bash calls timeout 600000):")
    print("- Long output (tests, builds, logs, wide searches): python3 %s/first-pass.py run --ask \"<question>\" -- "
          "<command>. The whole output goes to a file, a script shows the failing lines, the local model answers and "
          "each quoted line is checked. A file already saved: first-pass.py file <path> --ask \"<question>\"." % here)
    if on("scout"):
        print("- Where to look in a folder: echo \"<goal>\" | python3 %s/scout.py run --dir <folder> --timeout 180" % here)
    if on("picture"):
        print("- A closed question on a picture: echo \"<question>\" | python3 %s/local-job.py run --kind picture --dir "
              "<folder> --file <image> --wait 60 --no-checks \"closed question\"" % here)
    print("- Read the file yourself only where this failed or is unclear. Never through the local model: secrets, hooks, "
          "release and migration scripts, a merge decision, law, money, health.")
    return 0


def parse_args(argv):
    p = argparse.ArgumentParser(prog="first-pass", description="A script and the local model before Claude reads.")
    sub = p.add_subparsers(dest="command", required=True)
    one = sub.add_parser("run", help="run a command, keep its output, print a few lines")
    two = sub.add_parser("file", help="the same for a file")
    two.add_argument("path")
    for each in (one, two):
        each.add_argument("--ask", help="a question about the output for the local model")
        each.add_argument("--pick", help="a regular expression for the lines to print (default: failures and errors)")
        each.add_argument("--wait", type=int, default=60, help="seconds for the lane's slot (60)")
        each.add_argument("--timeout", type=int, default=150, help="seconds for the model (150)")
    one.add_argument("words", nargs=argparse.REMAINDER, help="-- <command> [args]")
    sub.add_parser("brief", help="the standing part of a job brief; nothing where the lane or the switch is off")
    return p.parse_args(argv)


def main(argv=None, launcher=None):
    args = parse_args(argv)
    if args.command == "brief":
        return brief()
    launcher = launcher or [sys.executable, LOCAL_JOB]
    return run(args, launcher) if args.command == "run" else read(args, launcher)


if __name__ == "__main__":
    sys.exit(main())
