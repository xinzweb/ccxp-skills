#!/usr/bin/env python3
"""PreToolUse(Bash) hook: deny commands that put a secret where it leaks.

Reads the Claude Code hook JSON on stdin and, when the command line holds a
secret, prints a JSON permissionDecision "deny" on stdout (exit 0), like
rm-guard.py. It never prints a matched value: token-shaped literals are masked
to a short prefix plus "...", every other value to its length only.

Rule ids (kept in step with the header of the hub repo's
scripts/lint-secret-handling.sh; tests/secret_guard_rules.bats compares them):
  token-literal   token-shaped literal (ghp_/github_pat_/xox*-/AKIA/private key/
                  Slack webhook, or SECRET_NAME=<long literal>)
  cmdline-secret  --token/--password <value>, password=<value>, curl -u u:p,
                  docker login -p <value>, user:pass@ URL, gh secret set --body,
                  NAME=<literal> for a secret-named variable
  echo-secret     echo/printf/cat<<< of a secret variable not piped to a
                  consumer or redirected to a file
  env-dump        bare env/printenv/export -p, printenv SECRET_NAME,
                  env|grep secret-ish, cat/head/grep ... .env
  set-x-secret    set -x / bash -x in the same command line as a secret variable
                  (hook semantics: one command line, not a whole script)

Scope: a heuristic backstop on the command string, not a sandbox. Text-only
commands (git commit/log/tag, gh pr|issue create|comment|edit, grep/rg/man, and
echo/printf for the flag rules) are not scanned for flag-like words, and heredoc
bodies are ignored except for token-shaped literals, unless the same command runs them
(bash <<EOF, or a file written by a heredoc then run by bash/source/./path): then the body is scanned
like a command. A script written in one call and run in another stays a documented gap.

Allow-list: .secret-guard-allow in the git toplevel of cwd, honoured only when
tracked and unmodified (an edit alone cannot grant a pass; a committed entry is
visible in review), one `rule-id:command-glob:reason` per line (rule id up to the
first colon, reason after the last, the glob may contain colons; the glob is
matched against the whole command string, `*` crosses spaces). Each hit is
logged like an override.

Override: CCXP_ALLOW_SECRETS=1 (handled by secret-guard.sh) still runs this
analyzer (--report-only) so the override log can name the rule ids.
"""
import fnmatch
import importlib.util
import json
import os
import re
import subprocess
import sys
import time


def load_heredocs():
    sys.dont_write_bytecode = True  # never leave __pycache__ next to the hooks
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "heredocs.py")
    spec = importlib.util.spec_from_file_location("heredocs", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


heredocs = load_heredocs()


def load_lexer():
    """rm-guard.py's shell lexer and analyzer (env-guard.py uses the same)."""
    sys.dont_write_bytecode = True
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "rm-guard.py")
    spec = importlib.util.spec_from_file_location("rm_guard", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rg = load_lexer()

RULE_IDS = ("token-literal", "cmdline-secret", "echo-secret", "env-dump", "set-x-secret")

# A secret-ish variable name: a whole "_"-separated word, so TOKENS_USED / TOKENIZER do not match.
SECRET_WORD = r"(?:TOKEN|SECRET|PASSWORD|PASSWD|PASSPHRASE|API_?KEY|APIKEY|PRIVATE_KEY|CREDENTIALS?|AUTH)"
# PAT counts only as an upper-case whole word (GH_PAT): a lowercase `pat` is a plain loop variable.
SECRET_NAME_RE = re.compile(r"(?:^|_)(?:(?i:" + SECRET_WORD + r")|PAT)(?:_|$)|(?i:(?:^|_)(?:gh|github)_pat(?:_|$))")
# AUTH/PAT alone are too common in config names (GH_AUTH=enabled): only echo/expansion rules use them.
STRONG_NAME_RE = re.compile(r"(?:^|_)(?:TOKEN|SECRET|PASSWORD|PASSWD|PASSPHRASE|API_?KEY|APIKEY|PRIVATE_KEY|CREDENTIALS?)(?:_|$)", re.I)
SAFE_SUFFIX = re.compile(r"_(?:FILE|PATH|NAME|ID|DIR|URL|VAR|ENV|LENGTH|LEN|COUNT|HOST|USER|MODE|TYPE|METHOD|ENABLED|ENABLE|DISABLED)$", re.I)

TOKEN_PATTERNS = [
    re.compile(r"\bgh[pousr]_[A-Za-z0-9]{20,}"),
    re.compile(r"\bgithub_pat_[A-Za-z0-9_]{20,}"),
    re.compile(r"\bglpat-[A-Za-z0-9_-]{20,}"),
    re.compile(r"\bxox[abprs]-[A-Za-z0-9-]{10,}"),
    re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"hooks\.slack\.com/services/T[A-Za-z0-9]+/B[A-Za-z0-9]+/[A-Za-z0-9]+"),
]
# NAME=<long literal> where NAME has a secret word; the value must mix a digit in (not a plain word or path).
NAMED_LITERAL = re.compile(
    r"(?<![\w$])([A-Za-z0-9_]*)=(['\"]?)([A-Za-z0-9+_\-]{16,})\2(?![A-Za-z0-9+_.\-])"
)
# NAME=<literal> as an env prefix or `-e NAME=literal`, any length >= 6, no expansion.
ENV_PREFIX = re.compile(r"(?:(?<=\s)|^)(?:-e\s+|--env[ =]\s*)?([A-Za-z_][A-Za-z0-9_]*)=(['\"]?)([^\s'\"$`()]{6,})\2(?=\s|$)")

