#!/usr/bin/env python3
"""PreToolUse(Bash) guard: deny commands that print the whole environment.

Reads the hook JSON on stdin. Prints a permissionDecision "deny" JSON object when
the Bash command would dump every environment variable into the transcript (that
is how a token ends up in a local transcript); prints nothing otherwise. Any
internal error or parse failure FAILS OPEN: one line on stderr, exit 0.

It reuses rm-guard.py's shell lexer and Analyzer (compound commands, pipes,
subshells, command substitutions, `bash -c`, eval, wrappers such as sudo/env/time,
heredocs fed to a shell), so a dump is found as a real command, not as text.

Blocked (a real command, in any of those positions):
  - bare `export`, `export -p`, `export -n`, `export -f` (no variable names)
  - `env` / `printenv` with no command or variable name (`env FOO=1`, `env -i`)
  - `set` with no arguments
  - `declare` / `typeset` / `readonly` with no names (`declare -x`, `declare -p`)
  - `compgen -v`, `-e`, `-A variable|export` (variable name listings)
  - reading `/proc/<pid>/environ` (cat, tr, strings, ..., or `< /proc/self/environ`)

Allowed: anything with a name or a command (`export FOO=bar`, `env FOO=1 cmd`,
`env -u X cmd`, `printenv HOME`, `declare -a arr`, `set -euo pipefail`, `set --`),
words in quotes, comments and heredoc bodies that no shell reads, and a dump piped
straight into a consumer that cannot print values (`| wc`, `| grep -q|-c|-l`,
`| cut -d= -f1`).

Escape hatch: CCXP_ALLOW_ENV_DUMP=1 in the environment of the Claude Code process.
"""
import importlib.util
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SAFE_ALT = '[ -n "${VAR:-}" ] && echo set'

PROC_ENVIRON = re.compile(r"^(?:\w+=)?/proc/(?:self|thread-self|\d+|\$\$|\$\{?\w+\}?|\*)(?:/task/[^/]+)?/environ$")
PROC_REDIRECT = re.compile(r"<\s*/proc/(?:self|thread-self|\d+|\$\$|\*)(?:/task/[^/]+)?/environ(?![\w.-])")
READERS = {"cat", "tac", "head", "tail", "less", "more", "strings", "tr", "xargs", "od", "xxd",
           "hexdump", "sed", "awk", "cut", "grep", "egrep", "fgrep", "rg", "base64", "sort",
           "paste", "nl", "bat", "tee", "cp", "dd", "python3", "python", "perl", "ruby"}
DECLARERS = {"declare", "typeset"}
# Pipe sinks that cannot echo a value: a count, a yes/no, or the names before '='.
COUNT_SINKS = {"wc"}


