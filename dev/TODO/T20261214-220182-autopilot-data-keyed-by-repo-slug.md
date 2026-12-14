---
status: In Progress
estimation: 1
source: Split of T20261213-371253 at drive time (phase 1, part C); owner decision d100000034
description: autopilot state, config, history, holds and cursors move to <profile>/ccxp-autopilot/<owner>--<repo>/, with a migration unit and the HUD and overdue reading the slug directory
related: T20261213-371253
type: feature
claimed_by: cc1-9f320372:079adf5b6dc200b9
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261214-220182: autopilot data keyed by repo slug under the profile folder

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: autopilot state lives in each clone's `dev/.autopilot-*` files, so two clones of a repo disagree and a run writes inside a clone.
- **Solution**: one `ap-data-dir <repo-root>` resolver gives `<profile>/ccxp-autopilot/<owner>--<repo>/` (`state.json`, `config.json`, `history.jsonl`, modes 600, atomic); the HUD and `ap-overdue` read it; a `migrate/migrations/<version>-autopilot-data-by-slug.sh` unit copies old files once. Part C of phase 1 of T20261213-371253.

## Problem

- `ap-state-file`, `ap-config-file` and `ap-history-file` default to `<root>/dev/.autopilot-*` (`autopilot/scripts/autopilot-state.sh:132-134`); the dispatch clone path hashes the clone path (`ap-clone-path`, `:1242`).
- The HUD reads autopilot cell, stats, config and trend from the cwd clone (`hud/scripts/hud-data.sh:124-128`, `:189`), so a switched session would show the wrong repo's run.
- Owner d100000034: autopilot state keyed by repo slug, no files in any clone.

## Context

- Depends on part B (T20261214-213302): the target repo is the bound clone, whatever the cwd.
- `repos-slug <dir>` (`_repos/repos.sh:104`) yields `owner/repo` from origin; profile dir from `_session/profile-dir.sh`.
- Existing migration contract and example: `migrate/SKILL.md`, `migrate/migrations/7.8.0-session-isolation.sh`.
- Open-question default (parent task): two sessions on one repo share the data; the busy marks and the task claim arbitrate best-effort, as for two sessions in one clone today (no owner-session refusal).

## Solution

- **`ap-data-dir <repo-root>`** in a sourceable `autopilot/scripts/ap-data.sh` used by `autopilot-state.sh` and the HUD: `<profile>/ccxp-autopilot/<owner>--<repo>/` (`/` written `--`); no origin remote: `local-<folder>-<8-char hash of the path>`. Overrides kept: `AUTOPILOT_STATE_FILE`, `AUTOPILOT_CONFIG_FILE`, `AUTOPILOT_HISTORY_FILE`, plus new `AUTOPILOT_DATA_DIR`.
- **Files**: `state.json` (status, counters, `holds`, `cursors`, `slots`, `dispatch_clone_paths`, lifetime fields), `config.json`, `history.jsonl`; modes 600, atomic writes; nothing written under any clone's `dev/`.
- **Dispatch clone path** hashed from the slug (`ap-clone-path`), so all clones of a repo share one dispatch clone.
- **HUD**: autopilot cell, stats, config and trend read the slug directory of `id_root`; ledger and CI stay with the session's clone. `ap-overdue` and the `report` line "overdue: no wake fired since ..." read the slug directory (`autopilot-state.sh:376`, `:1090`).
- **Migration unit** `migrate/migrations/<version>-autopilot-data-by-slug.sh`: for each registered clone with `dev/.autopilot-*` files, copy once into that clone's slug directory when the destination file is missing; several clones of one slug: newest wins for state and config, history merged unique by line sorted by `ts`; a state saying `on` or `paused` is skipped and reported; old files never touched; marker `migrated.json` makes a re-run a no-op. Release notes list it.
- **Alternatives rejected**:
  - State in the session slot: lost on a crash and not shared by two clones (owner dropped it).
  - State files in each clone: the status quo; clones disagree and a run dirties the clone.
  - Deleting or git-ignoring the old clone files in the migration: the unit must leave `git status` unchanged.

## Root cause

- The state file was placed in the clone's `dev/` when one clone meant one autopilot (`autopilot-state.sh:132`); the later multi-clone, multi-session and worktree world (`_worktree/`, session registry) made the clone the wrong key. An oversight of scale, not a deliberate per-clone design (d100000034 supersedes d100000032, the per-clone state file).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | `118-134`, `376`, `1090`, `1242` | paths, overdue, report, clone path |
| `hud/scripts/hud-data.sh` | `92-128`, `189` | HUD autopilot/stats/config/trend sources |
| `hud/scripts/hud-lib.sh` | `sl-autopilot-*` | readers to point at the slug directory |
| `migrate/SKILL.md`, `migrate/migrations/` | contract | new unit |
| `autopilot/SKILL.md`, `hud/README.md` | "Helper and files" | docs |
| `tests/ap_data.bats` (new), `tests/migrate_autopilot_data.bats` (new), `tests/hud_*.bats` | n/a | tests |

## Test plan

- [ ] `tests/ap_data.bats`: all reads and writes under `<profile>/ccxp-autopilot/<owner>--<repo>/`, nothing under any clone's `dev/`; no-origin repo uses the `local-` key; two clones of one slug share state, config, history, holds, cursors and one dispatch clone path; two slugs share nothing; `overdue` and `report` read the slug directory.
- [ ] Migration test (`tests/migrate_*.bats` style): copy-once, newest wins, history merge, `on`/`paused` skipped and reported, old files byte-identical, clone `git status` unchanged, re-run no-op via `migrated.json`.
- [ ] HUD tests: with an active repo the autopilot cell, stats, config and trend come from its slug directory; without one, from the cwd repo's.
- [ ] Existing `autopilot_state.bats`, `hud_*` tests stay green.

## Done criteria

- [ ] State, config, history, holds and cursors live in the slug directory; a run writes nothing into any clone: `tests/ap_data.bats` path cases.
- [ ] Two clones of one repo see the same data, two repos share nothing: `tests/ap_data.bats` sharing cases.
- [ ] Migration copies once, skips `on`/`paused`, leaves clone files and `git status` untouched, idempotent: `tests/migrate_autopilot_data.bats`.
- [ ] HUD autopilot cell, stats, config and trend and `overdue` read the active repo's slug directory; ledger and CI stay with the session clone: `tests/hud_data.bats`, `tests/hud_lib.bats`, `tests/hud_trend.bats` cases.
- [ ] Release note lists the migration: `migrate/SKILL.md` unit contract, `README.md` migrations line.

## Closed (YYYY-MM-DD)

Pending.

## Skills invoked

Pending.
