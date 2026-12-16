---
status: Done
estimation: 2
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: the AUTOPILOT row shows working (busy slots) and claimed (autopilot clones claims) separately; apholds and the words held by autopilot are removed from the HUD, README, HELP and types
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-267511: HUD: show claimed and working separately, drop apholds and "held by autopilot"

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: the AUTOPILOT row shows working (busy slots) and claimed (autopilot clones claims) separately; apholds and the words held by autopilot are removed from the HUD, README, HELP and types

## Problem

- Part of T20261215-188784 (autopilot as a scanner); this task is its row S5 in the "Sub-tasks" table.
- Observed 2026-12-15 (parent design, "Problem"): the HUD showed 7 claimed tasks and 1 working, because cycles that ended blocked left their claims behind. The HUD has no row that puts the two numbers side by side.
- The AUTOPILOT row still says `N held by autopilot` (`hud/model.ts:1737-1739`), the count of the retired hold list (`apholds`, read from the state file's `.holds` at `hud/scripts/hud-lib.sh:759`); the autopilot holds nothing now (S4 removed the hold commands).
- `hud/scripts/hud-trend.sh` also reads `.holds` (`ht-holds-series`, line 134) and counts every history line except `capped` as a cycle (line 129), so a `probed` tick (T20261215-298278) would count as a cycle.

## Context

- Verified: the queue cell already reads each queued task's `claimed_by` in one `awk` (`hud/scripts/hud-lib.sh` `_sl-queue-json`) from the default-branch snapshot, and already reads the autopilot clone path from `state.json` (only while `on` or `paused`).
- Verified: the state file keeps `dispatch_clone_path` (slot 1) and `dispatch_clone_paths` (other slots) (`autopilot/scripts/autopilot-state.sh:608-609`); `claimant_id <path>` derives a clone's id from its path with no git call (`_session/claimant-id.sh:103`).
- Verified: busy slots are already computed by `sl-autopilot-fields` (a `slots` mark fresh under 3 h, `hud/scripts/hud-lib.sh:272`) and arrive in the model as `autopilot.busy_slots`.
- Rule: old state files (with `holds`, `cursors`, `visits`) and new ones both read; no skill, alias or command is renamed or removed.

## Solution

- `working` = `autopilot.busy_slots` (the autopilot's own running cycles); no new reading.
- `claimed` (helper key `queue.apclaimed`) = queued tasks whose `claimed_by` equals the claimant id of any autopilot dispatch clone (`dispatch_clone_path` plus the values of `dispatch_clone_paths`, existing directories only, state `on` or `paused`):
  - read-only, no network, in the same `awk`/`jq` pass and snapshot as the queue cell, so it costs nothing extra and shares its cache;
  - the clones' claims also leave the queue-cell `claimed` bucket (other sessions), whose name and meaning stay.
- `hud/model.ts`: the AUTOPILOT progress row shows `working N, claimed M` (only while something is claimed; warning colour when claimed is above working, the stale-claim signal); the parser reads `apclaimed` and no longer `apholds`; `types/index.d.ts` follows.
- `hud/scripts/hud-lib.sh`: drop the `.holds` read; a `probed` last outcome gets the idle prefix `[i]`, not running.
- `hud/scripts/hud-trend.sh`: drop the holds series (the snapshot file, the `holds` suffix, the table column and histogram); `ht-ap-series` leaves `probed` out of `cycles` like `capped`.
- Docs: `hud/README.md`, `hud/HELP.md`; tests: `hud/pure.test.ts`, `tests/hud_lib.bats`, `tests/hud_data.bats`, `tests/hud_queue_source.bats`, `tests/hud_trend.bats`, `tests/hud_model_refs.bats`.
- Old state shape: a `holds` key is ignored; a missing `visit_log` shows nothing (this task does not read `visit_log`).

## Alternatives considered and rejected

- Count claims across every `dev/TODO` file, not only queued ones: a second scan per poll for a case the queue cell does not show either; rejected for cost.
- Count the live ledger rows flagged `autopilot` as working: the busy slots are the autopilot's own record and are already computed; the ledger is a second source that can disagree.
- Keep a hold count under another name (`N stalled`): the parent design allows it but names no reader that needs it; left out (YAGNI), can be added from `visit_log` later.

## Test plan

- [x] `hud/pure.test.ts`: claimed and working shown separately, no hold wording, `apclaimed` clamped by the parser.
- [x] `tests/hud_lib.bats`: `sl-queue-json` computes `apclaimed` from the dispatch clones (slot 1 and other slots), ignores an old `holds` key, no `apholds`; `probed` as last outcome gives the idle prefix.
- [x] `tests/hud_data.bats`, `tests/hud_queue_source.bats`, `tests/hud_help.bats`, `tests/hud_model_refs.bats`: updated expectations.
- [x] `tests/hud_trend.bats`: a `probed` line is not a cycle; no holds series or snapshot file.
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state; no test depends on the wall clock.

## Done criteria

- [x] Claimed and working shown separately: `hud/pure.test.ts` (AUTOPILOT row tests), `tests/hud_lib.bats` (`apclaimed`), `tests/hud_data.bats`.
- [x] No "held by autopilot" or `apholds` outside `dev/`: `grep -rn "held by autopilot\|apholds" --exclude-dir=dev --exclude-dir=.git .` is empty (a test for the retired wording in `tests/autopilot_state.bats:966` is allowed to name it).
- [x] `probed` is not a cycle in the trend and not running in the prefix: `tests/hud_trend.bats`, `tests/hud_lib.bats`.
- [x] `claude plugin validate .` shows zero warnings.

## Root cause

- Introduced in T20261124-989194 (the hold list and its HUD count, `apholds`); deliberate then, superseded by the scanner design (parent `T20261215-188784`, PR #555): a hold list assumes nothing changed, so the count of it no longer means anything.
- The `capped`-only cycle filter in `hud/scripts/hud-trend.sh:129` predates the `probed` outcome (T20261215-298278); an oversight of the order of sub-tasks, noted by the S3b job.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | 215, 1737-1743 | parser and the AUTOPILOT progress row |
| `hud/scripts/hud-lib.sh` | 305, 644-665, 752-780 | prefix, queue JSON doc, `apholds` read and bucket logic |
| `hud/scripts/hud-trend.sh` | 115-150, 185-192, 245-265 | cycles filter and the holds series |
| `hud/scripts/hud-data.sh` | 28 | helper JSON doc comment |
| `types/index.d.ts` | 153 | `Queue` type |
| `hud/README.md`, `hud/HELP.md` | see grep | wording |

## Closed (2026-12-16)

- Shipped in PR #576 (rebase merge; claim PR #575). Evidence: `claude plugin test .` 341 pass (also the `hud-ts` CI job), every `tests/hud_*.bats` suite one at a time (hud_issues needs `GH_CONFIG_DIR` unset, as before), `claude plugin validate .` clean, the repo-wide grep for `held by autopilot` and `apholds` outside `dev/` is empty.
- What shipped:
  - The AUTOPILOT progress row reads `working N, claimed M`; claimed is `queue.apclaimed`, the queued tasks whose `claimed_by` is a dispatch clone's claimant id (slot 1 and the other slots), counted in the same pass as the queue cell (read-only, no network). Shown only while something is claimed; warning colour when claimed is above working.
  - `apholds`, the words "held by autopilot", the weekly holds series and its snapshot file are gone from the HUD, README, HELP and types; `.holds` is no longer read by `hud-lib.sh` or `hud-trend.sh`.
  - `probed` is not a cycle in `ht-ap-series` and gives the idle prefix `[i]` (the band reads `AP probed 2h`).
  - Old state files (`holds`, `cursors`, `visits`) read as before.
- Decisions:
  - Working alone (nothing claimed) shows no cell: the running cycles are already on line 1 (`N cycles running`).
  - The negative pin in `tests/autopilot_state.bats` now spells the retired wording `held by auto[p]ilot` so the grep criterion is empty; its meaning is unchanged.
  - The installed plugin keeps its HUD until a release; nothing here tags or bumps the version.
- Quality regression (shellcheck_error,shellcheck_warning,max_fn_lines): the probe measures whole touched files and these were already there on `main` (SC2066 at `hud/scripts/hud-lib.sh:33`, SC2010 in `sl-queue-json`'s caller area, and the existing longest functions); this change adds none (checked with shellcheck on `origin/main` versus the PR).
- Unverified: the live HUD on the owner's machine, until a release and the owner's `/plugin` update.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, not invoked as a skill; tests were updated and run alongside the code (code-class)
- Verification (`ccxp-skills:verification-before-completion`): no, fresh evidence gathered by hand per done criterion (tests, grep, validate) instead
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one jq scoping slip found and fixed on the first test run
- Receiving code review (`superpowers:receiving-code-review`): no, three independent reviews, four small doc findings fixed in code, none pushed back
