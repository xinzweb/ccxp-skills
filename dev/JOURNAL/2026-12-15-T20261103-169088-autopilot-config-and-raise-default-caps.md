---
estimation: 1
status: Done
source: Owner chat 2026-11-03
description: Raise the autopilot defaults (merge cap 64, cycle cap 64, idle retry 32 min, max visits 4) and ship /autopilot config in a release
claimed_by:
claimed_takeover_from:
claimed_role:
scheduled: 2026-12-07
---

# T20261103-169088: Add /autopilot config and raise autopilot default caps

## Problem

- **Type**: feature
- Owner request, verbatim: "in ccxp-repo skills, let's create a new task to add the \"/autopilot config\" to it, and also, let's update the default for the cap, e.g. daily_merge_cap: 64, daily_cycle_cap: 64, idle_retry_minutes: 32, max_visits: 4"
- The `/autopilot config` subcommand (`config-show`, `config-set`, `config-reset`) was already implemented and merged in [PR #558](https://github.com/Synx-Data-Labs/ccxp-skills/pull/558) with no version bump.
  - It is not in an installed release yet: a 5.10.0 session rejects `/autopilot config` as unsupported.
  - Reaching users needs a release (version bump PR, tag) and then `/plugin update`.

## New defaults

| Key | Old | New | Bounds |
|---|---|---|---|
| `daily_merge_cap` | 12 | 64 | 1-1000 |
| `daily_cycle_cap` | 24 | 64 | 1-1000 |
| `idle_retry_minutes` | 45 | 32 | 30-60 |
| `max_visits` | 3 | 4 | 1-20 |

## Done when

- [x] Defaults changed in `autopilot/scripts/autopilot-state.sh` (cap check, `delay idle`, visit limit, `config-show` table, comments).
- [x] `autopilot/SKILL.md` prose and the config JSON example state the new defaults.
- [x] `tests/autopilot_state.bats` asserts the new defaults; the suite passes.
- [x] Maintainer step (done by later releases): bump the plugin version (MINOR: new subcommand), `claude plugin validate .` with zero warnings, tag, then `/plugin update` so `/autopilot config` works in installed sessions. Evidence: `/autopilot config` and the new caps first shipped in tag `ccxp-skills--v5.11.0` (a 5.10.0 session has neither) and are still in 7.13.0, 7.14.0 and 7.14.1 (`plugin.json` 7.14.1); the installed 7.14.0 plugin carries `config-show`.

## Closed (2026-12-15)

- Code and docs landed earlier (defaults 64/64/32, `/autopilot config`); the last box, the release step, is met by released plugin versions, verified from the tags:
  - `ccxp-skills--v5.11.0`: first release with it; 5.10.0 has neither `config-show` nor the 64 defaults in `autopilot-state.sh`.
  - `ccxp-skills--v7.13.0` (PR #425), `ccxp-skills--v7.14.0` (PR #448) and `ccxp-skills--v7.14.1` (PR #452, `plugin.json` 7.14.1) still carry it: `autopilot/SKILL.md` documents `config` / `config set` and the `config.json` example with `daily_cycle_cap` 64, `daily_merge_cap` 64, `idle_retry_minutes` 32; `autopilot-state.sh` has `config-show|set|reset` and the 64/64/32 defaults in the cap check, `delay idle` and the `config-show` table. All these tags are on `origin`.
  - The installed 7.14.0 plugin has `config-show` in `autopilot-state.sh`.
- `max_visits` (default 4) no longer exists: T20261124-115593 retired the visits counter and the key, so that part of the original ask is superseded, not unmet.
- No release was cut for this close; it only records the evidence.
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class
- Verification (`ccxp-skills:verification-before-completion`): yes, tags, `plugin.json` and the released scripts checked against the done criteria
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, clean review on the claim PR
