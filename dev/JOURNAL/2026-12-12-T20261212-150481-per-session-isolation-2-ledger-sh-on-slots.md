---
status: Done
estimation: 3
depends_on: [T20261212-235218]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 2/7: ledger.sh on slots
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-150481: per-session isolation 2/7: ledger.sh on slots

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 2 and sections 2 and 4. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `ledger.sh` path resolution via the resolver; pin decisions, authz and repos to the profile dir; per-session counters stay in the slot ledger; `d` counter moves to the decisions file header.
- New commands: `show <label>:<ref>` (read-only cross-slot), `file --md`, `sessions` peek.
- Depends on: sub-task 1 (T20261212-235218).

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Closed (2026-12-12)

- Shipped in the implementation PR for this task (claim PR #318); tests in `tests/ledger_slots.bats` (scratch dirs only), related files `ledger`, `ledger_scope`, `ledger_threads`, `ledger_agents_alive`, `session_slots`, `session_registry` pass locally.
- `hud/scripts/ledger.sh`:
  - `ledger-file` resolves through `session.sh ledger-file` once the `<sessions>/.isolation` flag exists (`CCXP_LEDGER_FILE` still wins; flag absent is the legacy path, unchanged); readers of an unresolvable session see an empty ledger, writers fail.
  - Decisions and authz are pinned to the profile dir (`ledger-shared-dir`); the `d` counter already lives in the decisions file header (`counter`), so no ledger or counters file holds it; `move d<n>` between slots is refused (shared file).
  - Job prompts go to `<slot>/prompts/`; scope stamping and filtering are skipped when isolated (one ledger per session).
  - New: `show <label>:<ref>` (read-only), `file [--md]`, `sessions [--rows]`.
- Done criteria: scratch-dir tests (`ledger_slots.bats` setup); legacy byte-identical (`ledger.bats` unchanged and green, `ledger_slots.bats` test 1); related files pass.
- Next sub-tasks: HUD and hooks use `ledger.sh file`/`session.sh slot`; `migrate-isolation` writes slots with `move --to-ledger`; job prompts put `CCXP_LEDGER_FILE=<abs path>` in start/finish lines.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - written alongside the code, bats added in the same change
- Verification (`ccxp-skills:verification-before-completion`): yes - related bats files run before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no - did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
