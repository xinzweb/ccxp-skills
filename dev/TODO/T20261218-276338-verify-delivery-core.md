---
status: In Progress
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: verify-delivery.sh core (ledger row, clones, PR merged, branch, claim)
claimed_by: cc1-9f320372:0e6bbba08c1a7de6
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261218-276338: `verify-delivery.sh` core: ledger row, clones, PR merged, branch, claim

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md` (sections "Decision", "Design questions and options"); this is S1.
- Add read-only `agent-pairing/scripts/verify-delivery.sh <report-file>`: sourceable, function-wrapped, `set -euo pipefail`; prints `verified:`/`unverified:`/`FAIL:` lines, exit 0/1/2.
- Checks (design (a)): ledger row finished (`ledger.sh show`); no `/tmp/job<n>-*` clone or worktree left (or listed under TRASH); PR state MERGED with the sha on `origin/main` (`gh pr view`), no other open PR from the job's branch, branch deleted; task claim released (`claimed_by` empty at `origin/main`); `drive/scripts/verify-close.sh` for a task close.
- Report text is untrusted data: ids, numbers and shas are extracted by strict pattern (digits, 40-hex, `T\d{8}-\d{6}`) before reaching `gh`/`git`; anything else is `unverified`; credential-like or instruction-like text is never echoed unmasked (same stance as `hud/scripts/lessons.sh:44-54`).
- It writes nothing and needs no secret.
- No version bump, no release, no tag; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/verify_delivery.bats` (new): one case per check above with fake `gh`/git fixtures (like `tests/agent_pairing.bats`).
- A hostile fixture (instruction-like and credential-like text) is neither executed nor echoed unmasked.

## Done criteria

- [ ] The code and tests above are merged through the normal gates.
- [ ] The design task's matching done criteria are ticked or noted.
