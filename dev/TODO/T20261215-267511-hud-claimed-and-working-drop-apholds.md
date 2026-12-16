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

- [ ] `hud/pure.test.ts`: claimed and working shown separately, no hold wording, `apclaimed` clamped by the parser.
- [ ] `tests/hud_lib.bats`: `sl-queue-json` computes `apclaimed` from the dispatch clones (slot 1 and other slots), ignores an old `holds` key, no `apholds`; `probed` as last outcome gives the idle prefix.
- [ ] `tests/hud_data.bats`, `tests/hud_queue_source.bats`, `tests/hud_help.bats`, `tests/hud_model_refs.bats`: updated expectations.
- [ ] `tests/hud_trend.bats`: a `probed` line is not a cycle; no holds series or snapshot file.
- [ ] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state; no test depends on the wall clock.

## Done criteria

- [ ] Claimed and working shown separately: `hud/pure.test.ts` (AUTOPILOT row tests), `tests/hud_lib.bats` (`apclaimed`), `tests/hud_data.bats`.
- [ ] No "held by autopilot" or `apholds` outside `dev/`: `grep -rn "held by autopilot\|apholds" --exclude-dir=dev --exclude-dir=.git .` is empty (a test for the retired wording in `tests/autopilot_state.bats:966` is allowed to name it).
- [ ] `probed` is not a cycle in the trend and not running in the prefix: `tests/hud_trend.bats`, `tests/hud_lib.bats`.
- [ ] `claude plugin validate .` shows zero warnings.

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
