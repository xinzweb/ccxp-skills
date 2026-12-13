#!/usr/bin/env python3
"""Rewrite legacy `blocks:` lines into `depends_on` entries (T20261125-366351), and move
`needs:` entries into `depends_on` (d101: one field for task ids and external conditions;
`status: Blocked by person:/ext:` forms land there too, T20261211-215356), and the legacy plain
`blocked-by:` frontmatter key moves there as well (T20261213-342026: task ids and person:/ext:
forms, de-duplicated, key removed; any other text stays and is reported). Do not run this
on live task files until the gate step (T20261211-351336) reads external depends_on entries,
or a migrated task stops being gated.

For each task A with `blocks: [X, ...]`: add A's id to X's `depends_on` (key
created when absent, de-duplicated, trailing comments and notes kept), then
remove the `blocks:` key from A. An id with no task file on the board cannot be
placed (also: the target has no frontmatter, or a multi-line flow
`depends_on: [` list this script will not reformat): it is reported and stays in
A's `blocks:` (nothing is dropped silently). A trailing comment on a `blocks:`
line is printed in the report, not carried over. Idempotent. `--dry-run` reports and writes nothing.

Unresolvable `blocks:` entries (T20261213-315919). Default: reported and kept, never dropped. The
warning names the task, the line and the missing id (`unresolved`); a free-text line with no task
id is kept whole. `--prune-missing` removes them instead: ids with no task file and id-less
free-text lines, each printed verbatim as `pruned` (a line with both resolvable and missing ids
keeps the resolvable ones). Nothing is ever removed without a printed line.

Usage: todo_deps_migrate.py [--dry-run] [--prune-missing] DIR [DIR ...]
Exit: 0 ok, 2 usage.
"""
import os
import re
import sys

ID = re.compile(r"T\d{8}-\d{6}")


def read_lines(path):
    with open(path, encoding="utf-8", newline="") as f:
        return f.read().split("\n")


def fm_bounds(lines):
    """(start, end) line indexes of the frontmatter body, or None."""
    if not lines or lines[0].rstrip("\r") != "---":
        return None
    for i in range(1, len(lines)):
        if lines[i].rstrip("\r") == "---":
            return (1, i)
    return None


def eol(lines):
    return "\r" if lines and lines[0].endswith("\r") else ""


def find_key(lines, key):
    """(first, last_exclusive) of `key:` and its block-list continuation, or None."""
    b = fm_bounds(lines)
    if not b:
        return None
    for i in range(b[0], b[1]):
        if lines[i].startswith(key + ":"):
            j = i + 1
            head = re.sub(r"#.*$", "", lines[i])
            if "[" in head and "]" not in head:  # multi-line flow list: up to the closing ]
                while j < b[1] and "]" not in lines[j - 1]:
                    j += 1
                return (i, j)
            while j < b[1] and re.match(r"^\s*(-|#|$)", lines[j].rstrip("\r")):
                j += 1
            # trailing blank/comment lines belong to what follows, not the list
            while j > i + 1 and not lines[j - 1].lstrip().startswith("-"):
                j -= 1
            return (i, j)
    return None


def ids_of(lines, span):
    text = "\n".join(re.sub(r"#.*$", "", l) for l in lines[span[0]:span[1]])
    return list(dict.fromkeys(ID.findall(text)))


def members(lines, span, key):
    out = []
    for l in lines[span[0]:span[1]]:
        l = re.sub(r"(^|\s)#.*$", "", l.rstrip("\r"))  # a comment starts at whitespace+#, `ext:org/repo#12` keeps its #
        l = re.sub(r"^\s*" + re.escape(key) + r":", "", l)
        for part in re.split(r"[,\[\]\n]", l):
            part = re.sub(r"^\s*-\s*", "", part).strip().strip("\"'").strip()
            if not part:
                continue
            if key == "depends_on" and ID.search(part):
                out.extend(ID.findall(part))  # `T1 T2` scalar forms: ids only
            else:
                out.append(part)
    return list(dict.fromkeys(out))


