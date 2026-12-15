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
- **Solution**: a request is an ordinary note with `kind: "request"`, its note id is the request id; the receiving side links that id to its task (`bus_ref`) or ledger row and writes one structured status line per state change (accepted, in-progress, done, aborted, declined) into a separate non-waking stream, like the receipts: never a note, never a wake-up, never a reply. Delivery proof is the receipt (`T20261215-266416`, shipped); no probe, no ping.
- **Needs the owner**: seven decisions below (section "Decisions for the owner"); D1 (automatic status writing) touches a standing rule and D7 (non-waking stream versus inbox notes) is the main design fork. Implementation tasks are filed only after the confirmation.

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
- **Task side**: a task file has an allowlisted frontmatter (`repo-conventions/scripts/lint_tasks.py:20-34`; an unlisted key fails the changed-file lint) and a close path (`task_claim.sh release`, `close-move.sh`); the ledger row takes `--task T<id>` (`hud/scripts/ledger.sh:551`).

## Solution

- **Request**: `bus.sh send --kind request --to <addr> -` writes the usual note (`_bus/bus.sh:842`) plus `"kind":"request"`. The request id is the note id (a ULID: unique, time-sorted, no second id to mint). Replies keep working as today (`--reply-to` and its thread, `bus.sh:837`); the request id is never overloaded onto `thread`.
- **Status event is not a note**: one line in a separate stream `<bus>/status/status-YYYYMMDD.jsonl` (same folder rules as `receipts/`; the writer creates `status/` lazily like `receipts/` (`bus_init_tree` returns early on an existing bus, `bus.sh:194`, so it is not the place), and `status` joins the date-named prune glob in `bus_prune_files`): `{"v":1,"kind":"status","req":<request id>,"state":<state>,"ref":<optional>,"at":<ISO>,"by":<profile>/<session>,"to":<requester key>}` (`to` is the inbox key form, `profile` or `profile.label`; `by` is the address form `profile/label`, as in the receipts).
  - It never lands in an inbox, so it cannot wake `watch` (`bus.sh:1043-1078`, the poll and `inotifywait` look at `inbox/` only), cannot be wrapped as another agent's words, and cannot invite a reply: the receipts property, kept on purpose. The `allow_from` filter (`bus.sh:478`) never sees it either.
  - The requester's `deliver` hook shows unseen events for its own key once, at its next prompt, as an information block (`<ccxp-status request="..." state="..." ref="...">` rendered from the validated fields, never from sender text), with its own cursor: `cursor/_status/<requester key>.json` holds the last shown line per stream file (file date plus byte offset), read and saved under that key's existing mailbox lock with the same print-before-commit order as `bus_cmd_deliver`, so two hooks cannot show an event twice and a crash cannot drop one. Only `SessionStart` and `UserPromptSubmit` render it; the idle-wake delivery does not, so the stream can never be what wakes a session. It never wakes an idle session; `bus.sh request show` reads the same files at any time.
- **State machine** (ranked, one event per state, first terminal wins):
  - rank 1 `accepted`, rank 2 `in-progress`, rank 3 terminal: `done`, `aborted`, `declined`, rank 4 `released` (only after `done`, once; the optional D4)
  - `declined` may follow the request directly; `accepted` may jump to a terminal state; an event of lower or equal rank than the request's current state is dropped, and the first terminal event wins a `done`/`aborted` race
  - a task reopened after `done` keeps its request id but sends nothing further: the requester files a new request (a new id) to continue
  - `expired` is never sent: the requester derives it (receipt still `queued` past the warning hours, or no event within its own limit)
- **Where the id is linked**:
  - the receiving task gets one frontmatter line `bus_ref: <request id>@<requester key>` (needs `bus_ref` on the lint allowlist, `repo-conventions/scripts/lint_tasks.py:20-34`; the allowlist change ships and merges before any task carries the key, because an older lint run fails the changed file otherwise)
  - a job with no task carries it on its ledger row (`ledger.sh start ... --bus-ref`, beside `--task`, `hud/scripts/ledger.sh:551`); `status-event` accepts either a task id or a ledger row
  - nothing is linked automatically: the receiving session links it when the user turns the request into a task or job
