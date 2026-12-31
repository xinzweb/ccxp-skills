"""Tick the test-plan items the check results prove, and no other.

Usage: match_testplan.py <body> <results.ndjson> <updated body>   (prints how many it ticked)

An item is ticked only when every word of it is about something one check measured, every route,
width and score it names was measured, and that check has no failure. An item with one word more,
or with more text on the next lines, is left for a person: a box left empty costs a minute, a box
ticked for nothing hides a fault.
"""
import json
import re
import sys

BOX = re.compile(r"^(\s*(?:[-*+]) )\[ \](\s.*)$", re.S)
LIST_ITEM = re.compile(r"\s*([-*+]|\d+[.)])\s")
NEW_BLOCK = re.compile(r"\s*(([-*+]|\d+[.)])\s|#|```|~~~|<!--|\||>|---)")
FENCE = re.compile(r"\s*(`{3,}|~{3,})(.*)$")
HEADING = re.compile(r"\s{0,3}(#{1,6})\s+(.*)")
AFTER = re.compile(r"(?i)\bpost[- ]?(merg|deploy|releas)|\b(after|once|following)\b.{0,20}\b(merg|deploy|releas)")
BEFORE = re.compile(r"(?i)\bpre[- ]?(merge|deploy)")

# A bad thing is claimed only as something denied: "no errors", "0 violations".
BAD = {"404", "404s", "500", "500s", "4xx", "5xx", "error", "errors", "overflow", "overflows", "overflowing",
       "scroll", "scrolling", "scrollbar", "scrollbars", "violation", "violations", "issue", "issues"}
CODES = {"404", "404s", "500", "500s", "4xx", "5xx", "http"}
SCROLL = {"scroll", "scrolling", "scrollbar", "scrollbars"}
NEGATIONS = {"no", "without", "zero"}
DENIERS = NEGATIONS | {"0", "nothing"}
COMPARE = {"least", "above", "over", "better", "higher", "more", "stay", "stays", "remain", "remains"}
EVERY = {"all", "every", "each", "any"}
PLACES = {"route", "routes", "page", "pages", "url", "urls"}
SCORE_WORDS = {"category", "categories", "score", "scores", "threshold", "thresholds", "lighthouse", "four", "4"}

COMMON = set("""the a an is are on of and or at to in with for site there""".split())
WHERE = set("""all every each any route routes page pages url urls home homepage preview locally""".split())

VOCABULARY = {
    "build": set("""npm run build builds building built passes pass succeeds succeed successful successfully green
        exit exits 0 code compiles compile completes complete has clean cleanly no without zero error errors
        production locally""".split()),
    "routes": WHERE | set("""return returns returning respond responds answer answers http status 200 ok load loads
        no without zero 404 404s 500 500s 4xx 5xx error errors code""".split()),
    "lighthouse": WHERE | set("""lighthouse score scores scoring performance perf accessibility a11y best practices seo
        category categories four least above over or better higher more meet meets threshold thresholds pass passes
        ok sample sampled stay stays remain remains""".split()),
    "a11y": WHERE | set("""axe accessibility a11y wcag wcag2a wcag2aa 2 a aa audit check checks scan reports report
        no without zero 0 nothing violation violations issue issues error errors pass passes clean green has have
        run runs found finds""".split()),
    "responsive": WHERE | set("""no without zero horizontal overflow overflows overflowing scroll scrolling scrollbar
        scrollbars width widths viewport viewports mobile tablet desktop responsive layout or down has have
        breakpoint breakpoints screen screens px""".split()),
}
CATEGORY = {"performance": "performance", "perf": "performance", "accessibility": "accessibility",
            "a11y": "accessibility", "best": "best-practices", "seo": "seo"}


def path_key(path):
    return path.rstrip("/") or "/"


def parse(text):
    """Words, numbers and paths of an item; None when a part of it is none of these."""
    text = re.sub(r"<!--.*?-->", " ", text).replace("`/`", " home ").replace("`", " ").replace("*", " ")
    text = re.sub(r"≥|>=|\+(?=\s|$|[,;.)])", " least ", text)
    paths = []

    def take(match):
        paths.append(path_key(match.group(2)))
        return match.group(1) + " "

    text = re.sub(r"(^|[\s(\[])(/(?!100\b)[A-Za-z0-9._~%-][A-Za-z0-9._~%/-]*?)(?=[.,;:)\]]?(\s|$))", take, text)
    text = text.lower().replace("axe-core", "axe").replace("/100", " ")
    text = re.sub(r"(\d)px\b", r"\1 px ", text)
    text = re.sub(r"[,;:.()\[\]!]+(?=\s|$)|(?<=\s)[(\[]+|[,;&|—–]|/|-", " ", " " + text + " ")
    words = text.split()
    if any(not re.fullmatch(r"[a-z0-9]+", word) for word in words):
        return None
    if words[:1] and words[0] in {"verify", "confirm", "check", "ensure"}:
        words = words[2:] if words[1:2] == ["that"] else words[1:]
    return words, paths


