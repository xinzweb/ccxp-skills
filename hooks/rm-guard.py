#!/usr/bin/env python3
"""PreToolUse(Bash) guard: deny plain file deletion, point the agent at trash.sh.

Reads the hook JSON on stdin. Prints a permissionDecision "deny" JSON object when
the Bash command would delete something outside a temp dir; prints nothing
(no opinion) otherwise. Any internal error or parse failure FAILS OPEN: one line
on stderr, nothing on stdout, exit 0.

Detected as a real invocation (command position, after tokenizing with a small
shell lexer, not a text grep): rm, unlink, `find ... -delete`, `find ... -exec rm`,
`xargs rm`, also behind /bin/rm, command, sudo, env, nohup, time, ... and inside
&&, ||, ;, |, $( ), backticks, ( ), `bash -c '...'`, eval, heredocs fed to a shell.
Not detected: `git rm`, `docker rm`, `npm rm`, `kubectl delete`, the word rm inside
quotes / echo / grep / commit messages, and rmdir (only removes empty dirs).

Allowed: every delete target resolves strictly under /tmp, /private/tmp or $TMPDIR
(simple `VAR=/tmp/x` assignments, `cd`, ~, $TMPDIR and `$(mktemp -d)` are followed).
A target that cannot be resolved statically ($(...), unknown $VAR, braces, xargs
stdin) counts as outside temp.

A `cd` counts only when it is sure to have happened: joined to the delete by `&&`,
followed by `|| exit`, run under `set -e`, or into a folder that exists now (or that
a `mkdir` of the same line makes). Otherwise the folder before it counts too.

Escape hatch: CCXP_ALLOW_RM=1 in the environment of the Claude Code process.
"""
import fnmatch
import itertools
import json
import os
import re
import sys
import time

TEMP_SENTINEL = "/tmp/.ccxp-mktemp"  # stands for "a fresh folder made by mktemp -d"
TEMP_OTHER = "/tmp/.ccxp-temp"  # a temp path a cd cannot count on: a file, or `mktemp -u`
MAX_DEPTH = 8
MAX_WAYS = 16  # values one variable may have, and readings of one command
MAX_FOLLOWED = 600  # commands read again through function calls, in one command line
FOLLOW_SECONDS = 3  # time for the following reading; a hook that times out blocks nothing
# Reading a command takes a few frames more than it did; every guard that imports this needs them.
sys.setrecursionlimit(max(sys.getrecursionlimit(), 4000))


class ParseError(Exception):
    pass


class OutOfTime(BaseException):
    """The following reading used up its time. Not an Exception: no inner fallback may swallow it."""


class TempVal(object):
    """Value of a variable assigned from `$(mktemp ...)` that lands in a temp dir."""

    def __init__(self, folder=True, may_fail=False):
        self.folder = folder      # a folder a cd can go into
        self.may_fail = may_fail  # the folder around it may be missing: the variable is then empty

    def path(self):
        return TEMP_SENTINEL if self.folder else TEMP_OTHER

    def __eq__(self, other):
        return isinstance(other, TempVal) and (self.folder, self.may_fail) == (other.folder, other.may_fail)

    def __hash__(self):
        return hash((self.folder, self.may_fail))


class Either(object):
    """A variable that may hold one of several values here: strings, TempVal, None (unknown).
    A command that names it is read once with each of them."""

    def __init__(self, values):
        self.values = values


class Word(object):
    def __init__(self):
        self.segs = []   # (kind, text); kind: lit | dq | raw | sub
        self.subs = []   # inner text of each command substitution

    def add(self, kind, text):
        if self.segs and self.segs[-1][0] == kind and kind != "sub":
            self.segs[-1] = (kind, self.segs[-1][1] + text)
        else:
            self.segs.append((kind, text))

    def empty(self):
        return not self.segs

    def source(self):
        return "".join(t for k, t in self.segs if k != "sub")


def lit_word(text):
    w = Word()
    w.add("lit", text)
    return w


class Cmd(object):
    def __init__(self, sep):
        self.sep = sep       # operator that preceded it: ; && || | |& & ( ) or ""
        self.words = []
        self.extra_subs = []  # substitutions found in redirection targets
        self.heredocs = []    # heredoc bodies attached to this command
        self.redirects = []   # (operator, target Word), heredocs not included
        self.stdout_to = None  # the target Word stdout is sent to; on a ")" marker the group's
        self.joined = ""      # on a "(" marker: the && or || that joins the group


# --------------------------------------------------------------------------- lexer

def heredoc_end(s, i):
    """s[i:] is just after '<<' inside $( ). Return the index just past the
    heredoc body's terminator line, or None when it is not a recognizable
    heredoc (then the caller scans on as before)."""
    n = len(s)
    if i < n and s[i] == "-":
        i += 1
    while i < n and s[i] in " \t":
        i += 1
    q = s[i] if i < n and s[i] in "'\"" else ""
    if q:
        i += 1
    j = i
    while j < n and (s[j].isalnum() or s[j] == "_"):
        j += 1
    delim = s[i:j]
    if not delim or (q and (j >= n or s[j] != q)):
        return None
    j += 1 if q else 0
    nl = s.find("\n", j)
    if nl < 0:
        return None
    pos = nl + 1
    while pos <= n:
        e = s.find("\n", pos)
        line = s[pos:] if e < 0 else s[pos:e]
        if line.strip("\t") == delim:
            return n if e < 0 else e
        if e < 0:
            return None
        pos = e + 1
    return None


def match_paren(s, i):
    """s[i:] is just after '('. Return index of the matching ')'."""
    depth, n = 1, len(s)
    while i < n:
        c = s[i]
        if c == "\\":
            i += 2
            continue
        if c == "<" and s.startswith("<<", i) and not s.startswith("<<<", i):
            k = heredoc_end(s, i + 2)
            if k is not None:
                i = k
                continue
        if c == "'":
            j = s.find("'", i + 1)
            if j < 0:
                raise ParseError("unterminated quote in $( )")
            i = j + 1
            continue
        if c == '"':
            i += 1
            while i < n and s[i] != '"':
                i += 2 if s[i] == "\\" else 1
            i += 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ParseError("unterminated $(")


def match_brace(s, i):
    j = s.find("}", i)
    if j < 0:
        raise ParseError("unterminated ${")
    return j


def read_backtick(s, i):
    """s[i:] is just after the opening backtick. Return (inner, index after closing)."""
    out, n = [], len(s)
    while i < n:
        c = s[i]
        if c == "\\" and i + 1 < n and s[i + 1] in "`\\$":
            out.append(s[i + 1])
            i += 2
            continue
        if c == "`":
            return "".join(out), i + 1
        out.append(c)
        i += 1
    raise ParseError("unterminated backtick")


def ansi_c(raw):
    try:
        return raw.encode("latin-1", "backslashreplace").decode("unicode_escape")
    except Exception:
        return raw


