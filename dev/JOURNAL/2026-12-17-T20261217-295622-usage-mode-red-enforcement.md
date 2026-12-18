---
status: Done
estimation: 3
type: feature
source: owner chat 2026-12-17 (token throttling), d256, d257
description: RED enforcement: one job at a time (PreToolUse hook and job-launch.sh)
related: T20261217-333788, T20261217-416803, T20261217-876577, T20261217-152484
---

# T20261217-295622: RED enforcement: one job at a time (PreToolUse hook and job-launch.sh)

## Problem

- Owner (2026-12-17): "Basically, I need a token throttling, to ensure I have enough token to last to the next reset (either day or week)."
- Decisions d256 and d257 (owner):
  - d256: fable is never used.
  - d257: a fork does not inherit the parent model; its model is chosen by the work. Three modes (GREEN, AMBER, RED) throttle parallelism from the usage projection.

## Design (owner-approved, shared by the five tasks T-A..T-E)

- Windows: DAY = 5 h (1 cell of time = 30 min), WEEK = 168 h (1 cell about 16.8 h). Bar of 10 cells; fill = tokens used, 10% per cell.
- `$` marker = projected runout time at the current rate, on the same cell axis (cell k = k tenths of the window). At or past the window end, or usage 0: cell 10.
- Rate = usage over a trailing span of at least one cell of time (`USAGE_MODE_SPAN`: DAY 30 min, WEEK 16.8 h), never shorter; with too little history, `used / max(elapsed, one cell)`.
- Runout from window start: `T = elapsed + (1 - used) / rate`; `$` cell `p = min(10, 10 * T / window)` (drawn at `round(p)`, at least 1).
- Colour per window, fill cells `f = used / 10`: RED when `f >= p - 0.5`; AMBER when `f >= p - 1.0`; else GREEN. Empty, absent or rolled-with-unknown-reset window: GREEN.
- Mode = worst of DAY and WEEK. Hysteresis: leaving a worse colour needs 0.2 cell of extra margin (`USAGE_MODE_HYST`), kept per window in a small state file.
- Owner change (d258, supersedes the model-switching idea): no model switching by mode. The dispatcher always runs on opus; jobs sonnet or haiku (never opus, never fable). Modes only set the degree of parallelism (DOP, Agent calls and `claude --bg` launches together): GREEN no new cap, AMBER 2, RED 1; requests beyond the DOP are queued and announced.

## Plan

- PreToolUse hook on the Agent tool and a check in `agent-pairing/scripts/job-launch.sh`: DOP limit from the mode (GREEN none, AMBER 2, RED 1) counted from the dispatcher's ledger; refuse with `AMBER: 2 jobs at a time, queued` or `RED: one job at a time, queued`.
- SendMessage to an existing job stays allowed; fail OPEN if the mode cannot be computed. Tests.

## Done criteria

- Tests pass in CI (`bats tests/`); nothing released, no version bump.

## Closed (2026-12-17)

- Shipped: `agent-pairing/scripts/dop-gate.sh` (`check [--job N]`, `limit`), `hooks/dop-hook.sh` (PreToolUse on `Agent`, job number from the `#<n>` description), a check in `job-launch.sh` (exit 4); `tests/dop_gate.bats` (9 tests: 0..3 running jobs in each mode, own row and autopilot rows not counted, fail open, hook and hooks.json wiring, launch refusal).
- Running jobs = running rows of this session's ledger, without autopilot-flagged rows and without the job being launched. SendMessage is another tool and is never gated.
