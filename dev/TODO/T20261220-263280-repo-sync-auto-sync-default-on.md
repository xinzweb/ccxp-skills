---
status: In Progress
estimation: 1
source: owner conversation 2026-12-20 ("706 on by default, file it")
type: feature
related: T20261220-264787
description: the SessionStart auto-sync of the session's own clone is on by default; CCXP_AUTO_SYNC=0 turns it off
claimed_by: cc1-9f320372:cc28b2df6ca79f5b
claimed_role: interactive
claimed_session: 6dc8b215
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
