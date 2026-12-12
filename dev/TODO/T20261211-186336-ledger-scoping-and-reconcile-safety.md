---
status: In Progress
estimation: 2
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 3 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-599533, T20261211-226150]
description: Ledger scoping (schema 5) and reconcile safety
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-186336: Ledger scoping (schema 5) and reconcile safety

## Problem

- **Type**: feature (sub-task 3 of T20261211-307689; design in that file)
- Add `repo` and `session` to the ledger and stop reconcile from killing another session's jobs (umbrella sections 3 and 4, decisions Q2 to Q6).

## Scope

- Schema 5: `repo`, `session`, `session_label` on running rows; `repo` on next, done, parked, threads; written from `session.sh whoami`. Schema 4 loads with empty values; backup keys on schema 5 (`hud/scripts/ledger.sh:266-277`).
- Default views (`reply`, `render`, `show`, `check`, HUD jobs cell) show this repo plus rows with empty repo (shown once in every session, legacy rows included; decided Q3, Q6).
- `reconcile --alive` considers only the caller's own session rows; rows of other live sessions are skipped and counted; rows of a dead session are adopted by the next session on that repo (decided Q2); legacy rows without session follow today's rule.
- Done cap 20 per repo (decided Q5); `check` uses the same filtered view.

## Test plan

- [ ] Ledger bats: reconcile with session A's rows and session B's alive list returns nothing for A.
- [ ] Schema 4 fixture with invented rows (one shop-api-like, one ccxp-skills-like) is filtered per session; unscoped rows show in both.
- [ ] Single-session golden test: `reply`, `render`, `show` output unchanged with no registry.
- [ ] Old script reading a schema 5 file ignores the extra fields.

## Done criteria

- [ ] Reconcile never reports another live session's job: `tests/ledger.bats` case passes.
- [ ] Done cap per repo covered by a test.
