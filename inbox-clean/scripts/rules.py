#!/usr/bin/env python3
"""Owner inbox rules for /mail clean (T20261211-188420).

The rules file is a YAML list in the owner's PRIVATE profile (default <profile>/ccxp-inbox-rules.yml, mode 600).
It holds addresses, so nothing here prints a match value to stdout except `export-gmail`, `list --full` and `match`
(the hit lines name the rule only). This module never talks to Gmail.

Usage (via inbox-clean.sh rules ...; --file F and --default-file F are set by the caller):
  validate                       exit 0 ok, 4 invalid (message names the rule and the field, never the value)
  list                           TSV: name, action, label, origin, added, match keys
  add --name N [--to A] [--from A] [--from-domain D] [--subject-contains S] [--list-id L]
      --action label|archive|label+archive [--label L] [--origin owner|proposed] [--added YYYY-MM-DD]
  remove --name N
  match                          stdin TSV thread_id, from, to, subject, list_id -> `thread_id<TAB>rule<TAB>name` (first rule wins)
  export-gmail                   Gmail filter XML (mailFilters.xml) on stdout
  expand                         stdin rule names -> `name<TAB>action<TAB>label` (exit 4 for an unknown name)
  check-labels                   stdin labels -> exit 0 when every one is an allowed owner label, 4 otherwise
Exit: 0 ok, 2 usage, 3 unreadable, 4 invalid/refused, 5 unattended run may not change rules.
"""
import datetime
import os
import re
import sys
import tempfile
from xml.sax.saxutils import quoteattr

import yaml

MATCH_KEYS = ("to", "from", "from_domain", "subject_contains", "list_id")
ACTIONS = ("label", "archive", "label+archive")
ORIGINS = ("owner", "proposed")
NAME_RE = re.compile(r"[a-z0-9][a-z0-9_-]{0,63}")
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}")
LABEL_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9 _.-]{0,99}(/[A-Za-z0-9][A-Za-z0-9 _.-]{0,99})*")
CCXP_RE = re.compile(r"ccxp/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*")
# Gmail system labels (any case) and the CATEGORY_* family: never an owner label, never added by a rule.
SYSTEM_LABELS = {"inbox", "trash", "spam", "sent", "draft", "drafts", "unread", "starred", "important", "chat",
                 "snoozed", "scheduled", "outbox", "all mail", "category", "yellow_star", "blue_star", "red_star",
                 "orange_star", "green_star", "purple_star", "red_bang", "orange_guillemet", "yellow_bang",
                 "green_check", "blue_info", "purple_question"}
ADDR_RE = re.compile(r"[^\s<>,;\"']+@[^\s<>,;\"']+")


class Bad(Exception):
    def __init__(self, msg, rc=4):
        super().__init__(msg)
        self.rc = rc


def die(msg, rc=4):
    print("inbox-clean: " + msg, file=sys.stderr)
    sys.exit(rc)


def label_problem(label):
    """Why `label` is not an allowed owner label, or None. The ccxp/ namespace is allowed too."""
    if not isinstance(label, str) or not LABEL_RE.fullmatch(label) or label.endswith((" ", ".")):
        return "label is not a plain Gmail label name"
    first = label.split("/")[0].lower().strip()
    if first in SYSTEM_LABELS or first.startswith("category_") or first.startswith("category "):
        return "label is a Gmail system label"
    return None


def check_rule(idx, r, names):
    where = "rule %d" % idx
    if not isinstance(r, dict):
        raise Bad("%s: not a mapping" % where)
    name = r.get("name")
    if not isinstance(name, str) or not NAME_RE.fullmatch(name):
        raise Bad("%s: name must match [a-z0-9][a-z0-9_-]*" % where)
    where = "rule '%s'" % name
    if name in names:
        raise Bad("%s: duplicate name" % where)
    names.add(name)
    unknown = set(r) - {"name", "match", "action", "label", "origin", "added"}
    if unknown:
        raise Bad("%s: unknown field(s) %s" % (where, ",".join(sorted(map(str, unknown)))))
    m = r.get("match")
    if not isinstance(m, dict) or not m:
        raise Bad("%s: match must be a non-empty mapping" % where)
    for k, v in m.items():
        if k not in MATCH_KEYS:
            raise Bad("%s: unknown match key '%s' (allowed: %s)" % (where, k, ", ".join(MATCH_KEYS)))
        if not isinstance(v, str) or not v.strip() or re.search(r"[\x00-\x1f]", v):
            raise Bad("%s: match.%s must be a non-empty single-line string" % (where, k))
    act = r.get("action")
    if act not in ACTIONS:
        raise Bad("%s: action must be one of %s" % (where, "|".join(ACTIONS)))
    label = r.get("label")
    if "label" in act:
        if label is None:
            raise Bad("%s: action %s needs a label" % (where, act))
        p = label_problem(label)
        if p:
            raise Bad("%s: %s" % (where, p))
    elif label is not None:
        raise Bad("%s: action archive takes no label" % where)
    if r.get("origin") not in ORIGINS:
        raise Bad("%s: origin must be owner or proposed" % where)
    added = r.get("added")
    if isinstance(added, datetime.date):
        added = added.isoformat()
    if not isinstance(added, str) or not DATE_RE.fullmatch(added):
        raise Bad("%s: added must be YYYY-MM-DD" % where)
    r["added"] = added