def add_dep(lines, dep, key="depends_on"):
    """Add `dep` to the `key` list in place. Returns 'added', 'already' or 'cannot'."""
    b = fm_bounds(lines)
    if b is None:
        return "cannot"
    span = find_key(lines, key)
    if span is None:
        lines.insert(b[1], "%s: [%s]%s" % (key, dep, eol(lines)))
        return "added"
    if dep in members(lines, span, key):
        return "already"
    first = lines[span[0]]
    nl = eol(lines)
    body = first.rstrip("\r")
    if span[1] - span[0] > 1 and "[" in body:
        return "cannot"  # multi-line flow list: not reformatted
    if span[1] - span[0] == 1:
        m = re.match(r"^(" + re.escape(key) + r":\s*)\[(.*?)\](\s*(#.*)?)$", body)
        if m:
            inner = m.group(2).strip()
            inner = inner.rstrip().rstrip(",").rstrip()
            inner = (inner + ", " + dep) if inner else dep
            lines[span[0]] = "%s[%s]%s%s" % (m.group(1), inner, m.group(3), nl)
            return "added"
        m = re.match(r"^" + re.escape(key) + r":\s*(#.*)?$", body)
        if m:  # bare key: becomes a flow list, keeping the comment
            c = (" " + m.group(1)) if m.group(1) else ""
            lines[span[0]] = "%s: [%s]%s%s" % (key, dep, c, nl)
            return "added"
        m = re.match(r"^" + re.escape(key) + r":\s*([^\[#]*?)\s*(#.*)?$", body)
        old = ID.findall(m.group(1)) if m else []
        if key == "depends_on" and m and re.sub(r"[\s,]|" + ID.pattern, "", m.group(1)) == "":
            c = (" " + m.group(2)) if m.group(2) else ""  # scalar ids: keep them, add dep
            lines[span[0]] = "depends_on: [%s]%s%s" % (", ".join(old + [dep]), c, nl)
            return "added"
        return "cannot"  # free text: never overwritten
    last = lines[span[1] - 1]
    indent = re.match(r"^(\s*)-", last).group(1)
    lines.insert(span[1], "%s- %s%s" % (indent, dep, "\r" if last.endswith("\r") else ""))
    return "added"


TOKEN = re.compile(r"(%s|person:[\w.-]+|ext:[\w./#:-]+(?: [\w./#:-]+)*?(?=\s+(?:and|&)\s+T\d|\s+[—–]|\s*,|\s*$))" % ID.pattern)


def parse_blocked_by(status):
    """(ids, needs, note) from a `status:` value starting `Blocked by`, or None."""
    m = re.match(r"^\s*[Bb]locked by\b\s*(.*)$", status.rstrip("\r"))
    if not m:
        return None
    rest = re.sub(r"\s+#.*$", "", m.group(1))
    ids, needs = [], []
    for t in TOKEN.findall(rest):
        t = t.strip()
        if ID.fullmatch(t):
            ids.append(t)
        else:
            needs.append(t)
    note = TOKEN.sub(" ", rest)
    note = re.sub(r"(?i)\b(and)\b|&", " ", note)
    note = re.sub(r"^[\s,;—–-]+|[\s,;—–-]+$", "", re.sub(r"\s*,\s*", " ", note)).strip()
    note = re.sub(r"\s{2,}", " ", note)
    return list(dict.fromkeys(ids)), list(dict.fromkeys(needs)), note


def reaches(graph, start, goal):
    seen, stack = set(), [start]
    while stack:
        n = stack.pop()
        if n == goal:
            return True
        if n in seen:
            continue
        seen.add(n)
        stack.extend(graph.get(n, ()))
    return False