FLAG_VALUE = re.compile(
    r"(?<![\w-])--(?:token|password|passwd|passphrase|api-key|apikey|auth-token|access-token)"
    r"(?:\s+|=)(?!-)(['\"]?)(\S+?)\1(?=\s|$|;|\||&)"
)
PASSWORD_ASSIGN = re.compile(r"(?<![\w-])password=(['\"]?)([^\s'\"$;|&]{4,})\1", re.I)
CURL_USER = re.compile(
    r"\bcurl\b[^|;&\n]*?\s(?:-[A-Za-z]*u\s*|--user[=\s]\s*)(['\"]?)([^\s:'\"]*):([^\s'\"]+)\1"
)
DOCKER_LOGIN = re.compile(r"\bdocker\s+login\b[^|;&\n]*?\s(?:-p|--password)(?:\s+|=)(['\"]?)(\S+?)\1(?=\s|$)")
MYSQL_P = re.compile(r"\b(?:mysql|mysqldump|mariadb)\w*\s[^|;&\n]*?\s-p([^\s-]\S*)")
URL_CREDS = re.compile(r"\b[a-z][a-z0-9+.-]*://[^\s/:@'\"]+:([^\s/@'\"]+)@")
GH_SECRET_BODY = re.compile(r"\bgh\s+secret\s+set\b[^|;&\n]*?\s(?:-b|--body)(?:\s+|=)(['\"]?)(\S+?)\1(?=\s|$)")

VAR_REF = re.compile(r"(?<!\\)\$\{?([A-Za-z_][A-Za-z0-9_]*)")

# Commands whose arguments are prose or patterns, not credentials.
TEXT_CMD = re.compile(
    r"\s*(?:grep|egrep|fgrep|rg|man|git\s+(?:commit|log|tag|notes)|gh\s+(?:pr|issue)\s+(?:create|comment|edit|review))\b"
)
ECHO_CMD = re.compile(r"\s*(?:echo|printf)\b")
# A pipe stage that prints its stdin back to the transcript.
PRINTING_SINK = re.compile(r"\s*(?:cat|sed|tee|base64|xxd|od|head|tail|less|more|awk|cut|tr|rev|nl|hexdump)\b")
ENV_FILE_CMD = re.compile(r"\s*(?:cat|head|tail|less|more|bat|grep|egrep|rg|sed|awk)\b")
ENV_FILE_ARG = re.compile(r"(?:^|\s)(?:<\s*)?(?:\S*/)?\.env(?:\.(?!tpl\b|example\b|sample\b|template\b)[A-Za-z0-9_-]+)?(?=\s|$)")
ENV_FILE_NAME = re.compile(r"\.env(?:\.(?!(?:tpl|example|sample|template)$)[A-Za-z0-9_-]+)?$")


