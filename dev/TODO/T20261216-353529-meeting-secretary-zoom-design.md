---
status: Design
estimation: 1
depends_on: [owner-decision]
source: Owner request typed in the work session and relayed to the home session by bus, 2026-12-16; filing authorized by the owner in the home session ("392 file it")
type: research
description: Design a Zoom meeting secretary that introduces the product and services: open questions, briefing-pack format, done criteria; design only
scheduled: 2026-12-21
---

# T20261216-353529: Meeting secretary for Zoom sessions (design only)

## TLDR

- **Type**: research (design only; needs a design pass and owner decisions before any implementation; estimation 1 is the filing placeholder, `/iterate` sizes it)
- **Problem**: the owner wants an agent that joins a Zoom session and helps introduce the company's product and services; nothing exists for joining a meeting, speaking or typing in it, or staying inside approved facts.
- **Solution (proposed split, not yet decided)**: the generic mechanism lives in this plugin as one skill (`meeting-secretary`); the company-specific content (briefing pack) stays on the work side in a Synx repo and is consumed read-only in the format under "Briefing pack format" below.
- **Needs the owner**: every "Decision" below; no spend, no account sign-up and no Zoom credentials are authorized by this task.

## Problem

- **Type**: research (design only; nothing is implemented under this task)
- Owner's words, typed in the work session and relayed by bus: "bus home, and create a product marketing secretary to join zoom session and help introduce the product and services"
- Owner's words in the home session, authorizing this filing only: "392 file it"
- Why the split: owner decision d98 says sessions on this account write nothing in the repos of the other organization. So:
  - generic mechanism: `xinzweb/ccxp-skills` (this repo)
  - product and services briefing, decks, FAQ: work side, produced in the pack format below and versioned in a Synx repo
- Done for this task: a design doc the owner has confirmed or amended (criteria at the end); implementation tasks are filed only after that.
- Out of scope here: contacting the work session, any bus note, any sign-up or spend, writing in any Synx repo.

## Context

- Nothing in this plugin joins a meeting today; the nearest pieces are `bus/` (cross-profile notes, read-only text) and `slack/` (outbound text).
- The Zoom connector already visible to the owner's Claude setup is a read-side connector; whether it can do anything useful here is one of the things the design must check (no new authorization is to be requested).
- Vendor facts below (Zoom app review rules, pricing, real-time stream scopes) change often and were not verified when this was filed: the design pass must confirm each against the vendor's current documentation before the owner decides.

## Open questions

### Q1. What the secretary does in a meeting

| Capability | Notes |
|---|---|
| Listen and take notes | needs transcript access (see Q2, Q3); produces notes plus action items |
| Answer product questions in chat | text only; lowest risk of the live behaviors |
| Short spoken or screen-shared intro | needs voice (Q3) or a human who shares; scripted from the pack, not improvised |
| Follow up afterwards | summary and open questions drafted for a human to send; never auto-sent to customers |

- Options for v1:
  - A: notes plus follow-up draft only (silent, listen-only)
  - B: A plus chat answers drawn from the pack's approved FAQ
  - C: B plus a scripted intro (spoken or screen-shared)
- Decision 1: which is v1. Suggested for the owner to weigh: A or B first, because they need no synthetic voice and keep a human visibly in charge.

### Q2. How it joins Zoom

