#!/usr/bin/env python3
"""Join and print the facts of the raised hands for `/task hands` (called by todo-hands.sh).

Read-only. It decides nothing: which hand comes first, and whether a fact settles one,
is the model's call (task/verbs/hands.md). The order below is only a reading order:
unsettled first, a date within 14 days, then how many tasks a hand frees, then age.
"""
import argparse
import datetime
import json
import os
import re
import subprocess

BLOCKS = 12      # hands printed in full; the rest get one line each
MAX_ROWS = 48    # one-line rows of hands that are still raised
READ_FIRST = 8   # files the model may read
NEAR_DAYS = 14
MAX_PRS = 40

TASK_RE = re.compile(r"(?<![A-Za-z0-9])[Tt](\d{8}-\d{6})(?!\d)")
DATE_RE = re.compile(r"(?<![\d-])(20\d\d-\d\d-\d\d)(?![\d-])")
HEADING_RE = re.compile(
    r"decisions? needed|open questions?|waiting (on|for) (the owner|you)|needs the owner\b|needs your (decision|answer|yes)"
    r"|open, on the owner|owner needs to (provide|decide|answer)|questions? for the owner|what is open|open (items|points)"
    r"|要您定|请您定|请主人定|待您定|待主人定|等您定|需要您(决定|定)|要主人定|要您决定|待决",
    re.I)
URL_PR = re.compile(r"github\.com/([\w.-]+)/([\w.-]+)/pull/(\d+)")
QUAL_PR = re.compile(r"(?<![\w/.-])([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)#(\d+)")
NAMED_PR = re.compile(r"(?<![\w/.#-])([A-Za-z0-9._-]+)#(\d+)")
BARE_PR = re.compile(r"\bPRs?\s*(#?\d+(?![\w])(?:\s*(?:,|and|&)\s*#?\d+(?![\w]))*)")
SLUG_RE = re.compile(r"(?<![\w./-])([A-Za-z0-9][A-Za-z0-9-]*)/([A-Za-z0-9._-]*[A-Za-z0-9])(?![\w/-])")
MACHINE_ENTRY = re.compile(r"^(pr|run):\d+$")
# A heading that says it is over ("no decisions needed", "(both answered)", ": none") holds no question,
# unless it also says that something is left ("not yet answered", "2 still open", "before this is settled").
SETTLED_HEADING_RE = re.compile(
    r"\bno (open |further )?(decisions?|questions?)\b|\b(none|resolved|answered|decided|settled)\b|已定|已答", re.I)
LEFT_HEADING_RE = re.compile(r"\b(not|still|yet|before|until|partly|to be)\b|尚未|未定", re.I)
# "1 answered, 2 open"; looked for outside the words that made it an asking heading ("3 open questions")
OPEN_COUNT_RE = re.compile(r"(?:[,;]\s*|\d\s*|\b(?:one|two|three|four|five|some|rest)\s+)open\b", re.I)
# "**Your next step:** ..." and "Reply: ...", bold or not (lifecycle.md, "Waiting on the owner")
NEXT_STEP_RE = re.compile(r"^\s*(?:[-*>]\s+)?(?:\*\*|__)?your next step(?:\*\*|__)?\s*[:：](?:\*\*|__)?\s*(.*)$", re.I)
REPLY_RE = re.compile(r"^\s*(?:[-*>]\s+)?(?:\*\*|__)?reply(?:\*\*|__)?\s*[:：](?:\*\*|__)?\s*(.*)$", re.I)
NOTHING_RE = re.compile(r"^[-*\s]*(none|n/?a|nothing|无|没有|沒有)( (left|open|yet|so far))?\s*[.。!]?$", re.I)


def clean(text, limit=300):
    """One printable line: no control characters, runs of space collapsed, cut."""
    text = "".join(c if c.isprintable() else " " for c in str(text))
    text = " ".join(text.split())
    return text if len(text) <= limit else text[: limit - 3] + "..."


