---
status: Done
estimation: 1
depends_on: [T20261212-295227]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 5/7: remove 7.7.0 filtered views and update docs
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-272832: per-session isolation 5/7: remove 7.7.0 filtered views and update docs

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 5 and sections 5 and 8. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: remove the 7.7.0 filtered views and reconcile filter; update `ledger.md` and `hud-ledger.md`; retire `scope-migrate` only after a release (do not run `scope-migrate --apply`).
- Depends on: sub-task 4 (T20261212-295227).

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Closed (2026-12-12)

- Shipped in the PR on branch `t20261212-272832-remove-filtered-views` (claim PR #324). Checks: `tests/ledger_slots.bats` cases 14-15 (no-op flags, reconcile without ownership filter; case 14 fails without the fix), plus `ledger*.bats`, `session_isolation_files.bats`, `agent_pairing.bats` green locally.
- **Done**: with isolation on, `ledger-scope-repo` returns no filter, so `--all`, `--mine`, `--repo` and `CCXP_LEDGER_ALL` are accepted no-ops and the `+N in other sessions` footer never prints. `reconcile` has no ownership logic in that mode (sub-task 2 already skipped the registry; now tested). `ledger.md` and `hud-ledger.md` describe this; the legacy scoping section is marked legacy-only.
- **Kept on purpose** (live when the flag is absent, which must stay byte-identical until the owner migrates): the scoping code, `reconcile` ownership branch, `sl-session-json` chip and row filter, and `scope-migrate` (its `repo` stamps feed the migration classifier). Nothing was removable as dead in both modes.
- **Follow-up for the release after isolation ships** (owner-run, after `migrate-isolation --apply`): delete the legacy scoping code, `scope-migrate`/`scope`, the no-op flags and the HUD chip/filter. Not filed as a task here (post-release step; the parent task tracks it).
- Quality probe: docs and shell only, no regression recorded.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; test red without the fix, green with it
- Verification (`ccxp-skills:verification-before-completion`): yes, local related bats and markdown lint
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
