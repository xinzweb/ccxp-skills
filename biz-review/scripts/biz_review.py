#!/usr/bin/env python3
"""biz_review.py: the deterministic parts of /biz-review (read-only; writes only to stdout).

  biz_review.py config [--config F]
      validate the profile config, print one TSV row per section: idx name kind skill args note
  biz_review.py queue-health [--hub P] [--stale-days N] [--old-days N] [--today D] [--input F]
      section block from `todo-hub.sh --json` (or F): claimed and open tasks older than N days (by id date)
  biz_review.py email-query --label L
      the Gmail search string for a needs-reply label
  biz_review.py email-flag [--days N] [--today D] [--input F|-]
      section block from a JSON array of threads: waiting more than N days for our reply
  biz_review.py assemble --dir D [--date D]
      one report from the section files D/*.txt (sorted): headline, per-section status, top 3 actions

Section block (what every section prints and `assemble` reads):
  STATUS: green|amber|red|unknown
  EVIDENCE: one line
  ACTION: one line      (zero to three)
"""
import datetime
import json
import os
import re
import subprocess
import sys

BUILTIN = {"queue-health", "email-digest"}
SECTION_KEYS = {"skill", "name", "args", "note"}
TOP_KEYS = {"sections"}
STATUSES = ("red", "amber", "green", "unknown")
SKILL_NAME = re.compile(r"(?:[a-z0-9][a-z0-9-]*:)?[a-z0-9][a-z0-9-]*")
HERE = os.path.dirname(os.path.abspath(__file__))


def default_config():
    return os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude"), "ccxp-biz-review.yml")


def load_yaml(path):
    try:
        import yaml
        with open(path) as f:
            return yaml.safe_load(f)
    except ImportError:
        out = subprocess.run(["yq", "-o=json", ".", path], capture_output=True, text=True, check=True)
        return json.loads(out.stdout)


def one_line(s, cap=200):
    return re.sub(r"\s+", " ", str(s)).strip()[:cap]


def block(status, evidence, actions=()):
    lines = ["STATUS: %s" % status, "EVIDENCE: %s" % one_line(evidence)]
    lines += ["ACTION: %s" % one_line(a) for a in list(actions)[:3]]
    return "\n".join(lines)


def cmd_config(argv):
    path = argv[argv.index("--config") + 1] if "--config" in argv else default_config()
    if not os.path.isfile(path):
        print("biz-review: no config at %s (see biz-review/biz-review.example.yml)" % path, file=sys.stderr)
        return 2
    if os.stat(path).st_mode & 0o077:
        print("biz-review: warning: %s is not mode 600; run chmod 600" % path, file=sys.stderr)
    try:
        data = load_yaml(path)
    except Exception as e:  # noqa: BLE001 - any parser failure is a config error
        print("biz-review: %s does not parse: %s" % (path, one_line(e)), file=sys.stderr)
        return 1
    errs = []
    if not isinstance(data, dict) or not isinstance(data.get("sections"), list) or not data["sections"]:
        errs.append("sections must be a non-empty list")
        data = {"sections": []}
    for k in data:
        if k not in TOP_KEYS:
            errs.append("unknown top-level key '%s'" % k)
    rows, seen = [], set()
    for i, s in enumerate(data["sections"], 1):
        if not isinstance(s, dict) or not set(s) <= SECTION_KEYS or not isinstance(s.get("skill"), str):
            errs.append("section %d must be {skill: ..., name: ..., args: ..., note: ...}" % i)
            continue
        skill = s["skill"].strip().lstrip("/")
        if not SKILL_NAME.fullmatch(skill):
            errs.append("section %d: bad skill name '%s' (use <plugin>:<skill> or a built-in)" % (i, s["skill"]))
            continue
        name = s.get("name") or skill.split(":")[-1]
        if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", str(name)) or name in seen:
            errs.append("section %d: name '%s' must be unique lowercase letters, digits and hyphens" % (i, name))
            continue
        seen.add(name)
        for k in ("args", "note"):
            if k in s and not isinstance(s[k], str):
                errs.append("section %d: %s must be a string" % (i, k))
        rows.append((i, name, "builtin" if skill in BUILTIN else "skill", skill, one_line(s.get("args", "")),
                     one_line(s.get("note", ""))))
    if errs:
        for e in errs:
            print("%s: %s" % (path, e), file=sys.stderr)
        return 1
    for r in rows:
        print("\t".join(str(x) if x != "" else "-" for x in r))
    return 0


