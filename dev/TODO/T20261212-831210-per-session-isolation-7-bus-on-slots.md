---
status: In Progress
estimation: 2
depends_on: [T20261212-235218]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 7/7: bus on slots
claimed_by: cc1-9f320372:c226cfbd7267be25
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-831210: per-session isolation 7/7: bus on slots

## TLDR

- **Type**: feature, sub-task 7/7 of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md) (design section 7).
- **Change**: with per-session isolation on, the bus addresses a slot as `<profile>/<label>`; the bare profile name is an error; an unknown label is rejected with nothing written; a known but dead label is queued with a warning.
- **Flag off**: unchanged (`tests/bus_sessions.bats`, `tests/bus.bats`).
- **Deviation (decided here, d85)**: the mailbox stays `inbox/<profile>.<label>.jsonl` in the bus tree, not inside `ccxp-sessions/<label>/`.

## Problem

- **Type**: feature (sub-task of the parent above)
- Parent design: "Proposed sub-tasks" row 7 and sections 7 and 8; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- T20261211-135660 (several sessions per profile, merged as d89f82f) already gives `profile/label` addresses and per-session mailboxes; what is missing is the section 7 rules, because it still lets a bare name reach "the oldest live session" and queues silently to a dead label (`_bus/bus.sh` `bus_cmd_send`, verified at origin/main 3b81dfb).
- Depends on sub-task 1 (T20261212-235218, merged): `session.sh isolation status` is the switch.

## Solution

- `bus_isolation_on` (`_bus/bus.sh`) asks `session.sh isolation status`; every new rule is gated on it, so flag off stays byte-identical (parent section 8).
- `bus_cmd_send`, flag on:
  - bare `--to <profile>` where that profile has session records: exit 3, "not an address", live `profile/label` list, nothing written. A profile without session records (older plugin copy) keeps its bare name.
  - unknown label: exit 3, "nothing written", live addresses listed.
  - known label whose pid is gone: queued, stderr warning "not live, queued"; the existing takeover in `bus_claim_session` delivers it when a session registers that label; retention expires it.
- Unique names and the "label held by a live pid" guard already come from the registry and `bus_claim_session` (unchanged).
- Docs: `_bus/README.md`, `dev/docs/cross-account-bus-spec.md` ("Bus on slots"), `bus/SKILL.md`.

### Alternatives rejected

- **Inbox file inside the slot (`ccxp-sessions/<label>/inbox.jsonl`)**: the design's wording, but a sender on another profile would write into the recipient's profile directory, outside the bus tree's permission, ownership and sync-folder checks (`bus_unsafe`), and the cursor, lock, watcher and archive files are all keyed in the bus tree. Kept the per-label mailbox in the bus tree, one per slot (label = slot name, so the mapping is one to one). Revisit only if the bus tree is ever moved per profile.
- **Reject the bare name even with the flag off**: breaks the single-session legacy path and old senders (parent section 8).
- **Check the slot folder at send time**: the sender cannot see the recipient profile's `ccxp-sessions/`; `agents.json` session records are written at register, the same moment as the slot folder, so they answer "known".

## Test plan

- [x] Tests use scratch dirs only (`CCXP_BUS_ROOT`, fake profile dirs under `$BATS_TEST_TMPDIR`, `HOME` redirected); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`: `tests/bus_slots.bats` `setup`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8): `tests/bus_slots.bats` "flag absent ..." plus `tests/bus_sessions.bats`, `tests/bus.bats` unchanged.
- [ ] Related bats files pass locally and CI is green.

## Done criteria

- [x] Bare profile name is an error listing live labels, nothing written: `tests/bus_slots.bats` case 1; `_bus/bus.sh` `bus_cmd_send`.
- [x] `<profile>/<label>` reaches that session only: `tests/bus_slots.bats` case 2.
- [x] Unknown label rejected, nothing written: `tests/bus_slots.bats` case 3.
- [x] Dead label queued with a warning and delivered on re-register: `tests/bus_slots.bats` case 4.
- [x] Unique names (`-2`): `tests/bus_slots.bats` case 6.
- [x] Flag off unchanged: `tests/bus_slots.bats` cases 7 and 8, `tests/bus_sessions.bats`.
- [x] Docs updated: `_bus/README.md` "Per-session isolation on", `dev/docs/cross-account-bus-spec.md` "Bus on slots", `bus/SKILL.md` line 37.

## Closed (2026-12-12)

- Shipped in PR #PR_NUMBER (implementation); claim PR #329.
- Met: every Done criterion above, with the inbox-location deviation recorded under "Alternatives rejected".
- Unverified: a live two-profile run (owner's end-to-end check after the owner runs `migrate-isolation`).
- Follow-ups: none filed; the persona edit stays in the owner's PR #327.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written with the change (code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR and /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
