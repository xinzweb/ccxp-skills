---
status: In Progress
estimation: 2
depends_on: [T20261215-145872, T20261215-298278]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot/SKILL.md, parallel.md and dispatch-prompt.md run the scanner loop; hold-add, holds, release, holds-check, prune and hold-report are removed; holds are dropped on the next write
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-333055: Autopilot skill wiring: switch the loop to the scanner and remove the hold surface

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: autopilot/SKILL.md, parallel.md and dispatch-prompt.md run the scanner loop; hold-add, holds, release, holds-check, prune and hold-report are removed; holds are dropped on the next write

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: an old state file with `holds` and `cursors` must still read. The removed `hold-add`, `holds`, `release`, `holds-check`, `prune` and `hold-report` are internal helper subcommands called only by `autopilot/SKILL.md`, not skill, alias or verb names (parent decision 6), so no deprecation row.

## Solution

- `autopilot/SKILL.md` Phase 3 and 4 and `autopilot/parallel.md`: the per-wake loop (`next-visit`, `task-ready.sh`, `probe-decision`, `visit`, `lap-end`, the old `drift` check at an idle lap), the post-cycle `task-ready.sh` snapshot passed to `visit`; no "hold" wording.
- Remove `hold-add`, `holds`, `release`, `holds-check`, `prune`, `hold-report`, `_ap_held` and the hold readers from `top` and `pickable`; `_ap_update` strips `holds` on every write (next to `visits` and `parked`); `final-report` lists stalled visits with their last probe time.
- `autopilot/dispatch-prompt.md`: "the dispatcher holds the task" becomes "the dispatcher records the visit", and the `[probe]` mark is part of the report format.

## Test plan

- [ ] `tests/autopilot_state.bats`: the removed commands are unknown, a running loop drops `holds` on its next write, `final-report` shows stalled visits, `top`/`pickable` no longer exclude held ids.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [ ] No hold surface left: `tests/autopilot_state.bats`, `autopilot/scripts/autopilot-state.sh`.
- [ ] "held by autopilot" and hold wording gone from the skill text: `grep -rniE "held by autopilot|hold-add|hold-report" autopilot drive tests/autopilot_state.bats` empty except the tests that assert the commands are gone; the whole-tree grep is S5's and the umbrella's final check.
- [ ] `claude plugin validate .` shows zero warnings.
