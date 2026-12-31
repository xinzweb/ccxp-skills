#!/usr/bin/env python3
"""PermissionRequest(Bash) hook: answer No to a command nobody can read at a glance.

Reads the hook JSON on stdin. The input carries the command but not why Claude
Code is asking, so the command itself is judged. Prints a decision "deny" with
what to do instead, or prints nothing (the prompt reaches the owner). Never
"allow". Any internal error or parse failure prints nothing and exits 0.

Lexed with rm-guard.py's shell lexer, so words in quotes, comments and heredoc
prose are data, not commands. A command is unreadable when:

  - code on the command line (python -c, node -e, bash -c, ...) has several
    lines, is over MAX_INLINE characters or holds quotes of both kinds; an awk
    program or an ssh command has several lines
  - code is fed to an interpreter by a heredoc, a here-string or a pipe of text
    made in the command (echo, printf, base64, heredoc)
  - a heredoc, or multi-line echo/printf text, writes a code file
  - eval
  - a command substitution names what is written or deleted
  - a command substitution sits inside another one
  - one call holds more than MAX_STATEMENTS commands (a pipeline counts once),
    or one command has more than MAX_BARE characters outside quotes

Off switch: CCXP_UNREADABLE_DENY=0 in the environment of the Claude Code process.
"""
import importlib.util
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

MAX_INLINE = 100
MAX_STATEMENTS = 6
MAX_BARE = 400

CODE_EXT = {".sh", ".bash", ".zsh", ".py", ".js", ".mjs", ".cjs", ".ts", ".tsx", ".jsx", ".rb",
            ".pl", ".php", ".swift", ".go", ".rs", ".c", ".h", ".cc", ".cpp", ".java", ".kt",
            ".sql", ".lua", ".awk", ".bats", ".ps1", ".applescript", ".scpt", ".command"}