GREPS = ("grep", "egrep", "fgrep", "rg")
# a grep pattern that can match a key name and its = but nothing of the value
NAMES_ONLY = re.compile(r"\^(?:\[\^=\]|\[[A-Za-z0-9_-]+\]|\$\{?\w+\}?|\w+)[*+]?=?$")
# a sed or awk program that keeps the key and drops or replaces the value
NAMES_SED = re.compile(r"s(.)=\.\*\1(?:(?!\1)[^&\\\n])*\1[gp]*$")
NAMES_AWK = re.compile(r"\{\s*print \$1;?\s*\}$")
READERS = GREPS + ("cat", "tac", "nl", "head", "tail", "less", "more", "bat", "sed", "awk")
# what a pipeline may pass through on its way to a stage that shows no value
PASS_THROUGH = GREPS + ("sort", "uniq", "tr", "head", "tail", "sed", "cut", "awk", "rev", "column", "paste")
# options that take the next word as their value
VALUE_OPTS = {
    "grep": "efABCmdD", "egrep": "efABCmdD", "fgrep": "efABCmdD", "rg": "efgtTABCmrEMdj",
    "sed": "ef", "awk": "fvF", "head": "nc", "tail": "nc", "cut": "bcdf",
}
VALUE_LONG = ("--regexp", "--file", "--after-context", "--before-context", "--context",
              "--max-count", "--glob", "--iglob", "--type", "--type-not", "--expression",
              "--include", "--exclude", "--exclude-dir", "--label", "--max-depth", "--maxdepth",
              "--sort", "--sortr", "--type-add", "--delimiter", "--fields")
# rg only: for grep, --color takes no separate word
RG_LONG = ("--color", "--colors", "--max-columns", "--max-filesize", "--threads", "--replace",
           "--encoding")
# where stdout still reaches the transcript
TERMINAL = re.compile(r"[0-9]+|-|/dev/(?:stdout|stderr|tty|fd/.*)|/proc/self/fd/.*|")
# a <( ) that source, `.` or the input of a read loop takes in is not printed
TAKEN_IN = re.compile(r"((?:\b(?:done|mapfile|readarray|read)\b[^|;&\n<]*<\s*)"
                      r"|(?:(?:^|[;&|{\n]|\bthen\s|\bdo\s)[ \t]*(?:source|\.)[ \t]+))<\(")
OPENERS = {"{": "}", "(": ")", "if": "fi", "for": "done", "select": "done", "while": "done",
           "until": "done", "case": "esac"}


def read_words(base, args):
    """(operands, flags, (option, value) pairs) of a reading command."""
    operands, flags, values, i, options = [], set(), [], 0, True
    takes = VALUE_OPTS.get(base, "")
    while i < len(args):
        a = args[i]
        i += 1
        if options and a == "--":
            options = False
        elif options and a.startswith("--"):
            name, eq, value = a.partition("=")
            flags.add(name)
            if (name in VALUE_LONG or base == "rg" and name in RG_LONG) and not eq:
                value = args[i] if i < len(args) else ""
                i += 1
            values.append((name, value))
        elif options and a.startswith("-") and len(a) > 1:
            for k, letter in enumerate(a[1:], 1):
                flags.add("-" + letter)
                if letter in takes:
                    value = a[k + 1:]
                    if not value and i < len(args):
                        value = args[i]
                        i += 1
                    values.append(("-" + letter, value))
                    break
        else:
            operands.append(a)
    return operands, flags, values


def pattern_in_option(values):
    return any(n in ("-e", "-f", "--regexp", "--file", "--expression") for n, _ in values)


