---
status: Done
estimation: 3
depends_on: [T20261212-150481]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 4/7: migrate-isolation
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-295227: per-session isolation 4/7: migrate-isolation

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 4 and section 6 (migration, backup, rollback) and Q5. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `migrate-isolation` with a content classifier (no blanket default), dry run with a review list, `--apply` with backup, rollback, old-plugin stray-ledger warning; bats on a scratch profile with unscoped, ambiguous and cross-repo fixtures.
- Hard limit: never run `--apply` or any write against the owner's real files; the owner runs it on the live profile after a release.
- Depends on: sub-task 2 (T20261212-150481).

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Solution

- New `_session/migrate-isolation.sh`, reached as `session.sh migrate-isolation --dry-run | --apply | --rollback` (design section 6).
- Alternative rejected: reusing `ledger.sh move --to-ledger` for every row. It only moves Next items, decisions and threads, so running, parked and done rows could not be placed; slot ledgers are built in one jq pass instead, then normalized and rendered through the real writer (`set-counter`) and row-count checked before the flag.
- Order: slots, then the flag, then the renames (an interrupted run finishes the renames on re-run). The design lists flag then rename; the flag still lands after all slot data.

## Done criteria

- Content classifier, dry run, review list: `tests/session_migrate_isolation.bats` tests 1-2.
- Apply refuses while unplaced rows lack an answer; keeper keeps refs, others renumber with `aliases`; backup, flag, renames; idempotent: tests 3-7.
- Rollback byte-identical; stray ledger blocks it: tests 8-10.
- Old-plugin stray-ledger warning in `ledger.sh`: test 11. Flag absent stays byte-identical: test 12.
- `agent-pairing/scripts/ci-failures.sh` also searches every slot ledger: `tests/ci_failures.bats` last test.

## Closed (2026-12-12)

- Shipped in the implementation PR for this task (claim PR #322). Related files pass locally: `session_migrate_isolation`, `ci_failures`, `ledger`, `ledger_slots`, `ledger_scope`, `ledger_threads`, `session_slots`, `session_lib`, `session_registry`, `session_isolation_files`, `session_scoping_fixes`. All tests use scratch dirs; no migration was run against any real profile.
- The owner runs it, after a release carrying this code: `session.sh migrate-isolation --dry-run`, read `<profile>/ccxp-sessions/migration-review.md` and fill each `slot:` (a label or `skip`), then `--apply`; undo with `--rollback`.
- For sub-tasks 5 and 6: rows may carry `aliases` (old refs, kept by `ledger.sh` reads and writes); `session`/`session_label` stamps are stripped on migration; `ledger.sh` warns when `<profile>/ccxp-ledger.json` exists next to the flag; the `d` counter already lives in the decisions file, so nothing moves for it.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (tests written with the code, bats on scratch dirs)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats files run locally
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, the one failure (empty fields shifting under a whitespace IFS) was found by a direct dry run
- Receiving code review (`superpowers:receiving-code-review`): yes, independent review of PR #323; fixed a failed-apply or interrupted-apply leftover (slot files put back, corrupt slot ledger refused), reading the ledger under its lock, rollback restoring pre-existing slot ledgers and warning on changed ones, newline in row text, done-row keys, slot-label normalization; left as is: thread aliases of gone rows are dropped in renumbered slots, `ci-failures.sh` does not search `*.migrated-*` files
