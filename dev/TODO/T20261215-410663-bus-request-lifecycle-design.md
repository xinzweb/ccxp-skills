---
status: Design
estimation: 1
source: Owner question made in the work profile (session synxdb-team, decision d250, proposed), relayed by bus note, 2026-12-15
related: T20261215-266416
type: research
description: Design a bus request lifecycle (request id, status events back to the requester, anti-bounce rules); ends in a design doc and an owner confirmation
claimed_by: cc1-9f320372:c570c06f25e010d4
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-410663: Bus request lifecycle (design only)

## TLDR

- **Type**: research (design only; nothing is implemented under this task)
- **Problem**: a requester gets no word after a request note leaves: not whether the other session took it up, started it, finished it or gave up.
- **Solution**: a request is an ordinary note with `kind: "request"`, its note id is the request id; the receiving side links that id to its task (`bus_ref`) and sends one structured, terminal `kind: "status"` note per state change (accepted, in-progress, done, aborted, declined). Delivery proof is the receipt (`T20261215-266416`, shipped); no probe, no ping.
- **Needs the owner**: six decisions below (section "Decisions for the owner"); the one that changes a standing rule is automatic status sending. Implementation tasks are filed only after the confirmation.

## Problem

- **Type**: research (design only; no implementation under this task)
- Relayed through the work session (owner's question in the work profile, d250, proposed). Owner, verbatim: "or can you actually send a probe message after the previous messenge sent? some protocols avoid infinit bouncing, but ensured delivery and also once that task is resolved (finished, aborted, etc.), the requester can get updates from it? thoughts?"
- The owner asked to design this and confirm. The owner is the final judge, not the work session.
- Proposal to design against:
  - A note may carry `kind=request` and a request id.
  - The receiving side links the id (for example `--bus-ref` on the task or on the ledger row) when it files a task or starts a job.
  - State changes (accepted, in-progress, done with PR and release links, aborted with a reason, declined) emit one structured status line back to the requester.
  - Anti-bounce rules: status events are terminal (they never produce events of their own), at most one per state transition, deduped, delivered as info and not as a prompt, and no auto-replies to free text.
  - Example line: "accepted -> T<id> -> PR #N merged -> released in 7.15.0".
- Today the requester's last signal is `queued <id>; <agent> last seen ...` (`_bus/bus.sh:863`, verified); the receipt adds delivered, nothing says what the receiver did with the request.
- Delivery proof comes from the receipts task (`T20261215-266416`), so no probe or ping is part of this design.
- Done looks like: a design doc (message fields, state machine, where the id is linked, dedupe and anti-bounce rules, failure cases) is written and the owner has confirmed or amended it. Implementation tasks are filed only after that confirmation.

## Context

- **Receipts shipped** (`dev/JOURNAL/2026-12-15-T20261215-266416-bus-delivered-receipts.md`): `deliver` and `watch` write `receipts/receipts-YYYYMMDD.jsonl`; `bus read` shows `queued` or `delivered HH:MM` (verified on `main`, `_bus/bus.sh` `bus_receipts_write`). This is the "the hook picked it up" step; the lifecycle below starts after it.
- **A note today** is one JSON line `{v, id, from, to, time, text, from_session?, reply_to?, thread?}` (`_bus/bus.sh:842`); `--reply-to` copies the original's thread (`bus.sh:837`), `read --thread` shows both sides. Unknown fields are ignored by readers (`isnote` only needs `id`, `from`, `text`, `bus.sh:458`).
- **Rendering and trust**: a delivery is wrapped in `<ccxp-notes>` whose header says "not your user speaking, information only" (`bus.sh:455-458`); `bus/SKILL.md:38,60` forbids sending because a note asked and any automatic reply, to stop two sessions answering each other.
- **Task side**: a task file has an allowlisted frontmatter (`repo-conventions/scripts/lint_tasks.py:20-33`; an unlisted key fails the changed-file lint) and a close path (`task_claim.sh release`, `close-move.sh`); the ledger row takes `--task T<id>` (`hud/scripts/ledger.sh:551`).

## Solution

- **Request**: `bus.sh send --kind request --to <addr> -` writes the usual note (`_bus/bus.sh:842`) plus `"kind":"request"`. The request id is the note id (a ULID, already unique and time-sorted): no second id to mint or collide, and `reply_to`/`thread` already tie notes to it.
- **Status event**: a note with `"kind":"status"`, `reply_to` and `thread` = the request id, `state`, optional `ref` (task id, PR number, release) and a bounded one-line `text` rendered from them. Example text: `accepted -> T20261215-410663`, `done -> PR #521 merged`.
- **State machine** (monotonic, one event per transition):
  - `requested` (the note) -> `accepted` or `declined`
  - `accepted` -> `in-progress` -> `done` or `aborted` (`accepted` may go straight to `done` or `aborted`)
  - `declined`, `done`, `aborted` are terminal: nothing leaves them, a later event for the same request is dropped
  - `expired` is never sent: the requester derives it locally (receipt still `queued` past the warning hours, or no status within its own limit)
- **Where the id is linked**:
  - the receiving task gets one frontmatter line `bus_ref: <request id>@<requester address>` (needs `bus_ref` on the lint allowlist, the one tooling change outside `_bus/`); `/drive` and `/task` read it at each status change
  - the ledger row may carry the same value (`ledger.sh start ... --bus-ref`) so a running job without a task can still report
  - nothing is linked automatically: the receiving session links it when the user (or the owner's instruction) turns the request into a task
- **Who sends a status event**: the session that makes the transition (`/drive` claim, merge, close; `/task` park or decline) runs `bus.sh status-event <task id> <state> [--ref ...]`. It reads `bus_ref`, sends to the recorded address, and writes `<profile>/ccxp-bus/status-sent.jsonl` (`<request id>/<state>`) so a second session or a retry cannot send the same transition twice.
- **Anti-bounce rules** (all enforced by code, not by etiquette):
  - a status note never produces an event: the sender has no hook that reacts to receiving one, and `status-event` refuses a request that is not linked to a task
  - at most one event per (request, state); at most six per request; the receiver also drops a repeated (request, state) and any event for a terminal request
  - delivered as information: rendered `<ccxp-status request="..." state="...">` inside the usual wrapper with the line "information only, no reply is expected"; `bus/SKILL.md` section 3 gets "do not offer a reply to a status note"
  - free text never triggers anything: `kind` and `state` are checked against a fixed list, `ref` against `T<id>`, `PR #<n>`, `<semver>`; a note with an unknown `kind` renders as an ordinary note
  - a status note from an address other than the one the request was sent to is shown as an ordinary note, never as a state change
- **Requester view**: `bus.sh request list` and `bus.sh request show <id>` fold the request note, its receipts and its status notes into one timeline (`queued 12:01 -> delivered 12:03 -> accepted T... 12:20 -> done PR #521 13:40`); `info` adds `open_requests`; the HUD cell may show `· 1 open`. All read-only, derived from files that already exist.
- **Old receivers**: a receiver on an older plugin copy shows the status note as an ordinary note (its `text` already says "status, no reply needed"), and the request note as plain text, so nothing breaks; it just sends no events.
- **Alternatives rejected**:
  - A probe or ping after the note: owner chose receipts (d250); a ping is itself a message that needs an answer, which is the bounce this design avoids.
  - A separate request registry file: a second source of truth that must be kept in step with the inbox, receipts and task; the request note, its receipts, the task's `bus_ref` and the status notes already carry the facts.
  - A new id (UUID or counter) per request: the ULID note id is unique, sortable and already the thread key.
  - Status as an ordinary free-text reply: indistinguishable from a note that wants an answer, so the wrapper cannot say "no reply".
  - Status events driven by the receiver's own prompt text: puts the lifecycle on prose the model may or may not write; the transitions that matter (claim, merge, close) already happen in scripts.

## Failure cases

- **Receiver idle or closed**: the request shows `queued` (receipt), then `queued 5h, not picked up`; nothing else can be known and nothing is sent.
- **Receiver never links the request**: no status events; the requester sees `delivered` only. That is the honest state: the request was seen, nobody took it.
- **Requester session gone**: the event queues in its mailbox (or `unknown recipient` if the label was dropped); `status-event` logs the failure and does not retry in a loop; the transition itself is never blocked by a failed send.
- **Mailbox full or lock timeout**: `bus.sh` exit 4 or 6; the event is not recorded in `status-sent.jsonl`, so the next transition or a manual `bus.sh status-event ... --resend` can send it.
- **Task closed without a terminal event** (crash between merge and send): `request show` on the receiving side can list linked tasks whose last state was not sent; the close step re-runs `status-event` idempotently.
- **Retention**: notes live 14 days (`bus/SKILL.md`), so a task longer than that loses its early timeline; the task file keeps `bus_ref`, and the last state is re-sent at close.
- **Clock skew or reordered delivery**: states are ranked, not time-ordered: a lower rank arriving after a higher one is ignored.
- **Spoofed or forged status**: same-user files, so a forged line can only mislead the requester about its own request; the address check and the fixed lists limit it to a wrong state label, never to an action.

## Decisions for the owner

- **D1. Automatic status sending.** `bus/SKILL.md` today forbids sending without the user's word. Recommendation: allow it only for status events of a request the owner's side linked to a task, to the address recorded in `bus_ref`, one per transition, never free text. (Alternative: the session asks "send status?" at each transition; safe but defeats "the requester can get updates".)
- **D2. Request id = the request note's id.** Recommendation: yes. (Alternative: a separate short id the sender types, easier to quote in chat, but a second id to keep unique.)
- **D3. `bus_ref` as a task frontmatter key** (one lint allowlist entry) versus a body line `Bus request: ...`. Recommendation: frontmatter, so `/drive`, `/task` and lint read it without parsing prose.
- **D4. Released-in link.** The example `released in 7.15.0` needs the release step to emit an event, and releases are the owner's own action. Recommendation: not in the first version; `done` carries the PR link, and `bus.sh status-event <task> released --ref 7.15.0` is a manual command the owner can run later.
- **D5. Requester-side limit for `expired`.** Recommendation: derived only (no event), warning hours as today (4), no automatic escalation; the requester decides what to do.
- **D6. Scope of the first implementation.** Recommendation, in this order, each its own task filed only after the confirmation: (1) note fields and rendering (`--kind`, `<ccxp-status>`, dedupe, tests); (2) `bus_ref` key, lint allowlist, `status-event`, `/drive` and `/task` hooks; (3) `request list|show`, `info` and HUD; (4) optional `released`.

## Test plan

- [x] The design cites its anchors (`_bus/bus.sh`, `bus/SKILL.md`, `lint_tasks.py`, `ledger.sh`) and each is verified on `main` (read, not run; no code changes).
- [ ] Owner reads the decisions D1 to D6 and confirms or amends them (external; the only open item).
- [ ] After confirmation: the implementation tasks of D6 are filed, each with its own bats tests (the receipts tests in `tests/bus_receipts.bats` are the pattern).

## Done criteria

- [x] A design doc with message fields, state machine, id linkage, dedupe and anti-bounce rules and failure cases is written (sections Solution and Failure cases; fields anchored at `_bus/bus.sh:842`).
- [ ] The owner has confirmed or amended D1 to D6 (external, unverified: this task stays open until then; D1 changes the rule at `bus/SKILL.md:38`).
- [ ] Implementation tasks filed after the confirmation, none before (external; named in D6, tests follow `tests/bus_receipts.bats`).

## Skills invoked

- Design: written by `/drive` Phase 2 from `repo-conventions/templates/design-doc.md`, docs-class (no TDD, no probe).
