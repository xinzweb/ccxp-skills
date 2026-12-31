#!/usr/bin/env python3
"""queue-merge.py <base> <ours> <theirs>: 3-way merge of dev/TODO/queue.md that keeps order.

"ours" is the branch being rebased onto, "theirs" the PR's commit (git's stage 2 and 3).
Lines are matched by task id, other lines by their text. A line either side removed stays
removed. The order comes from the side that changed it; the other side's new lines go after
the line they followed there, one added at the end goes to the end. Exit 0 with the result on
stdout; exit 3 with the reason when both cannot be kept (T20261230-380895).
"""
import re
import sys

ITEM = re.compile(r"^- \[([^\]]+)\]")


def parse(path):
    keys, lines, seen = [], {}, {}
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as fh:
        text = fh.read()
    rows = text.split("\n")[:-1] if text.endswith("\n") else text.split("\n")
    names = []
    for line in rows:
        match = ITEM.match(line)
        names.append(("id", match.group(1)) if match else ("line", line) if line.strip() else None)
    for at, (line, name) in enumerate(zip(rows, names)):
        if name is None:
            # a blank line belongs to the heading or prose beside it, not to a count of blanks
            prev = next((n for n in reversed(names[:at]) if n), None)
            after = next((n for n in names[at + 1:] if n), None)
            if prev and prev[0] == "id" and after and after[0] == "line":
                name = ("blank", "before", after)
            else:
                name = ("blank", "after", prev)
        seen[name] = seen.get(name, 0) + 1
        key = name + (seen[name],)
        keys.append(key)
        lines[key] = line
    return keys, lines


def cannot(reason):
    print(reason)
    sys.exit(3)


def merge(base, ours, theirs):
    (bk, bl), (ok, ol), (tk, tl) = base, ours, theirs
    keep = {k for k in set(ok) | set(tk)
            if (k in ol and k in tl) or k not in bl}
    lines = {}
    for k in keep:
        o, t, b = ol.get(k), tl.get(k), bl.get(k)
        if o is None:
            lines[k] = t
        elif t is None or o == t or t == b:
            lines[k] = o
        elif o == b:
            lines[k] = t
        else:
            cannot(f"both sides changed the line of {k[1]}")
    common = [k for k in bk if k in keep and k in ol and k in tl and k[0] != "blank"]
    wanted = set(common)
    in_ours = [k for k in ok if k in wanted]
    in_theirs = [k for k in tk if k in wanted]
    if in_ours != common and in_theirs != common and in_ours != in_theirs:
        cannot("both sides changed the order of the same tasks, in different ways")
    skeleton, other = (tk, ok) if in_theirs != common else (ok, tk)
    result = [k for k in skeleton if k in keep]
    placed = set(result)
    for at, key in enumerate(other):
        if key not in keep or key in placed:
            continue
        at_end = all(k not in bl for k in other[at + 1:])
        before = next((k for k in reversed(other[:at]) if k in placed), None)
        if at_end and before not in bl and before is not None:
            index = result.index(before) + 1  # follows what was just added at the end
        elif at_end:
            items = [i for i, k in enumerate(result) if k[0] == "id"]
            index = items[-1] + 1 if items else len(result)
        else:
            index = result.index(before) + 1 if before else 0
        result.insert(index, key)
        placed.add(key)
    return [lines[k] for k in result]


def main():
    if len(sys.argv) != 4:
        print("usage: queue-merge.py <base> <ours> <theirs>", file=sys.stderr)
        sys.exit(2)
    merged = merge(*(parse(p) for p in sys.argv[1:]))
    sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="")
    sys.stdout.write("\n".join(merged) + "\n")


if __name__ == "__main__":
    main()
