---
status: Done
estimation: 2
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 3 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-599533, T20261211-226150]
description: Ledger scoping (schema 5) and reconcile safety
claimed_by:
claimed_role:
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

## Design (decisions for this sub-task, 2026-12-11)

- Design lives in the umbrella T20261211-307689 sections 3 and 4; the choices below are the ones this task had to make.
- **Schema bump is additive**: the file is `"schema":5` only while a row carries `repo` or `session`, else it stays 4 byte for byte. Older scripts ignore the fields on read and refuse to write a newer schema (the guard in every released version, checked in the 6.10 to 6.12 cache), so they cannot drop them. The first write that makes a schema 4 file schema 5 copies it to `.bak-*` (verified: `hud/scripts/ledger.sh` `ledger-migrate-backup`).
- **Registry only for this profile's ledger**: scoping applies when the ledger is in the profile dir or `CCXP_SESSIONS_DIR` is set. Other paths (tests, `move --to-ledger`) stay unscoped.
- **Filtering needs two live sessions**; with one the output is today's. `--all` or `CCXP_LEDGER_ALL=1` shows everything.
- **Reconcile**: own rows, same-repo dead-session rows and (only while no other session is live) legacy rows are reported; rows of another live session and of a dead session on another repo are skipped and counted on stderr. Caller not resolved: rows of a provably live session are still skipped (review of the PR), the rest is today's output.
- Out of scope here (other sub-tasks): footer, `--repo`, `thread list` and `thread default`, HUD cell, `scope-migrate`.

## Test plan

- [x] Ledger bats: reconcile with session A's rows and session B's alive list returns nothing for A (`tests/ledger_scope.bats` tests 4 and 5).
- [x] Schema 4 fixture with invented rows (one shop-api-like, one ccxp-skills-like) is filtered per session; unscoped rows show in both (test 9; migration without loss: test 1).
- [x] Single-session golden test: `reply`, `render`, `show` output unchanged with no registry (test 11, plus the unchanged `tests/ledger*.bats`).
- [x] Old script reading a schema 5 file ignores the extra fields (test 14, runs the pre-change script from commit 6dcaa1b).

## Done criteria

- [x] Reconcile never reports another live session's job: `tests/ledger_scope.bats` tests 4 to 7.
- [x] Done cap per repo covered by a test: `tests/ledger_scope.bats` tests 12 and 13.

## Closed (2026-12-11)

- Shipped in the PR titled "feat(ledger): scope rows by repo and session, reconcile never touches another live session's jobs (T20261211-186336)"; evidence: `tests/ledger_scope.bats` (16 cases), `tests/ledger.bats`, `tests/ledger_threads.bats`, `tests/ledger_agents_alive.bats`, `tests/hud_lib.bats`, `tests/hud_data.bats` all green locally.
- Met: reconcile safety (tests 4 to 7), schema 4 fixture filtering and lossless migration (tests 1 and 9), single-session golden (test 11), old script on a schema 5 file (test 14), done cap per repo (tests 12 and 13).
- Not done here, owned by other sub-tasks: HUD jobs cell filter (T20261211-369114), footer, `--repo` and thread list/default scoping (T20261211-246068), `scope-migrate` backfill (T20261211-777743).
- Unverified until two real sessions run: whoami resolution through process ancestry in a live profile (manual end-to-end test of the umbrella).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no (not invoked as a skill; tests written with the change and the existing suites rerun)
- Verification (`ccxp-skills:verification-before-completion`): yes, tests rerun before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