- **Who writes an event**: the session that makes the transition (`/drive` claim, merge, close; `/task` park or decline) runs `bus.sh status-event <task id|job> <state> [--ref ...]`.
  - It reads the link, checks the rank against the stream, and appends the line under `lock_acquire` on `lock/_status.lock` (a name no profile or session key can take, since keys are `[a-z0-9-]` and never start with an underscore; the existing `_session/lock.sh`): check and append are one atomic step, so two sessions of one profile cannot both write the same (request, state), and a crash cannot leave "recorded but not sent" or the reverse, because the line is the send.
  - A failed write (lock timeout, disk, bus unsafe) is reported on stderr, never blocks the transition, and leaves no record; the next `status-event` call for that state writes it, and a call for a state that already has a line is a no-op. The close step (`close-move.sh`) calls it again for the terminal state, which is the retry for a failed `done`.
- **Anti-bounce rules**:
  - a status event never produces an event: nothing reads the stream except `deliver` (display) and `request show`; no hook reacts to an event
  - at most one line per (request, state) and at most four per request (`accepted`, `in-progress`, one terminal state, `released`), enforced by the writer under the lock and re-checked by the reader
  - information only: the block says "information only, no reply is expected" and `bus/SKILL.md` section 3 gets "never offer a reply to a status block"
  - every field is validated: `state` from the fixed list, `ref` against `T<id>`, `PR #<n>` or a semver, `req` a note id the reader sent (found in its inbox or archives) or, once that note is gone, an id whose stored `to` equals the requester key (every line also carries `to`), `by` the profile the request went to, compared at profile level when the request note is still there (a renamed or reused session label does not matter); anything else is ignored, not shown
  - free text from the sender is never displayed: the line is rendered from `state` and `ref` by the reader
- **Requester view**: `bus.sh request list` and `request show <id>` fold the request note, its receipts and its events into one timeline (`queued 12:01 -> delivered 12:03 -> accepted T... 12:20 -> done PR #521 13:40`); `info` adds `open_requests`; the HUD cell may show an open count. Read-only, derived from files that exist.
- **Receiving side sees the kind**: the delivery wrapper gains `kind="request"` on a request note (`bus.sh:455`) and the header adds one line: "This is a request: if your user turns it into a task, record the link (`bus_ref`) so status can flow back; do nothing else." The model still acts only on its user's word.
- **Versions**: an older receiver ignores `kind` and shows the request as a plain note and writes no events, so the requester sees `delivered` and nothing more (stated in `bus/SKILL.md`). An older requester has no reader for the stream and sees nothing: no stray "reply?" offers, no loops.
- **Alternatives rejected**:
  - A probe or ping after the note: owner chose receipts (d250); a ping is itself a message that needs an answer, which is the bounce this design avoids.
  - Status events as inbox notes with `kind: status`: they would wake an idle requester for a model turn, pass through `allow_from` (silently dropped when the receiver is not admitted), wear the "another agent's words" wrapper and need a thread-override rule; the stream keeps the receipts guarantees and fewer moving parts. This is decision D7.
  - A separate request registry file: a second source of truth to keep in step with the inbox, receipts, task and stream; those already carry every fact.
  - A new id (UUID or counter) per request: the ULID note id is unique, sortable and already known to both sides.
  - A `status-sent` log beside the stream: check-then-send-then-append races across sessions; making the stream line the send removes the race.
  - Events driven by the receiver's prompt text: puts the lifecycle on prose the model may or may not write; the transitions that matter (claim, merge, close) already happen in scripts.

## Failure cases

