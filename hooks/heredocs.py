"""Which lines of a command are heredoc bodies, for secret-guard.py and env-guard.py.

A body is data, so those guards skip it. A `<<word` only opens one when the shell
reads it as an operator: not in `<<<` (a here-string), not inside quotes, not in a
comment and not in arithmetic (`$((1<<n))`). Taking any of those for a heredoc
would hide every later line from the guards.
"""
import re

OPENING = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
# `((` is arithmetic after a blank or an operator, and written onto one of these words
BEFORE_ARITHMETIC = re.compile(r"(?:^|[\s;&|])(?:for|if|elif|while|until)?$")


def scan_line(line, stack):
    """Read one line that is not part of a body.

    stack holds what is still open from earlier lines: "'", "$'", '"', "(" or "`"
    (a command line inside another one), "((" (arithmetic). It is updated.
    Returns (the line with quoted text and comments blanked, the delimiters of the
    heredocs the line opens).
    """
    flat, words, i, n = [], [], 0, len(line)

    def blank(count):
        flat.append(" " * count)

    while i < n:
        top = stack[-1] if stack else ""
        c = line[i]
        if top == "'":
            if c == "'":
                stack.pop()
            blank(1)
            i += 1
            continue
        if c == "\\":
            blank(len(line[i:i + 2]))
            i += 2
            continue
        if top == "$'":
            if c == "'":
                stack.pop()
            blank(1)
            i += 1
            continue
        if top == "((":
            if line.startswith("))", i):
                stack.pop()
                flat.append("))")
                i += 2
                continue
            if c == "(":
                stack.append("[")
            elif c == ")":
                stack[-1] = "("  # not arithmetic after all: ((cd a && ls) | wc -l)
            flat.append(c)
            i += 1
            continue
        if top == "[":  # a plain parenthesis inside arithmetic
            if c == "(":
                stack.append("[")
            elif c == ")":
                stack.pop()
            flat.append(c)
            i += 1
            continue
        # quoted text and command lines both read $( ) and backticks
        if line.startswith("$((", i):
            stack.append("((")
            flat.append("$((")
            i += 3
            continue
        if line.startswith("$(", i):
            stack.append("(")
            flat.append("$(")
            i += 2
            continue
        if line.startswith("$[", i) and "]" in line[i:]:  # old arithmetic
            end = line.index("]", i) + 1
            flat.append(line[i:end])
            i = end
            continue
        if c == "`":
            if top == "`":
                stack.pop()
            else:
                stack.append("`")
            flat.append(c)
            i += 1
            continue
        if top == '"':
            if c == '"':
                stack.pop()
            blank(1)
            i += 1
            continue
        if line.startswith("$'", i):
            stack.append("$'")
            blank(2)
            i += 2
            continue
        if c in "'\"":
            stack.append(c)
            blank(1)
            i += 1
            continue
        if c == "#" and (i == 0 or line[i - 1] in " \t;&|("):
            break
        if line.startswith("((", i) and BEFORE_ARITHMETIC.search(line[:i]):
            stack.append("((")
            flat.append("((")
            i += 2
            continue
        if c == "(":
            stack.append("(")
        elif c == ")" and top == "(":
            stack.pop()
        elif line.startswith("<<<", i):
            flat.append("<<<")
            i += 3
            continue
        elif line.startswith("<<", i):
            m = OPENING.match(line, i)
            if m:
                words.append(m.group(2))
                flat.append(m.group(0))
                i = m.end()
                continue
            flat.append("<<")
            i += 2
            continue
        flat.append(c)
        i += 1
    return "".join(flat), words


def read(command):
    """Return (the lines outside heredoc bodies, the same lines blanked, the bodies)."""
    code, flat, bodies = [], [], []
    stack, waiting, body = [], [], []
    for line in command.split("\n"):
        if waiting:
            if line.strip() == waiting[0]:
                waiting.pop(0)
                bodies.append("\n".join(body))
                body = []
            else:
                body.append(line)
            continue
        code.append(line)
        blanked, words = scan_line(line, stack)
        flat.append(blanked)
        waiting.extend(words)
    if waiting and body:
        bodies.append("\n".join(body))
    return "\n".join(code), "\n".join(flat), bodies