def family_of(words):
    have = set(words)
    if have & {"build", "builds", "compiles", "compile"}:
        return "build"
    if have & {"lighthouse", "score", "scores", "performance", "perf", "seo", "practices"}:
        # without the word Lighthouse or a number, "performance is ok" speaks of anything
        return "lighthouse" if "lighthouse" in have or any(w.isdigit() for w in words) else None
    if have & {"axe", "a11y", "accessibility", "wcag"}:
        return "a11y"
    if have & ({"overflow", "overflows", "overflowing"} | SCROLL):
        # only overflow is measured: "responsive at 375px" alone claims more
        return "responsive" if have & NEGATIONS else None
    if have & {"200", "load", "loads", "404", "404s", "500", "500s", "4xx", "5xx"}:
        return "routes"
    return None


class Results:
    def __init__(self, records):
        self.records = records
        discovery = [r for r in records if r.get("check") == "discovery"]
        self.routes = {path_key(p) for r in discovery for p in r.get("routes", [])}
        # a crawl of one hop does not know all the routes of a site
        self.complete = bool(discovery) and discovery[-1].get("source") != "crawl"

    def passed(self, family):
        """The passing records of a family; empty when it has none or has anything else but skips."""
        mine = [r for r in self.records if r.get("check") == family and r.get("status") != "skip"]
        return mine if all(r.get("status") == "pass" for r in mine) else []


def wording_allows(family, words):
    """What the words say beyond their vocabulary: denials, comparisons, what was and was not measured."""
    if COMPARE & set(words) and not any(w.isdigit() for w in words):
        return False  # "better" than what?
    for i, word in enumerate(words):
        following = words[i + 1:i + 2]
        if word in NEGATIONS and not BAD & set(words[i + 1:i + 5]):
            return False
        if word in BAD and not DENIERS & set(words[:i]):
            return False
        if word in CODES and following and following[0] in {"page", "route", "url"}:
            return False  # "on the 404 page": a page nobody requested
        if family == "routes" and word in {"error", "errors"} and (i == 0 or words[i - 1] not in CODES):
            return False  # HTTP status says nothing of console errors
        if word == "down" and not (following == ["to"] and words[i + 2:i + 3] and words[i + 2].isdigit()):
            return False  # "and down": nothing narrower was measured
        if word in SCROLL and "horizontal" not in words:
            return False
    return True


def speaks_of_every_page(family, words, paths):
    have = set(words)
    if family == "lighthouse" and have & {"sample", "sampled"}:
        return False
    if have & {"routes", "pages", "urls"}:
        return True
    every = any(w in EVERY and not SCORE_WORDS & set(words[i + 1:i + 2]) for i, w in enumerate(words))
    if every and have & PLACES:
        return True
    return family == "routes" and not paths and bool(have & NEGATIONS)


def scores_allow(words, records):
    """Every number in a Lighthouse item is a floor for the categories named since the number before."""
    # "all 4 categories" counts them: that 4 is no floor
    words = [w for i, w in enumerate(words)
             if not (w == "4" and words[i + 1:i + 2] and words[i + 1] in {"categories", "scores", "lighthouse"})]
    floors, named, numbers = [], [], [int(w) for w in words if w.isdigit()]
    if any(n > 100 for n in numbers):
        return False
    for word in words:
        if word in CATEGORY:
            named.append(CATEGORY[word])
        elif word.isdigit():
            floors.append((named, int(word)))
            named = []
    every = set(CATEGORY.values())
    if len(set(numbers)) == 1:
        mentioned = {CATEGORY[w] for w in words if w in CATEGORY}
        floors = [(sorted(mentioned or every), numbers[0])]
    elif numbers and (named or not all(cats for cats, _ in floors)):
        return False  # several numbers, and no telling which category each is for
    for categories, floor in floors:
        for record in records:
            scores = record.get("scores", {})
            if any(scores.get(c, -1) < floor for c in categories):
                return False
    return True