def names_only(base, args):
    """True when the command prints keys and nothing of the values."""
    operands, flags, values = read_words(base, args)
    given = pattern_in_option(values)
    if base in GREPS:
        return "-o" in flags and not given and bool(operands) and bool(NAMES_ONLY.match(operands[0]))
    if base == "cut":
        opts = dict((n.replace("--fields", "-f").replace("--delimiter", "-d"), v) for n, v in values)
        return opts.get("-f") == "1" and opts.get("-d") == "=" and "--complement" not in flags
    if base == "sed":
        if "-f" in flags or "--file" in flags:
            return False
        programs = [v for n, v in values if n in ("-e", "--expression")] or operands[:1]
        return bool(programs) and all(NAMES_SED.match(p) for p in programs)
    if base == "awk":
        return ("-F", "=") in values and bool(operands) and bool(NAMES_AWK.match(operands[0]))
    return False


def shows_no_value(base, args):
    """A pipe stage whose output tells nothing of the values it was fed."""
    if base == "wc":
        return True
    if base in GREPS and read_words(base, args)[1] & {"-q", "-c", "-l", "--quiet", "--count"}:
        return True
    return names_only(base, args)


def env_files_read(base, args):
    """The env files a reading command would print, by its words with the quotes removed."""
    operands, flags, values = read_words(base, args)
    globbed = []
    if base in GREPS:
        quiet = {"-q", "-c", "-l", "--quiet", "--silent", "--count", "--files-with-matches",
                 "--files-without-match"}
        if base != "rg":
            quiet.add("-L")
        if flags & quiet:
            return []  # says yes, no, a count or a file name: never a line
        globbed = [v for n, v in values if n in ("--include", "--glob", "--iglob", "-g")]
    if (base == "sed" and any(f == "-i" or f.startswith("--in-place") for f in flags)
            and not any("/dev/std" in a for a in args)):
        return []  # edits the file, prints nothing of it
    if names_only(base, args):
        return []  # the way the keys of two env files are compared
    if base in GREPS + ("sed", "awk") and not pattern_in_option(values):
        operands = operands[1:]  # the first word is the pattern or the program, not a file
    return [a for a in operands + globbed if ENV_FILE_NAME.match(os.path.basename(a))]