def load(path, explicit=False):
    if not os.path.exists(path):
        if explicit:
            raise Bad("rules file not found", 3)
        return []
    try:
        with open(path) as fh:
            data = yaml.safe_load(fh)
    except (OSError, ValueError, yaml.YAMLError) as e:
        raise Bad("cannot read rules file: %s" % type(e).__name__, 3)
    if data is None:
        return []
    if not isinstance(data, list):
        raise Bad("rules file must be a YAML list")
    names = set()
    for i, r in enumerate(data, 1):
        check_rule(i, r, names)
    return data


def has_comment(text):
    """A comment stands between two tokens; a # inside a value does not count."""
    end = 0
    for token in yaml.scan(text):
        if "#" in text[end:token.start_mark.index]:
            return True
        end = max(end, token.end_mark.index)
    return "#" in text[end:]


def keep_comments(path, text):
    """The re-dump drops comments: keep a copy of a file that has them, and name it."""
    if not has_comment(text):
        return
    stem = "%s.bak-%s" % (path, datetime.datetime.now().strftime("%Y%m%d-%H%M%S"))
    copy, n = stem, 0
    while os.path.lexists(copy):
        n += 1
        copy = "%s-%d" % (stem, n)
    fd = os.open(copy, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as out:
        out.write(text)
    print("rules: comments are not kept in the file; it is copied as it was to %s" % copy, file=sys.stderr)


def save(path, rules):
    real = os.path.realpath(path)  # a linked rules file stays a link
    d = os.path.dirname(real)
    os.makedirs(d, mode=0o700, exist_ok=True)
    if os.path.exists(path):
        with open(path) as src:
            text = src.read()
        keep_comments(path, text)
        fd = os.open(path + ".bak", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as out:
            out.write(text)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".ccxp-inbox-rules-")
    try:
        with os.fdopen(fd, "w") as out:
            yaml.safe_dump(rules, out, sort_keys=False, default_flow_style=False, allow_unicode=True)
        linked = os.path.islink(path) and os.path.exists(real)  # its mode is the user's
        os.chmod(tmp, os.stat(real).st_mode & 0o777 if linked else 0o600)
        os.replace(tmp, real)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def addrs(s):
    """Addresses of a From/To header. A display name never counts: only the <addr> part, or a bare address."""
    out = []
    for part in re.sub(r'"(?:[^"\\]|\\.)*"', "", s or "").split(","):
        m = re.search(r"<([^<>]*)>", part)
        out += ADDR_RE.findall(m.group(1) if m else part)
    return [a.lower().rstrip(".") for a in out]


def list_id(s):
    s = s or ""
    m = re.search(r"<([^<>]+)>", s)
    return (m.group(1) if m else s).strip().lower()


def hit(rule, frm, to, subj, lid):
    m = rule["match"]
    f, t = addrs(frm), addrs(to)
    for k, v in m.items():
        v = v.strip().lower()
        if k == "to":
            ok = v in t
        elif k == "from":
            ok = v in f
        elif k == "from_domain":
            v = v.lstrip("@")
            ok = any(a.rsplit("@", 1)[1] == v or a.rsplit("@", 1)[1].endswith("." + v) for a in f)
        elif k == "subject_contains":
            ok = v in (subj or "").lower()
        else:
            ok = list_id(lid) == v.strip("<>")
        if not ok:
            return False
    return True


def cmd_match(rules):
    for n, line in enumerate(sys.stdin.read().splitlines(), 1):
        if not line.strip():
            continue
        cols = (line.split("\t") + [""] * 5)[:5]
        tid = cols[0]
        if not re.match(r"^[0-9a-f]{6,32}$", tid):
            raise Bad("line %d: bad thread id" % n)
        for r in rules:
            if hit(r, cols[1], cols[2], cols[3], cols[4]):
                print("%s\trule\t%s" % (tid, r["name"]))
                break


def gmail_props(rule):
    props = []
    for k, v in rule["match"].items():
        v = v.strip()
        if k == "to":
            props.append(("to", v))
        elif k == "from":
            props.append(("from", v))
        elif k == "from_domain":
            props.append(("from", "@" + v.lstrip("@")))
        elif k == "subject_contains":
            props.append(("subject", v))
        else:
            props.append(("hasTheWord", 'list:"%s"' % v.strip("<>").replace('"', "")))
    act = rule["action"]
    if "label" in act:
        props.append(("label", rule["label"]))
    else:
        props.append(("label", "ccxp/archived"))
    if "archive" in act:
        props.append(("shouldArchive", "true"))
    return props


def cmd_export(rules):
    out = ["<?xml version='1.0' encoding='UTF-8'?>",
           "<feed xmlns='http://www.w3.org/2005/Atom' xmlns:apps='http://schemas.google.com/apps/2006'>",
           "  <title>Mail Filters</title>"]
    for r in rules:
        out.append("  <entry>")
        out.append("    <category term='filter'></category>")
        out.append("    <title>Mail Filter</title>")
        out.append("    <content></content>")
        for k, v in gmail_props(r):
            out.append("    <apps:property name=%s value=%s/>" % (quoteattr(k), quoteattr(v)))
        out.append("  </entry>")
    out.append("</feed>")
    print("\n".join(out))


def parse_args(argv, spec):
    """Tiny flag parser: spec maps flag -> dest; every flag takes one value."""
    got, i = {}, 0
    while i < len(argv):
        a = argv[i]
        if a not in spec or i + 1 >= len(argv):
            raise Bad("unknown or incomplete argument '%s'" % a if a.startswith("-") else "unexpected argument", 2)
        got[spec[a]] = argv[i + 1]
        i += 2
    return got


def main(argv):
    sys.stdin.reconfigure(errors="replace")   # undecodable input fails the validators, never a traceback
    path = os.environ.get("CCXP_INBOX_RULES_FILE", "")
    default = ""
    explicit = False
    rest = []
    i = 0
    while i < len(argv):   # --file / --default-file may come before or after the verb
        if argv[i] in ("--file", "--default-file") and i + 1 < len(argv):
            if argv[i] == "--file":
                path, explicit = argv[i + 1], True
            else:
                default = argv[i + 1]
            i += 2
        else:
            rest.append(argv[i])
            i += 1
    path = path or default
    if not rest:
        raise Bad("rules: verb needed (validate|list|add|remove|match|export-gmail)", 2)
    verb, args = rest[0], rest[1:]
    if verb == "check-labels":
        bad = [l for l in sys.stdin.read().splitlines()
               if l and not (CCXP_RE.fullmatch(l) if l.startswith("ccxp/") else not label_problem(l))]
        if bad:
            raise Bad("a label in the note is not allowed")
        return
    if not path:
        raise Bad("rules: no rules file (set --file, CCXP_INBOX_RULES_FILE or a profile dir)", 3)
    if verb in ("add", "remove") and os.environ.get("CCXP_CRON_MODE") == "1":
        raise Bad("an unattended run (CCXP_CRON_MODE=1) never changes the rules file", 5)
    rules = load(path, explicit and verb in ("validate", "list", "match", "export-gmail", "expand"))
    if verb == "validate":
        if os.path.exists(path) and os.stat(path).st_mode & 0o077:
            print("inbox-clean: warning: rules file is readable by others; chmod 600", file=sys.stderr)
        print("ok rules=%d" % len(rules))
    elif verb == "list":
        for r in rules:
            print("\t".join([r["name"], r["action"], r.get("label") or "-", r["origin"], r["added"], ",".join(r["match"])]))
    elif verb == "match":
        cmd_match(rules)
    elif verb == "export-gmail":
        cmd_export(rules)
    elif verb == "expand":
        by = {r["name"]: r for r in rules}
        for name in sys.stdin.read().split():
            if name not in by:
                raise Bad("rule '%s' is not in the rules file" % name)
            print("%s\t%s\t%s" % (name, by[name]["action"], by[name].get("label") or "-"))
    elif verb == "remove":
        g = parse_args(args, {"--name": "name"})
        keep = [r for r in rules if r["name"] != g.get("name")]
        if len(keep) == len(rules):
            raise Bad("no rule named '%s'" % g.get("name", ""))
        save(path, keep)
        print("removed %s" % g["name"])
    elif verb == "add":
        spec = {"--name": "name", "--action": "action", "--label": "label", "--origin": "origin", "--added": "added",
                "--to": "to", "--from": "from", "--from-domain": "from_domain",
                "--subject-contains": "subject_contains", "--list-id": "list_id"}
        g = parse_args(args, spec)
        rule = {"name": g.get("name"),
                "match": {k: g[k] for k in MATCH_KEYS if k in g},
                "action": g.get("action")}
        if "label" in g:
            rule["label"] = g["label"]
        rule["origin"] = g.get("origin", "owner")
        rule["added"] = g.get("added") or datetime.date.today().isoformat()
        check_rule(len(rules) + 1, rule, {r["name"] for r in rules})
        save(path, rules + [rule])
        print("added %s" % rule["name"])
    else:
        raise Bad("rules: unknown verb '%s'" % verb, 2)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Bad as e:
        die(str(e), e.rc)
    except BrokenPipeError:
        pass