def opt(argv, name, default=None):
    return argv[argv.index(name) + 1] if name in argv and argv.index(name) + 1 < len(argv) else default


def today_of(argv):
    t = opt(argv, "--today")
    return datetime.date.fromisoformat(t) if t else datetime.date.today()


def id_date(task_id):
    m = re.match(r"T(\d{4})(\d{2})(\d{2})-", task_id or "")
    if not m:
        return None
    try:
        return datetime.date(int(m.group(1)), int(m.group(2)), int(m.group(3)))
    except ValueError:
        return None


def cmd_queue_health(argv):
    stale, old = int(opt(argv, "--stale-days", 14)), int(opt(argv, "--old-days", 30))
    today = today_of(argv)
    src = opt(argv, "--input")
    if src:
        with open(src) as f:
            raw = f.read()
    else:
        script = os.path.join(HERE, "..", "..", "todo", "scripts", "todo-hub.sh")
        cmd = ["bash", script, "--json"] + (["--hub", opt(argv, "--hub")] if opt(argv, "--hub") else [])
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode != 0:
            print(block("unknown", "todo-hub.sh failed: %s" % one_line(r.stderr, 120)))
            return 0
        raw = r.stdout
    data = json.loads(raw)
    tasks = data.get("tasks", [])
    claimed = [t for t in tasks if t.get("claimed_by")]
    stale_claims = [t for t in claimed if (id_date(t.get("id")) or today) < today - datetime.timedelta(days=stale)]
    old_open = [t for t in tasks if not t.get("claimed_by") and (id_date(t.get("id")) or today) < today - datetime.timedelta(days=old)]
    gated = [t for t in tasks if t.get("gated")]
    if len(stale_claims) >= 3 or len(old_open) >= 25:
        status = "red"
    elif stale_claims or len(old_open) >= 10:
        status = "amber"
    else:
        status = "green"
    ev = "%d open across %d repos; %d claimed on tasks over %dd old; %d unclaimed over %dd old; %d gated" % (
        len(tasks), len(data.get("members", [])), len(stale_claims), stale, len(old_open), old, len(gated))
    actions = []
    if stale_claims:
        oldest = sorted(stale_claims, key=lambda t: t.get("id", ""))[0]
        actions.append("Release or finish stale claims, oldest %s:%s" % (oldest.get("repo", "?"), oldest.get("id")))
    if old_open:
        oldest = sorted(old_open, key=lambda t: t.get("id", ""))[0]
        actions.append("Close, park or schedule tasks over %dd old, oldest %s:%s" % (old, oldest.get("repo", "?"), oldest.get("id")))
    for w in data.get("warnings", [])[:1]:
        actions.append("Hub warning: %s" % w)
    print(block(status, ev, actions))
    return 0


def cmd_email_query(argv):
    label = opt(argv, "--label")
    if not label:
        print("biz-review: email-query needs --label", file=sys.stderr)
        return 2
    print("label:%s" % re.sub(r"[/\s]+", "-", label.strip()))
    return 0


