---
status: Done
estimation: 2
scheduled: 2026-12-07
source: owner message 2026-11-21 (job 1355)
description: HUD red-CI cell counts superseded failures; add a list subcommand to see the unhandled runs
type: bug
claimed_by:
claimed_role:
---

# T20261121-261197: HUD red-CI counts superseded failures; add `hud-redci.sh list`

## Problem

- **Type**: bug
- Owner (2026-11-21): "if the CI is passing, why the hud shows red? what are the 7 unhandled CI?"
- Root cause: `hud/scripts/hud-redci.sh` looked up successes with one repo-wide `gh run list --status success --limit 50`; on a busy repo an older workflow's later success falls outside that window, so its failures stay counted (SynxDB2 Install Test, 2 failures with later successes on main).
- The cell shows only a count and at most 3 names; nothing shows event, run id or URL.
- Done: superseded failures are dropped per (workflow, branch); `hud-redci.sh list` prints id, workflow, event, branch, age, URL for every unhandled run.
- Decision kept (d137): manual `workflow_dispatch` failures on the default branch count ("red is red"); documented in `hud/README.md`.

## Solution

- One `gh run list --workflow <id> --branch <b> --status success --limit 1` per distinct failing pair (max 20), replacing the repo-wide window.
- Items carry `id`, `ev`, `br`, `url`; new `list` CLI subcommand; bats tests with the real data shape (success outside the newest-50 window).

## Closed (2026-12-11)

- Shipped in commit 9d1a77d (fix(hud): red-CI drops superseded failures per workflow; add hud-redci.sh list), already on main; verified by this run.
- Verified: `bats tests/hud_redci.bats tests/hud_ci.bats` 0 failures; tests 18-22 cover the out-of-window success, per-branch supersede, per-pair lookup, and the `list` subcommand.
- Later owner decision d143 (T20261122-192945) removed the red-CI cell from the band; `hud-redci.sh list` remains as a manual drill-down tool, documented in hud/README.md.
- No follow-up tasks filed.

## Skills invoked

- TDD (superpowers:test-driven-development): no, close-only run, fix already on main
- Verification (superpowers:verification-before-completion): yes, bats run before close
- Systematic debugging: no, did not get stuck
- Receiving code review: no, no review comments