def main(argv):
    dry = False
    prune = False
    dirs = []
    for a in argv:
        if a == "--dry-run":
            dry = True
        elif a == "--prune-missing":
            prune = True
        elif a.startswith("-"):
            sys.stderr.write(__doc__)
            return 2
        else:
            dirs.append(a)
    if not dirs:
        sys.stderr.write(__doc__)
        return 2
    files = {}
    for d in dirs:
        if not os.path.isdir(d):
            continue
        for n in sorted(os.listdir(d)):
            if re.match(r"^T\d{8}-\d{6}-.+\.md$", n):
                if n[:16] in files:
                    print("  duplicate id %s (%s): skipped, only the first file is migrated" % (n[:16], os.path.join(d, n)))
                    continue
                files[n[:16]] = os.path.join(d, n)
    docs = {}  # id -> lines (loaded lazily, edited in memory)
    dirty = set()

    def load(i):
        if i not in docs:
            docs[i] = read_lines(files[i])
        return docs[i]

    stats = dict(files=0, relations=0, added=0, already=0, unknown=0, self=0, cannot=0)
    unres = dict(kept=0, pruned=0)
    print("%s: blocks -> depends_on" % ("DRY RUN" if dry else "MIGRATE"))
    for a in sorted(files):
        lines = load(a)
        span = find_key(lines, "blocks")
        if span is None:
            continue
        stats["files"] += 1
        keep = []
        shown = " | ".join(l.rstrip("\r").strip() for l in lines[span[0]:span[1]])  # the whole entry, multi-line lists included
        if not ids_of(lines, span):
            if not prune:
                unres["kept"] += 1
                print("  %s: blocks line names no task id, kept (free text is never dropped; --prune-missing removes it): %s" % (a, shown))
                continue
            unres["pruned"] += 1
            print("  %s: blocks line names no task id, pruned: %s" % (a, shown))
        for x in ids_of(lines, span):
            stats["relations"] += 1
            if x == a:
                stats["self"] += 1
                print("  %s blocks itself: dropped" % a)
            elif x not in files:
                stats["unknown"] += 1
                if prune:
                    unres["pruned"] += 1
                    print("  %s blocks %s: unknown id, pruned (line: %s)" % (a, x, shown))
                    continue
                unres["kept"] += 1
                keep.append(x)
                print("  %s blocks %s: unknown id, cannot convert (kept in blocks:; --prune-missing removes it) (line: %s)" % (a, x, shown))
            else:
                r = add_dep(load(x), a)
                if r == "cannot":
                    stats["cannot"] += 1
                    keep.append(x)
                    print("  %s blocks %s: cannot edit %s (no frontmatter or multi-line flow depends_on); kept in blocks:" % (a, x, x))
                    continue
                stats[r] += 1
                dirty.add(x)
                print("  %s blocks %s: %s in %s depends_on" % (a, x, "added" if r == "added" else "already present", x))
        lines = docs[a]
        span = find_key(lines, "blocks")
        for ln in lines[span[0]:span[1]]:
            note = re.search(r"#(.*)$", ln)
            if note:
                print("  %s: note on blocks line not carried over:%s" % (a, note.group(1).rstrip("\r")))
        if keep:
            lines[span[0]:span[1]] = ["blocks: [%s]%s" % (", ".join(keep), eol(lines))]
        else:
            del lines[span[0]:span[1]]
        dirty.add(a)
    print("SUMMARY files-with-blocks=%d relations=%d added=%d already=%d unknown=%d self=%d cannot=%d%s" % (
        stats["files"], stats["relations"], stats["added"], stats["already"],
        stats["unknown"], stats["self"], stats["cannot"], " (nothing written)" if dry else ""))
    print("SUMMARY-BLOCKS-UNRESOLVED kept=%d pruned=%d%s" % (unres["kept"], unres["pruned"], " (nothing written)" if dry else ""))
    # --- second pass: `status: Blocked by ...` -> depends_on / needs ---------
    bstats = dict(files=0, converted=0, unknown=0, free=0, cycle=0, cannot=0)
    print("%s: blocked-by -> depends_on / needs" % ("DRY RUN" if dry else "MIGRATE"))
    for a in sorted(files):
        lines = load(a)
        b = fm_bounds(lines)
        if b is None:
            continue
        si = next((i for i in range(b[0], b[1]) if lines[i].startswith("status:")), None)
        if si is None:
            continue
        parsed = parse_blocked_by(lines[si][len("status:"):])
        if parsed is None:
            continue
        ids, needs, note = parsed
        bstats["files"] += 1
        if not ids and not needs:
            bstats["free"] += 1
            print("  %s: Blocked by text names no task id or person:/ext: form, left as is: %s" % (a, lines[si].rstrip("\r")))
            continue
        bad = [x for x in ids if x not in files]
        if bad:
            bstats["unknown"] += 1
            print("  %s: Blocked by %s: unknown id (no task file on the board), left as is" % (a, bad[0]))
            continue
        graph = {}
        for k in files:
            sp = find_key(load(k), "depends_on")
            graph[k] = ids_of(docs[k], sp) if sp else []
        loop = [x for x in ids if x == a or reaches(graph, x, a)]
        if loop:
            bstats["cycle"] += 1
            print("  %s: Blocked by %s would close a dependency cycle, left as is" % (a, loop[0]))
            continue
        work = list(lines)
        ok = True
        for x in ids:
            if add_dep(work, x) == "cannot":
                ok = False
        for n in needs:
            if add_dep(work, n) == "cannot":
                ok = False
        if not ok:
            bstats["cannot"] += 1
            print("  %s: Blocked by -> cannot edit depends_on/needs (no frontmatter, multi-line flow list or free text); left as is" % a)
            continue
        bi = next(i for i in range(len(work)) if work[i].startswith("status:") and i >= 1)
        real = "Design" if any(re.match(r"^##\s+Design\b", l) for l in work[fm_bounds(work)[1] + 1:]) else "Open"
        work[bi] = "status: %s%s%s" % (real, (" \u2014 " + note) if note else "", eol(work))
        docs[a] = work
        dirty.add(a)
        bstats["converted"] += 1
        parts = []
        if ids or needs:
            parts.append("depends_on [%s]" % ", ".join(ids + needs))
        print("  %s: Blocked by -> status %s, %s" % (a, real, ", ".join(parts)))
    print("SUMMARY-BLOCKED-BY files=%d converted=%d unknown=%d free-text=%d cycle=%d cannot=%d%s" % (
        bstats["files"], bstats["converted"], bstats["unknown"], bstats["free"],
        bstats["cycle"], bstats["cannot"], " (nothing written)" if dry else ""))
    # --- third pass: `needs:` -> depends_on (d101, T20261211-168622) --------
    nstats = dict(files=0, moved=0, cannot=0)
    print("%s: needs -> depends_on" % ("DRY RUN" if dry else "MIGRATE"))
    for a in sorted(files):
        lines = load(a)
        span = find_key(lines, "needs")
        if span is None:
            continue
        items = members(lines, span, "needs")
        if not items:
            del lines[span[0]:span[1]]  # bare/empty needs: nothing to carry
            dirty.add(a)
            continue
        nstats["files"] += 1
        work = list(lines)
        if any(add_dep(work, n) == "cannot" for n in items):
            nstats["cannot"] += 1
            print("  %s: needs -> cannot edit depends_on (no frontmatter, multi-line flow list or free text); left as is" % a)
            continue
        sp = find_key(work, "needs")
        del work[sp[0]:sp[1]]
        docs[a] = work
        dirty.add(a)
        nstats["moved"] += 1
        print("  %s: needs [%s] -> depends_on" % (a, ", ".join(items)))
    print("SUMMARY-NEEDS files=%d moved=%d cannot=%d%s" % (
        nstats["files"], nstats["moved"], nstats["cannot"], " (nothing written)" if dry else ""))
    # --- fourth pass: legacy plain `blocked-by:` frontmatter key -> depends_on (T20261213-342026) ---
    kstats = dict(files=0, moved=0, kept=0)
    print("%s: blocked-by key -> depends_on" % ("DRY RUN" if dry else "MIGRATE"))
    for a in sorted(files):
        lines = load(a)
        span = find_key(lines, "blocked-by")
        if span is None:
            continue
        items = members(lines, span, "blocked-by")
        if not items:
            del lines[span[0]:span[1]]  # bare/empty key: nothing to carry
            dirty.add(a)
            continue
        kstats["files"] += 1
        odd = [x for x in items if not re.fullmatch(ID.pattern + r"|person:[\w.-]+|ext:.+", x)]
        if odd or a in items:
            kstats["kept"] += 1
            print("  %s: blocked-by key holds %s, not a task id or person:/ext: form; left as is" % (a, ("itself" if a in items else "'%s'" % odd[0])))
            continue
        work = list(lines)
        if any(add_dep(work, n) == "cannot" for n in items):
            kstats["kept"] += 1
            print("  %s: blocked-by -> cannot edit depends_on (no frontmatter, multi-line flow list or free text); left as is" % a)
            continue
        sp = find_key(work, "blocked-by")
        for ln in work[sp[0]:sp[1]]:
            note = re.search(r"(?:^|\s)#(.*)$", ln)
            if note:
                print("  %s: note on blocked-by line not carried over:%s" % (a, note.group(1).rstrip("\r")))
        del work[sp[0]:sp[1]]
        docs[a] = work
        dirty.add(a)
        kstats["moved"] += 1
        print("  %s: blocked-by [%s] -> depends_on" % (a, ", ".join(items)))
    print("SUMMARY-BLOCKED-BY-KEY files=%d moved=%d kept=%d%s" % (
        kstats["files"], kstats["moved"], kstats["kept"], " (nothing written)" if dry else ""))
    if not dry:
        for i in sorted(dirty):
            with open(files[i], "w", encoding="utf-8", newline="") as f:
                f.write("\n".join(docs[i]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
