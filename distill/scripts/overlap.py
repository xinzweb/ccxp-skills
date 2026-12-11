"""overlap.py PERSONA MIN STOPWORDS < decisions.json -- the overlap step of persona-review.sh.

One process instead of a fork per (decision, word, persona line): for each active decision
(JSON array on stdin) print, per persona line, `ref<TAB>line<TAB>section<TAB>cites ref` when the
line names the ref, else `ref<TAB>line<TAB>section<TAB>shared words` when it shares >= MIN
meaningful words (>= 5 chars, ASCII alnum, lowercase, no stopword, unique, decision order).
Output is byte-identical to the former bash/grep loop. stdlib only; run with `python3 -I`.
"""
import json
import re
import sys

LOWER = {c: c + 32 for c in range(65, 91)}  # ASCII-only, like `tr '[:upper:]' '[:lower:]'`


def words(text, stop):
    seen, out = set(), []
    for w in re.findall(r"[a-z0-9]+", text.translate(LOWER)):
        if len(w) >= 5 and w not in stop and w not in seen:
            seen.add(w)
            out.append(w)
    return out


def persona_lines(path):
    with open(path, encoding="utf-8", errors="surrogateescape", newline="") as f:
        lines = f.read().split("\n")
    lines.pop()  # a final unterminated line was never reached by the old `while read` loop
    return lines


def main(argv):
    persona, minimum, stop = argv[1], int(argv[2]), set(argv[3].split())
    lines = persona_lines(persona)
    sections, cur = [], ""
    for line in lines:
        if line.startswith("## "):
            cur = line[3:].split("\t")[0]  # the old awk -F'\t' printed only the first field
        sections.append(cur)
    line_words = [set(words(line, stop)) for line in lines]
    out = sys.stdout
    raw = sys.stdin.read()
    for d in (json.loads(raw) if raw.strip() else []):
        ref, text = str(d.get("ref") or ""), str(d.get("text") or "")
        mine = words(text, stop)
        cite = re.compile(r"\b" + re.escape(ref) + r"\b")
        for i, line in enumerate(lines):
            if cite.search(line):
                out.write("%s\t%d\t%s\tcites %s\n" % (ref, i + 1, sections[i], ref))
                continue
            hits = [w for w in mine if w in line_words[i]]
            if len(hits) >= minimum:
                out.write("%s\t%d\t%s\t%s\n" % (ref, i + 1, sections[i], " ".join(hits)))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="\n")
    main(sys.argv)
