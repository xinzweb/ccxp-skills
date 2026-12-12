---
status: Done
estimation: 2
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 1/7: resolver and slots
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-235218: per-session isolation 1/7: resolver and slots

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 1 and sections 1-2 and 8. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: `session.sh slot` and `session.sh ledger-file` resolver, registry `slot` field, slot folder created at register time, `.isolation` flag, and the fail-safe rule.
- Fail-safe: an unresolvable slot never falls back to a shared ledger (no leakage by default).
- Depends on: none. Foundation for sub-tasks 2, 3, 7.

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Closed (2026-12-12)

- Shipped in this PR: `session.sh slot`, `session.sh ledger-file [--hook] [--fail-open]`, `session.sh isolation status`, registry `slot` field, slot folder at register when the `.isolation` flag exists, fail-safe rule (exit 3, or the empty `.none` path with `--fail-open`). Tests: `tests/session_slots.bats` (12 cases) plus the existing session bats unchanged.
- Not in scope here (sub-task 2): `ledger.sh` calling the resolver; nothing writes the flag yet (sub-task 4), so behavior is unchanged for everyone today.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the new resolver functions and the `session_main` case arms grew `session.sh` (322 to about 400 lines); one long main dispatcher already existed. Splitting `session.sh` is a separate cleanup.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, resolver tests written with the code, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats files run locally, CI on the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, 1 fix (slot-name collisions), 2 pushbacks (inherited whoami cwd fallback, comment wording)
