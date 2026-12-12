---
status: In Progress
estimation: 2
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 1 of T20261211-307689
related: T20261211-307689, T20261211-135660
description: Session registry: _session/session.sh and hook entries
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-599533: Session registry: _session/session.sh and hook entries

## Problem

- **Type**: feature (sub-task 1 of T20261211-307689; design in that file)
- Add the per-session registry the umbrella designs (section 1): `<profile>/ccxp-sessions/<session_id>.json`, one file per session.

## Scope

- `_session/session.sh` with `register`, `touch`, `whoami`, `list`, `sweep`; atomic temp file + `mv`, mode 600.
- Label = repo basename; a second live session on the same repo gets `-2`, then `-3` (decided Q1), allocated under `ccxp-sessions/.lock` via `_session/lock.sh`.
- Live = pid alive and `pid_start` matches; dead records older than 7 days swept at register time.
- `/clear` and `/resume` update the record in place and keep the old id in `aliases`.
- `whoami` order: `CCXP_SESSION` env, hook `session_id`, process ancestry, cwd repo when unique, else none (unscoped, today's behavior).
- Hook entries in `hooks/hooks.json` call `session.sh register` at SessionStart and `touch` at UserPromptSubmit and Stop.

## Test plan

- [ ] Registry unit tests (bats) in `tests/session_registry.bats`: label suffix for two sessions on one repo, pid reuse, `/clear` alias, sweep, `whoami` fallbacks in order.

## Done criteria

- [ ] `_session/session.sh` and `tests/session_registry.bats` exist and pass; hooks call register and touch.