def load_rm_guard():
    sys.dont_write_bytecode = True  # never leave __pycache__ next to the hooks
    spec = importlib.util.spec_from_file_location("rm_guard", os.path.join(HERE, "rm-guard.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rg = load_rm_guard()


def blank_quotes_and_heredocs(text):
    """Text with quoted spans, comments and heredoc bodies blanked (for the < redirect scan)."""
    out, term = [], None
    for line in text.split("\n"):
        if term is not None:
            if line.strip() == term:
                term = None
            continue
        m = re.search(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1", line)
        flat, q, i = [], None, 0
        while i < len(line):
            c = line[i]
            if c == "\\" and q != "'" and i + 1 < len(line):
                flat.append("  "); i += 2; continue
            if q is None and c in "'\"":
                q = c; flat.append(" ")
            elif q == c:
                q = None; flat.append(" ")
            elif q:
                flat.append(" ")
            elif c == "#" and (not flat or flat[-1] in " \t;&|("):
                break
            else:
                flat.append(c)
            i += 1
        out.append("".join(flat))
        if m and not line[m.start():].startswith("<<<"):
            term = m.group(2)
    return "\n".join(out)


class EnvAnalyzer(rg.Analyzer):
    def __init__(self):
        super().__init__()
        self.sink = None  # words of the command this one is piped into, if any

    # -- annotate each command with the command it pipes into
    def analyze_text(self, text, st, depth=0):
        if depth > rg.MAX_DEPTH:
            return
        if PROC_REDIRECT.search(blank_quotes_and_heredocs(text)):
            self.violate("<redirect from /proc/*/environ", ["environment dump"])
        cmds = rg.parse(text)
        for i, c in enumerate(cmds):
            c.sink = None
            if i + 1 < len(cmds) and cmds[i + 1].sep in ("|", "|&") and cmds[i + 1].words:
                c.sink = cmds[i + 1].words
        self.run_cmds(cmds, st, depth)

    def run_cmd(self, cmd, st, depth, fed_text):
        saved, self.sink = self.sink, getattr(cmd, "sink", None)
        try:
            super().run_cmd(cmd, st, depth, fed_text)
        finally:
            self.sink = saved

    # -- helpers
    def strs(self, words, st):
        return [rg.expand_soft(w, st) if rg.expand_str(w, st) is None else rg.expand_str(w, st)
                for w in words]

    def sink_is_safe(self, st):
        """True when the pipe target can only count or test, never show values."""
        if not self.sink:
            return False
        s = [x if x is not None else "" for x in self.strs(self.sink, st)]
        if not s:
            return False
        name = os.path.basename(s[0])
        args = s[1:]
        if name in COUNT_SINKS:
            return True
        if name in ("grep", "egrep", "fgrep", "rg"):
            return any(re.fullmatch(r"-[A-Za-z]*[qcl][A-Za-z]*", a) or a in ("--quiet", "--count", "--files-with-matches")
                       for a in args)
        if name == "cut":
            return not any(a.startswith("--complement") for a in args) and "-f1" in args and ("-d=" in args or ("-d" in args and "=" in args))
        return False

    def dump(self, what, st):
        if self.sink_is_safe(st):
            return
        self.violate(what, ["environment dump"])

    def run_words(self, words, st, depth, heredocs, fed_text):
        words, _ = self.strip_prefix(words, st)
        if not words:
            return
        name = rg.expand_str(words[0], st)
        if name is None:
            return
        base = os.path.basename(name)
        args = words[1:]
        strs = [rg.expand_str(w, st) for w in args]
        opts = [s for s in strs if s is not None and s.startswith("-") and len(s) > 1 and s != "--"]
        operands = [i for i, s in enumerate(strs)
                    if s is None or not (s.startswith("-") and len(s) > 1) or s == "--"]
        named = [strs[i] for i in operands if strs[i] != "--"]

        if base in ("env", "printenv") and any(s in ("--help", "--version") for s in strs if s):
            pass  # prints usage, not the environment
        elif base == "env":
            rest = self.strip_wrapper("env", args, st)
            if rest is not None and not rest:
                self.dump("env", st)
        elif base == "printenv":
            if not named:
                self.dump("printenv", st)
        elif base == "export":
            if not named:
                self.dump("export " + " ".join(s for s in strs if s), st)
        elif base in DECLARERS or base == "readonly":
            flat = "".join(o[1:] for o in opts)
            if not named and not (base in DECLARERS and re.search(r"[fF]", flat)):
                self.dump(base + " " + " ".join(s for s in strs if s), st)
        elif base == "set":
            if not args:
                self.dump("set", st)
        elif base == "compgen":
            for i, s in enumerate(strs):
                nxt = strs[i + 1] if i + 1 < len(strs) else ""
                if s in ("-e", "-v") or (s == "-A" and nxt in ("variable", "export")):
                    self.dump("compgen " + s, st)
                    break
        elif base in READERS:
            for w in args:
                if PROC_ENVIRON.match(w.source()):
                    self.violate(base + " /proc/*/environ", ["environment dump"])
                    break
        super().run_words(words, st, depth, heredocs, fed_text)


def deny_reason(violations):
    shown = "; ".join(v[0] for v in violations[:3])
    return (
        "Blocked by the ccxp-skills env-guard hook: this command would print the whole "
        "environment (a token in it would land in the transcript). Check one named variable "
        "instead: `" + SAFE_ALT + "`, or `printenv NAME` for a non-secret one. "
        "Blocked: " + shown + " (the owner can override with CCXP_ALLOW_ENV_DUMP=1 in the Claude Code environment)."
    )


def main():
    try:
        raw = sys.stdin.read()
        data = json.loads(raw) if raw.strip() else {}
        if os.environ.get("CCXP_ALLOW_ENV_DUMP") == "1":
            return 0
        if data.get("tool_name", "Bash") != "Bash":
            return 0
        command = (data.get("tool_input") or {}).get("command")
        if not isinstance(command, str) or not command.strip():
            return 0
        an = EnvAnalyzer()
        an.analyze_text(command, rg.State(None))
        if not an.violations:
            return 0
        sys.stdout.write(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": deny_reason(an.violations),
        }}) + "\n")
        return 0
    except Exception as e:  # fail open
        sys.stderr.write("env-guard: could not analyze the command (%s: %s); allowing it\n"
                         % (type(e).__name__, e))
        return 0


if __name__ == "__main__":
    sys.exit(main())