CODE_NAMES = {"Makefile", "Dockerfile"}
WRITE_OPS = {">", ">>", ">|", "&>", "&>>", "<>", ">&"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh", "ash", "su"}
# These only carry another command: look for an interpreter among their words.
CARRIERS = {"find", "xargs", "docker", "podman", "kubectl", "flock", "watch", "parallel",
            "uv", "poetry", "pipenv", "bundle"}
SQL_CLIENTS = {"psql", "mysql", "sqlite3"}
TEXT_MAKERS = {"echo", "printf", "base64"}


def load_rm_guard():
    sys.dont_write_bytecode = True  # never leave __pycache__ next to the hooks
    spec = importlib.util.spec_from_file_location("rm_guard", os.path.join(HERE, "rm-guard.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rg = load_rm_guard()


def interpreter(base):
    """(family, letters that take code on the command line, options that take a value)."""
    if base in SHELLS:
        return ("shell", "c", {"-o", "+o", "-O", "+O", "--rcfile", "--init-file"})
    if re.fullmatch(r"python(\d+(\.\d+)?)?", base):
        return ("python", "c", {"-W", "-X"})
    if base in ("node", "nodejs", "bun"):
        return ("node", "ep", {"-r", "--require", "--import", "--input-type", "--loader"})
    if base == "ruby":
        return ("ruby", "e", {"-I", "-r"})
    if base == "perl":
        return ("perl", "eE", {"-I", "-M", "-m"})
    if base == "php":
        return ("php", "r", {"-d", "-c"})
    if base == "osascript":
        return ("osascript", "e", {"-l"})
    if base == "swift":
        return ("swift", "e", set())
    return None


def operands(words, text, with_value):
    """The words that are not options; an option in with_value takes the next word."""
    out, skip = [], False
    for word in words:
        value = text(word)
        if skip:
            skip = False
        elif value in with_value:
            skip = True
        elif value == "-" or not value.startswith("-"):
            out.append(word)
    return out


class Judge(object):
    def __init__(self):
        self.reasons = []
        self.state = rg.State(None)
        self.wrappers = rg.Analyzer()

    def flag(self, reason):
        if reason not in self.reasons:
            self.reasons.append(reason)

    # -- words
    def text(self, word):
        """The word as the next reader sees it; unresolved parts stay as typed."""
        value = rg.expand_soft(word, self.state)
        return word.source() if value is None else value

    def command_of(self, words):
        """(basename, argument words) behind reserved words, VAR=val and wrappers."""
        for _ in range(rg.MAX_DEPTH):
            words = self.wrappers.strip_prefix(words, self.state)[0]
            if not words:
                return None, []
            base = os.path.basename(self.text(words[0]))
            if base not in rg.WRAPPERS:
                return base, words[1:]
            words = self.wrappers.strip_wrapper(base, words[1:], self.state) or []
        return None, []

    # -- the whole command
    def pipelines(self, text):
        """[(commands, counts)]: counts is False inside `[[ ]]` and `(( ))`.

        The lexer splits at every ( ), so `[[ $x =~ a(b) ]]` or `for ((;;))` come in
        pieces that are not commands of their own.
        """
        out, last, depth, arithmetic, testing = [], "", 0, None, False
        for cmd in rg.parse(text):
            if cmd.sep in ("(", ")") and not cmd.words:
                depth += 1 if cmd.sep == "(" else -1
                if arithmetic is None and cmd.sep == "(" == last:
                    arithmetic = depth - 2  # (( : until both are closed again
                elif arithmetic is not None and depth <= arithmetic:
                    arithmetic = None
                last = cmd.sep
                continue
            last = ""
            bare = ["".join(t for k, t in w.segs if k == "raw") for w in cmd.words]
            counts = not testing and arithmetic is None
            testing = (testing or "[[" in bare) and "]]" not in bare
            if cmd.sep in ("|", "|&") and out:
                out[-1][0].append(cmd)
            elif cmd.words or cmd.redirects or cmd.heredocs:
                out.append(([cmd], counts))
        return out

    def judge(self, text, depth=0, top=True):
        if depth > rg.MAX_DEPTH:
            return
        statements = 0
        for pipeline, counts in self.pipelines(text):
            words = [w for cmd in pipeline for w in cmd.words]
            statements += counts and bool(words)  # fi, done and else are lines to read too
            if sum(len(t) + 1 for w in words for k, t in w.segs if k == "raw") > MAX_BARE:
                self.flag("one command has a very long line")
            made_text = made_lines = False
            for cmd in pipeline:
                self.command(cmd, made_text, made_lines, depth)
                base, args = self.command_of(cmd.words)
                made_text = made_text or base in TEXT_MAKERS or bool(cmd.heredocs)
                made_lines = made_lines or self.several_lines(cmd, base, args)
        if top and statements > MAX_STATEMENTS:
            self.flag("a script of %d commands in one call" % statements)

    def several_lines(self, cmd, base, args):
        """A heredoc, or echo/printf text of several lines (a final newline is not a line)."""
        return bool(cmd.heredocs) or (base in ("echo", "printf") and any(
            "\n" in t.replace("\\n", "\n").strip() for t in map(self.text, args)))

    def command(self, cmd, piped_text, piped_lines, depth):
        for word in cmd.words + [w for _, w in cmd.redirects]:
            self.substitutions(word, depth)
        for op, word in cmd.redirects:
            if op in WRITE_OPS and word.subs:
                self.flag("a command substitution names the file that is written")
        base, args = self.command_of(cmd.words)
        self.writes(cmd, base, args, piped_lines)
        if base is None:
            return
        fed = bool(cmd.heredocs) or piped_text or any(op == "<<<" for op, _ in cmd.redirects)
        self.run(base, args, fed, cmd, depth)

    def substitutions(self, word, depth):
        if depth > rg.MAX_DEPTH:
            return
        for inner in word.subs:
            words = [w for cmd in rg.parse(inner) for w in cmd.words + [t for _, t in cmd.redirects]]
            if inner.startswith("(") and inner.endswith(")"):
                # $(( ... )) is arithmetic: its > and >> are not redirections
                for w in words:
                    self.substitutions(w, depth + 1)
                continue
            if any(not s.startswith("(") for w in words for s in w.subs):
                self.flag("a command substitution inside another one")
            self.judge(inner, depth + 1, top=False)

    def run(self, base, args, fed, cmd, depth):
        if base == "eval" and args:
            self.flag("eval")
        elif base in ("source", ".") and fed and args and self.text(args[0]) in ("/dev/stdin", "/dev/fd/0"):
            self.flag("code fed to the shell by a heredoc or pipe")
        elif interpreter(base):
            self.interpret(base, args, fed, depth)
        elif base == "deno" and len(args) > 1 and self.text(args[0]) == "eval":
            self.inline(self.text(args[-1]), "node", depth)
        elif base == "ssh":
            self.remote(args, fed, cmd)
        elif base in SQL_CLIENTS and fed:
            self.flag("statements fed to a database by a heredoc or pipe")
        elif base in ("awk", "gawk") and any("\n" in self.text(w).strip() for w in args):
            self.flag("an awk program of several lines")
        elif base in CARRIERS:
            self.carried(base, args, fed, cmd, depth)
        self.targets(base, args)

    def remote(self, args, fed, cmd):
        """ssh: a heredoc is code; piped text is code when a remote shell reads it."""
        rest = operands(args, self.text, {"-" + c for c in "bcDEeFIiJLlmOopQRSWw"})[1:]
        shell_reads = not rest or os.path.basename(self.text(rest[0])) in SHELLS
        if cmd.heredocs or any(op == "<<<" for op, _ in cmd.redirects) or (fed and shell_reads):
            self.flag("code fed to a remote shell")
        if any("\n" in self.text(w) for w in args):
            self.flag("a remote command of several lines")

    def carried(self, base, args, fed, cmd, depth):
        """The interpreter, database client or ssh that find, xargs, docker, ... start."""
        start = 0
        if base in ("find", "xargs", "parallel", "watch"):
            # what is piped in are names, unless it lands right after -c or -e
            fed = fed and bool(args) and bool(re.fullmatch(r"-[A-Za-z]*[ce]", self.text(args[-1])))
        if base == "find":
            start = next((i + 1 for i, w in enumerate(args)
                          if self.text(w) in ("-exec", "-execdir", "-ok", "-okdir")), len(args))
        for i in range(start, len(args)):
            name = os.path.basename(self.text(args[i]))
            if interpreter(name) or name in SQL_CLIENTS or name == "ssh":
                self.run(name, args[i + 1:], fed, cmd, depth)
                break

    def interpret(self, base, args, fed, depth):
        family, letters, takes_value = interpreter(base)
        i, from_stdin = 0, True
        while i < len(args):
            arg = self.text(args[i])
            code = None
            if arg in takes_value or (family == "shell" and re.fullmatch(r"[-+][A-Za-z]*[oO]", arg)):
                i += 2  # -o pipefail, -euo pipefail: the value is not a script file
                continue
            if len(arg) > 2 and arg[:2] in takes_value:
                i += 1  # -rreadline: the value is attached
                continue
            if family == "python" and arg.startswith("-m"):
                from_stdin = False
                break
            if family == "node" and arg in ("--eval", "--print"):
                code = args[i + 1] if i + 1 < len(args) else None
            elif family == "node" and arg.startswith(("--eval=", "--print=")):
                code = rg.lit_word(arg.split("=", 1)[1])
            elif re.fullmatch(r"-[A-Za-z]*[%s][A-Za-z]*" % letters, arg) and family == "shell":
                rest = operands(args[i + 1:], self.text, takes_value)
                code = rest[0] if rest else None
            elif re.fullmatch(r"-[A-Za-z0-9]*[%s]" % letters, arg):
                code = args[i + 1] if i + 1 < len(args) else None
            elif arg[:1] == "-" and arg[1:2] and arg[1] in letters:
                code = rg.lit_word(arg[2:])
            elif arg == "-" or (family == "shell" and arg == "-s") or arg in ("/dev/stdin", "/dev/fd/0"):
                break
            elif arg.startswith(("-", "+")):
                i += 1
                continue
            else:
                from_stdin = False  # a script file: what follows is its own business
                break
            if code is not None:
                self.inline(self.text(code), family, depth)
                from_stdin = False
            break
        if from_stdin and fed:
            self.flag("code fed to %s by a heredoc or pipe" % base)

    def inline(self, code, family, depth):
        if "\n" in code.strip():
            self.flag("code of several lines on the command line")
        elif len(code) > MAX_INLINE:
            self.flag("a long piece of code on the command line")
        elif "'" in code and '"' in code:
            self.flag("code with nested quotes on the command line")
        elif family == "shell":
            self.judge(code, depth + 1, top=False)

    # -- what is written or deleted
    def targets(self, base, args):
        named = [w for w in args if not self.text(w).startswith("-")]
        if base in ("rm", "rmdir", "unlink", "shred", "truncate", "tee", "mv"):
            hit = any(w.subs for w in named)
        elif base in ("cp", "ln", "install", "rsync"):
            into = any(self.text(w) == "-t" or self.text(w).startswith("--target-directory") for w in args)
            hit = any(w.subs for w in args if into) or bool(named) and bool(named[-1].subs)
        elif base == "sed" and any(self.text(w).startswith("-i") for w in args):
            files = [w for w in operands(args, self.text, {"-e", "-f"}) if self.text(w)]
            if not any(self.text(w) in ("-e", "-f") for w in args):
                files = files[1:]  # the first is the sed script: a $( ) there names no file
            hit = any(w.subs for w in files)
        elif base == "dd":
            hit = any(w.subs and w.source().startswith("of=") for w in args)
        elif base == "find" and any(self.text(w) == "-delete" for w in args):
            hit = any(w.subs for w in args)
        else:
            return
        if hit:
            self.flag("a command substitution names what is written or deleted")

    def writes(self, cmd, base, args, piped_lines):
        """A heredoc, or text of several lines, written into a code file."""
        targets = [self.text(w) for op, w in cmd.redirects if op in WRITE_OPS]
        if base == "tee":
            targets += [t for t in (self.text(w) for w in args) if not t.startswith("-")]
        # >&2, >&- and /dev/null write no file
        targets = [t for t in targets if not re.fullmatch(r"\d+|-|/dev/.*", t)]
        if not targets:
            return
        script = any(body.startswith("#!") for body in cmd.heredocs)
        lines = self.several_lines(cmd, base, args) or (base == "tee" and piped_lines)
        code = any(os.path.splitext(t)[1].lower() in CODE_EXT or os.path.basename(t) in CODE_NAMES
                   for t in targets)
        if script or (lines and code):
            self.flag("code written into a file from the command line")


def message(reasons):
    trash = os.path.join(os.path.dirname(HERE), "agent-pairing", "scripts", "trash.sh")
    return (
        "Refused by the owner's standing rule (ccxp-skills unreadable-command hook): nobody can "
        "judge this command at a glance (" + "; ".join(reasons[:3]) + "). Write it again so that it "
        "can be read: put code into a file with the Write or Edit tool and start it with one short "
        "command; one purpose per command; literal absolute paths. If it deletes anything, never send "
        "that delete again in another form: use bash '" + trash + "' <paths>, or stop and report. "
        "If a guard refuses what the command does, stop and report it; never disguise it."
    )


def main():
    try:
        data = json.loads(sys.stdin.read())
        if os.environ.get("CCXP_UNREADABLE_DENY") == "0":
            return 0
        if data.get("tool_name") != "Bash":
            return 0
        command = (data.get("tool_input") or {}).get("command")
        if not isinstance(command, str) or not command.strip():
            return 0
        judge = Judge()
        judge.judge(command)
        if not judge.reasons:
            return 0
        sys.stdout.write(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PermissionRequest",
            "decision": {"behavior": "deny", "message": message(judge.reasons)},
        }}) + "\n")
        return 0
    except Exception as e:  # its own fault: no answer
        sys.stderr.write("unreadable-command: could not judge the command (%s); no answer\n"
                         % type(e).__name__)
        return 0


if __name__ == "__main__":
    sys.exit(main())
