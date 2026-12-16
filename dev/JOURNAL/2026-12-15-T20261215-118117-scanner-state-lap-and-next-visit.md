---
status: Done
estimation: 2
depends_on: [T20261215-142642]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot-state.sh gained the scanner: visit_log and lap state, next-visit (tiers, cursor, foreign skip, no --skip-gated), visit, lap-end; old state files still read
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-118117: Scanner state: visit_log, lap, next-visit, visit, lap-end

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: autopilot-state.sh gains the scanner: visit_log and lap state, next-visit (tiers, cursor, foreign skip, no --skip-gated), visit, lap-end; old state files still read

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: an old state file with `holds` and `cursors` must still read, and nothing is renamed or removed that a caller types.

## Solution

- State keys `visit_log` (`{id: {at, verdict advanced|stalled|not-ready, reason, snapshot}}`) and `lap` (`{n, started_at, visited, progress}`), additive; `_ap_fresh` carries `visit_log` across `off` and `start`; pruned of ids that left `dev/TODO`.
- `next-visit [root] [--urgent]`, `visit <id> <verdict> "<reason>" <snapshot>`, `lap-end` as in the parent design section "The scanner". `next-visit` lists with `todo-next.sh --ids` without `--skip-gated`, skips a foreign `target-repo` by rule, replaces a task with open dependencies by its first free leaf, keeps hub pins first.
- Compat: the hold commands, `top`, `pickable` and `cursors` keep working untouched; an old file with `holds`, `cursors` and the retired `visits` still reads, and `visit_log` survives every `_ap_update`.
- Header usage text in `autopilot-state.sh` documents the new commands.

## Context