def cmd_email_flag(argv):
    days = int(opt(argv, "--days", 3))
    today = today_of(argv)
    src = opt(argv, "--input", "-")
    threads = json.load(sys.stdin if src == "-" else open(src))
    waiting = []
    for t in threads:
        if t.get("last_from_me"):
            continue
        try:
            age = (today - datetime.date.fromisoformat(str(t.get("last_date"))[:10])).days
        except ValueError:
            continue
        if age > days:
            waiting.append((age, t))
    waiting.sort(key=lambda x: -x[0])
    if not threads:
        status = "green"
    elif waiting and (len(waiting) >= 3 or waiting[0][0] > 2 * days):
        status = "red"
    elif waiting:
        status = "amber"
    else:
        status = "green"
    ev = "%d needs-reply threads; %d waiting over %dd" % (len(threads), len(waiting), days)
    actions = []
    for age, t in waiting[:3]:
        extra = "; ".join(x for x in (("due %s" % t["deadline"]) if t.get("deadline") else "",
                                      ("amount %s" % t["amount"]) if t.get("amount") else "") if x)
        actions.append("Reply to %s about '%s' (%dd waiting%s)" % (t.get("from", "?"), t.get("subject", "?"), age,
                                                                  ("; " + extra) if extra else ""))
    print(block(status, ev, actions))
    return 0


def parse_section(text):
    status, ev, actions = "unknown", "no result", []
    for line in text.splitlines():
        k, _, v = line.partition(":")
        k, v = k.strip().upper(), v.strip()
        if k == "STATUS" and v.lower() in STATUSES:
            status = v.lower()
        elif k == "EVIDENCE" and v:
            ev = v
        elif k == "ACTION" and v and len(actions) < 3:
            actions.append(v)
    return status, ev, actions


def cmd_assemble(argv):
    d = opt(argv, "--dir")
    if not d or not os.path.isdir(d):
        print("biz-review: assemble needs --dir", file=sys.stderr)
        return 2
    date = opt(argv, "--date") or datetime.date.today().isoformat()
    secs = []
    for fn in sorted(os.listdir(d)):
        if fn.endswith(".txt"):
            name = re.sub(r"^\d+-", "", fn[:-4])
            with open(os.path.join(d, fn)) as f:
                secs.append((name,) + parse_section(f.read()))
    if not secs:
        print("biz-review: no section files in %s" % d, file=sys.stderr)
        return 2
    counts = {s: sum(1 for x in secs if x[1] == s) for s in STATUSES}
    overall = "RED" if counts["red"] else "AMBER" if counts["amber"] or counts["unknown"] else "GREEN"
    out = ["Business review %s: %s (%d red, %d amber, %d green%s)" % (
        date, overall, counts["red"], counts["amber"], counts["green"],
        ", %d unknown" % counts["unknown"] if counts["unknown"] else "")]
    for name, status, ev, _ in secs:
        out.append("- [%s] %s: %s" % (status.upper(), name, ev))
    order = {"red": 0, "amber": 1, "unknown": 2, "green": 3}
    ranked = [(order[s[1]], i, a) for i, s in enumerate(secs) for a in s[3]]
    ranked.sort()
    top, seen = [], set()
    for _, _, a in ranked:
        if a.lower() not in seen:
            seen.add(a.lower())
            top.append(a)
    out.append("Top actions:")
    out += ["%d. %s" % (i, a) for i, a in enumerate(top[:3], 1)] or ["None."]
    print("\n".join(out))
    return 0


def main(argv):
    cmds = {"config": cmd_config, "queue-health": cmd_queue_health, "email-query": cmd_email_query,
            "email-flag": cmd_email_flag, "assemble": cmd_assemble}
    if not argv or argv[0] not in cmds:
        print(__doc__, file=sys.stderr)
        return 2
    if argv[0] in ("queue-health", "email-flag"):
        try:
            return cmds[argv[0]](argv[1:])
        except Exception as e:  # noqa: BLE001 - a section never crashes the review
            print(block("unknown", "%s failed: %s: %s" % (argv[0], type(e).__name__, one_line(e, 120))))
            return 0
    return cmds[argv[0]](argv[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
