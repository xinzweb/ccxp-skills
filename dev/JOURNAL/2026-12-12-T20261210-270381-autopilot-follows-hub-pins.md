---
status: Done
estimation: 3
source: owner decisions d234-d237, 2026-12-10 (hub queue research, job 1913); phase 3 of 3
description: member-repo autopilot picks a pinned task of its own repo first, then its own queue
depends_on: [T20261210-756563]
---

# T20261210-270381: Member-repo autopilot follows hub pins

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Phase 3 of 3. Needs the `dev/HUB.md` format and reader from [T20261210-756563](T20261210-756563-hub-file-and-todo-hub-command.md); pin editing from [T20261210-433758](T20261210-433758-hub-hud-cell-and-pin-helpers.md) is how pins change, not a prerequisite.
- Owner (d237): "autopilot can follow those pins"; pins can be changed by "anybody through a PR" in the hub repo.
- Owner (d234): "synxdb-team, will be the one repo rules all repos" and "one view of everything, and ranking them."
- Owner (d235): unpinned tasks are ranked "by task id, e.g. the time of creation and the random ID, i.e. if the tasks opened within the same date, then they can be executed in random order." Pins are the only override.
- Owner (d236): members are "only repos finished migration (i.e. with queue.md)"; "synx-skills is" a member, "ccxp-skills is not". A non-member repo's autopilot ignores the hub.
- Wanted behaviour:
  - Each member repo's autopilot still runs in its own repo and claims there; no cross-repo clone and `DRIVE_STRICT_CLONE` stays untouched (research r1913 phase 3).
  - Before its own queue it reads the hub's pins from the hub `origin/<default>` and picks the first pin that names its own repo and is eligible (open, ungated, unclaimed, not held); otherwise it falls back to its own queue order (tier, then `queue.md`).
  - Hub unreachable, `HUB.md` missing or repo not a member: silently fall back to today's behaviour.
- Touch points to start from: `autopilot/SKILL.md` Phase 3, `autopilot/scripts/autopilot-state.sh` (eligible and tier cursor), `todo-next.sh --skip-gated --ids`.
- Done looks like: BATS for the pin-first pick and every fallback, docs in `autopilot/SKILL.md` and `todo/SKILL.md`, a release.

## Outcome

- Shipped in PR #281: `todo/scripts/hub-pins.sh` plus a pins-first step in `autopilot-state.sh top`; hub named by `AUTOPILOT_HUB_DIR` or the config string key `hub` (opt-in, unset = today's order).
- Pins only reorder: held, in-flight, claimed, gated, closed tasks are passed over; `pickable` and `eligible` unchanged. Non-member, missing hub, `HUB.md` or origin ref: silent fallback.
- Tests: `tests/autopilot_state.bats` (8 hub-pin cases, fixture hubs in temp dirs). Docs: `autopilot/SKILL.md`, `todo/hub.md`.
- Not done here: the release (owner-gated, no version bump in an autopilot cycle).
- Known limit: the 5 s bound needs `timeout` or `gtimeout`; the read is local git only.