def read_lines(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read().splitlines()
    except OSError:
        return []


def load_json(path, default):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return json.load(fh)
    except (OSError, ValueError):
        return default


def ids_in(*texts):
    out = []
    for text in texts:
        for m in TASK_RE.findall(text or ""):
            if "T" + m not in out:
                out.append("T" + m)
    return out


def section(lines):
    """The first lines under a heading that asks the owner something; "" when there is none."""
    got, level, fence = [], 0, False  # level: of the asking heading we are under, 0 = under none
    for line in lines:
        if line.lstrip().startswith("```"):
            fence = not fence
            continue
        if fence:
            continue
        head = re.match(r"^(#{1,6})\s+(.*)$", line)
        if head and (not level or len(head.group(1)) <= level):
            if got:
                break
            title = head.group(2)
            counted = re.sub(r"\b0\s+open\b", " ", HEADING_RE.sub(" ", title))  # "0 open" leaves nothing
            left = LEFT_HEADING_RE.search(title) or OPEN_COUNT_RE.search(counted)
            asks = HEADING_RE.search(title) and (left or not SETTLED_HEADING_RE.search(title))
            level = len(head.group(1)) if asks else 0
            continue
        text = head.group(2) if head else line.strip()  # a deeper heading is part of the question
        if level and text and not text.startswith("<!--"):
            if not got and NOTHING_RE.match(text):
                level = 0
                continue
            got.append(text)
            if len(got) == 3:
                break
    return clean(" / ".join(got))


def next_step(lines):
    """(question, reply) of the "Your next step" line near the top, before the first "##" heading; ("", "")
    without one or with an empty or "none" one. The text runs to the next blank line; the Reply line is in it
    or is the next one."""
    def ends(line):  # a heading, not a wrapped line that starts "#12"
        return not line.strip() or re.match(r"#{1,6}(\s|$)", line) or line.lstrip().startswith("```")

    fence, start, i = False, None, 0
    for i, line in enumerate(lines):
        if line.lstrip().startswith("```"):
            fence = not fence
        elif not fence:
            start = NEXT_STEP_RE.match(line)
            if start or line.startswith("##"):
                break
    if not start:
        return "", ""
    if lines[i].lstrip().startswith(">"):  # a quoted step: read its paragraph without the marks
        lines = [re.sub(r"^\s*>\s?", "", line) for line in lines]
    text, reply, j = [start.group(1)], [], i + 1
    while j < len(lines) and not ends(lines[j]):
        found = REPLY_RE.match(lines[j])
        if found:
            reply = [found.group(1)]
        else:
            (reply or text).append(lines[j].strip())
        j += 1
    if not reply:
        while j < len(lines) and not lines[j].strip():
            j += 1
        found = REPLY_RE.match(lines[j]) if j < len(lines) else None
        if found:
            reply, j = [found.group(1)], j + 1
            while j < len(lines) and not ends(lines[j]):
                reply.append(lines[j].strip())
                j += 1
    question = clean(" ".join(text))
    if not question or NOTHING_RE.match(question):
        return "", ""
    return question, clean(" ".join(reply))


class Task:
    def __init__(self, tid, path):
        self.id, self.path = tid, path
        self.lines = read_lines(path)
        self.front, self.body = {}, self.lines
        if self.lines and self.lines[0] == "---":
            for i, line in enumerate(self.lines[1:], 1):
                if line == "---":
                    self.body = self.lines[i + 1:]
                    break
                m = re.match(r"^([\w-]+):\s*(.*)$", line)
                if m:
                    self.front.setdefault(m.group(1), m.group(2))
        self.status = clean(self.front.get("status", ""), 40)
        self.deadline = re.sub(r"\s*#.*$", "", self.front.get("deadline", "")).strip(" \"'")
        head = next((ln for ln in self.body if ln.startswith("# ")), "# " + tid)
        self.title = clean(re.sub(r"^# (T[0-9-]+:\s*)?", "", head), 90)

    def boxes(self):
        """(ticked, open) checkboxes outside code fences."""
        done = todo = 0
        fence = False
        for line in self.body:
            if line.lstrip().startswith("```"):
                fence = not fence
            m = None if fence else re.match(r"^\s*[-*] \[([ xX])\]", line)
            if m and m.group(1) == " ":
                todo += 1
            elif m:
                done += 1
        return done, todo


class Backlog:
    def __init__(self, src, journal):
        self.todo = self._files(os.path.join(src, "dev", "TODO"))
        self.parking = self._files(os.path.join(src, "dev", "PARKING"))
        self.journal = {}
        for path in journal:
            m = re.match(r"^(?:\d{4}-\d\d-\d\d-)?(T\d{8}-\d{6})", os.path.basename(path))
            if m:
                self.journal[m.group(1)] = os.path.basename(path)
        self.cache = {}

    @staticmethod
    def _files(folder):
        out = {}
        try:
            names = sorted(os.listdir(folder))
        except OSError:
            return out
        for name in names:
            m = re.match(r"^(T\d{8}-\d{6}).*\.md$", name)
            if m:
                out.setdefault(m.group(1), os.path.join(folder, name))
        return out

    def task(self, tid):
        path = self.todo.get(tid) or self.parking.get(tid)
        if not path:
            return None
        if tid not in self.cache:
            self.cache[tid] = Task(tid, path)
        return self.cache[tid]

    def closed_on(self, tid):
        """The date in a closed task's journal file name, or ""."""
        if tid in self.todo or tid in self.parking:
            return ""
        m = re.match(r"\d{4}-\d\d-\d\d(?=-)", self.journal.get(tid, ""))
        return m.group(0) if m else ""

    def gone(self, tid):
        """Why a task no longer asks for anything, or ""."""
        if tid in self.todo:
            status = self.task(tid).status
            return f"{tid} has status {status}" if re.match(r"(Done|Parked|Revisit)", status) else ""
        if tid in self.parking:
            return f"{tid} is parked (dev/PARKING)"
        if tid in self.journal:
            return f"{tid} is closed (dev/JOURNAL/{self.journal[tid]})"
        return ""


class Hand:
    def __init__(self, key, task=None):
        self.key, self.task = key, task
        self.where, self.asks, self.entries, self.facts, self.also = [], [], [], [], []
        self.briefings, self.prs, self.texts = [], [], []
        self.title, self.raised, self.asked, self.repo, self.reply = "", "", "", "", ""
        self.entry_prs, self.nstrong = set(), 0
        self.direct = self.all = 0

    @property
    def strong(self):
        return self.nstrong > 0

    def raise_on(self, stamp):
        """raised = the first day it was raised; asked = the last time it was asked."""
        if DATE_RE.match(stamp or ""):
            if not self.raised or stamp[:10] < self.raised:
                self.raised = stamp[:10]
            self.asked = max(self.asked, stamp)

    def ask(self, source, text):
        if text and (source, text) not in self.asks:
            self.asks.append((source, text))

    def fact(self, text, strong=False):
        """strong = it moves the hand behind the others; a weak fact is only shown."""
        if text not in self.facts:
            # strong ones first: a one-line row shows only the first two
            self.facts.insert(self.nstrong if strong else len(self.facts), text)
            self.nstrong += strong


class Refs:
    """PR references of one text, as (owner/name, number). A bare number counts only when the text
    says whose it is; a wrong guess would offer a proof that is none."""

    def __init__(self, acting, registry):
        self.acting = acting
        self.names, owners = {}, set()
        repos = load_json(registry, {})
        for r in (repos.get("repos") or []) if isinstance(repos, dict) else []:
            slug = r.get("slug") or "" if isinstance(r, dict) else ""
            if "/" in slug:
                self.names[str(r.get("name") or slug.split("/")[-1]).lower()] = slug
        if "/" in acting:
            self.names[acting.split("/")[1].lower()] = acting
        for slug in self.names.values():
            owners.add(slug.split("/")[0].lower())
        self.owners = owners

    def named_slugs(self, text):
        found = {f"{o}/{n}".lower(): f"{o}/{n}" for o, n in SLUG_RE.findall(text) if o.lower() in self.owners}
        for name, slug in self.names.items():
            if re.search(r"(?<![\w./-])" + re.escape(name) + r"\s+(?:fork\s+)?PRs?\b", text, re.I):
                found[slug.lower()] = slug
        return list(found.values())

    def in_text(self, text):
        out = []
        for o, n, num in URL_PR.findall(text) + QUAL_PR.findall(text):
            out.append((f"{o}/{n}", int(num)))
        for name, num in NAMED_PR.findall(text):
            if name.lower() in self.names:
                out.append((self.names[name.lower()], int(num)))
        slugs = self.named_slugs(text)
        if len(slugs) == 1:
            for group in BARE_PR.findall(text):
                out += [(slugs[0], int(num)) for num in re.findall(r"\d+", group)]
        return out

    def link(self, value, text, repo=""):
        """A thread's own `pr` link. `repo` is the repo the thread was raised in: a bare number of a
        thread of another repo is not looked up in the acting one."""
        found = self.in_text(value)
        if found:
            return found
        m = re.fullmatch(r"#?(\d+)", value)
        own = not repo or repo.lower() in (self.acting.lower(), self.acting.split("/")[-1].lower())
        slugs = self.named_slugs(text) or ([self.acting] if own else [])
        return [(slugs[0], int(m.group(1)))] if m and len(slugs) == 1 and slugs[0] else []


def pr_states(prs, clone):
    """One GraphQL request for all named PRs: ({(slug, n): (state, when)}, ok)."""
    parts = []
    for i, (slug, num) in enumerate(prs):
        owner, _, name = slug.partition("/")
        if re.fullmatch(r"[A-Za-z0-9-]+", owner) and re.fullmatch(r"[A-Za-z0-9._-]+", name):
            parts.append(f'p{i}: repository(owner: "{owner}", name: "{name}") '
                         f"{{ pullRequest(number: {num}) {{ state mergedAt closedAt }} }}")
    if not parts:
        return {}, True
    try:
        run = subprocess.run(["gh", "api", "graphql", "-f", "query=query { " + " ".join(parts) + " }"],
                             capture_output=True, text=True, timeout=15, cwd=clone, check=False)
        data = json.loads(run.stdout)["data"]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        return {}, False
    out = {}
    for i, key in enumerate(prs):
        pr = ((data or {}).get(f"p{i}") or {}).get("pullRequest")
        if pr:
            out[key] = (pr.get("state") or "", pr.get("mergedAt") or pr.get("closedAt") or "")
    return out, True


def collect(args):
    facts = lambda name: os.path.join(args.facts, name)
    backlog = Backlog(args.src, read_lines(facts("journal")))
    refs = Refs(args.slug, args.registry)
    ledger = load_json(facts("ledger.json"), None)
    entries = {}
    for line in read_lines(facts("external")):
        tid, _, entry = line.partition("\t")
        if entry not in ("", "null", "~"):
            entries.setdefault(tid, []).append(clean(entry, 200))
    needs = [i for i in read_lines(facts("needs")) if i]
    counts = {}
    for line in read_lines(facts("counts")):
        tid, direct, total = (line.split("\t") + ["0", "0"])[:3]
        counts[tid] = (int(direct), int(total))

    hands = {}

    def hand_for_task(tid):
        if tid not in hands:
            hands[tid] = Hand(tid, tid)
        return hands[tid]

    unqueued = [t for t in entries if t not in needs]
    for tid in dict.fromkeys(needs + unqueued):
        h = hand_for_task(tid)
        h.where.append("queue" if tid in needs else "unqueued")
        h.entries = entries.get(tid, [])
        h.raise_on(f"{tid[1:5]}-{tid[5:7]}-{tid[7:9]}")
        for e in h.entries:
            if e.startswith("ext:"):
                h.ask("entry", clean(e[4:]))
            if re.fullmatch(r"pr:\d+", e) and args.slug:
                h.prs.append((args.slug, int(e[3:])))
                h.entry_prs.add((args.slug, int(e[3:])))

    def primary(named):
        """Of the ids an item names: one that already has a hand, else an open one, else the first."""
        for test in (lambda t: t in hands, lambda t: t in backlog.todo, lambda t: True):
            for tid in named:
                if test(tid):
                    return tid
        return None

    def join(key, named):
        tid = primary(named)
        h = hand_for_task(tid) if tid else hands.setdefault(key, Hand(key))
        h.also += [t for t in named if t != tid and t not in h.also]
        return h

    threads, aliases, nexts = [], {}, []
    if isinstance(ledger, dict):
        threads = ledger.get("threads") or []
        aliases = ledger.get("aliases") or {}
        nexts = ledger.get("next") or []

    thread_hand, waiting = {}, 0
    for t in threads:
        if t.get("state") != "waiting-on-you":
            continue
        waiting += 1
        slug = clean(t.get("slug", ""), 40)
        question, briefing = t.get("question", ""), t.get("briefing", "")
        title = t.get("title", "")
        links = t.get("links") or {}
        named = list(links.get("tasks") or [])
        named += [i for i in ids_in(question, title, os.path.basename(briefing)) if i not in named]
        h = join(f"work:{slug}", named)
        thread_hand[slug] = h
        h.where.append(f"work:{slug}")
        h.title = h.title or clean(title, 90)
        h.ask(f"thread {slug}", clean(question))
        h.raise_on(t.get("question_at") or t.get("created_at") or "")
        h.texts += [question, title]
        if briefing:
            h.briefings.append(briefing)
        for value in links.get("prs") or []:
            h.prs += refs.link(str(value), f"{question} {title}", t.get("repo", ""))
        h.prs += refs.in_text(question)
        h.repo = h.repo or t.get("repo", "")

    by_slug = {t.get("slug"): t for t in threads}
    states = {slug: t.get("state") for slug, t in by_slug.items()}
    for item in nexts:
        ref, text, context = item.get("ref", ""), item.get("text", ""), item.get("context", "")
        thread = aliases.get(ref)
        h = thread_hand.get(thread)
        if h is None:
            # the item's own ids; only an item that names none goes by the tasks its thread links
            named = ids_in(text, os.path.basename(context))
            h = join(f"next:{ref}", named or list(((by_slug.get(thread) or {}).get("links") or {}).get("tasks") or []))
        h.where.append(f"next:{ref}")
        h.ask(f"next {ref}", clean(text))
        h.raise_on(item.get("added_at", ""))
        h.texts.append(text)
        h.prs += refs.in_text(text)
        if context:
            h.briefings.append(context)
        if thread and states.get(thread) in ("closed", "parked"):
            # weak: a thread is also closed when its job ends, while the question stays open
            h.fact(f"its thread {thread} is {states[thread]} (the item itself is still open)")
        h.repo = h.repo or item.get("repo", "")

    decisions = load_json(facts("decisions.json"), [])
    for h in hands.values():
        task = backlog.task(h.task) if h.task else None
        h.briefings = [p for p in dict.fromkeys(h.briefings) if os.path.isfile(p)]
        for path in h.briefings:
            h.ask("briefing", section(read_lines(path)))
        if task:
            h.title = task.title
            step, h.reply = next_step(task.body)
            if step:
                h.asks.insert(0, ("next step", step))  # it leads; the headings are the fallback
            else:
                h.ask("task file", section(task.body))
        if h.task:
            h.direct, h.all = counts.get(h.task, (0, 0))
            gone = backlog.gone(h.task)
            if gone:
                # a question asked on or after the day the task closed is a follow-up: closing did not answer it
                closed_on = backlog.closed_on(h.task)
                h.fact(gone, strong=not (closed_on and h.asked[:10] >= closed_on))
            done, todo = task.boxes() if task else (0, 0)
            if done and not todo:
                h.fact(f"all {done} boxes of {h.task} are ticked", strong=True)
            named = re.compile(re.escape(h.task) + r"(?!\d)", re.I)
            newer = [d for d in decisions if isinstance(d, dict)
                     and (d.get("added_at") or "") >= h.asked
                     and named.search(" ".join(str(d.get(k, "")) for k in ("text", "quote", "source", "enforced_by")))]
            for d in newer[:2]:
                h.fact(f"decision {d.get('ref')} ({d.get('added_at', '')[:10]}) names {h.task}: {clean(d.get('text', ''), 160)}")
        h.prs = list(dict.fromkeys(h.prs))

    wanted = list(dict.fromkeys(p for h in hands.values() for p in h.prs))[:MAX_PRS]
    pr_note = ""
    if wanted and args.no_net:
        pr_note = "PR states not read (--no-net)."
    elif wanted:
        found, ok = pr_states(wanted, args.top or None)
        if not ok:
            pr_note = "PR states not read (gh failed or no network)."
        elif len(found) < len(wanted):
            pr_note = "Not every named PR could be read."
        for h in hands.values():
            # `pr:` entries settle a hand only when it waits for nothing else: every entry is a PR, each
            # of them is merged (a `run:` is never looked at) and no thread or Next item asks anything
            met = bool(h.entries) and all(
                re.fullmatch(r"pr:\d+", e) and found.get((args.slug, int(e[3:])), ("",))[0] == "MERGED"
                for e in h.entries) and not any(s.startswith(("thread ", "next n")) for s, _ in h.asks)  # not "next step"
            for key in h.prs:
                state, when = found.get(key, ("", ""))
                # A PR that was already merged when the hand was last raised answers nothing, unless the
                # hand waits for exactly that merge (a `pr:` entry).
                if state not in ("MERGED", "CLOSED"):
                    continue
                if key in h.entry_prs:
                    strong = met
                elif when and when >= h.asked:
                    strong = True
                else:
                    continue
                h.fact(f"PR {key[0]}#{key[1]} {state.lower()}{' ' + when[:10] if when else ''}", strong=strong)

    info = {
        "queue": len(needs), "unqueued": len(unqueued), "work": waiting, "next": len(nexts),
        "ledger": isinstance(ledger, dict), "pr_note": pr_note, "backlog": backlog,
    }
    return list(hands.values()), info


def describe(h, backlog, today):
    """The derived fields of one hand: age, deadline, coming dates, whether anything is asked."""
    task = backlog.task(h.task) if h.task else None
    texts = h.texts + [text for _, text in h.asks]
    coming = sorted({d for d in DATE_RE.findall(" ".join(texts + (task.body if task else []))) if d >= today.isoformat()})
    asked = sorted({d for d in DATE_RE.findall(" ".join(texts)) if d >= today.isoformat()})
    h.deadline, h.days = task.deadline if task else "", None
    h.coming = coming[:4]
    near = h.deadline or (asked[0] if asked else "")
    try:
        h.days = (datetime.date.fromisoformat(near) - today).days
    except ValueError:
        pass
    try:
        # ledger stamps are UTC: something raised this evening must not read as -1 days old
        h.age = max(0, (today - datetime.date.fromisoformat(h.raised)).days)
    except ValueError:
        h.age = None


def order(h):
    near = h.days is not None and h.days <= NEAR_DAYS
    place = min(0 if w.startswith("work:") else 2 if w.startswith("next:") else 1 for w in h.where)
    return (h.strong, not near, h.days if near else 0, -h.all, -h.direct, not h.asks, place, h.raised or "9999", h.key)


def machine_only(h):
    """Waits only for a merge or a run (`pr:`, `run:`): nobody has a question to write."""
    return bool(h.entries) and all(MACHINE_ENTRY.match(e) for e in h.entries)


def question(h):
    if h.asks:
        return h.asks[0][1]
    if machine_only(h):
        return f"waits for {', '.join(h.entries)}: met by the merge or the run itself, nobody has to answer"
    return "NOT WRITTEN" + (f" (entry only: {', '.join(h.entries)})" if h.entries else "")


def deadline_text(h, today):
    if not h.deadline:
        return ""
    try:
        days = (datetime.date.fromisoformat(h.deadline) - today).days
    except ValueError:
        return f"{h.deadline} (unreadable date)"
    when = f"overdue {-days} days" if days < 0 else "today" if days == 0 else f"in {days} days"
    return f"{h.deadline} ({when})"


def also_text(h, backlog):
    return ", ".join(t + (" (closed or parked)" if backlog.gone(t) else "") for t in h.also)


def block(n, h, backlog, today):
    out = [f"--- {n}. [{h.key}] {h.title}".rstrip(), "where: " + ", ".join(h.where) + (f" | repo: {h.repo}" if h.repo else "")]
    line = [f"raised: {h.raised or '?'}" + (f" (age {h.age}d)" if h.age is not None else "")]
    if h.deadline:
        line.append("deadline: " + deadline_text(h, today))
    if h.coming:
        line.append("dates named: " + ", ".join(h.coming))
    line.append(f"frees: {h.direct} direct / {h.all} all")
    out.append(" | ".join(line))
    if h.entries:
        out.append("entry: " + ", ".join(h.entries))
    for source, text in h.asks:
        out.append(f"{'says' if source.startswith('next n') else 'asks'} [{source}]: {text}")
        if source == "next step" and h.reply:
            out.append("Reply: " + h.reply)
    if not h.asks:
        out.append("asks: " + (question(h) if machine_only(h) else "NOT WRITTEN"))
    files = list(h.briefings)
    if h.task and backlog.task(h.task):
        files.append(backlog.task(h.task).path)
    if files:
        out.append("files: " + " ".join(files))
    if h.also:
        out.append("also names: " + also_text(h, backlog))
    out += ["fact: " + f for f in h.facts]
    return "\n".join(out)


def row(n, h):
    line = f"{n}. [{h.key}] {', '.join(h.where)} | {h.age if h.age is not None else '?'}d | frees {h.all}"
    if h.deadline:
        line += f" | deadline {h.deadline}"
    # without a written question the title is all that says what the hand is about, and a next step
    # often leans on it ("see the sample and say yes or no")
    if h.title and all(source in ("entry", "next step") for source, _ in h.asks):
        line += f" | {clean(h.title, 40 if any(s == 'next step' for s, _ in h.asks) else 60)}"
    line += f" | {clean(question(h), 120)}"
    if h.reply:
        line += f" | Reply: {h.reply}"
    line += "".join(f" | fact: {clean(f, 100)}" for f in h.facts[:2])
    return line + (f" | +{len(h.facts) - 2} facts" if len(h.facts) > 2 else "")


def table(hands, today):
    cell = lambda s: str(s).replace("\\", "\\\\").replace("|", "\\|")
    out = ["| # | hand | title | where | age | deadline | frees | asks | facts |", "|---|---|---|---|---|---|---|---|---|"]
    for n, h in enumerate(hands, 1):
        out.append("| " + " | ".join(cell(c) for c in (
            n, h.key, clean(h.title, 50) or "-", ", ".join(h.where), f"{h.age}d" if h.age is not None else "?",
            deadline_text(h, today) or "-", f"{h.direct}/{h.all}",
            clean(question(h), 100) + (f" Reply: {h.reply}" if h.reply else ""),
            clean("; ".join(h.facts), 100) or "-")) + " |")
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    for name in ("--facts", "--src", "--top", "--label", "--slug", "--registry", "--today"):
        ap.add_argument(name, default="")
    ap.add_argument("--has-queue", default="0")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--no-net", action="store_true")
    args = ap.parse_args()
    today = datetime.date.fromisoformat(args.today)
    hands, info = collect(args)

    notes = []
    if not info["ledger"]:
        notes.append("No ledger in this session: only QUEUE is shown.")
    if args.has_queue != "1":
        notes.append("No dev/TODO/queue.md: only WORK and NEXT.")
    if not hands:
        print(" ".join([f"Nothing is waiting for you ({args.label})."] + notes))
        return
    for h in hands:
        describe(h, info["backlog"], today)
    hands.sort(key=order)

    entries = info["queue"] + info["unqueued"] + info["work"] + info["next"]
    print(f"Raised hands: {args.label} | today {today.isoformat()}")
    head = f"Raised: QUEUE {info['queue']} | WORK {info['work']} | NEXT {info['next']}"
    if info["unqueued"]:
        head += f" | not in queue.md {info['unqueued']} (the HUD does not count these)"
    print(f"{head} -> {len(hands)} hands" + (f" ({entries - len(hands)} joined)" if entries > len(hands) else ""))
    for note in notes + ([info["pr_note"]] if info["pr_note"] else []):
        print(note)
    mute = [h.key for h in hands if not h.asks and not machine_only(h)]
    if mute:
        print(f"No question written: {len(mute)} ({', '.join(mute[:20])}{', ...' if len(mute) > 20 else ''})")
    if args.all:
        print(table(hands, today))
        return
    print(f"Task files: {os.path.join(args.src, 'dev', 'TODO')}")
    first = []
    for h in hands:
        task = info["backlog"].task(h.task) if h.task else None
        path = h.briefings[0] if h.briefings else task.path if task else ""
        if path and not h.strong and path not in first:
            first.append(path)
    print("Read first:" + "".join("\n  " + p for p in first[:READ_FIRST]))
    for n, h in enumerate(hands[:BLOCKS], 1):
        print(block(n, h, info["backlog"], today))
    if len(hands) > BLOCKS:
        print("--- more hands, one line each")
        # the output must fit one reading: the raised ones are capped, those with a proof are all listed
        shown, left = 0, 0
        for n, h in enumerate(hands[BLOCKS:], BLOCKS + 1):
            if not h.strong:
                if shown == MAX_ROWS:
                    left += 1
                    continue
                shown += 1
            print(row(n, h))
        if left:
            print(f"not listed: {left} more raised hands (--all has every one)")


if __name__ == "__main__":
    main()