def widths_allow(words, records):
    checked = {r.get("width") for r in records}
    named = [int(w) for w in words if w.isdigit()]
    if any(n not in checked for n in named):
        return False
    ranges = {"mobile": (0, 480), "tablet": (600, 1024), "desktop": (1024, 10 ** 6)}
    return all(any(w is not None and low <= w <= high for w in checked)
               for name, (low, high) in ranges.items() if name in words)


def proven(item, results):
    parsed = parse(item)
    if parsed is None:
        return False
    words, paths = parsed
    family = family_of(words)
    if family is None:
        return False
    numbers_fine = family in ("lighthouse", "responsive")
    for word in words:
        if word in COMMON or word in VOCABULARY[family] or (numbers_fine and word.isdigit()):
            continue
        return False
    records = results.passed(family)
    if not records or not wording_allows(family, words):
        return False
    if family == "build":
        return not paths
    covered = {path_key(r["route"]) for r in records if "route" in r}
    if {"home", "homepage"} & set(words):
        paths = paths + ["/"]
    if any(p not in covered for p in paths):
        return False
    if speaks_of_every_page(family, words, paths) and not (results.complete and results.routes <= covered):
        return False
    if family == "lighthouse":
        return scores_allow(words, records)
    if family == "responsive":
        return widths_allow(words, records)
    return True


def indent(line):
    return len(line.expandtabs(4)) - len(line.expandtabs(4).lstrip())


def stands_alone(lines, i):
    """The box at line i is the whole item: no more text below it, and no list item above holds it."""
    depth = indent(lines[i])
    for above in reversed(lines[:i]):
        if above.strip() and indent(above) < depth:
            if LIST_ITEM.match(above):
                return False
            break
    after = lines[i + 1:]
    if after and after[0].strip() and indent(after[0]) <= depth:
        return bool(NEW_BLOCK.match(after[0]))  # else a wrapped line of this item
    following = next((line for line in after if line.strip()), "")
    return not following or indent(following) <= depth


def items(lines):
    """The indexes of the boxes that are items to do before the merge: not in code, not in a comment."""
    fence, in_comment, after_level = None, False, None
    for i, line in enumerate(lines):
        mark = FENCE.match(line)
        if fence:
            if mark and mark.group(1).startswith(fence) and not mark.group(2).strip():
                fence = None
            continue
        if in_comment:
            in_comment = "-->" not in line
            continue
        if mark:
            fence = mark.group(1)
            continue
        if "<!--" in line and "-->" not in line.rsplit("<!--", 1)[1]:
            in_comment = True
        heading = HEADING.match(line)
        level, title = (len(heading.group(1)), heading.group(2)) if heading else (7, line)
        title = re.sub(r"[*_`:#]", "", title).strip()
        # a short line such as "**Post-merge**" or "After deploy:" heads a part too
        label = not heading and not LIST_ITEM.match(line) and len(title) <= 60
        if AFTER.search(title) and (heading or (label and (AFTER.match(title) or BEFORE.match(title)))):
            after_level = level if after_level is None else min(level, after_level)
        elif after_level is not None and ((heading and level <= after_level) or (BEFORE.match(title) and (heading or label))):
            after_level = None
        if after_level is None and BOX.match(line):
            yield i


def load(path):
    """The records, or None when one line cannot be read: then nothing is proven."""
    records = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if line.strip():
                try:
                    record = json.loads(line)
                except ValueError:
                    return None
                if not isinstance(record, dict):
                    return None
                records.append(record)
    return records


def main(body_path, results_path, out_path):
    with open(body_path, encoding="utf-8", newline="") as handle:
        lines = handle.read().split("\n")
    records = load(results_path)
    if records is None:
        print("match-testplan: a result cannot be read, so nothing is ticked", file=sys.stderr)
    results = Results(records or [])
    plain = [line.rstrip("\r") for line in lines]
    ticked = 0
    for i in items(plain):
        if records is not None and stands_alone(plain, i) and proven(BOX.match(plain[i]).group(2).strip(), results):
            lines[i] = lines[i].replace("[ ]", "[x]", 1)
            ticked += 1
    with open(out_path, "w", encoding="utf-8", newline="") as handle:
        handle.write("\n".join(lines))
    print(ticked)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("usage: match_testplan.py <body> <results> <out>")
    try:
        main(*sys.argv[1:])
    except OSError as error:
        sys.exit(f"match-testplan: cannot read body or results: {error}")