| Option | Paid account or spend | Owner's Zoom credentials | Main risk |
|---|---|---|---|
| a. Meeting-bot service (a vendor sends a bot that joins by link) | yes, usually per meeting hour plus a vendor account | no Zoom credentials; vendor API key | third party sees meeting audio and transcript; vendor terms; bot name shown to attendees |
| b. Zoom Meeting SDK app (own bot joins as a registered app) | developer account is free; joining meetings of other accounts needs app review or authorization | yes, app client id and secret (not authorized) | marketplace review time; Zoom can refuse; credential custody |
| c. Zoom real-time media streams (RTMS) | may need a paid Zoom plan and an app approved on the host account | yes, app credentials and account-admin consent (not authorized) | read-only (it gives audio, video, transcript; it cannot speak or type into the meeting) |
| d. Human-hosted local agent (owner joins from the owner's own Zoom client, shares screen or audio; the agent runs locally) | none new | stays inside the owner's own client; the agent never holds it | owner must be present; audio routing setup on the Mac; no unattended runs |
| e. Chat-only through Zoom Team Chat or in-meeting chat (a chat app, or the owner's client types the approved answers) | chat app needs an app registration; in-meeting chat via the owner's client needs nothing | as b for a chat app; none for the owner's client | no voice, so no spoken intro |
| f. No joining: use Zoom's own AI notes (if the plan includes it) plus a post-meeting transcript fed to the secretary | depends on the plan | none for the agent | no live behavior; only Q1 option A's follow-up half |

- Decision 2: which join path for v1, and who creates any account or app (all of a, b, c, e-app involve either spending money or the owner's credentials; none is authorized here).
- Suggested design question to answer first: can v1 be option d plus f (no spend, no credentials handed over), leaving a, b, c as later steps.
- The mechanism should hide the join path behind one adapter interface (see "Where it lives") so the path can change without touching the pack or the guardrails.

### Q3. Voice

- Speech to text:
  - the transcript the join path already provides (bot service, RTMS, Zoom captions)
  - a local model on the owner's Mac (no audio leaves the machine; slower, needs audio capture)
- Text to speech:
  - a vendor service (spend, audio leaves the machine, latency dependent on network)
  - the Mac's own voices (free, robotic)
  - pre-recorded, human-approved clips for the scripted intro only (no live synthesis at all)
- Latency budget to define: chat answer within a few seconds is acceptable; a spoken reply that takes longer than the natural turn gap feels broken, so spoken answers to live questions may be out of v1.
- Is a synthetic voice acceptable to attendees? Options: disclose it at join and keep spoken output to the scripted intro; or no synthetic voice at all (chat plus a human speaking).
- Proposed exclusion for the owner to confirm: never clone a real person's voice.
- Decision 3: synthetic voice yes or no for v1; if yes, scripted intro only or live answers too.

### Q4. Consent and law (not legal advice; counsel or the company's rules decide)

- Announcing an AI participant:
  - visible participant name that says it is an AI (for example "<Company> Assistant (AI)"), a join message in chat, and a spoken line when it speaks
  - any attendee can ask for it to leave, and the host can remove it at any time
- Recording and transcription consent:
  - several US states require all-party consent (for example California, Florida, Illinois, Washington; the list must be confirmed), and attendees outside the US may bring other regimes (EU data protection rules among them)
  - options: no recording and no stored transcript (notes only, kept short and then deleted); or transcript stored with a stated retention period and the host's explicit announcement
  - Zoom's own notices and vendor terms apply on top
- The company's customer-communication rules: unknown to this repo; the work side supplies them (or says there are none) before anything customer-facing runs.
- Customer-visible statements are an owner decision: the secretary says nothing to a customer until the owner has approved the pack and the join announcement wording.
- Decision 4: the announcement text, the recording and transcription stance, the retention period, and who signs off on customer-facing wording.

### Q5. Guardrails

- Facts: answers come only from the approved entries of the briefing pack; each answer cites the entry id it used (kept in the meeting log, shown in chat as "per our product FAQ").
- Unknown or out of pack: say it does not know, and hand off to a human (name or role from the pack's escalation file) in the same message; never guess.
- No commitments: no price, discount, contract term, delivery date, roadmap promise, security or compliance claim, or legal statement; these match the pack's do-not-say list and also a built-in default pattern list that applies even if the pack omits it.
- Scope: joins only meetings on an allowlist (meeting id or host) the owner set; a named human host must be in the meeting; no cold joins.
- Kill switch, three independent paths, each tested:
  - a chat command from the host or owner that makes it leave at once
  - a local stop file or command that the running agent checks every few seconds
  - removal by the host (the agent must not try to rejoin)
- Fail closed: if the pack is missing, expired, fails lint or its version cannot be proved, the secretary refuses to join.
- Decision 5: the default pattern list, who may stop it, and whether an unattended run (host absent) is ever allowed (suggested: never in v1).

## Briefing pack format (the deliverable the work side asked for)

A folder in a Synx repo, plain markdown with front matter, versioned in git, consumed read-only by the mechanism (the mechanism pins a commit or tag and never writes to it).

```text
briefing-pack/
  pack.md                one-page product overview; front matter below
  services.md            services list, one H2 per service
  faq/<slug>.md          one approved answer per file
  do-not-say.md          statements the secretary never makes
  escalation.md          who to hand off to (placeholders, no personal data in the repo)
  intro.md               scripted intro per audience, spoken-length (about 60 to 90 seconds)
  disclosure.md          exact AI-participant announcement and consent wording
  decks/index.md         deck list with links (links only; the files stay where they are)
  CHANGELOG.md           what changed per pack version
```

- `pack.md` front matter:
  - `pack_version: 1` (schema version of this format), `content_version: <semver>`, `company`, `product`
  - `status: draft|approved`, `approved_by: <role or alias>`, `approved_on: YYYY-MM-DD`, `valid_until: YYYY-MM-DD` (past it, the pack is refused)
  - `language: en` and `audiences: [prospect, customer, partner]`
- `faq/<slug>.md` front matter:
  - `id: faq-<slug>`, `question`, `aliases: [...]` (other phrasings), `audience: [...]`
  - `status: draft|approved` (only `approved` is usable), `approved_by`, `approved_on`
  - `source: <doc or deck link>`, `escalate_if: [pricing, contract, security, ...]`
  - body: the approved answer text, at most about 80 words, written to be said or typed as is
- `do-not-say.md`: a list of entries, each `id`, `pattern` (words or phrases), `reason`, `safe_alternative` (what to say instead, often "I will connect you with <role>").
- `escalation.md`: a list of `role`, `contact_alias`, `channel` (a placeholder such as `<role-email>`; real values are filled in outside the repo), `when`, `hours`.
- `decks/index.md`: `id`, `title`, `url`, `version`, `audience`, `notes`.
- Rules the lint will check:
  - every file named above exists; front matter parses; ids are unique
  - no `draft` entry is referenced; no entry is past `valid_until`
  - no customer names, emails, phone numbers, prices or secrets in any file (the pack is public to everyone who can read the repo)
  - length caps on answers and the intro
- Open points for the owner to decide: whether `services.md` needs a structured form (name, one-line, who it is for), and whether decks may be screen-shared by the secretary or only linked.

## Where it lives in this plugin

- Skill: `meeting-secretary/` (proposed name; alternatives: `meeting-bot`, `zoom-secretary`; the name should not say Zoom, because the join path is an adapter)
  - `SKILL.md`: verbs `prepare <pack-path>` (lint and pin), `dry-run <fixture>`, `join <meeting>` (only after Decision 2 and 5), `stop`
  - `scripts/pack-lint.py`: validates the format above (same style as `repo-conventions/scripts/lint_tasks.py`)
  - `scripts/pack-pin.sh`: records the pack's commit sha and refuses a dirty or unproved version
  - `scripts/answer-guard.py`: takes a draft answer and the pack, returns allow, rewrite-to-escalation or refuse (do-not-say, price and contract patterns, uncited claims)
  - `scripts/notes-render.sh`: turns the meeting event log into notes, action items and a follow-up draft (draft only)
  - `adapters/<join-path>/`: one directory per join option from Q2, all behind the same small interface (`events in`, `chat out`, `speech out`, `leave`)
- Plugin rules: a new skill is a MINOR bump (`dev/guidelines.md` rubric); `skill-conventions` governs the SKILL.md; no company-specific content in this repo.

## Test plan

- Synthetic meeting fixtures in `meeting-secretary/tests/fixtures/`: a timestamped event stream (join, speech lines, chat questions, a host "stop" command) plus the expected outcome per question (answer with entry id, escalate, or refuse).
- A synthetic pack for the tests (a made-up product) in the same folder; the real pack is never needed to test the mechanism.
- Dry run: `dry-run <fixture>` replays the stream through the guard with a fake adapter, prints what it would say and type, and exits non-zero on any answer without a citation or any do-not-say hit.
- Bats tests (`tests/`) for `pack-lint.py` (good pack, each failure class), the guard (price, contract, unknown question, expired pack, draft entry) and the kill switch (stop command, stop file, removal).
- A recorded real meeting is used only if the owner supplies one (consent and content are the owner's call); otherwise synthetic only.
- First live run, once Decisions 1 to 5 are made and any account exists: an internal meeting with only the owner and a human host present, announced as a test.

## Done criteria for the design phase

- The owner has decided or amended Decisions 1 to 5, each recorded in the design doc.
- The briefing pack format is confirmed or amended by the owner, and the format section is ready to be passed to the work side (passing it on is the owner's call; this task sends nothing).
- The design doc names the chosen join path, its cost and credential needs, and who creates any account.
- The consent text and the do-not-say default list are drafted for the owner's sign-off (not signed off by this task).
- Implementation tasks are filed (adapter, pack lint, guard, dry-run harness, kill switch), each small, with depends_on on the decisions; none is started under this task.
