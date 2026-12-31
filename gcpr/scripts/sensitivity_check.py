#!/usr/bin/env python3
"""Sensitivity check for /pr land: customer/partner names in added lines and commit messages.

The deny-list is private and NEVER committed. Same posture as
repo-conventions/scripts/lint_identifiers.py (env var or file, unset = no-op),
but this check needs whole-word matching and must not echo the matched term,
so it carries its own small matcher instead of calling that linter (which
substring-matches and prints the term).

Deny-list / alias map (private, outside the repo): SENSITIVE_NAMES_DENYLIST_FILE
(path) wins over SENSITIVE_NAMES_DENYLIST (same content inline); when neither is
set the default file ${XDG_CONFIG_HOME:-~/.config}/ccxp/sensitive-aliases is read
if it exists. One entry per line: `term` or `term => alias` (the alias, a safe
stand-in such as `customer A`, is printed as the suggested replacement; the term
never is). Blank lines and lines starting with # are ignored. Matching is
whole-word and case-insensitive.

--pii adds pattern classes that need no list: e-mail addresses (except example.*,
anthropic.com, github.com, reserved test TLDs; extend with
SENSITIVE_PII_EMAIL_ALLOW=dom1,dom2) and US SSN-shaped numbers. --text-file F
scans a whole file (context file, ledger, Slack draft); its path is redacted
when it matches.

Scope: lines ADDED by the working tree and the index vs HEAD (untracked too),
by every commit in <base>..HEAD (a merge: its own changes), and the text of those
commit messages plus any --message-file (a drafted commit message or PR text).
--committed leaves the working tree out: what a push publishes.

Output never contains a term or the matched line: only `HIT <where>` rows and a
count. Exit 0 clean or not configured (fail-soft, warns on stderr), 1 hits, 2 not
checked (git failed, a given file or a configured list cannot be read).

Usage: sensitivity_check.py [--base-ref REF] [--message-file F]...
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys

EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"


DEFAULT_LIST = os.path.join(
    os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
    "ccxp", "sensitive-aliases")
EMAIL_RX = re.compile(r"[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,})(?![\w-])")
SSN_RX = re.compile(r"(?<![\w-])\d{3}-\d{2}-\d{4}(?![\w-])")
EMAIL_OK = ("example.com", "example.org", "example.net", "anthropic.com",
            "github.com", "gitlab.com", "bitbucket.org", "localhost")
EMAIL_OK_TLD = ("test", "invalid", "example", "local", "localhost")


def pii_kinds(text):
    kinds = []
    extra = [d.strip().lower() for d in
             os.environ.get("SENSITIVE_PII_EMAIL_ALLOW", "").split(",") if d.strip()]
    for m in EMAIL_RX.finditer(text):
        if text[max(0, m.start() - 0):m.end()].lower().startswith("git@"):
            continue
        dom = m.group(1).lower()
        ok = EMAIL_OK + tuple(extra)
        if dom.rsplit(".", 1)[-1] in EMAIL_OK_TLD or any(
                dom == d or dom.endswith("." + d) for d in ok):
            continue
        kinds.append("email")
        break
    if SSN_RX.search(text):
        kinds.append("ssn")
    return kinds


def load_entries():
    """Return (terms, aliases): aliases maps lower(term) -> safe alias text."""
    path = os.environ.get("SENSITIVE_NAMES_DENYLIST_FILE", "")
    raw = None
    if path:
        try:
            with open(path, encoding="utf-8") as fh:
                raw = fh.read()
        except (OSError, UnicodeDecodeError):
            # a configured list that cannot be read is not "no list": the names were meant to be checked
            raise DenyListError
    if raw is None:
        raw = os.environ.get("SENSITIVE_NAMES_DENYLIST", "")
    if not raw and not path:
        try:
            with open(DEFAULT_LIST, encoding="utf-8") as fh:
                raw = fh.read()
        except FileNotFoundError:
            raw = ""
        except (OSError, UnicodeDecodeError):
            raise DenyListError
    terms, aliases = [], {}
    for ln in raw.splitlines():
        ln = ln.strip()
        if not ln or ln.startswith("#"):
            continue
        term, sep, alias = ln.partition("=>")
        term, alias = term.strip(), alias.strip()
        if term:
            terms.append(term)
            if sep and alias:
                aliases[term.lower()] = alias
    return terms, aliases


# writing that puts no space between words (or glues particles on): Thai, kana, bopomofo,
# Han, Hangul. A neighbour of these does not make a name part of a longer word.
_UNSPACED = (r"\u0e00-\u0e7f\u3005-\u3007\u3040-\u30ff\u3100-\u318f\u31f0-\u31ff\u3400-\u4dbf"
             r"\u4e00-\u9fff\uac00-\ud7af\uf900-\ufaff\uff66-\uff9f\U00020000-\U0003ffff")


def _whole_word(term):
    """The term as a pattern: whole-word on each side whose own character is of a spaced script."""
    spaced = [not re.match("[%s]" % _UNSPACED, c) for c in (term[0], term[-1])]
    before = r"(?<![^\W%s])" % _UNSPACED if spaced[0] else ""
    after = r"(?![^\W%s])" % _UNSPACED if spaced[1] else ""
    return before + re.escape(term) + after


def build_regex(terms):
    if not terms:
        return re.compile(r"(?!x)x")
    alts = "|".join(_whole_word(t) for t in sorted(set(terms), key=len, reverse=True))
    return re.compile(r"(?:%s)" % alts, re.IGNORECASE)


class GitError(Exception):
    pass


class DenyListError(Exception):
    pass


def git(*args, check=True):
    r = subprocess.run(["git", "-c", "core.quotepath=off", *args], capture_output=True)
    if check and r.returncode != 0:
        raise GitError(args[0])
    # decoded here, not by text=True: that would make a lone carriage return end a diff line
    return r.returncode, r.stdout.decode("utf-8", "replace")


# plain added lines whatever the git config or attributes say
DIFF = ("-U0", "--text", "--no-color", "--no-ext-diff", "--no-textconv",
        "--inter-hunk-context=0", "--src-prefix=a/", "--dst-prefix=b/")
MEDIA = (".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".pdf", ".woff", ".woff2", ".ttf",
         ".otf", ".mp4", ".mov")


_UNQUOTE = {"\\\\": "\\", '\\"': '"', "\\t": "\t", "\\n": "\n"}


def clean_path(p):
    p = p.split("\t")[0] if not p.startswith('"') else p
    if p.startswith('"') and p.endswith('"'):
        p = re.sub(r'\\[\\"tn]', lambda m: _UNQUOTE[m.group(0)], p[1:-1])
    return p


def added_lines(diff_text):
    """Yield (path, lineno, text, sha_or_None) for each added line of a -U0 diff.

    Hunk lengths from the @@ header decide which rows are content, so an added
    line that itself starts with "++" or "+++ " is still scanned.
    """
    path, ln, sha = None, 0, None
    rem_add = rem_del = 0
    for row in diff_text.split("\n"):
        if rem_add or rem_del:
            if row.startswith("-") and rem_del:
                rem_del -= 1
                continue
            if row.startswith("+") and rem_add:
                rem_add -= 1
                if path:
                    yield path, ln, row[1:], sha
                ln += 1
                continue
            if row.startswith("\\"):
                continue
            rem_add = rem_del = 0
        if row.startswith("COMMIT "):
            sha, path = row[7:15], None
        elif row.startswith("+++ "):
            p = clean_path(row[4:])
            path = None if p == "/dev/null" else (p[2:] if p.startswith("b/") else p)
        elif row.startswith("@@"):
            m = re.match(r"@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", row)
            if m:
                rem_del = int(m.group(1)) if m.group(1) is not None else 1
                ln = int(m.group(2))
                rem_add = int(m.group(3)) if m.group(3) is not None else 1


def textual(rows):
    """The added lines, without those of a picture or the like: a media name AND a NUL byte.
    A text file under such a name is read like any other."""
    rows = list(rows)
    binary = {(sha, path) for path, _, text, sha in rows
              if "\0" in text and path.lower().endswith(MEDIA)}
    return [r for r in rows if (r[3], r[0]) not in binary]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--base-ref", default="")
    ap.add_argument("--message-file", action="append", default=[])
    ap.add_argument("--text-file", action="append", default=[])
    ap.add_argument("--pii", action="store_true")
    ap.add_argument("--text-only", action="store_true",
                    help="check the given files alone, not the repository")
    ap.add_argument("--committed", action="store_true",
                    help="what a push publishes: the commits after --base-ref, not the working tree")
    args = ap.parse_args(argv)
    if args.committed and not args.base_ref:
        ap.error("--committed needs --base-ref")

    try:
        terms, aliases = load_entries()
    except DenyListError:
        print("SENSITIVITY=blocked reason=deny-list-unreadable")
        print("sensitivity-check: the configured deny-list cannot be read (check "
              "SENSITIVE_NAMES_DENYLIST_FILE); names were NOT checked", file=sys.stderr)
        return 2
    if not terms and not args.pii:
        print("sensitivity-check: WARNING no deny-list configured (set "
              "SENSITIVE_NAMES_DENYLIST_FILE, SENSITIVE_NAMES_DENYLIST or create "
              "~/.config/ccxp/sensitive-aliases); "
              "customer/partner names were NOT checked", file=sys.stderr)
        print("SENSITIVITY=skipped")
        return 0
    rx = build_regex(terms)
    names_off = not terms
    if names_off:
        print("sensitivity-check: WARNING no deny-list configured; customer/partner "
              "names were NOT checked (PII patterns only)", file=sys.stderr)
    hits = []

    def label(path):
        # A path that itself matches is never printed: an opaque id stands in.
        if rx.search(path):
            return "file#" + hashlib.sha1(path.encode()).hexdigest()[:8]
        return path

    def suggest(text):
        # Only the alias (a safe stand-in) is ever printed, never the term.
        for m in rx.finditer(text):
            a = aliases.get(m.group(0).lower())
            if a:
                return f' use "{a}"'
        return ""

    def scan(path, ln, text, sha=None):
        where = f"{label(path)}:{ln}" + (f" ({sha})" if sha else "")
        if rx.search(text):
            hits.append(where + suggest(text))
        if args.pii:
            for k in pii_kinds(text):
                hits.append(f"{where} [pii:{k}]")

    def scan_name(path, sha=None):
        if rx.search(path):
            hits.append(f"{label(path)}:name" + (f" ({sha})" if sha else ""))

    def scan_working_tree():
        rc, _ = git("rev-parse", "--verify", "-q", "HEAD", check=False)
        head = "HEAD" if rc == 0 else EMPTY_TREE
        names = ""
        # the index too: a staged line stays staged when the working file is changed back
        for staged in ((), ("--cached",)):
            _, diff = git("diff", *staged, *DIFF, head)
            for path, ln, text, _ in textual(added_lines(diff)):
                scan(path, ln, text)
            _, more = git("diff", *staged, "--name-only", "-z", "--diff-filter=ACMR", head)
            names += more
        _, untracked = git("ls-files", "-o", "--exclude-standard", "-z")
        for path in filter(None, (names + untracked).split("\0")):
            scan_name(path)
        for path in filter(None, untracked.split("\0")):
            try:
                with open(path, "rb") as fh:
                    data = fh.read()
            except OSError:
                if not os.path.isfile(path):  # a nested repository or a dead link: nothing to read
                    continue
                print("SENSITIVITY=blocked reason=untracked-file-unreadable")
                return 2
            if b"\0" in data:
                continue
            for i, text in enumerate(data.decode("utf-8", "replace").splitlines(), 1):
                scan(path, i, text)

        return 0

    def scan_commits():
        span = f"{args.base_ref}..HEAD"
        # a merge is read for what it changed itself (conflict fixes), not for what it brought in
        # remerge needs git 2.36; an older one reads a merge against its first parent (more, not less)
        old, _ = git("log", "-0", "--diff-merges=remerge", check=False)
        merges = "--diff-merges=" + ("first-parent" if old else "remerge")
        _, log = git("log", merges, "-p", *DIFF, "--format=COMMIT %H", span)
        _, cnames = git("log", merges, "--name-only", "-z", "--diff-filter=ACMR",
                        "--format=", span)
        # an octopus merge has no remerge diff: compare it with its first parent
        _, octopus = git("rev-list", "--min-parents=3", span)
        for sha in octopus.split():
            _, diff = git("diff", *DIFF, f"{sha}^1", sha)
            log += f"\nCOMMIT {sha}\n{diff}"
            _, more = git("diff", "--name-only", "-z", "--diff-filter=ACMR", f"{sha}^1", sha)
            cnames += more
        for path, ln, text, sha in textual(added_lines(log)):
            scan(path, ln, text, sha)
        for path in filter(None, cnames.split("\0")):
            scan_name(path.strip("\n"))
        _, msgs = git("log", "--format=%h%x1f%B%x1e", span)
        for rec in filter(str.strip, msgs.split("\x1e")):
            sha, _, body = rec.strip().partition("\x1f")
            for i, text in enumerate(body.splitlines(), 1):
                if rx.search(text):
                    hits.append(f"commit {sha} message:{i}" + suggest(text))
                if args.pii:
                    for k in pii_kinds(text):
                        hits.append(f"commit {sha} message:{i} [pii:{k}]")

    try:
        if not args.text_only:
            if not args.committed and scan_working_tree():
                return 2
            if args.base_ref:
                scan_commits()
    except GitError as e:
        print(f"SENSITIVITY=blocked reason=git-{e}-failed")
        return 2

    for mf in args.message_file:
        try:
            with open(mf, encoding="utf-8", errors="replace") as fh:
                lines = fh.read().splitlines()
        except OSError:
            print("SENSITIVITY=blocked reason=message-file-unreadable")
            return 2
        for i, text in enumerate(lines, 1):
            if rx.search(text):
                hits.append(f"message-file:{i}" + suggest(text))
            if args.pii:
                for k in pii_kinds(text):
                    hits.append(f"message-file:{i} [pii:{k}]")

    for tf in args.text_file:
        try:
            with open(tf, encoding="utf-8", errors="replace") as fh:
                lines = fh.read().splitlines()
        except OSError:
            print("SENSITIVITY=blocked reason=text-file-unreadable")
            return 2
        for i, text in enumerate(lines, 1):
            scan(tf, i, text)

    hits = list(dict.fromkeys(hits))
    for h in hits:
        print(f"HIT {h}")
    if hits:
        print(f"SENSITIVITY=blocked count={len(hits)}")
        print("sensitivity-check: replace names with aliases (customer A / partner B); "
              "do not print the matched term", file=sys.stderr)
        return 1
    print(f"SENSITIVITY=clean terms={len(set(terms))}" + (" pii=on" if args.pii else "")
          + (" names=skipped" if names_off else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
