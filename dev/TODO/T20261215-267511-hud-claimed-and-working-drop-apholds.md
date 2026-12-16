---
status: In Progress
estimation: 2
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: the AUTOPILOT row shows working (busy slots) and claimed (autopilot clones claims) separately; apholds and the words held by autopilot are removed from the HUD, README, HELP and types
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-267511: HUD: show claimed and working separately, drop apholds and "held by autopilot"

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: the AUTOPILOT row shows working (busy slots) and claimed (autopilot clones claims) separately; apholds and the words held by autopilot are removed from the HUD, README, HELP and types

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: an old state file with `holds` must still read (the key is ignored); no skill, alias or command is renamed or removed.

## Solution

- `hud/model.ts` AUTOPILOT progress row (lines around 1737-1743) and the parser (line 215): `working N, claimed M` from the state file `slots` and a new `apclaimed` count; remove `apholds`.
- `hud/scripts/hud-data.sh`, `hud/scripts/hud-lib.sh`, `types/index.d.ts`, `hud/README.md`, `hud/HELP.md`, `hud/pure.test.ts`, `tests/hud_*.bats`: drop `apholds` and "held by autopilot"; settle how the dispatch clones claimant ids are read; the existing queue-cell `claimed` bucket (other sessions) keeps its name and meaning.
- The history log gains the outcome `probed` (T20261215-298278, not a cycle, as `autopilot-state.sh stats` counts it): `hud/scripts/hud-trend.sh` `ht-ap-series` must leave it out of `cycles` like `capped`, and `hud/scripts/hud-lib.sh` (last-outcome prefix) must not show it as running; tests for both.
- Tolerates the old state shape (an old `holds` key is ignored; a missing `visit_log` shows nothing).

## Test plan

- [ ] `hud/pure.test.ts`: claimed and working shown separately, no hold wording. `tests/hud_data.bats`, `tests/hud_lib.bats`, `tests/hud_queue_source.bats`, `tests/hud_help.bats`: updated expectations, `apclaimed` computed.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] Claimed and working shown separately: `hud/pure.test.ts`, `tests/hud_data.bats`.
- [ ] No "held by autopilot" or `apholds` outside `dev/`: `grep -rn "held by autopilot\|apholds" --exclude-dir=dev --exclude-dir=.git .` empty.
- [ ] `claude plugin validate .` shows zero warnings.
