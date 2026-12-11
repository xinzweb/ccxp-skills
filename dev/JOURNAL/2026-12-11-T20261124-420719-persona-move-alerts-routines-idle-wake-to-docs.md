---
status: Done
estimation: 1
blocks: [T20261124-315192]
blocked-by: T20261124-147908
source: owner request 2026-11-24 (decision d155), epic E2
related: [T20261124-147908]
description: Replace the persona's Slack alerts, Routines due and Idle wake sections with 2 to 4 line pointers to the existing docs and scripts
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261124-420719: Persona move 1: alerts, routines due, idle wake become pointers

## TLDR

- **Type**: chore
- **Problem**: the persona repeats alerts, routines and idle-wake procedure text that already lives in `agent-pairing/*.md`.
- **Solution**: each section becomes a short pointer (trigger plus command); persona-only rules move into the doc first.

## Problem

- Persona sections "Slack alerts check" 1345 B, "Routines due" 1011 B, "Idle wake" 471 B (`agent-pairing/assets/ccxp-agent.md:60-70` before the change; verified with `retro/scripts/persona-review.sh size`, persona 44997 B).
- The persona is loaded every session; `tests/agent_pairing.bats` guards it under 45000 B (3 B headroom) and 48500 B.
- Epic E2, owner decision d155.

## Context

- Chore: the friction is persona size on every turn; docs `alerts.md`, `rituals.md`, `idle-wake.md` already carry the procedures (verified by reading them).
- Persona-only rules found (verified by diff of old text against the docs):
  - alerts: exit 3 says so once and skips; `slack_read_thread` only when needed; isolation per "Jobs that could collide"; never re-dispatch a `ts` that `plan` did not print as `dispatch`; `next` lines under Next.
  - routines: worktree isolation, `CCXP_CRON_MODE=1`, attempts cap check with release, pre-authorization and `## Authorization`, `every:` routines never claimed.
  - idle wake: none (all in `idle-wake.md`).

## Solution

- Move the persona-only rules into `agent-pairing/alerts.md` and a new "Dispatching a claim" section of `agent-pairing/rituals.md`.
- Add the sentence that `-` in `alerts.tsv` means an empty run id or workflow (`alerts.md`, Record bullet).
- Cut the three persona sections to 2-4 lines: trigger, command, doc pointer.
- Alternatives rejected:
  - Leave as is: persona keeps drifting from the docs (two copies).
  - Move the rules into the scripts: they are dispatcher judgment, not script output.
- Pointers resolve under `<plugin-dir>/agent-pairing/` like the existing pointers; the refresh hook copies the persona only (`persona-refresh.md`), docs ship with the plugin.

## Test plan

- [x] `bats tests/agent_pairing.bats` (new test "short pointers; every moved rule is in the doc", old greps repointed to the docs).
- [x] `bats tests/alerts_due.bats tests/idle_wake.bats tests/routine_due.bats tests/ritual_due.bats tests/distill.bats`.
- [x] `bash retro/scripts/persona-review.sh size` before 44997 B, after 43638 B.

## Done criteria

- [x] Persona at most 46500 B: `tests/agent_pairing.bats` new test (`-lt 46500`); 43638 B.
- [x] Each section under 900 B and every moved rule present in the doc: same test, greps on `alerts.md`, `rituals.md`, `idle-wake.md`.
- [x] `-` meaning documented: `agent-pairing/alerts.md` Record bullet.
- [x] `bats tests/agent_pairing.bats` green.

## Closed (2026-12-11)

- Shipped in **PR #169**; persona 44997 B to 43638 B (`persona-review.sh size`), cap test 46500.
- Met: all done criteria; related bats files green (agent_pairing, alerts_due, idle_wake, routine_due, ritual_due, distill).
- Pointers resolve under `<plugin-dir>/agent-pairing/` like existing pointers; not exercised against an installed copy.
- No follow-up tasks filed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (bats test added alongside)
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review
