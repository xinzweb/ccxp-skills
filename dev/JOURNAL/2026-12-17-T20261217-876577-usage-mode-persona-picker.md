---
status: Done
estimation: 3
type: feature
source: owner chat 2026-12-17 (token throttling), d256, d257
description: Persona and model picker follow the modes (no fable, no opus jobs)
related: T20261217-333788, T20261217-416803, T20261217-295622, T20261217-152484
---

# T20261217-876577: Persona and model picker follow the modes (no fable, no opus jobs)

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

- `pick-model.sh`: fable refused everywhere (even `--owner fable`, exit 2); jobs lookup/status-probe -> haiku, everything else -> sonnet; owner-named opus for a job is still honoured (explicit owner choice); autopilot cycles sonnet.
- Persona: fork is not inherit; reads the mode each user turn and on each job result; announces a change once (`mode now AMBER: 2 jobs at a time`); queues jobs beyond the DOP; the dispatcher stays on opus; keeps judging each subagent's result for effectiveness.
- Update `tests/pick_model.bats` and persona doc tests.

## Done criteria

- Tests pass in CI (`bats tests/`); nothing released, no version bump.

## Closed (2026-12-17)

- `pick-model.sh`: fable is a bad value everywhere (`--owner fable` exits 2; decisions and config naming it are skipped); the table gives haiku for lookup and status-probe, sonnet for every other kind including autopilot cycles (`--task-file`, `--estimation`, `--type` accepted and ignored); owner-named opus (flag, decision or config pin) is still honoured as an explicit choice.
- Persona (`agent-pairing/assets/ccxp-agent.md`): `model: opus` in the frontmatter; a "Usage mode (throttling)" section (reads `usage-mode.sh --explain` each user turn and on every job result, announces a mode change once, queues beyond the DOP, resumes always allowed); a `fork` is picked by its work; each result is judged for effectiveness before relaying. `agent-pairing/job-prompt.md` follows.
- Tests: `tests/pick_model.bats` (21), `tests/agent_pairing.bats` (78).