- **Receiver idle or closed**: the request shows `queued`, then `queued 5h, not picked up` (receipts); no event can exist and none is guessed.
- **Receiver never links the request**: no events; the requester sees `delivered` only, which is the true state: seen, nobody took it.
- **Requester session gone or its label renamed**: events wait in the stream under the requester key; any session of the requester profile sees them with `request show`, and the label's next session sees the block at its prompt. A label re-registered by a different session receives them, exactly as notes do today (accepted).
- **Writer cannot write** (lock timeout, bus unsafe, full disk): the transition goes ahead; the event is missing until the next `status-event` call; `request show` on the receiving side lists linked tasks whose latest state has no line.
- **Race or reorder**: `done` and `aborted` at once: the first line under the lock wins and the second call is a no-op; a lower rank arriving after a higher one is ignored by the reader.
- **Retention**: stream files are pruned by date with the archives (14 days). A request note older than that is gone, so `request list` forgets it; the events of a long task are written when they happen, so the final state still lands, and `request show` can print a timeline from the stream alone (`request note expired`).
- **Forged or odd lines**: same-user files, so a forgery can only mislead the requester about its own request; field validation and the profile-level address check limit it to a wrong state label, never an action or text.
- **Note dropped by the receiver's `allow_from`**: no receipt and no events; the request stays `queued` and then late, which is the signal that it never arrived.
- **Receiver dies mid-task**: the last state stays (for example `in-progress`) with no end; the requester's own limit for "no news" is the same warning hours as `queued` (D5), derived at display time (`in-progress since 2 days`), never sent.
- **Two sessions of one profile both accept**: the first line wins under the lock; the second `accepted` is a no-op and that session sees it from the command's output.
- **Task reopened or request resent**: see the state machine; a resent request is a new request with a new id, by design.
- **Batching**: the stream has its own cap per prompt (10 blocks), independent of the inbox `BUS_MAX_NOTES`.

## Decisions for the owner

- **D1. Automatic status writing.** `bus/SKILL.md:38` forbids sending without the user's word. A stream line is not a send to a session, but it is still an automatic message to another profile. Recommendation: allow it only for a request the owner's side linked to a task or job, one line per state, fields only, never free text. (Alternative: ask "record status?" at each transition: safe, but defeats "the requester can get updates".)
- **D2. Request id = the request note's id.** Recommendation: yes. (Alternative: a short id the sender types, easier to quote in chat, but a second id to keep unique.)
- **D3. `bus_ref` as a task frontmatter key** (one lint allowlist entry, merged first) versus a body line `Bus request: ...`. Recommendation: frontmatter, so `/drive`, `/task` and lint read it without parsing prose.
- **D4. `released` link.** The example `released in 7.15.0` needs the release step to emit an event, and releases are the owner's own action. Recommendation: not in the first version; `done` carries the PR link, and `bus.sh status-event <task> released --ref 7.15.0` is a manual command the owner can run after a release.
- **D5. `expired` on the requester side.** Recommendation: derived only (no event), warning hours as today (4), no automatic escalation.
- **D6. Order of the implementation tasks**, each filed only after this confirmation: (1) `bus_ref` on the lint allowlist and the ledger flag; (2) the stream, writer, `status-event` and tests; (3) the `deliver` block, `request list|show`, `info` and HUD; (4) the `/drive` and `/task` hooks; (5) optional `released`.
- **D7. Status channel: non-waking stream (recommended) or inbox notes.** The stream never wakes an idle requester, skips `allow_from`, and cannot be answered; the cost is that the requester sees an event at its next prompt (or via `request show`), not the moment it happens. Inbox notes would wake it at once but bring the loop and filter risks listed under the rejected alternatives. If you want an immediate wake for terminal states only, that is a small addition on top of the stream.

## Test plan

- [x] The design cites its anchors (`_bus/bus.sh`, `bus/SKILL.md`, `lint_tasks.py`, `ledger.sh`) and each is verified on `main` (read, not run; no code changes).
- [ ] Owner reads the decisions D1 to D7 and confirms or amends them (external; the only open item).
- [ ] After confirmation: the implementation tasks of D6 are filed, each with its own bats tests (the receipts tests in `tests/bus_receipts.bats` are the pattern).

## Done criteria

- [x] A design doc with message fields, state machine, id linkage, dedupe and anti-bounce rules and failure cases is written (sections Solution and Failure cases; fields anchored at `_bus/bus.sh:842`).
- [ ] The owner has confirmed or amended D1 to D7 (external, unverified: this task stays open until then; D1 changes the rule at `bus/SKILL.md:38`).
- [ ] Implementation tasks filed after the confirmation, none before (external; named in D6, tests follow `tests/bus_receipts.bats`).

## Skills invoked

- Design: written by `/drive` Phase 2 from `repo-conventions/templates/design-doc.md`, docs-class (no TDD, no probe).