def read_dollar(s, i, word, in_dq):
    """s[i] == '$'. Append to word; return the new index."""
    n = len(s)
    kind = "dq" if in_dq else "raw"
    nxt = s[i + 1] if i + 1 < n else ""
    if nxt == "(":
        j = match_paren(s, i + 2)
        word.subs.append(s[i + 2:j])
        word.add("sub", str(len(word.subs) - 1))
        return j + 1
    if nxt == "{":
        j = match_brace(s, i + 2)
        word.add(kind, s[i:j + 1])
        return j + 1
    if nxt == "'" and not in_dq:
        j = i + 2
        while j < n and s[j] != "'":
            j += 2 if s[j] == "\\" else 1
        if j >= n:
            raise ParseError("unterminated $'")
        word.add("lit", ansi_c(s[i + 2:j]))
        return j + 1
    if nxt == '"' and not in_dq:
        return i + 1  # $"..." locale string: drop the $
    m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*|[0-9@*#?$!-]").match(s, i + 1)
    if m:
        word.add(kind, s[i:m.end()])
        return m.end()
    word.add(kind, "$")
    return i + 1


def read_dquote(s, i, word):
    """s[i] is just after the opening quote. Return index after the closing quote."""
    n = len(s)
    word.add("dq", "")
    while i < n:
        c = s[i]
        if c == '"':
            return i + 1
        if c == "\\" and i + 1 < n:
            if s[i + 1] in '$"`\\':
                word.add("lit", s[i + 1])
            elif s[i + 1] == "\n":
                pass
            else:
                word.add("dq", s[i:i + 2])
            i += 2
            continue
        if c == "$":
            i = read_dollar(s, i, word, True)
            continue
        if c == "`":
            inner, i = read_backtick(s, i + 1)
            word.subs.append(inner)
            word.add("sub", str(len(word.subs) - 1))
            continue
        word.add("dq", c)
        i += 1
    raise ParseError("unterminated double quote")


def parse(s):
    """Lex shell text into a flat list of Cmd (group parens are Cmd with words==[])."""
    cmds, n, i = [], len(s), 0
    cur = Cmd("")
    word = Word()
    pending = []  # (cmd, delimiter, strip_tabs) heredocs awaiting their body
    groups = []   # for each open "(": "sub" (process substitution), "arith" ((( ))) or ""

    def flush_word():
        nonlocal word
        if not word.empty():
            cur.words.append(word)
        word = Word()

    def end_cmd(next_sep):
        nonlocal cur
        flush_word()
        if cur.words or cur.sep in ("(", ")") or cur.extra_subs or cur.heredocs:
            cmds.append(cur)
        cur = Cmd(next_sep)

    def read_redir_target(j, op):
        """Read the word after a redirection operator; return new index."""
        nonlocal word
        while j < n and s[j] in " \t":
            j += 1
        saved_word = word
        word = Word()
        j = read_plain_word(j)
        cur.extra_subs.extend(word.subs)
        cur.redirects.append((op, word))
        word = saved_word
        return j

    def send_stdout(at):
        """The redirection whose operator is at s[at] takes stdout; after a `)` on the
        same line it is the group's."""
        closes = not cur.words and word.empty() and cur.sep == "" and cmds and cmds[-1].sep == ")"
        same_line = closes and "\n" not in s[s.rfind(")", 0, at):at]
        (cmds[-1] if same_line else cur).stdout_to = cur.redirects[-1][1]

    def read_plain_word(j):
        """Read one word starting at j into `word`; return index after it."""
        while j < n:
            c = s[j]
            if c in " \t\n;&|<>()":
                break
            j = read_char(j)
        return j

    def read_char(j):
        c = s[j]
        if c == "\\":
            if j + 1 < n:
                if s[j + 1] == "\n":
                    return j + 2
                word.add("lit", s[j + 1])
                return j + 2
            return j + 1
        if c == "'":
            k = s.find("'", j + 1)
            if k < 0:
                raise ParseError("unterminated single quote")
            word.add("lit", s[j + 1:k])
            return k + 1
        if c == '"':
            return read_dquote(s, j + 1, word)
        if c == "$" and s[j + 1:j + 2] == "[" and "]" in s[j + 2:]:
            k = s.index("]", j + 2)  # $[ ] is arithmetic: a << in it is a shift
            word.add("raw", s[j:k + 1])
            return k + 1
        if c == "$":
            return read_dollar(s, j, word, False)
        if c == "`":
            inner, k = read_backtick(s, j + 1)
            word.subs.append(inner)
            word.add("sub", str(len(word.subs) - 1))
            return k
        word.add("raw", c)
        return j + 1

    while i < n:
        c = s[i]
        if c in " \t":
            flush_word()
            i += 1
        elif c == "\n":
            # a line that ends in | || && goes on: the operator stays with the next command
            going_on = cur.sep in ("|", "|&", "||", "&&") and not cur.words and word.empty()
            end_cmd(cur.sep if going_on else "")
            i += 1
            if pending:
                for (pcmd, delim, strip) in pending:
                    body = []
                    while i <= n:
                        eol = s.find("\n", i)
                        line = s[i:] if eol < 0 else s[i:eol]
                        i = n + 1 if eol < 0 else eol + 1
                        chk = line.lstrip("\t") if strip else line
                        if chk == delim:
                            break
                        body.append(line)
                    pcmd.heredocs.append("\n".join(body))
                pending = []
        elif c == "#" and word.empty():
            while i < n and s[i] != "\n":
                i += 1
        elif c == ";":
            end_cmd(";")
            i += 1
        elif c == "&" and s[i:i + 2] == "&&":
            end_cmd("&&")
            i += 2
        elif c == "&" and s[i:i + 2] == "&>":
            flush_word()
            op = "&>>" if s[i:i + 3] == "&>>" else "&>"
            at = i
            i = read_redir_target(i + len(op), op)
            send_stdout(at)
        elif c == "&":
            end_cmd("&")
            i += 1
        elif c == "|":
            if s[i:i + 2] == "||":
                end_cmd("||")
                i += 2
            elif s[i:i + 2] == "|&":
                end_cmd("|&")
                i += 2
            else:
                end_cmd("|")
                i += 1
        elif c in "<>":
            if i + 1 < n and s[i + 1] == "(":
                end_cmd("(")  # process substitution: a subshell group
                cmds.append(cur)
                cur = Cmd("")
                groups.append("sub")
                i += 2
                continue
            fd = ""
            subscript = bool(re.match(r"[A-Za-z_]\w*\[[^\]]*$", word.source()))
            if re.fullmatch(r"[0-9]+", word.source()) and len(word.segs) == 1:
                fd = word.source()  # fd number of the redirection
                word = Word()
            else:
                flush_word()
            m = re.compile(r"<<<|<<-?|>>|>\||>&|<&|<>|>|<").match(s, i)
            op = m.group(0)
            at, i = i, m.end()
            if op in ("<<", "<<-") and ("arith" in groups or subscript):
                word.add("raw", op)  # a shift ((x<<=2)), a[1<<3]=x), not a heredoc
            elif op in ("<<", "<<-"):
                while i < n and s[i] in " \t":
                    i += 1
                saved = word
                word = Word()
                i = read_plain_word(i)
                delim = "".join(t for k, t in word.segs if k != "sub")
                word = saved
                pending.append((cur, delim, op == "<<-"))
            else:
                i = read_redir_target(i, op)
                if op.startswith(">") and fd in ("", "1"):
                    send_stdout(at)
        elif c == "(":
            prev = word.source()[-1:] if not word.empty() else ""
            if not word.empty() and prev in "?*+@!":
                depth, j = 1, i + 1
                while j < n and depth:
                    depth += (s[j] == "(") - (s[j] == ")")
                    j += 1
                word.add("raw", s[i:j])
                i = j
            elif not word.empty() and prev == "=":
                j = s.find(")", i)
                if j < 0:
                    raise ParseError("unterminated array assignment")
                word.add("lit", s[i:j + 1])
                i = j + 1
            else:
                joined = cur.sep if cur.sep in ("&&", "||") and not cur.words and word.empty() else ""
                end_cmd("(")
                cur.joined = joined
                cmds.append(cur)
                cur = Cmd("")
                groups.append("arith" if i and s[i - 1] == "(" and groups else "")
                i += 1
        elif c == ")":
            end_cmd(")")
            cmds.append(cur)
            # after <( ) or >( ) the words still belong to the command before it
            cur = Cmd("+" if groups and groups.pop() == "sub" else "")
            i += 1
        else:
            i = read_char(i)
    end_cmd("")
    # Re-stamp: a marker Cmd has sep "(" or ")" and no words; fine for the analyzer.
    return cmds


# --------------------------------------------------------------------------- state

class State(object):
    def __init__(self, cwd, env=None):
        # the folders the shell may be in here: a frozenset, or None (unknown)
        self.cwd = frozenset([cwd]) if isinstance(cwd, str) else cwd
        self.env = dict(env or {})  # name -> str | TempVal | None (unknown)
        self.errexit = False   # `set -e` is on
        self.made = set()      # folders a mkdir of this command line surely creates
        self.removed = set()   # what the line deletes or moves; shared by every copy
        self.funcs = {}        # name -> (cmds, first, last, sure) of a shell function's { }
        self.follow = True     # the reading that follows every way (see both_readings)

    def copy(self):
        st = State(self.cwd, self.env)
        st.errexit, st.made, st.removed = self.errexit, set(self.made), self.removed
        st.funcs, st.follow = dict(self.funcs), self.follow
        return st


MAX_CWDS = 32  # each uncertain cd can double the set; past this the folder is unknown


def either(a, b):
    """The folders of both ways a command line can go; unknown stays unknown."""
    if a is None or b is None or len(a | b) > MAX_CWDS:
        return None
    return a | b


GLOB = re.compile(r"[*?\[]")


def covers(removed, path):
    """Does deleting `removed` take `path` with it: it, or a folder above it? A * of the shell
    stays within one name; it never crosses a /."""
    want, have = removed.split("/"), path.split("/")
    return len(want) <= len(have) and all(
        w == h or (GLOB.search(w) is not None and fnmatch.fnmatchcase(h, w)) for w, h in zip(want, have))


class Chain(object):
    """Commands joined by && and ||: any of them may stop the ones after it."""

    def __init__(self, st):
        self.entry = st.cwd
        self.entry_env = dict(st.env)
        self.escaped = frozenset()  # where the shell is if the chain stopped early
        self.sure = None            # (made, errexit, env) before the first command that may not run or fail
        self.negated = False        # a leading !
        self.flipped = False        # the && behind a ! has been seen: it runs on failure
        self.has_and = False
        self.has_or = False

    def failed(self):
        """Where the shell is when the chain did not go through."""
        return self.entry if self.escaped == frozenset() else self.escaped

    def may_stop(self, st):
        if self.sure is None:
            self.sure = (set(st.made), st.errexit, dict(st.env))

    def went_through(self, st):
        """`|| exit`: whatever follows, what is set now was set."""
        if self.sure is not None:
            self.sure = (self.sure[0], self.sure[1], dict(st.env))

    def env_now(self, st):
        """The variables behind the chain: what every way through it agrees on."""
        if self.sure is None or not st.follow:
            return st.env
        stopped = dict(self.sure[2])
        for name, value in st.env.items():
            if isinstance(value, TempVal) and value.may_fail and stopped.get(name) is not value:
                stopped[name] = ""  # a failed mktemp leaves the variable empty
        return merge_env(st.env, stopped)

    def finish(self, st, background=False):
        if background:
            st.cwd = self.entry
            if st.follow:
                st.env = dict(self.entry_env)
            return
        st.cwd = either(st.cwd, self.escaped)
        st.env = self.env_now(st)
        if self.sure is not None:
            st.made, st.errexit = self.sure[0] & st.made, self.sure[1] and st.errexit


class Block(object):
    """A ( ), { }, if, loop or case that is still open."""

    def __init__(self, kind, st, outer):
        self.kind = kind            # "(", "{", "func", "if", "loop", "case"
        self.saved = st.copy()      # the state on the way in
        self.outer = outer          # the chain the block is part of
        self.ends = []              # the folders at the end of each branch
        self.env_ends = []          # the variables at the end of each branch
        self.cond = None            # the folders once the condition of an if or loop has run
        self.cond_env = None        # the variables then
        self.arms = 0               # the branches or case patterns read so far
        self.name = ""              # the function a "func" block defines
        self.first = 0              # the command that opened it
        self.sure_name = False      # the definition surely happens: at the top, not behind && or ||
        self.called = False         # a function body that runs now, not one that is defined
        self.has_else = False       # one of the branches runs: an else, or a case with *)
        self.until = False
        self.gone = ""              # how the branch or arm being read leaves before its end
        self.seen = []              # the folders an earlier pass of a loop may bring from one
        self.ends_the_shell = False  # `|| { ...; exit 1; }`
        self.entry = None           # the folders inside such a group, as it starts
        self.skippable = False      # a { } behind ||: it does not run when the left side worked
        self.errexit_back = None    # `set -e` to give back: it is off in a group before && or ||


def temp_roots():
    roots = set()
    for p in ("/tmp", "/private/tmp"):
        roots.add(p)
        roots.add(os.path.realpath(p))
    td = os.environ.get("TMPDIR")
    if td and os.path.isabs(td):
        r = os.path.realpath(td)
        home = os.path.realpath(os.environ.get("HOME", "/nonexistent"))
        # A TMPDIR of "/" or of $HOME (or above it) would turn the guard off.
        if r != "/" and not (home == r or home.startswith(r.rstrip("/") + "/")):
            roots.add(r)
    return roots


def normalize(p):
    """Absolute path with parents resolved; the last component is not followed."""
    base = os.path.basename(p)
    if p.endswith("/") or base in ("", ".", ".."):
        return os.path.realpath(p)
    return os.path.join(os.path.realpath(os.path.dirname(p)), base)


def under_temp(path, cwd):
    """cwd: the folders the shell may be in (None: unknown). A relative path has to be temp in all."""
    if not os.path.isabs(path):
        return bool(cwd) and all(under_temp(os.path.join(c, path), None) for c in cwd)
    p = normalize(path)
    for r in temp_roots():
        if p != r and p.startswith(r.rstrip("/") + "/"):
            return True
    return False


# --------------------------------------------------------------------------- expansion

_VAR = re.compile(r"\$(?:\{([^}]*)\}|([A-Za-z_][A-Za-z0-9_]*|[0-9@*#?$!-]))")
_UNRESOLVED = object()


def lookup(name, env):
    if name in env:
        return env[name]
    if name in ("TMPDIR", "HOME"):
        return os.environ.get(name)
    return _UNRESOLVED


def alternatives(name, v):
    """Every value behind v."""
    if v is _UNRESOLVED:  # not set on this line: what the shell inherits, if anything
        v = os.environ.get(name, "")
    return v.values if isinstance(v, Either) else (v,)


def merge_value(name, a, b):
    """A variable after two ways that may each have been the one taken."""
    if a is b or (isinstance(a, str) and a == b):
        return a
    values = []
    for v in alternatives(name, a) + alternatives(name, b):
        if v not in values:
            values.append(v)
    if len(values) == 1:
        return values[0]
    return Either(tuple(values)) if len(values) <= MAX_WAYS else None


def merge_env(a, b):
    return dict((name, merge_value(name, a.get(name, _UNRESOLVED), b.get(name, _UNRESOLVED)))
                for name in set(a) | set(b))


def expand_var(expr, env):
    """expr is the inside of ${...} or a bare name. Return str, TempVal or _UNRESOLVED."""
    if expr in ("$", "!", "#", "?"):
        return "1"  # numeric specials ($$ pid, $? status, ...): never a path on their own
    m = re.fullmatch(r"([A-Za-z_][A-Za-z0-9_]*)(?::?[-=](.*))?", expr, re.S)
    if not m:
        return _UNRESOLVED
    name, default = m.group(1), m.group(2)
    v = lookup(name, env)
    if isinstance(v, Either):
        return _UNRESOLVED
    if v is _UNRESOLVED or v is None:
        if name == "TMPDIR" and default is not None:
            return default
        return _UNRESOLVED
    if isinstance(v, str) and v == "" and default is not None:
        return default
    return v


def expand(word, st, soft=False):
    """Return (string, flags) or (None, flags) when it cannot be resolved statically.

    soft=True is for text that will be re-parsed as a script (bash -c, eval, trap):
    an unresolvable $VAR or $(...) stays in the text verbatim instead of failing.
    """
    out, flags = [], set()
    for idx, (kind, text) in enumerate(word.segs):
        if kind == "sub":
            if not soft:
                return None, flags
            out.append("$(" + word.subs[int(text)] + ")")
            continue
        if kind == "lit":
            out.append(text)
            continue
        if kind == "raw":
            if re.search(r"[{}]", _VAR.sub("", text)):
                return None, flags
            if idx == 0 and text.startswith("~"):
                m = re.match(r"~(/|$)", text)
                if not m:
                    return None, flags
                home = os.environ.get("HOME")
                if not home:
                    return None, flags
                text = home + text[1:]
            if re.search(r"[*?\[]", _VAR.sub("", text)):
                flags.add("glob")
        # raw / dq: expand variables
        pieces, last = [], 0
        for m in _VAR.finditer(text):
            pieces.append(text[last:m.start()])
            v = expand_var(m.group(1) if m.group(1) is not None else m.group(2), st.env)
            if v is _UNRESOLVED:
                if not soft:
                    return None, flags
                pieces.append(m.group(0))
            else:
                pieces.append(v.path() if isinstance(v, TempVal) else v)
            last = m.end()
        pieces.append(text[last:])
        out.append("".join(pieces))
    s = "".join(out)
    if "glob" in flags:
        for comp in s.split("/"):
            if comp.startswith(".") and re.search(r"[*?\[]", comp):
                return None, flags  # .* can match .. in some shells
    return s, flags


def expand_str(word, st):
    return expand(word, st)[0]


def expand_soft(word, st):
    return expand(word, st, soft=True)[0]


# --------------------------------------------------------------------------- analysis

RESERVED = {"!", "{", "}", "if", "then", "else", "elif", "do", "while", "until",
            "coproc", "fi", "done", "esac"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "ash"}
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\+?=")

# wrapper -> options that consume a separate argument
WRAPPERS = {
    "sudo": set("-u -g -h -p -C -D -R -T -U -r -t --user --group --host --prompt "
                "--chdir --close-from --role --type --other-user".split()),
    "doas": {"-u", "-C"},
    "env": {"-u", "-C", "--unset", "--chdir"},
    "nohup": set(),
    "nice": {"-n", "--adjustment"},
    "time": {"-f", "-o", "--format", "--output"},
    "timeout": {"-s", "-k", "--signal", "--kill-after"},
    "stdbuf": {"-i", "-o", "-e"},
    "ionice": {"-c", "-n", "-p", "-t"},
    "exec": {"-a"},
    "command": set(),
    "builtin": set(),
}
XARGS_ARG_OPTS = {"-a", "-d", "-E", "-I", "-L", "-n", "-P", "-s", "-R", "-S",
                  "--arg-file", "--delimiter", "--max-args", "--max-procs",
                  "--max-lines", "--max-chars", "--eof", "--replace"}
# commands that leave a chain to go on: a failure of theirs is not a real way out
CANNOT_FAIL = {"echo", "printf", "true", ":", "set", "export", "shopt", "unset", "umask", "trap"}
LEAVES = {"exit", "return", "continue", "break"}


class Analyzer(object):
    def __init__(self, follow=True):
        self.follow = follow  # False: assignments count in order and no function call is followed
        self.violations = []
        self.unsure_cd = False  # a delete was refused because a cd before it may not have happened
        self.followed = 0
        self.deadline = None

    # -- helpers
    def violate(self, what, why):
        if (what, why) not in self.violations:  # a function's body is read again at each call
            self.violations.append((what, why))

    def check_targets(self, label, target_words, st, extra_strs=(), allow_empty=False):
        """target_words: list of Word; extra_strs: already-resolved strings.
        allow_empty: rm and unlink remove nothing when a variable target comes out empty."""
        bad = []
        for w in target_words:
            s = expand_str(w, st)
            if s == "" and allow_empty and self.follow and "$" in w.source():
                continue
            if s is None:
                bad.append(w.source() or "<expr>")
            elif not under_temp(s, st.cwd):
                bad.append(s)
        for s in extra_strs:
            if not under_temp(s, st.cwd):
                bad.append(s)
        if bad:
            self.violate(label, bad)
            if (st.cwd and len(st.cwd) > 1 and any(not os.path.isabs(b) for b in bad)
                    and any(under_temp(os.path.join(c, "x"), None) for c in st.cwd)):
                self.unsure_cd = True

    def analyze_text(self, text, st, depth=0):
        if depth > MAX_DEPTH:
            return
        cmds = parse(text)
        self.run_cmds(cmds, st, depth)

    def run_cmds(self, cmds, st, depth, called=False):
        blocks, chain = [], Chain(st)
        function_next = called  # `name()` was just read: the { } that follows does not run here
        function_name, function_sure = "", False
        prev_pipe_text = None  # (basename, joined args) of an echo/printf feeding a pipe
        for idx, cmd in enumerate(cmds):
            if cmd.sep == "(" and not cmd.words:
                blocks.append(Block("(", st, chain))
                if cmd.joined == "||":
                    st.cwd, st.env = either(st.cwd, chain.escaped), dict(chain.env_now(st))
                if self.behind_group(cmds, idx) in ("&&", "||"):
                    st.errexit = False
                chain = Chain(st)
                continue
            if cmd.sep == ")" and not cmd.words:
                top = blocks[-1] if blocks else None
                if top and top.kind == "case":  # the end of a pattern: a new arm
                    before_it = cmds[idx - 1].words
                    top.has_else = top.has_else or bool(before_it) and before_it[-1].source() == "*"
                    self.next_branch(top, top.saved.cwd, top.saved.env, st, chain, blocks)
                    chain = Chain(st)
                elif top and top.kind == "(":
                    blocks.pop()
                    chain.finish(st)  # a folder the subshell surely made stays made
                    st.cwd, st.env, st.errexit = top.saved.cwd, top.saved.env, top.saved.errexit
                    st.funcs = top.saved.funcs
                    chain = top.outer
                    function_next = cmds[idx - 1].sep == "(" and not cmds[idx - 1].words
                    if function_next and idx >= 2 and cmds[idx - 2].words:
                        function_name = cmds[idx - 2].words[-1].source()
                        function_sure = not blocks and cmds[idx - 2].sep in ("", ";")
                    elif self.follow and idx + 1 < len(cmds) and cmds[idx + 1].sep in ("&&", "||"):
                        chain.may_stop(st)  # the group may fail: what follows may not run
                continue
            nxt = cmds[idx + 1].sep if idx + 1 < len(cmds) else ""
            if nxt == "(":
                nxt = cmds[idx + 1].joined
            if self.follow and [w.source() for w in cmd.words[:1]] == ["function"] and len(cmd.words) > 1:
                function_next, function_name = True, cmd.words[1].source()
                function_sure = not blocks and cmd.sep in ("", ";")
                cmd.words = cmd.words[2:]  # `function go {`: what is left starts the body
                if not cmd.words:
                    continue
            # `then` and `do` read the condition chain themselves: its success goes into the body.
            # So does a `}` before &&: the group's failure is the failure of its last chain.
            words = self.keywords(cmd)[:1]
            if (cmd.sep not in ("&&", "||", "|", "|&", "+") and words not in (["then"], ["do"])
                    and not (words == ["}"] and nxt == "&&")):
                chain.finish(st, background=cmd.sep == "&")
                chain = Chain(st)
            if cmd.sep == "&&":
                chain.has_and = True
                if chain.negated and not chain.flipped:
                    st.cwd = either(st.cwd, chain.failed())
                    chain.flipped = True
            chain = self.open_and_close(cmds, idx, st, blocks, chain, function_next, nxt)
            if function_next and blocks and blocks[-1].kind == "func" and blocks[-1].first == idx:
                blocks[-1].name, blocks[-1].called = function_name, called and len(blocks) == 1
                blocks[-1].sure_name = function_sure
            function_next, function_name = False, ""
            piped = cmd.sep in ("|", "|&") or nxt in ("|", "|&", "&")
            for w in cmd.words:
                for inner in w.subs:
                    self.analyze_text(inner, self.subshell(st), depth + 1)
            for inner in cmd.extra_subs:
                self.analyze_text(inner, self.subshell(st), depth + 1)
            condition = bool(blocks) and blocks[-1].kind in ("if", "loop") and blocks[-1].cond is None
            errexit = st.errexit and nxt not in ("&&", "||") and not condition and not chain.negated
            certain = not piped and all(self.cannot_fail(cmd, way, errexit=errexit)
                                        for way in self.readings(cmd, st))
            before = st.cwd
            fresh = False  # the first command of the chain that may fail, and surely runs
            if not certain or cmd.sep == "||":
                fresh = chain.sure is None and cmd.sep != "||"
                chain.may_stop(st)
            if cmd.sep == "||":
                work = st.copy()
                work.cwd = either(st.cwd, chain.escaped)  # it runs where the failure left the shell
                work.env = dict(chain.env_now(st))
            else:
                work = st.copy() if piped else st
            fed = prev_pipe_text if cmd.sep in ("|", "|&") else None
            was_call, earlier = False, dict(work.env)
            # `name` before `()` is a definition's header, not a command
            header = (self.follow and idx + 2 < len(cmds)
                      and cmds[idx + 1].sep == "(" and not cmds[idx + 1].words
                      and cmds[idx + 2].sep == ")" and not cmds[idx + 2].words
                      and bool(cmd.words) and not ASSIGN.match(cmd.words[-1].source()))
            if not header:
                was_call = self.run_cmd(cmd, work, depth, fed)
            if certain:  # it worked, or `set -e` ends the shell: no variable was left empty
                for k, v in list(work.env.items()):
                    if isinstance(v, TempVal) and v.may_fail and earlier.get(k) is not v:
                        work.env[k] = TempVal(v.folder)
            if fresh:  # what follows it in the chain may not run; it has
                ran = dict(st.env)
                for k, v in ran.items():
                    if isinstance(v, TempVal) and v.may_fail and earlier.get(k) is not v:
                        ran[k] = ""  # a failed mktemp leaves the variable empty
                chain.sure = (chain.sure[0], chain.sure[1], ran)
            if cmd.sep == "||" and idx:
                self.ensured_dir(cmds[idx - 1], cmd, st, work, chain)
            leaves = "" if piped else self.leaves(cmd, st, blocks)
            if leaves:
                self.carry(leaves, work.cwd, work.env, blocks)
                if (blocks and blocks[-1].kind in ("if", "case") and cmd.sep not in ("&&", "||") and nxt != "||"
                        and not self.brings(leaves, work.cwd, blocks[-1].saved.cwd)):
                    blocks[-1].gone = leaves
            if cmd.sep == "||" and leaves:
                chain.escaped = frozenset()  # `|| exit`: whatever follows, the chain went through
                chain.went_through(st)
            else:
                if cmd.sep == "||":
                    chain.has_or = True
                    if not piped:
                        st.cwd = either(st.cwd, work.cwd)
                        if self.follow:
                            st.env = merge_env(st.env, work.env)
                        else:
                            for k, v in work.env.items():
                                old = st.env.get(k, _UNRESOLVED)
                                plain = not isinstance(v, TempVal) and not isinstance(old, TempVal)
                                if old != v if plain else old is not v:
                                    st.env[k] = None
                if not certain:
                    # a function's own cd is followed inside it, so its failure changes nothing here
                    chain.escaped = either(chain.escaped, work.cwd if was_call else before)
            prev_pipe_text = self.echo_text(cmd, st) if nxt in ("|", "|&") else None

    # -- the shape of the command line: what runs, and where it leaves the shell

    def subshell(self, st):
        """$( ): the same folder, but `set -e` does not reach into it."""
        inner = st.copy()
        inner.errexit = False
        return inner

    def keywords(self, cmd):
        """The words that open, split or close a block, at the start of a command."""
        out = []
        for w in cmd.words:
            src = w.source()
            raw = bool(w.segs) and w.segs[0][0] == "raw"
            if raw and src in ("for", "select", "case"):
                return out + [src]
            if not (raw and src in RESERVED):
                return out
            out.append(src)
        return out

    def open_and_close(self, cmds, idx, st, blocks, chain, function_next, nxt):
        """Follow { }, if, loops and case. Returns the chain the command belongs to."""
        cmd = cmds[idx]
        for word in self.keywords(cmd):
            top = blocks[-1] if blocks else None
            kind = top.kind if top else ""
            if word == "!":
                chain.negated = True
                continue
            if word == "{":
                block = Block("func" if function_next else "{", st, chain)
                block.first = idx
                if cmd.sep == "||":
                    block.ends_the_shell = self.group_leaves(cmds, idx, blocks)
                    st.cwd, st.env = either(st.cwd, chain.escaped), dict(chain.env_now(st))
                    block.entry, block.skippable = st.cwd, True
                if self.behind_group(cmds, idx) in ("&&", "||"):
                    block.errexit_back, st.errexit = st.errexit, False
            elif word in ("if", "while", "until", "for", "select", "case"):
                if word in ("for", "select") and self.follow:
                    self.loop_variable(cmd, word, st)
                block = Block({"if": "if", "case": "case"}.get(word, "loop"), st, chain)
                block.until = word == "until"
                if block.kind == "loop" and self.follow:
                    self.loop_assigns(cmds, idx, st)
            elif word in ("then", "do") and kind in ("if", "loop"):
                success, success_env = st.cwd, st.env
                failed = chain.failed()
                chain.finish(st)
                top.cond, top.cond_env = st.cwd, dict(st.env)
                if chain.negated and not (chain.has_and or chain.has_or or top.until):
                    top.cond, st.cwd = success, failed  # `if ! cd x`: the body runs where x was not
                elif not (chain.negated or chain.has_or or top.until):
                    st.cwd, st.env = success, dict(success_env)
                chain = Chain(st)
                continue
            elif word in ("else", "elif") and kind == "if":
                self.next_branch(top, top.cond, top.cond_env or top.saved.env, st, chain, blocks)
                top.has_else = word == "else"
                chain = Chain(st)
                continue
            elif (word == "}" and kind in ("{", "func")) or (word, kind) in (
                    ("fi", "if"), ("done", "loop"), ("esac", "case")):
                blocks.pop()
                chain = self.close(top, chain, st, nxt, blocks)
                if top.kind == "func" and top.name and self.follow:
                    st.funcs[top.name] = (cmds, top.first, idx,
                                          top.sure_name and nxt not in ("|", "|&", "&"))
                continue
            else:
                continue
            blocks.append(block)
            chain = Chain(st)
        return chain

    def loop_variable(self, cmd, word, st):
        """`for d in ...` sets d, to what is not followed here."""
        words = [w.source() for w in cmd.words]
        after = words[words.index(word) + 1:]
        if after and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", after[0]):
            st.env[after[0]] = None

    def loop_assigns(self, cmds, idx, st):
        """A later pass of a loop sees what an earlier one set, above the assignment too."""
        depth, seq = 0, st.copy()
        for cmd in cmds[idx:]:
            for word in self.keywords(cmd):
                depth += {"while": 1, "until": 1, "for": 1, "select": 1, "done": -1}.get(word, 0)
            words, assigns = self.strip_prefix(cmd.words, st.copy())
            if words and words[0].source() in ("export", "declare", "typeset", "local", "readonly"):
                words, assigns = [], [w for w in words[1:] if ASSIGN.match(w.source())]
            if not words:  # `A=x cmd` sets A for that command only
                for a in assigns:
                    self.apply_assign(a, seq)
                    name = a.source().split("=", 1)[0].rstrip("+")
                    st.env[name] = merge_value(name, st.env.get(name, _UNRESOLVED), seq.env[name])
            if depth <= 0:
                return

    def next_branch(self, block, base, base_env, st, chain, blocks):
        """A branch or arm ends and the next one starts from `base`."""
        end = either(st.cwd, chain.escaped)
        if not block.gone:
            block.ends.append(end)
            if block.kind != "case" or block.arms:  # before the first pattern there is no arm
                block.env_ends.append(chain.env_now(st))
        if block.gone != "exit":
            block.seen.append(end)
        block.arms += 1
        block.gone = ""
        st.cwd = base
        if self.follow:
            st.env = dict(base_env)
        if any(b.kind == "loop" for b in blocks):  # an earlier pass may have run one of those
            for way in block.seen:
                st.cwd = either(st.cwd, way)

    def close(self, block, inner, st, nxt, blocks):
        """The state behind a block, and the chain that goes on."""
        chain = block.outer
        if block.kind == "{" and nxt == "&&" and not block.ends_the_shell:
            # && goes on only if the group's last chain went through
            chain.escaped = either(chain.escaped, inner.escaped)
            if chain.sure is None:
                chain.sure = inner.sure
        else:
            inner.finish(st)
        if block.errexit_back is not None:
            st.errexit = block.errexit_back
        if (block.kind == "{" and block.ends_the_shell
                and not self.brings(block.ends_the_shell, st.cwd, block.entry)):
            self.carry(block.ends_the_shell, st.cwd, st.env, blocks)
            st.cwd = block.saved.cwd  # only the way past the group goes on
            if self.follow:
                st.env = dict(block.saved.env)
            chain.escaped = frozenset()
            chain.went_through(st)
            return chain
        if block.skippable:
            st.cwd = either(block.saved.cwd, st.cwd)  # where the left side's success leaves the shell
            if self.follow:
                st.env = merge_env(block.saved.env, st.env)
        if block.kind == "func":
            # a definition may be called later: its cd and assignments count, as one way.
            # A call runs the body: it ends at its last command, or at a return.
            ways = block.ends if block.called else [block.saved.cwd] + block.ends
            for way in ways:
                st.cwd = either(st.cwd, way)
            for env in (block.env_ends + ([] if block.called else [block.saved.env])) if self.follow else []:
                st.env = merge_env(st.env, env)
            if not block.called:
                st.errexit, st.made = block.saved.errexit, block.saved.made
        elif block.kind != "{":
            envs = list(block.env_ends)
            if not block.gone:
                envs.append(st.env)
            if not block.has_else:  # no branch ran, or the loop ran no pass
                envs.append(block.saved.env if block.cond_env is None else block.cond_env)
            if envs and self.follow:
                st.env = envs[0]
                for env in envs[1:]:
                    st.env = merge_env(st.env, env)
            ways = list(block.ends)
            if not block.gone:
                ways.append(st.cwd)
            if block.kind == "case":
                ways.append(block.saved.cwd)  # no arm may match
            elif not block.has_else:
                ways.append(block.saved.cwd if block.cond is None else block.cond)
            ways = ways or [st.cwd]
            st.cwd = ways[0]
            for way in ways[1:]:
                st.cwd = either(st.cwd, way)
            st.made = st.made & block.saved.made
            st.errexit = st.errexit and block.saved.errexit
        if nxt == "&&":
            chain.escaped = either(chain.escaped, st.cwd)
        if self.follow and nxt in ("&&", "||"):
            chain.may_stop(st)  # the group may fail: what follows may not run
        return chain

    def leaves(self, cmd, st, blocks):
        """How the command leaves: exit; return in a function; continue or break in a loop.
        "" when it does not."""
        words = self.strip_prefix(cmd.words, st.copy())[0]
        name = words[0].source() if words else ""
        if name not in LEAVES:
            return ""
        kind = {"return": "func", "continue": "loop", "break": "loop"}.get(name)
        return name if kind is None or any(b.kind == kind for b in blocks) else ""

    def brings(self, how, cwd, entry):
        """A continue that takes a new folder to the next pass of the loop is no way out."""
        return how == "continue" and (cwd is None or entry is None or not cwd <= entry)

    def carry(self, word, cwd, env, blocks):
        """continue, break and return take the folder and the variables along: past the loop,
        out of the function."""
        kind = {"return": "func", "continue": "loop", "break": "loop"}.get(word)
        for block in reversed(blocks):
            if block.kind == kind:
                block.ends.append(cwd)
                block.env_ends.append(dict(env))
                return

    def group_end(self, cmds, idx):
        """The index of the command that closes the ( ) or { } group opened at cmds[idx]."""
        paren, depth = not cmds[idx].words, 0
        for n in range(idx, len(cmds)):
            if paren:
                if not cmds[n].words:
                    depth += {"(": 1, ")": -1}.get(cmds[n].sep, 0)
            else:
                words = self.keywords(cmds[n])
                depth += words.count("{") - words.count("}")
            if depth <= 0:
                return n
        return None

    def behind_group(self, cmds, idx):
        """The operator that follows the group opened at cmds[idx]."""
        end = self.group_end(cmds, idx)
        return cmds[end + 1].sep if end is not None and end + 1 < len(cmds) else ""

    def group_leaves(self, cmds, idx, blocks):
        """How the { } group that starts at cmds[idx] surely leaves, or "". Not from a ( ), an if
        or a loop inside it, not on one side of && or ||, and not when the group is in a pipeline."""
        end = self.group_end(cmds, idx)
        if end is None or self.behind_group(cmds, idx) in ("|", "|&", "&"):
            return ""
        nesting = -1  # its own {
        for n in range(idx, end):
            cmd = cmds[n]
            if not cmd.words:
                nesting += {"(": 1, ")": -1}.get(cmd.sep, 0)
                continue
            for word in self.keywords(cmd):
                if word in ("{", "if", "while", "until", "for", "select", "case"):
                    nesting += 1
                elif word in ("}", "fi", "done", "esac"):
                    nesting -= 1
            after = cmds[n + 1].sep
            if nesting == 0 and (n == idx or cmd.sep in ("", ";")) and after not in ("||", "|", "|&", "&"):
                how = self.leaves(cmd, State(None), blocks)
                if how:
                    return how
        return ""

    def ensured_dir(self, test, cmd, st, work, chain):
        """`[ -d x ] || mkdir x`: after it the folder is there, whichever of the two ran."""
        tested = self.strip_prefix(test.words, st.copy())[0]
        head = [w.source() for w in tested]
        # that test and nothing more: `[ -d x -o -n y ]` can be true without x
        if not (head[:2] == ["test", "-d"] and len(head) == 3
                or head[:2] in (["[", "-d"], ["[[", "-d"]) and len(head) == 4):
            return
        words = self.strip_prefix(cmd.words, work.copy())[0]
        if not words or words[0].source() != "mkdir":
            return
        folder = self.paths(tested[2], st)
        made = self.mkdir_makes(words[1:], work)
        if folder and made and set(folder) <= made:
            st.made.update(folder)
            if chain.sure is not None:
                chain.sure[0].update(folder)

    def cannot_fail(self, cmd, st, errexit):
        """True when what follows can count on the command having worked."""
        words, assigns = self.strip_prefix(cmd.words, st)
        while words and words[0].source() in ("builtin", "command"):
            words = words[1:]
        if not words:  # with `set -e` a failed mktemp ends the shell
            return all(not a.subs or self.assigns_temp(a, st, errexit) for a in assigns)
        if words[0].source() in st.funcs:
            return False
        name = expand_str(words[0], st)
        if name is None:
            return False
        base, args = os.path.basename(name), words[1:]
        if base == "cd":
            where = self.cd_target(args, st)
            return where is not None and (errexit or all(self.surely_there(p, st) for p in where))
        if base == "mkdir":
            return self.mkdir_makes(args, st) is not None
        if base == "rm":
            return any(re.match(r"-[A-Za-z]*f", w.source()) for w in args)
        return base in CANNOT_FAIL

    def assigns_temp(self, word, st, errexit):
        probe = st.copy()
        self.apply_assign(word, probe)
        return any(isinstance(v, TempVal) and (errexit or not v.may_fail)
                   for k, v in probe.env.items() if st.env.get(k) is not v)

    def parent_there(self, path, st):
        """Is the folder mktemp is to write into surely there?"""
        if not os.path.isabs(path) and st.cwd is None:
            return False
        paths = [path] if os.path.isabs(path) else [os.path.join(c, path) for c in st.cwd]
        return all(self.surely_there(os.path.realpath(os.path.dirname(p)), st) for p in paths)

    def paths(self, word, st):
        """The absolute paths a word can name here, or None when that is unknown."""
        s = expand_str(word, st)
        if s is None:
            return None
        if os.path.isabs(s):
            return [os.path.realpath(s)]
        if st.cwd is None:
            return None
        return [os.path.realpath(os.path.join(c, s)) for c in st.cwd]

    def taken_away(self, path, st):
        """An earlier command of the line deletes or moves the path or a folder above it."""
        return any(covers(r, path) for r in st.removed)

    def surely_there(self, path, st):
        if path in st.made or path == os.path.realpath(TEMP_SENTINEL):
            return True
        return not self.taken_away(path, st) and os.path.isdir(path) and os.access(path, os.X_OK)

    def mkdir_makes(self, args, st):
        """The folders a mkdir is sure to leave behind, or None when it may fail."""
        parents, out, skip, found = False, set(), False, False
        for w in args:
            s = expand_str(w, st)
            if skip:
                skip = False
            elif s in ("-m", "--mode"):
                skip = True
            elif s is not None and s.startswith("-") and len(s) > 1:
                parents = parents or s == "--parents" or (not s.startswith("--") and "p" in s)
            else:
                for word in self.braces(w):
                    paths = self.paths(word, st)
                    if paths is None:
                        return None
                    for path in paths:
                        above = os.path.dirname(path)
                        if parents:
                            above = path
                            while (above not in st.made and above not in out and above != os.path.dirname(above)
                                    and (not os.path.lexists(above) or self.taken_away(above, st))):
                                out.add(above)
                                above = os.path.dirname(above)
                        elif os.path.lexists(path) and not self.taken_away(path, st):
                            return None  # "File exists"
                        if not (above in out or above in st.made or above == os.path.realpath(TEMP_SENTINEL)
                                or (self.surely_there(above, st) and os.access(above, os.W_OK))):
                            return None
                        out.add(path)
                        found = True
        return out if found else None

    def braces(self, word):
        """`dir/{a,b}`, unquoted, as the words the shell makes of it; any other word as it is."""
        if len(word.segs) != 1 or word.segs[0][0] != "raw":
            return [word]
        m = re.match(r"^([^{}]*)\{([^{}$]*,[^{}$]*)\}([^{}]*)$", word.segs[0][1])
        if not m:
            return [word]
        out = []
        for part in m.group(2).split(","):
            one = Word()
            one.add("raw", m.group(1) + part + m.group(3))
            out.append(one)
        return out

    def note_removed(self, words, st):
        for w in words:
            for path in (None if self.follow and expand_str(w, st) == "" else self.paths(w, st)) or ():
                st.removed.add(path)
                st.made.difference_update([m for m in st.made if covers(path, m)])

    def echo_text(self, cmd, st):
        words = self.strip_prefix(cmd.words, st.copy())[0]
        if not words:
            return None
        name = expand_str(words[0], st)
        if name is None or os.path.basename(name) not in ("echo", "printf", "cat"):
            return None
        parts = [expand_soft(w, st) for w in words[1:]]
        parts = [p for p in parts if p is not None and not p.startswith("-")]
        return " ".join(parts) + "\n" + "\n".join(cmd.heredocs)

    def strip_prefix(self, words, st):
        """Drop reserved words and VAR=val prefixes. Returns (rest, inline_assignments)."""
        i, assigns = 0, []
        while i < len(words):
            src = words[i].source()
            if src in RESERVED and words[i].segs and words[i].segs[0][0] == "raw":
                i += 1
                continue
            m = ASSIGN.match(src)
            if m and words[i].segs[0][0] in ("raw", "lit"):
                assigns.append(words[i])
                i += 1
                continue
            break
        return words[i:], assigns

    def apply_assign(self, w, st):
        src = w.source()
        name = src[:src.index("=")].rstrip("+")
        # value word = everything after the first '='
        val = Word()
        consumed = False
        for kind, text in w.segs:
            if not consumed and "=" in text and kind in ("raw", "lit"):
                head, _, tail = text.partition("=")
                consumed = True
                if tail:
                    val.segs.append((kind, tail))
            elif consumed:
                val.segs.append((kind, text))
        val.subs = w.subs
        if src.partition("=")[0].endswith("+"):
            st.env[name] = None
            return
        meaningful = [x for x in val.segs if x != ("dq", "")]
        if len(meaningful) == 1 and meaningful[0][0] == "sub":
            inner = val.subs[int(meaningful[0][1])]
            if not self.follow:
                st.env[name] = TempVal() if self.mktemp_plain(inner, st) else None
                return
            if re.fullmatch(r"\(\s*\$?\w+(\s*[-+*/%]\s*\$?\w+)*\s*\)", inner):
                st.env[name] = "0"  # $(( )): a number, whatever it is
                return
            st.env[name] = self.mktemp_in_temp(inner, st)
            return
        s, _ = expand(val, st)
        st.env[name] = s

    def mktemp_plain(self, inner, st):
        """The plain reading: does `$(mktemp ...)` name a temp path?"""
        try:
            cmds = parse(inner)
        except ParseError:
            return False
        if len(cmds) != 1:
            return False
        words, _ = self.strip_prefix(cmds[0].words, st)
        strs = [expand_str(w, st) for w in words]
        if not strs or strs[0] is None or os.path.basename(strs[0]) != "mktemp":
            return False
        args, tmpdir_opt, tmpl_opt, i = [], None, False, 1
        while i < len(strs):
            a = strs[i]
            if a is None:
                return False
            if a == "-p" or a == "--tmpdir":
                if a == "-p" or (i + 1 < len(strs) and not strs[i + 1].startswith("-")):
                    if i + 1 >= len(strs) or strs[i + 1] is None:
                        return False
                    tmpdir_opt = strs[i + 1]
                    i += 2
                    continue
                tmpl_opt = True
            elif a.startswith("--tmpdir="):
                tmpdir_opt = a.split("=", 1)[1]
            elif a == "-t":
                tmpl_opt = True
            elif a.startswith("-") and a != "--":
                pass
            else:
                args.append(a)
            i += 1
        if tmpdir_opt is not None:
            return under_temp(tmpdir_opt + "/x", st.cwd)
        if args:
            tpl = args[0]
            if "/" in tpl:
                return under_temp(tpl, st.cwd)
            return tmpl_opt  # bare template: temp dir only with -t
        return True  # no template: $TMPDIR (or /tmp)

    def mktemp_in_temp(self, inner, st):
        """The TempVal of `$(mktemp ...)` that lands in a temp dir, else None."""
        try:
            cmds = parse(inner)
        except ParseError:
            return None
        if len(cmds) != 1:
            return None
        words, _ = self.strip_prefix(cmds[0].words, st)
        strs = [expand_str(w, st) for w in words]
        if not strs or strs[0] is None or os.path.basename(strs[0]) != "mktemp":
            return None
        args, tmpdir_opt, tmpl_opt, i = [], None, False, 1
        folder, dry = False, False
        while i < len(strs):
            a = strs[i]
            if a is None:
                return None
            if a == "--tmpdir":
                if i + 1 < len(strs) and strs[i + 1] and not strs[i + 1].startswith("-"):
                    if i + 1 >= len(strs) or strs[i + 1] is None:
                        return None
                    tmpdir_opt = strs[i + 1]
                    i += 2
                    continue
                tmpl_opt = True
            elif a.startswith("--tmpdir="):
                tmpdir_opt = a.split("=", 1)[1]
            elif a.startswith("--") and a != "--":
                folder = folder or a == "--directory"
                dry = dry or a == "--dry-run"
            elif a.startswith("-") and len(a) > 1 and a != "--":
                for j, letter in enumerate(a[1:], 1):
                    folder = folder or letter == "d"
                    dry = dry or letter == "u"
                    tmpl_opt = tmpl_opt or letter == "t"
                    if letter == "p":  # the folder: the rest of this word, or the next one
                        value = a[j + 1:]
                        if not value:
                            value = strs[i + 1] if i + 1 < len(strs) else None
                            i += 1
                        if not value:
                            return None
                        tmpdir_opt = value
                        break
            else:
                args.append(a)
            i += 1
        path = None  # the path whose parent must exist; None: $TMPDIR (or /tmp)
        if tmpdir_opt is not None:
            if not under_temp(tmpdir_opt + "/x", st.cwd):
                return None
            path = os.path.join(tmpdir_opt, args[0] if args else "x")
        elif args and "/" in args[0]:
            if not under_temp(args[0], st.cwd):
                return None
            path = args[0]
        elif args and not tmpl_opt:
            return None  # bare template: temp dir only with -t
        return TempVal(folder and not dry, path is not None and not self.parent_there(path, st))

    def split(self, cmd, st):
        """(names, tuples of values): the variables the command names that may hold several."""
        texts = [t for w in cmd.words for t in [w.source()] + w.subs]
        names = []
        for m in _VAR.finditer(" ".join(texts)):
            name = re.match(r"[A-Za-z_][A-Za-z0-9_]*", m.group(1) or m.group(2) or "")
            if name and isinstance(st.env.get(name.group(0)), Either) and name.group(0) not in names:
                names.append(name.group(0))
        values = [st.env[n].values for n in names]
        count = 1
        for v in values:
            count *= len(v)
        if not names or count > MAX_WAYS:
            return [], []
        return names, list(itertools.product(*values))

    def readings(self, cmd, st):
        """The states the command is read in: one per combination of values."""
        names, combinations = self.split(cmd, st)
        if not names:
            return [st]
        ways = []
        for combination in combinations:
            way = st.copy()
            way.env.update(zip(names, combination))
            ways.append(way)
        return ways

    def run_cmd(self, cmd, st, depth, fed_text):
        """Run one command of the line, once with each value of a variable that may hold
        several. True when it called a function of the line."""
        ways = self.readings(cmd, st)
        if ways == [st]:
            return self.run_once(cmd, st, depth, fed_text)
        was_call = False
        for way in ways:
            was_call = self.run_once(cmd, way, depth, fed_text) or was_call
        st.cwd, st.env, st.made, st.funcs = ways[0].cwd, ways[0].env, ways[0].made, ways[0].funcs
        for way in ways[1:]:
            st.cwd, st.env = either(st.cwd, way.cwd), merge_env(st.env, way.env)
            st.made &= way.made
        st.errexit = all(way.errexit for way in ways)
        return was_call

    def run_once(self, cmd, st, depth, fed_text):
        if self.deadline is not None and time.monotonic() > self.deadline:
            raise OutOfTime()
        words, assigns = self.strip_prefix(cmd.words, st)
        if not words:
            for a in assigns:
                self.apply_assign(a, st)
            return False
        func = st.funcs.get(words[0].source())
        if func is not None:
            self.call(func, assigns, st, depth)
        if assigns:
            st = st.copy()
            for a in assigns:
                self.apply_assign(a, st)
        # also after a call: a function named rm, defined on a way not taken, hides nothing
        self.run_words(words, st, depth, cmd.heredocs, fed_text)
        return func is not None

    def locals_of(self, cmds, st):
        """The names a function body declares for itself: the caller keeps its own."""
        names = set()
        for cmd in cmds:
            words = [w.source() for w in self.strip_prefix(cmd.words, st.copy())[0]]
            while words and words[0] in RESERVED:
                words = words[1:]
            if words[:1] and words[0] in ("local", "declare", "typeset"):
                if not any(re.match(r"-[A-Za-z]*g", w) for w in words[1:]):
                    names.update(w.split("=", 1)[0].rstrip("+") for w in words[1:]
                                 if re.match(r"[A-Za-z_]\w*(\+?=|$)", w))
        return names

    def call(self, func, assigns, st, depth):
        """A call of a function of this line: its body runs here, with the folder and the
        variables of here. Where the definition may not have happened, the call is one way."""
        cmds, first, last, sure = func
        self.followed += last - first + 1
        if self.followed > MAX_FOLLOWED or depth >= MAX_DEPTH:
            st.cwd, st.env = None, dict((name, None) for name in st.env)
            return
        skipped = st.copy()
        before = {}
        for name in self.locals_of(cmds[first:last + 1], st):
            before[name] = st.env.get(name, _UNRESOLVED)
        for a in assigns:  # `A=x go`: A is set for the call only
            name = a.source().split("=", 1)[0].rstrip("+")
            before[name] = st.env.get(name, _UNRESOLVED)
            self.apply_assign(a, st)
        self.run_cmds(cmds[first:last + 1], st, depth + 1, called=True)
        for name, value in before.items():
            if value is _UNRESOLVED:
                st.env.pop(name, None)
            else:
                st.env[name] = value
        if not sure:
            st.cwd, st.env = either(skipped.cwd, st.cwd), merge_env(skipped.env, st.env)

    def no_word(self, w, st):
        """An unquoted variable that is empty: the shell passes nothing for it."""
        return "$" in w.source() and all(k == "raw" for k, t in w.segs) and expand_str(w, st) == ""

    def run_words(self, words, st, depth, heredocs, fed_text):
        words, _ = self.strip_prefix(words, st)
        # an unquoted empty variable is no word at all: `$SUDO rm x` runs rm
        while self.follow and words and self.no_word(words[0], st):
            words = words[1:]
        if not words:
            return
        name = expand_str(words[0], st)
        if name is None:
            return  # command name unknowable
        base = os.path.basename(name)
        args = words[1:]

        if base in WRAPPERS:
            rest = self.strip_wrapper(base, args, st)
            if rest is not None and rest:
                self.run_words(rest, st, depth, heredocs, fed_text)
            return
        if base in ("rm",):
            self.do_rm("rm", args, st)
        elif base == "unlink":
            self.check_targets("unlink", [w for w in args
                                          if (expand_str(w, st) or "x") != "--"], st, allow_empty=True)
        elif base == "find":
            self.do_find(args, st, depth)
        elif base == "xargs":
            self.do_xargs(args, st, depth, heredocs, fed_text)
        elif base in SHELLS:
            self.do_shell(args, st, depth, heredocs, fed_text)
        elif base == "eval":
            parts = [expand_soft(w, st) for w in args]
            if all(x is not None for x in parts):
                self.analyze_text(" ".join(parts), st.copy(), depth + 1)
        elif base == "trap":
            if args:
                script = expand_soft(args[0], st)
                if script and not script.startswith("-"):
                    self.analyze_text(script, st.copy(), depth + 1)
        elif base == "cd":
            st.cwd = self.cd_target(args, st)
        elif base in ("pushd", "popd"):
            st.cwd = None
        elif base == "mkdir":
            st.made.update(self.mkdir_makes(args, st) or ())
        elif base == "mv":
            moved = [w for w in args if not (expand_str(w, st) or "x").startswith("-")]
            self.note_removed(moved[:-1], st)
        elif base == "rmdir":
            self.note_removed(args, st)
        elif base == "unset":
            if "-f" in [expand_str(w, st) for w in args]:
                for w in args:
                    st.funcs.pop(w.source(), None)
        elif base == "set":
            self.do_set(args, st)
        elif base in ("export", "declare", "typeset", "local", "readonly"):
            for w in args:
                if ASSIGN.match(w.source()):
                    self.apply_assign(w, st)
                    name = w.source().split("=", 1)[0].rstrip("+")
                    value = st.env.get(name)
                    if isinstance(value, TempVal) and value.may_fail:
                        st.env[name] = Either(("", TempVal(value.folder)))  # `export` hides the failure

    def strip_wrapper(self, wrapper, args, st):
        if wrapper == "command":
            strs = [expand_str(w, st) for w in args]
            for s in strs:
                if s in ("-v", "-V"):
                    return None  # lookup, not execution
        argopts = WRAPPERS[wrapper]
        i, n = 0, len(args)
        if wrapper == "env":
            while i < n:
                s = expand_str(args[i], st)
                if s is None:
                    return None
                if s == "--":
                    i += 1
                    break
                if s in ("-S", "--split-string") and i + 1 < n:
                    t = expand_soft(args[i + 1], st)
                    if t is not None:
                        self.analyze_text(t, st.copy(), 1)
                    return None
                if s in argopts:
                    i += 2
                elif s.startswith("-") and len(s) > 1:
                    i += 1
                elif ASSIGN.match(args[i].source()):
                    i += 1
                else:
                    break
            return args[i:]
        while i < n:
            s = expand_str(args[i], st)
            if s is None:
                return None
            if s == "--":
                i += 1
                break
            if s in argopts:
                i += 2
            elif s.startswith("-") and len(s) > 1:
                i += 1
            else:
                break
        if wrapper == "timeout" and i < n:
            i += 1  # the duration
        return args[i:]

    def cd_target(self, args, st):
        """Where the shell is after a cd that worked: a frozenset, or None (unknown)."""
        pairs = [(expand_str(w, st), w) for w in args]
        pairs = [(s, w) for s, w in pairs if s is None or s not in ("--", "-P", "-L")]
        strs = [s for s, w in pairs]
        if len(strs) != 1 or strs[0] is None or strs[0] == "-":
            return None
        if self.follow and strs[0] == "" and all(k == "raw" for k, t in pairs[0][1].segs):
            return None  # an unquoted empty variable: a bare cd, which goes home
        t = strs[0]
        if os.path.isabs(t):
            return frozenset([os.path.realpath(t)])
        if st.cwd is None:
            return None
        return frozenset(os.path.realpath(os.path.join(c, t)) for c in st.cwd)

    def do_set(self, args, st):
        strs = [expand_str(w, st) or "" for w in args]
        for i, s in enumerate(strs):
            if s == "--":
                return
            named = s in ("-o", "+o") and strs[i + 1:i + 2] == ["errexit"]
            if named or re.fullmatch(r"[-+][A-Za-z]*e[A-Za-z]*", s):
                st.errexit = s.startswith("-")
            elif re.fullmatch(r"[-+][A-Za-z]*o", s) and strs[i + 1:i + 2] == ["errexit"]:
                st.errexit = s.startswith("-")

    def do_rm(self, label, args, st):
        targets, opts_done, shown = [], False, ["rm"]
        folders = False  # -r or -d: a * may take a folder away
        for w in args:
            s = expand_str(w, st)
            shown.append(w.source())
            if not opts_done and s is not None and s == "--":
                opts_done = True
                continue
            if not opts_done and s is not None and s.startswith("-") and len(s) > 1:
                folders = folders or s in ("--recursive", "--dir") or (
                    not s.startswith("--") and bool(set(s) & set("rRd")))
                continue
            targets.append(w)
        if targets:
            self.check_targets(" ".join(shown), targets, st, allow_empty=True)
            self.note_removed([w for w in targets if folders or not GLOB.search(w.source())], st)

    def do_find(self, args, st, depth):
        if self.follow:
            args = [w for w in args if not self.no_word(w, st)]
        strs = [expand_str(w, st) for w in args]
        n, i = len(args), 0
        while i < n and strs[i] is not None and (
                strs[i] in ("-H", "-L", "-P") or re.match(r"-O\d", strs[i])):
            i += 1
        if i < n and strs[i] == "-D":
            i += 2
        start = i
        while i < n and not (strs[i] is not None and (
                strs[i].startswith("-") or strs[i] in ("(", ")", "!", ","))):
            i += 1
        roots = args[start:i] or [lit_word(".")]
        shown = "find " + " ".join(w.source() for w in args)
        j = i
        while j < n:
            s = strs[j]
            if s == "-delete":
                self.check_targets(shown, roots, st)
            elif s in ("-exec", "-execdir", "-ok", "-okdir"):
                k = j + 1
                body = []
                while k < n and strs[k] not in (";", "+"):
                    body.append(args[k])
                    k += 1
                if body and self.exec_deletes(body, st):
                    extra = [w for w in self.rm_extra_args(body, st) if w.source() != "{}"]
                    self.check_targets(shown, roots + extra, st)
                elif body:
                    self.run_words(body, st.copy(), depth, [], None)
                j = k
            j += 1

    def exec_deletes(self, words, st):
        w, _ = self.strip_prefix(words, st)
        while w:
            name = expand_str(w[0], st)
            if name is None:
                return False
            base = os.path.basename(name)
            if base in ("rm", "unlink"):
                return True
            if base in WRAPPERS:
                w = self.strip_wrapper(base, w[1:], st) or []
                continue
            return False
        return False

    def rm_extra_args(self, words, st):
        w, _ = self.strip_prefix(words, st)
        while w:
            base = os.path.basename(expand_str(w[0], st) or "")
            if base in WRAPPERS:
                w = self.strip_wrapper(base, w[1:], st) or []
                continue
            break
        out, done = [], False
        for x in w[1:]:
            s = expand_str(x, st)
            if not done and s == "--":
                done = True
                continue
            if not done and s is not None and s.startswith("-") and len(s) > 1:
                continue
            out.append(x)
        return out

    def do_xargs(self, args, st, depth, heredocs, fed_text):
        strs = [expand_str(w, st) for w in args]
        i, n = 0, len(args)
        while i < n:
            s = strs[i]
            if s is None:
                # Unresolvable option token such as -I{}: skip it. Anything
                # else unresolvable is the command itself; give up (allow).
                if args[i].source().startswith("-"):
                    i += 1
                    continue
                return
            if s == "--":
                i += 1
                break
            if s in XARGS_ARG_OPTS:
                i += 2
            elif s.startswith("-") and len(s) > 1:
                i += 1
            else:
                break
        rest = args[i:]
        if not rest:
            return
        if self.exec_deletes(rest, st):
            self.violate("xargs " + " ".join(w.source() for w in rest),
                         ["<paths read from stdin>"])
        else:
            self.run_words(rest, st.copy(), depth, heredocs, fed_text)

    def do_shell(self, args, st, depth, heredocs, fed_text):
        i, n = 0, len(args)
        child = st.copy()  # a new shell: its own `set -e`, and none of the functions
        child.errexit, child.funcs = False, {}
        while i < n:
            s = expand_str(args[i], st)
            if s is None:
                return
            if s == "--":
                i += 1
                break
            if re.fullmatch(r"-[A-Za-z]+", s) and "e" in s:
                child.errexit = True
            if re.fullmatch(r"-[A-Za-z]+", s) and "c" in s:
                if i + 1 < n:
                    script = expand_soft(args[i + 1], st)
                    if script is not None:
                        self.analyze_text(script, child, depth + 1)
                return
            if s.startswith("-") or s.startswith("+"):
                if s in ("-o", "+o") and i + 1 < n and expand_str(args[i + 1], st) == "errexit":
                    child.errexit = s == "-o"
                i += 2 if re.fullmatch(r"[-+][A-Za-z]*[oO]", s) else 1
                continue
            break
        if i >= n:  # no script file: `bash <<EOF ...` or `echo '...' | bash`
            for body in heredocs:
                self.analyze_text(body, child.copy(), depth + 1)
            if fed_text:
                self.analyze_text(fed_text, child.copy(), depth + 1)


# --------------------------------------------------------------------------- main

CD_HINT = ("The cd before the delete may fail or not run, and the delete would then happen in the "
           "current folder: write `cd <dir> && rm ...`, or name the absolute path. ")


def deny_reason(violations, trash_path, trash_ok, unsure_cd=False):
    shown = []
    for what, why in violations[:3]:
        shown.append("%s  [outside temp: %s]" % (what, ", ".join(why)))
    mover = ("bash '%s' [--label <job>] <paths>" % trash_path) if trash_ok else \
        "mv <paths> ~/.Trash/<YYYYMMDD-HHMMSS>-<label>/ (trash.sh is missing)"
    return (
        "Blocked by the ccxp-skills rm-guard hook: " + (CD_HINT + "Nothing" if unsure_cd else "nothing") +
        " is deleted outright, "
        "it goes to the Trash. Run " + mover + " instead, then list what you moved "
        "and the TRASH <dir> line in your report. Deletes whose targets all sit under "
        "/tmp, /private/tmp or $TMPDIR are allowed. Blocked: " + " ; ".join(shown) +
        " (the owner can override with CCXP_ALLOW_RM=1 in the Claude Code environment)."
    )


def both_readings(make, command, cwd):
    """The plain reading first, then the one that follows every way a variable or a function
    may take. Their refusals add up, so following can only refuse more, never allow what the
    plain one refuses; should it fail or take too long, the plain one's answer stands."""
    result = None
    for follow in (False, True):
        an = make(follow)
        st = State(cwd)
        st.follow = follow
        if result is not None:
            an.deadline = time.monotonic() + FOLLOW_SECONDS
        try:
            an.analyze_text(command, st)
        except OutOfTime:
            pass  # what it has refused up to here still counts
        except Exception:
            if result is None:
                raise
            continue
        if result is None:
            result = an
        else:
            result.violations += [v for v in an.violations if v not in result.violations]
            result.unsure_cd = result.unsure_cd or an.unsure_cd
    return result


def main():
    try:
        raw = sys.stdin.read()
        data = json.loads(raw) if raw.strip() else {}
        if os.environ.get("CCXP_ALLOW_RM") == "1":
            return 0
        if data.get("tool_name", "Bash") != "Bash":
            return 0
        command = (data.get("tool_input") or {}).get("command")
        if not isinstance(command, str) or not command.strip():
            return 0
        cwd = data.get("cwd")
        if not isinstance(cwd, str) or not os.path.isabs(cwd):
            cwd = os.getcwd()
        an = both_readings(Analyzer, command, os.path.realpath(cwd))
        if not an.violations:
            return 0
        root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        trash = os.path.join(root, "agent-pairing", "scripts", "trash.sh")
        out = {"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": deny_reason(an.violations, trash, os.path.isfile(trash), an.unsure_cd),
        }}
        sys.stdout.write(json.dumps(out) + "\n")
        return 0
    except Exception as e:  # fail open
        sys.stderr.write("rm-guard: could not analyze the command (%s: %s); allowing it\n"
                         % (type(e).__name__, e))
        return 0


if __name__ == "__main__":
    sys.exit(main())