- Parent design: `T20261215-188784`, section "The scanner" (state, commands, `next-visit` without `--skip-gated`) and Decision 4 (foreign repo skipped in `next-visit` only); verified by reading it on `main` (PR #555).
- Built on `drive/scripts/task-ready.sh` (S1, PRs #558 and #559): it is the one readiness gate, so `next-visit` lists with `todo-next.sh --ids` and no `--skip-gated`; verified in `todo/scripts/todo-next.sh:143` (`--ids` prints before the peer-claim check).
- Not in this task: `probe-decision`, `record probed`, the cap and `probe_recheck_hours` (S3b `T20261215-298278`), the skill wiring and hold removal (S4 `T20261215-333055`), the HUD (S5). The new commands are additive and unused until S4.

## Root cause

- The hold list lives in the same state file as the cursor and says "skip until a condition": `ap-top` passes over every held id (`autopilot/scripts/autopilot-state.sh:1109`, `_ap_exclude`), so a task is skipped long after it could move.
- The state writer deletes the retired `visits` key from every write (`_ap_update`, line 391), so the scanner's log needs a new key, `visit_log`, and `_ap_fresh` (line 404) must carry it across `off` and `start` as it carries `holds` and `cursors`.
- Introduced by T20261124-340374 (holds) and T20261124-670976 (cursors), deliberate at the time (d152, d156); the owner reversed the holds half on 2026-12-15.

## Test plan

- [x] `tests/autopilot_state.bats:2020-2310` (fixture state and repo via `mktemp -d`, `AUTOPILOT_STATE_FILE` set): cursor wrap and lap detection, a busy slot keeps the lap open, `lap-end` idle/continue with `lap.progress` seeded directly in the fixture (the `record progress` path is S3b), foreign repo skipped, gated task still visited, old-state compat, `visit_log` survives writes and an `off`/`start`.
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Alternatives considered and rejected

- Extend `ap-top` with a scanner mode: rejected, `top` and `pickable` must keep their behavior for the installed loop until S4 (the task's compatibility rule); a separate `ap-next-visit` costs about 40 duplicated lines and changes nothing existing.
- Put `visits` back as the log key: rejected, `_ap_update` deletes `visits` from every write and an old file's `visits` has another shape (a counter); the key is `visit_log`.
- Foreign-repo check inside `task-ready.sh`: rejected by the parent design (Decision 4), an explicit `/drive` of such a task takes the cross-repo route.
- Skip a task with a peer claim in `next-visit`: rejected, the readiness script already says `NOT-READY claimed by a live session` and the visit log records it; skipping would hide the revisit.

## Decisions made while implementing

- `lap-end` takes the state lock for its busy re-check, progress read and write (`_ap_update` honors `AP_LOCK_HELD`); a missing `dev/TODO/queue.md` is an error for `next-visit` (exit 3) and keeps the lap open in `lap-end`, never an empty lap; an empty `dev/TODO` never prunes `visit_log`.
- `lap-end` called early prints `busy` (a slot is running) or `open <id>` (next-visit still has one), exits 1 and writes nothing; the parent text only fixes the idle/continue outputs.
- `visit <id> advanced ...` also sets `lap.progress`, so a lap with an advanced visit never idles even before S3b wires `record progress` to the same flag (it is the same fact; S3b may still set it from `record`).
- A foreign check needs this clone's origin repo: with no origin remote the own repo is unknown and nothing is called foreign (fail open, like the readiness script).
- `task-ready.sh` leaves remote branches ending in `-claim` or `-release` out of its snapshot digest (friction note from S2): documented in the `visit` usage text (`autopilot/scripts/autopilot-state.sh`, header), no change to `task-ready.sh`; the caller passes the digest taken after the cycle's claim release.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | 391-404 | `_ap_update` (drops `visits`), `_ap_fresh` (carries `visit_log`) |
| `autopilot/scripts/autopilot-state.sh` | 1190-1308 | `_ap_foreign`, `ap-next-visit`, `ap-visit`, `ap-lap-end` |
| `autopilot/scripts/autopilot-state.sh` | 1069, 1109 | `_ap_rotate` (reused), `ap-top` (untouched) |
| `tests/autopilot_state.bats` | 2012-2310 | the scanner tests; the retired-commands test no longer lists `visit` |
| `drive/scripts/task-ready.sh` | 31-34, 155-159 | snapshot digest the caller passes to `visit` |

## Done criteria

- [x] The scanner walk works: `tests/autopilot_state.bats:2020-2136` (`next-visit`, `visit`, `lap-end` tests, "next-visit: tiers" to "visit and lap-end without a state file").
- [x] Foreign repo skipped by rule: `tests/autopilot_state.bats:2137` ("a task whose target-repo names another repo is skipped by rule").
- [x] Old state files still read: `tests/autopilot_state.bats:2216` ("an old file with holds, cursors and the retired visits still reads") and `:2297` (existing commands untouched).
- [x] `claude plugin validate .` shows zero warnings: command output at close (`Validation passed`, no warning lines).

## Closed (2026-12-15)

- Shipped in **PR #564** (claim PR #563): `visit_log` and `lap` state, `next-visit`, `visit` and `lap-end` in `autopilot/scripts/autopilot-state.sh`, 19 new tests in `tests/autopilot_state.bats` and one edited (202 in the suite, all green in CI), header usage text.
- Met: every done criterion above; `claude plugin validate .` printed `Validation passed` with no warning lines; design-score 76.
- Review: a first independent review (read in the run, not posted on the PR) found issues that were fixed before merge (lap-end lock, missing queue, prune guards); the second review is on PR #564 (clean, three low notes answered there).
- Quality regression (shellcheck_warning,shellcheck_info,file_loc): the two shellcheck warnings (SC2088 in `_ap_hub_dir`, SC2054 in `ap-top`) are in code this PR does not touch, and the probe's deltas for this record equal the previous task's record exactly, so they look like a baseline artifact of the probe; the info notes are mostly SC2016 (jq in single quotes, the file's style) plus a few SC1091 and SC2015; `file_loc` grows because 19 tests and three commands live in two existing files.
- Not in this task: `probe-decision`, `record probed`, the cap and `probe_recheck_hours` (S3b `T20261215-298278`), the skill wiring and hold removal (S4 `T20261215-333055`), the HUD (S5). The new commands are additive and unused until S4.

## Root cause

- The hold list lives in the same state file as the cursor and says "skip until a condition": `ap-top` passes over every held id (`autopilot/scripts/autopilot-state.sh:1109`, `_ap_exclude`), so a task is skipped long after it could move.
- The state writer deletes the retired `visits` key from every write (`_ap_update`, line 391), so the scanner's log needs a new key, `visit_log`, and `_ap_fresh` (line 404) must carry it across `off` and `start` as it carries `holds` and `cursors`.
- Introduced by T20261124-340374 (holds) and T20261124-670976 (cursors), deliberate at the time (d152, d156); the owner reversed the holds half on 2026-12-15.

## Test plan

- [x] `tests/autopilot_state.bats:2020-2310` (fixture state and repo via `mktemp -d`, `AUTOPILOT_STATE_FILE` set): cursor wrap and lap detection, a busy slot keeps the lap open, `lap-end` idle/continue with `lap.progress` seeded directly in the fixture (the `record progress` path is S3b), foreign repo skipped, gated task still visited, old-state compat, `visit_log` survives writes and an `off`/`start`.
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Alternatives considered and rejected

- Extend `ap-top` with a scanner mode: rejected, `top` and `pickable` must keep their behavior for the installed loop until S4 (the task's compatibility rule); a separate `ap-next-visit` costs about 40 duplicated lines and changes nothing existing.
- Put `visits` back as the log key: rejected, `_ap_update` deletes `visits` from every write and an old file's `visits` has another shape (a counter); the key is `visit_log`.
- Foreign-repo check inside `task-ready.sh`: rejected by the parent design (Decision 4), an explicit `/drive` of such a task takes the cross-repo route.
- Skip a task with a peer claim in `next-visit`: rejected, the readiness script already says `NOT-READY claimed by a live session` and the visit log records it; skipping would hide the revisit.

## Decisions made while implementing

- `lap-end` takes the state lock for its busy re-check, progress read and write (`_ap_update` honors `AP_LOCK_HELD`); a missing `dev/TODO/queue.md` is an error for `next-visit` (exit 3) and keeps the lap open in `lap-end`, never an empty lap; an empty `dev/TODO` never prunes `visit_log`.
- `lap-end` called early prints `busy` (a slot is running) or `open <id>` (next-visit still has one), exits 1 and writes nothing; the parent text only fixes the idle/continue outputs.
- `visit <id> advanced ...` also sets `lap.progress`, so a lap with an advanced visit never idles even before S3b wires `record progress` to the same flag (it is the same fact; S3b may still set it from `record`).
- A foreign check needs this clone's origin repo: with no origin remote the own repo is unknown and nothing is called foreign (fail open, like the readiness script).
- `task-ready.sh` leaves remote branches ending in `-claim` or `-release` out of its snapshot digest (friction note from S2): documented in the `visit` usage text (`autopilot/scripts/autopilot-state.sh`, header), no change to `task-ready.sh`; the caller passes the digest taken after the cycle's claim release.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | 391-404 | `_ap_update` (drops `visits`), `_ap_fresh` (carries `visit_log`) |
| `autopilot/scripts/autopilot-state.sh` | 1190-1308 | `_ap_foreign`, `ap-next-visit`, `ap-visit`, `ap-lap-end` |
| `autopilot/scripts/autopilot-state.sh` | 1069, 1109 | `_ap_rotate` (reused), `ap-top` (untouched) |
| `tests/autopilot_state.bats` | 2012-2310 | the scanner tests; the retired-commands test no longer lists `visit` |
| `drive/scripts/task-ready.sh` | 31-34, 155-159 | snapshot digest the caller passes to `visit` |

## Done criteria

- [x] The scanner walk works: `tests/autopilot_state.bats:2020-2136` (`next-visit`, `visit`, `lap-end` tests, "next-visit: tiers" to "visit and lap-end without a state file").
- [x] Foreign repo skipped by rule: `tests/autopilot_state.bats:2137` ("a task whose target-repo names another repo is skipped by rule").
- [x] Old state files still read: `tests/autopilot_state.bats:2216` ("an old file with holds, cursors and the retired visits still reads") and `:2297` (existing commands untouched).
- [x] `claude plugin validate .` shows zero warnings: command output at close (`Validation passed`, no warning lines).

## Closed (2026-12-15)

- Shipped in **PR #564** (claim PR #563): `visit_log` and `lap` state, `next-visit`, `visit` and `lap-end` in `autopilot/scripts/autopilot-state.sh`, 19 new tests in `tests/autopilot_state.bats` and one edited (202 in the suite, all green in CI), header usage text.
- Met: every done criterion above; `claude plugin validate .` printed `Validation passed` with no warning lines; design-score 76; two independent reviews, the first one's findings fixed before merge (lap-end lock, unreadable queue, prune guards).
- Quality regression (shellcheck_warning,shellcheck_info,file_loc): the two shellcheck warnings (SC2088, SC2054) already exist in the unchanged `_ap_hub_dir` and `ap-top` code, the probe just has no earlier baseline for this file; the info notes are the same `SC2016` jq-in-single-quotes style the file already uses; `file_loc` grows because 19 tests and three commands live in two existing files.
- Not in this task (by design): `probe-decision`, `record probed`, the cap and `probe_recheck_hours` (S3b `T20261215-298278`), the skill wiring and hold removal (S4 `T20261215-333055`), the HUD (S5). The new commands are additive and unused until S4.
- Follow-up: none filed; `task-ready.sh` friction note (claim and release branches left out of the digest) is documented in the `visit` usage text.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class (tests written first, red confirmed)
- Verification (`ccxp-skills:verification-before-completion`): yes, via the pre-merge gate and fresh test runs (Phase 3.6 + 7.0 + /address-pr gate)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, findings of the first review were fixed directly; the second review's low notes were answered in its PR comment