class EnvFileReads(rg.Analyzer):
    """Every command the line runs, as the shell reads it. What a command reads counts when
    its output reaches the transcript; a substitution counts when an echo prints it."""

    def __init__(self):
        super().__init__(follow=False)  # what is printed is read in order, not down every way
        self.found = False
        self.unseen = 0  # inside a command whose output does not reach the transcript

    def subshell(self, st):
        inner = super().subshell(st)
        inner.captured = True
        return inner

    def analyze_text(self, text, st, depth=0):
        if getattr(st, "captured", False) or depth > rg.MAX_DEPTH:
            return
        cmds = rg.parse(TAKEN_IN.sub(r"\1$(", text))
        self.mark(cmds)
        self.run_cmds(cmds, st, depth)

    def stage(self, cmd):
        """(name, arguments) of a pipe stage."""
        words = self.strip_prefix(cmd.words, rg.State(None))[0]
        if not words:
            return "", []
        return os.path.basename(words[0].source()), [w.source() for w in words[1:]]

    @staticmethod
    def to_file(cmd):
        return cmd.stdout_to is not None and not TERMINAL.fullmatch(cmd.stdout_to.source())

    def pipes(self, cmds):
        """For each command: is its output piped on, to a stage that hides it, to one that
        prints it. Read from the last stage back, so that a long pipeline stays quick."""
        piped = [c.sep in ("|", "|&") for c in cmds[1:]] + [False]
        hides, prints = [False] * len(cmds), [False] * len(cmds)
        for i in reversed(range(len(cmds) - 1)):
            if not piped[i]:
                continue
            base, args = self.stage(cmds[i + 1])
            quiet = shows_no_value(base, args)
            hides[i] = quiet or (base in PASS_THROUGH and (self.to_file(cmds[i + 1]) or hides[i + 1]))
            prints[i] = prints[i + 1] or (bool(PRINTING_SINK.match(base)) and not quiet)
        return piped, hides, prints

    def mark(self, cmds):
        """Set .unseen where the output is not shown, .quiet_echo where an echo's is not."""
        opened = []  # (the closing word, index) of the groups still open
        piped, hides, prints = self.pipes(cmds)
        for i, cmd in enumerate(cmds):
            marker = not cmd.words
            words = [cmd.sep] if marker else self.keywords(cmd)
            opened += [(OPENERS[w], i) for w in words if w in OPENERS]
            hidden = self.to_file(cmd) or hides[i]  # of a command, or of the group it ends
            closed = [w for w in words if opened and w == opened[-1][0]]
            for _ in closed:
                start = opened.pop()[1]
                if hidden:
                    for inside in cmds[start:i + 1]:
                        inside.unseen = inside.quiet_echo = True
            if hidden and not closed:
                cmd.unseen = True
            # an echo handed to a pipe is printed only by a stage that prints what it gets
            if self.to_file(cmd) or (piped[i] and not prints[i]):
                cmd.quiet_echo = True

    def run_cmd(self, cmd, st, depth, fed_text):
        words = self.strip_prefix(cmd.words, st.copy())[0]
        fed = [w.source() for op, w in cmd.redirects if op in ("<", "<>")]
        unseen = bool(getattr(cmd, "unseen", False))
        if not self.unseen and not unseen:
            self.look(words, st, fed)
        if not self.unseen and not getattr(cmd, "quiet_echo", False):
            self.look_substituted(words, cmd)
        self.unseen += unseen
        try:
            super().run_cmd(cmd, st, depth, fed_text)
        finally:
            self.unseen -= unseen

    def look_substituted(self, words, cmd):
        """An echo, a printf or a `cat <<<` that prints a $( ) which reads an env file."""
        base = os.path.basename(words[0].source()) if words else ""
        printed = []
        if base in ("echo", "printf"):
            printed = [inner for w in words[1:] for inner in w.subs]
        elif base == "cat":
            printed = [inner for op, w in cmd.redirects if op == "<<<" for inner in w.subs]
        for inner in printed:
            # `$(< file)` has no command word: it is the file's text
            if reads_env_file("cat " + inner if inner.lstrip().startswith("<") else inner):
                self.found = True

    def look(self, words, st, fed):
        words = self.strip_prefix(words, st.copy())[0]
        if not words:
            return
        base = os.path.basename(words[0].source())
        if base in rg.WRAPPERS:
            rest = self.strip_wrapper(base, words[1:], st)
            if rest:
                self.look(rest, st, fed)
        elif base in READERS and (env_files_read(base, [w.source() for w in words[1:]])
                                  or any(ENV_FILE_NAME.match(os.path.basename(f)) for f in fed)):
            self.found = True


def reads_env_file(script):
    """True when a command of script prints an env file. Text the lexer cannot read falls
    back to the plain pattern, statement by statement."""
    try:
        an = EnvFileReads()
        st = rg.State(None)
        st.follow = an.follow
        an.analyze_text(script, st)
        return an.found
    except Exception:
        code = split_heredocs(script)[0]
        return any(ENV_FILE_CMD.match(s) and ENV_FILE_ARG.search(s)
                   for s in (x.strip() for x in split_stages(code, pipes=False)))


