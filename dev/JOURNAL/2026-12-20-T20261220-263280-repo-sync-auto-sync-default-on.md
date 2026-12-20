---
status: Done
estimation: 1
source: owner conversation 2026-12-20 ("706 on by default, file it")
type: feature
related: T20261220-264787
description: the SessionStart auto-sync of the session's own clone is on by default; CCXP_AUTO_SYNC=0 turns it off
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-263280: Auto-sync on by default

## Problem

- **Type**: feature
- The SessionStart auto-sync added by T20261220-264787 is opt-in: `hooks/session-brief-hook.sh` returns unless `CCXP_AUTO_SYNC` is `1`.
- Owner decision: it should be ON by default; `CCXP_AUTO_SYNC=0` turns it off.
- Documented as opt-in in `repo/verbs/sync.md`, `README.md`, `_repos/README.md`, `agent-pairing/repo-freshness.md`, `agent-pairing/assets/ccxp-agent.md`; tested in `tests/repo_sync.bats`.

## Scope

- Hook runs unless `CCXP_AUTO_SYNC` is exactly `0`; any other value (unset, `1`, empty, `false`) is on.
- Keep: 7 s bound, end-of-freshness ordering, profile/account gate, fast-forward only, silent unless skip or failure.
- Docs: replace "opt-in" wording everywhere listed above; the persona is at its size cap, so shorten in the same section.
- Tests: default on, `=0` off, `=1` still on.
- Release-notes line for the next release: "auto-sync is now on by default; set CCXP_AUTO_SYNC=0 to turn it off".

## Done

- MINOR change under d100000184: no version bump, no tag, no release.

## Closed (2026-12-20)

- Shipped in the PR of branch `t20261220-263280-autosync-default-on` (hook, docs, tests); MINOR, no version bump, tag or release (d100000184).
- Behaviour: `hooks/session-brief-hook.sh` runs the autosync step unless `CCXP_AUTO_SYNC` is exactly `0`; unset, empty, `1`, `false` or any other value leaves it on.
  - Kept: 7 s bound, end-of-freshness ordering, profile/account gate (in `repo-sync.sh`), fast-forward only, a line only on skip or failure.
- Tests (`tests/repo_sync.bats`): default on (unset), exact `0` off, `1` and other values on, a default-on skip prints the line naming the off switch. `tests/session_brief_hook.bats` sets `CCXP_AUTO_SYNC=0` in setup so its fetch tests stay hermetic.
- Docs updated: `repo/verbs/sync.md`, `README.md` row, `_repos/README.md`, `agent-pairing/repo-freshness.md`, persona line (shortened, 38418 B under the 38422 B cap). No HELP text mentions it.
- Release-notes line for the next release: "auto-sync is now on by default; set CCXP_AUTO_SYNC=0 to turn it off".
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests updated with the change (small hook edit)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats suites run green before the PR, /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR review comment
