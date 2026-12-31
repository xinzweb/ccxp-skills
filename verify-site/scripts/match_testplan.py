"""Tick the test-plan items the check results prove, and no other.

Usage: match_testplan.py <body> <results.ndjson> <updated body>   (prints how many it ticked)

An item is ticked only when every word of it is about something one check measured, every route,
width and score it names was measured, and that check has no failure. An item with one word more
is left for a person: a box left empty costs a minute, a box ticked for nothing hides a fault.
"""
import json
import re
import sys

BOX = re.compile(r"^(\s*- )\[ \](\s.*)$", re.S)

# What "no ..." may deny. "No route returns 200" denies none of these and is not a claim we know.
BAD = {"404", "404s", "500", "500s", "4xx", "5xx", "error", "errors", "overflow", "overflows", "overflowing",
       "scroll", "scrolling", "scrollbar", "scrollbars", "violation", "violations", "issue", "issues"}
NEGATIONS = {"no", "without", "zero"}
DENIERS = NEGATIONS | {"0", "nothing"}
EVERY = {"all", "every", "each", "any"}
PLACES = {"route", "routes", "page", "pages", "url", "urls"}

COMMON = set("""the a an is are on of and or at to in with for site there""".split())
WHERE = set("""all every each any route routes page pages url urls home homepage preview locally""".split())

VOCABULARY = {
    "build": set("""npm run build builds building built green passes pass succeeds succeed successful successfully
        exit exits 0 code compiles compile clean cleanly no without zero error errors production""".split()),
    "routes": WHERE | set("""return returns returning respond responds answer answers http status 200 ok load loads
        no without zero 404 404s 500 500s 4xx 5xx error errors code""".split()),
    "lighthouse": WHERE | set("""lighthouse score scores scoring performance perf accessibility a11y best practices seo
        category categories least above over or better more higher meet meets threshold thresholds pass passes
        green ok sample sampled stay stays remain remains""".split()),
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
    text = text.lower().replace("`", " ").replace("*", " ")
    text = re.sub(r"≥|>=|\+(?=\s|$|[,;.)])", " least ", text)
    paths = []

    def take(match):
        paths.append(path_key(match.group(2)))
        return match.group(1) + " "

    text = re.sub(r"(^|[\s(\[])(/(?!100\b)[a-z0-9._~%/-]*?)(?=[.,;:)\]]?(\s|$))", take, text)
    text = text.replace("/100", " ")
    text = re.sub(r"(\d)px\b", r"\1 px ", text)
    text = re.sub(r"[,;:.()\[\]!]+(?=\s|$)|(?<=\s)[(\[]+|[,;&|—–]|/|-", " ", " " + text + " ")
    words = text.split()
    if any(not re.fullmatch(r"[a-z0-9]+", word) for word in words):
        return None
    return words, paths


def family_of(words):
    have = set(words)
    if have & {"build", "builds", "compiles", "compile"}:
        return "build"
    if have & {"lighthouse", "score", "scores", "performance", "perf", "seo", "practices"}:
        return "lighthouse"
    if have & {"axe", "a11y", "accessibility", "wcag"}:
        return "a11y"
    if have & {"overflow", "overflows", "overflowing", "scroll", "scrolling", "scrollbar", "scrollbars"}:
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


def denials_allow(words):
    """A bad thing (an error, a 404, overflow) only as something denied, and nothing else denied."""
    for i, word in enumerate(words):
        if word in NEGATIONS and not BAD & set(words[i + 1:i + 5]):
            return False
        if word in BAD and not DENIERS & set(words[:i]):
            return False
    return True


def scores_allow(words, records):
    """Every number in a Lighthouse item is a floor for the categories named since the number before."""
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
    if not records or not denials_allow(words):
        return False
    if family == "build":
        return not paths
    covered = {path_key(r["route"]) for r in records if "route" in r}
    if {"home", "homepage"} & set(words):
        paths = paths + ["/"]
    if any(p not in covered for p in paths):
        return False
    # "every page", and "no 404s" without a named page, speak of the whole site
    universal = any(w in EVERY and PLACES & set(words[i + 1:i + 3]) for i, w in enumerate(words))
    universal = universal or (family == "routes" and not paths and bool(NEGATIONS & set(words)))
    if universal and not (results.complete and results.routes <= covered):
        return False
    if family == "lighthouse":
        return scores_allow(words, records)
    if family == "responsive":
        return widths_allow(words, records)
    return True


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
    ticked, after_merge = 0, False
    for i, line in enumerate(lines):
        heading = re.match(r"\s{0,3}(#{1,6})\s+(.*)", line)
        if heading:
            after_merge = bool(re.match(r"(?i)post-merge", heading.group(2)))
        box = BOX.match(line)
        if box and records is not None and not after_merge and proven(box.group(2).strip(), results):
            lines[i] = box.group(1) + "[x]" + box.group(2)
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