def mask(v, token_shaped=False):
    """Token-shaped literals show a short prefix; anything else shows a length only."""
    if token_shaped:
        return v[: min(len(v) // 4, 4)] + "..."
    return "(%d chars)" % len(v)


def split_heredocs(cmd):
    """Return (command without heredoc bodies, list of body texts).

    Bodies are data (an apostrophe there would confuse quoting), so the main scan skips them.
    """
    code, _, bodies = heredocs.read(cmd, comments=False)
    return code, bodies


# any `<<word`, quoted or not: a heredoc inside a quoted -c script is one for the inner shell
ANY_HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")


def loose_heredocs(cmd):
    """Read line by line, whatever the quotes: (the other lines, the bodies). Only ever used to
    scan more text, never to skip any."""
    out, bodies, term, cur = [], [], None, []
    for line in cmd.split("\n"):
        if term is not None:
            if line.strip() == term:
                term = None
                bodies.append("\n".join(cur))
                cur = []
            else:
                cur.append(line)
            continue
        out.append(line)
        m = ANY_HEREDOC.search(line)
        if m:
            term = m.group(2)
    if term is not None and cur:
        bodies.append("\n".join(cur))
    return "\n".join(out), bodies


# A stage that runs a script: a shell, source/., an interpreter anywhere in it (sudo bash, ssh h bash), or a path executed directly.
RUNS_SCRIPT = re.compile(r"\s*\.{0,2}/\S+(?=\s|$)|(?:^|[\s/=])(?:(?:ba|z|da|k)?sh|python[\d.]*|node|perl|ruby|source|eval|\.)(?=\s|$)")


def runs_script(stripped):
    return any(RUNS_SCRIPT.search(st) for st in split_stages(stripped, pipes=True))


def split_stages(cmd, pipes=True):
    """Split on newline ; && || & (and a single | when pipes) outside quotes."""
    parts, cur, q, i = [], [], None, 0
    n = len(cmd)
    while i < n:
        c = cmd[i]
        if c == "\\" and q != "'" and i + 1 < n:
            cur.append(cmd[i:i + 2]); i += 2; continue
        if q is None and c in "'\"":
            q = c
        elif q == c:
            q = None
        if q is None:
            two = cmd[i:i + 2]
            if two in ("&&", "||"):
                parts.append("".join(cur)); cur = []; i += 2; continue
            if c in "\n;" or (c == "&" and cmd[i - 1:i] != ">" and cmd[i + 1:i + 2] != ">") or (c == "|" and pipes):
                parts.append("".join(cur)); cur = []; i += 1; continue
        cur.append(c); i += 1
    parts.append("".join(cur))
    return [x for x in parts if x.strip()]


def unquoted_has(text, pattern):
    """True when regex pattern matches outside quotes in text."""
    q = None
    i = 0
    flat = []
    while i < len(text):
        c = text[i]
        if c == "\\" and q != "'" and i + 1 < len(text):
            flat.append("  "); i += 2; continue
        if q is None and c in "'\"":
            q = c; flat.append(" ")
        elif q == c:
            q = None; flat.append(" ")
        else:
            flat.append(" " if q else c)
        i += 1
    return re.search(pattern, "".join(flat)) is not None


def secret_var(text):
    """Return the first secret-looking $VAR name expanded in text, or None."""
    text = re.sub(r"'[^']*'", "''", text)          # single quotes never expand
    text = re.sub(r"\$\{#\w+\}|\$\{\w+:\+[^}]*\}", "", text)  # ${#X} length and ${X:+set} idioms
    for m in VAR_REF.finditer(text):
        name = m.group(1)
        if SAFE_SUFFIX.search(name):
            continue
        if SECRET_NAME_RE.search(name) or name.lower() in ("pass",):
            return name
    return None


def analyze(cmd, loosely=True):
    """Return a list of (rule_id, masked_value) findings for one command string.

    loosely: also scan what loose_heredocs takes for a body; not again inside such a text,
    where each `<<<word` line would call for one more level."""
    out = []

    def add(rule, val, token_shaped=False):
        item = (rule, mask(val, token_shaped))
        if item not in out:
            out.append(item)

    for pat in TOKEN_PATTERNS:
        for m in pat.finditer(cmd):
            add("token-literal", m.group(0), True)

    body, bodies = split_heredocs(cmd)
    # A heredoc the same command runs (bash <<EOF, or written to a file then run) is a script:
    # scan its body like a command. Prose heredocs (cat > notes.md <<EOF) stay data.
    scripts = [(text, loosely) for text in bodies] if bodies and runs_script(body) else []
    if loosely:
        loose_code, loose = loose_heredocs(cmd)
        if loose != bodies and runs_script(loose_code):
            scripts += [(text, False) for text in loose if text not in bodies]
    for text, again in scripts:
        for item in analyze(text, again):
            if item not in out:
                out.append(item)

    for m in NAMED_LITERAL.finditer(heredocs.read(cmd)[0]):  # comments too: a literal leaks there
        name, val = m.group(1), m.group(3)
        if (STRONG_NAME_RE.search(name) and not SAFE_SUFFIX.search(name)
                and re.search(r"\d", val) and re.search(r"[A-Za-z]", val)):
            add("token-literal", val)

    for stage in split_stages(body, pipes=True):
        if TEXT_CMD.match(stage):
            continue
        is_echo = bool(ECHO_CMD.match(stage))
        if not is_echo:
            for m in FLAG_VALUE.finditer(stage):
                add("cmdline-secret", m.group(2).lstrip("$"))
            for m in PASSWORD_ASSIGN.finditer(stage):
                add("cmdline-secret", m.group(2))
            for m in ENV_PREFIX.finditer(stage):
                if (STRONG_NAME_RE.search(m.group(1)) and not SAFE_SUFFIX.search(m.group(1))
                        and not re.search(r"^[/.~]|\.[A-Za-z]{1,5}$", m.group(3))):  # a file path is not a value
                    add("cmdline-secret", m.group(3))
            for pat, grp in ((CURL_USER, 3), (DOCKER_LOGIN, 2), (MYSQL_P, 1), (GH_SECRET_BODY, 2)):
                for m in pat.finditer(stage):
                    add("cmdline-secret", m.group(grp).lstrip("$"))
        for m in URL_CREDS.finditer(stage):
            add("cmdline-secret", m.group(1).lstrip("$"))

    for s in (x.strip() for x in split_stages(body, pipes=False)):
        m = re.search(r"(?:^|[\s({]|\bthen\s|\bdo\s)(?:echo|printf)\b(.*)", s, re.S)
        if m and not TEXT_CMD.match(s):
            rest = m.group(1)
            name = secret_var(rest)
            to_file = unquoted_has(rest, r"(?<![0-9&])>>?\s*(?!&|/dev/std)\S")
            piped = unquoted_has(rest, r"(?<!\|)\|(?!\|)")
            if piped:
                after = split_stages(rest, pipes=True)[1:]
                printing = any(PRINTING_SINK.match(a) or re.match(r"\s*tee\s+/dev/std", a) for a in after)
                piped = not printing
            if name and not to_file and not piped:
                add("echo-secret", name)
        m = re.match(r"cat\s*<<<\s*(.*)", s)
        if m and secret_var(m.group(1)) and not unquoted_has(s, r"[|>]"):
            add("echo-secret", secret_var(m.group(1)))

    for s in (x.strip() for x in split_stages(body, pipes=False)):
        if re.match(r"(?:env|printenv|export\s+-p|declare\s+-[xp]+|set)\s*$", s):
            add("env-dump", "env")
        m = re.match(r"(?:env|printenv|export\s+-p)\s*\|\s*(.*)", s)
        if m:
            rest = m.group(1)
            if re.match(r"(?:cat|less|more|sort|head|tail)\b[^|]*$", rest):
                add("env-dump", "env")
            g = re.match(r"(?:grep|egrep|rg)\s+(.*)", rest)
            if g and re.search(r"(?i)token|secret|passw|api_?key|credential|aws_", g.group(1)) and not re.search(
                r"(?:^|\s)-[a-zA-Z]*[qcl]", g.group(1)
            ):
                add("env-dump", "env")
        m = re.match(r"printenv\s+([A-Za-z_][A-Za-z0-9_]*)\s*$", s)
        if m and SECRET_NAME_RE.search(m.group(1)) and not SAFE_SUFFIX.search(m.group(1)):
            add("env-dump", m.group(1))

    if reads_env_file(cmd):
        add("env-dump", ".env")

    m = re.search(r"(?<![\w-])(?:set\s+-[a-zA-Z]*x|set\s+-o\s+xtrace|(?:ba|z)?sh\s+(?:-\S+\s+)*-[a-zA-Z]*x)\b", body)
    if m:
        name = secret_var(body)
        if name:
            add("set-x-secret", name)
    return out


def toplevel(cwd):
    try:
        r = subprocess.run(["git", "-C", cwd or ".", "rev-parse", "--show-toplevel"],
                           capture_output=True, text=True, timeout=5)
        if r.returncode == 0 and r.stdout.strip():
            return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    return cwd or "."


def log_line(text):
    # secret-guard.sh passes the resolved path in CCXP_SECRET_GUARD_LOG; the fallback
    # only serves a direct run (tests) and mirrors the helper's order.
    log = os.environ.get("CCXP_SECRET_GUARD_LOG") or os.path.join(
        os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude"),  # profile-dir-ok
        "secret-guard-overrides.log")
    try:
        os.makedirs(os.path.dirname(log), exist_ok=True)
        with open(log, "a", encoding="utf-8") as fh:
            fh.write(text + "\n")
    except OSError:
        pass


def allowlist_trusted(top, path):
    """The file must be tracked and unmodified, so a bare edit cannot grant a pass."""
    def git(*a):
        return subprocess.run(["git", "-C", top] + list(a), capture_output=True, timeout=5).returncode
    try:
        return git("ls-files", "--error-unmatch", path) == 0 and git("diff", "--quiet", "HEAD", "--", path) == 0
    except (OSError, subprocess.SubprocessError):
        return False


def allowed_rules(cmd, cwd):
    """Rule ids allowed for this command by a committed, unmodified .secret-guard-allow."""
    top = toplevel(cwd)
    path = os.path.join(top, ".secret-guard-allow")
    allow = set()
    if not os.path.isfile(path) or not allowlist_trusted(top, ".secret-guard-allow"):
        return allow
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except OSError:
        return allow
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        # rule-id up to the first ":", reason after the LAST ":", glob in between (may hold ":").
        head, _, rest = line.partition(":")
        glob, _, reason = rest.rpartition(":")
        if not head or not glob or not reason.strip():
            continue  # reason is mandatory; malformed entries allow nothing
        if fnmatch.fnmatchcase(cmd, glob.strip()):
            allow.add(head.strip())
    return allow


def deny_message(findings):
    lines = ["secret-guard: this command would expose a secret (values are masked here):"]
    for rule, val in findings:
        lines.append("  - %s: %s" % (rule, val))
    lines += [
        "Use a safe form instead:",
        "  - read it from stdin: `cmd --password-stdin <<< \"$VAR\"` or `printf %s \"$VAR\" | cmd --token-stdin`",
        "  - pass a file: `--token-file <path>`; or inject at run time: `op run -- cmd`, `op inject -i .env.tpl`",
        "  - never echo, `env`, `set -x` or `cat .env` a secret; do not write the value in the command",
        "Deliberate exception: add a line `rule-id:command-glob:reason` to a committed .secret-guard-allow, or set "
        "CCXP_ALLOW_SECRETS=1 in the Claude Code process environment (the override is logged).",
    ]
    return "\n".join(lines)


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        sys.stderr.write("secret-guard: unparsable hook input; allowing the command\n")
        return 0
    if not isinstance(data, dict) or data.get("tool_name") not in (None, "Bash"):
        return 0
    cmd = (data.get("tool_input") or {}).get("command") or ""
    findings = analyze(cmd)
    if findings:
        ok = allowed_rules(cmd, data.get("cwd", ""))
        hit = sorted({f[0] for f in findings if f[0] in ok})
        if hit:
            log_line("%s allow-list rules=%s" % (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), ",".join(hit)))
        findings = [f for f in findings if f[0] not in ok]
    if "--report-only" in sys.argv[1:]:
        # Used by secret-guard.sh under CCXP_ALLOW_SECRETS=1: print rule ids only.
        print(",".join(sorted({r for r, _ in findings})))
        return 0
    if not findings:
        return 0
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": deny_message(findings),
    }}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
