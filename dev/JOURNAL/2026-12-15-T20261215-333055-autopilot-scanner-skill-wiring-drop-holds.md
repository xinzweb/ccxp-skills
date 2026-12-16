---
status: Done
estimation: 2
depends_on: [T20261215-145872, T20261215-298278]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot/SKILL.md, parallel.md and dispatch-prompt.md run the scanner loop; hold-add, holds, release, holds-check, prune and hold-report are removed; holds are dropped on the next write
claimed_by:
claimed_role:
claimed_session:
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

- [x] `tests/autopilot_state.bats`: the removed commands are unknown, a running loop drops `holds` on its next write, `final-report` shows stalled visits, `top`/`pickable` no longer exclude held ids (tests "removed: ...", "holds: an old file's holds ...", "final-report: stalled visits ...", "top and pickable: ...").
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [x] No hold surface left: `tests/autopilot_state.bats` ("removed: ..." tests grep the script for the six commands, `_ap_held` and `_ap_hold_`), `autopilot/scripts/autopilot-state.sh`.
- [x] "held by autopilot" and hold wording gone from the skill text: `grep -rniE "held by autopilot|hold-add|hold-report" autopilot drive tests/autopilot_state.bats` empty except the tests that assert the commands are gone; the whole-tree grep is S5's and the umbrella's final check.
- [x] `claude plugin validate .` shows zero warnings (`Validation passed`).

## Closed (2026-12-15)

- Shipped in **PR #571** (claim PR #570): the autopilot skill now runs the scanner loop (`autopilot/SKILL.md` Phases 2 to 4 and the new "The scanner loop" section of `autopilot/parallel.md`: `next-visit`, `task-ready.sh`, `probe-decision`, `visit`, `lap-end`, the `drift` check at an idle lap, the post-cycle snapshot); `autopilot-state.sh` lost `hold-add`, `holds`, `release`, `holds-check`, `prune`, `hold-report`, `_ap_held`, the hold readers of `top`/`pickable` and the `held` delay; `_ap_update` and `_ap_fresh` drop `holds`; `report` and `final-report` list stalled visits with their last probe time; `autopilot/dispatch-prompt.md` says the dispatcher records the visit and teaches the `[probe]` mark.
- Met: every done criterion above. `tests/autopilot_state.bats` 217 tests green, plus `ap_data`, `autopilot_binding`, `autopilot_quota_steer`, `job_gates`, `migrate_autopilot_data`, `drive`, `skill_review_regressions`, `hud_data`, `persona_check`, `agent_pairing`, `idle_wake`, `single_skill_rules`, `skill_script_contract`, `lint-docs`, `readme_skill_count`; the skill score ratchet holds (`autopilot` 88, as baseline); the new tests were run red against the old script first (6 of 8).
- Deviation, one addition: `visit <id> stalled "<reason>" <snapshot> --unchanged`. The parent design says a `probe-decision` skip is recorded with `visit`; a plain `visit` stores the current time, so a task skipped as "unchanged" every lap would never reach the `probe_recheck_hours` bound (the clock restarts each lap), and a `not-ready` record would make the next lap dispatch at once. `--unchanged` marks the task visited and moves the cursor but keeps the stalled entry as it is.
- Caller check before removing the commands: no skill, hook, HUD script, doc, test or manifest outside `autopilot/` calls or advertises them. The HUD reads the state file's `.holds` key directly (`hud/scripts/hud-lib.sh`, `hud/scripts/hud-trend.sh`): with the key gone it reads 0 (S5 removes `apholds`). Internal helper commands, so no `upgrades.md` or `dev/DEPRECATIONS.md` row (parent decision 6).
- Review: the first independent review found three real problems, all fixed with tests or doc assertions: `visit --unchanged` on an id absent from the log emptied the whole `visit_log` (a jq precedence slip), an empty `--urgent` walk had no exit in the loop text (it could reach `lap-end`, which reads all tiers), and an empty snapshot was dropped when passed unquoted. The second found that an unreadable queue ended the turn with no wake armed (now `wake 600 "queue unreadable"` plus `ScheduleWakeup`), plus two wording slips in `SKILL.md` (which scanner keys survive `off`/`start`, which ids `plan` names).
- Quality regression (design_score): the task file was written short at the split (71 against the previous record's 78; it passes the 70 threshold, and the design lives in the parent's merged section); no code-quality metric regressed.
- Not here (by design): the HUD (S5 `T20261215-267511`), `/drive`, `task-ready.sh`, the persona file. The installed plugin keeps the old skill text until a release and `/plugin` update, so nothing here changes the live loop.
- Follow-up: `T20261215-163390` (drive/SKILL.md lines 26 and 38 still say holds; out of scope here).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no skill call; tests were edited with the code and checked red against the old script (6 of 8 new tests failed there)
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 (pre-pr) + /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR review comment
