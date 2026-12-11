---
status: Done
scheduled: 2026-12-07
estimation: 1
source: Owner chat 2026-11-24 (job 1490)
depends_on: [T20261124-168446, T20261124-182499]
related: [T20261103-169088]
description: Autopilot computes an effective max_dop from the HUD's subscription-quota cache (burn rate vs time left), opt-in
claimed_by:
claimed_role:
---

# T20261124-140678: Autopilot steers max_dop from subscription quota headroom

## Problem

- **Type**: feature
- Owner (2026-11-24): "if the subscription time limit is only 20% left, I would reduce the maxdop of AP down to 3." Phase 2 of the display-first request. Depends on T20261124-168446 (the HUD cache file `rate-limits.json`, closed 2026-11-24, shipped in PR #745 and #748) and on T20261124-182499 (max_dop minimum 3, `reserved_slots`, closed). Owner rule d158 retires the `Blocked by` status, so the dependency is the `depends_on:` field; queue order keeps it after both.
- Ordering: after T20261124-168446 and after the open autopilot-config task for max_dop minimum 3 and the `reserved_slots` key (owner decision d157: `max_dop` must be 3 or more because 2 slots are always reserved; T20261103-169088 is the earlier config task, the min-3 follow-up is T20261124-182499).

## Design

- Input: the HUD's rate-limit cache file; fresh data only (age under a configured limit); absent or stale means no change.
- Decision: burn rate versus time left, not percent alone (20 percent left with 10 minutes to the reset is fine; 20 percent left with 4 hours is not). Both the 5h and 7d windows count; the tighter one wins.
- Output: an effective `max_dop`; the configured value is never rewritten. Floor is `reserved_slots + 1` (3 by default).
- At the low-headroom floor: new dispatches pause and running cycles finish.
- Config: thresholds configurable; the whole feature opt-in (default off).
- Visibility: show the effective value in `autopilot-state.sh status` and the HUD AP cell.
- Caveats to document: running cycles cannot be shrunk; the quota is shared across all the owner's sessions, so the cache can lag another session's burn.

## TLDR

- `autopilot-state.sh` gains an opt-in effective `max_dop`: with `quota_steer 1` it reads the HUD's `rate-limits.json` and lowers the limit by burn rate versus time left (`autopilot-state.sh:163`).
- Default off; every existing subcommand keeps its arguments and output (steering text appears only while on).
- Floor is `reserved_slots + 1` and pauses new routine dispatch; the configured `max_dop` is never rewritten.
- Shown in `status --long`, `report`, `slots --summary`, `effective-dop --json` and the HUD AP cell.

## Context

- Cache format and reader: `hud/scripts/hud-rate-cache.sh:85` (`read --max-age`, drops expired windows).
- Routine limit and dispatch verdicts read `ap-routine-limit`; steering hooks in there (`autopilot/scripts/autopilot-state.sh:163`).
- HUD gets its config via `config-show --json` (`hud/scripts/hud-lib.sh` `sl-autopilot-config`), cached; the quota moves, so it is merged live.

## Solution

- Config keys `quota_steer` (0|1, default 0), `quota_low_pct` (default 20), `quota_max_age_minutes` (default 10) in the existing config spec (verified).
- Per window (5h, 7d): runs out before reset when `used * secs_left > left * elapsed` (same projection as the HUD runout; needs 1% used and 2 min elapsed). Not running out: no change. Running out at or below `quota_low_pct` left: floor. Up to twice that: half of `max_dop`, not under the floor. Tighter window wins.
- Floor pauses new routine dispatch (routine limit 0); running cycles finish; urgent work in reserved slots is not paused.
- Alternatives rejected: rewriting the config value (loses the owner's setting, task says never); a percent-only rule (task says burn rate); a new HUD cell (existing AP/dop cell carries it); dispatch pause for urgent work too (reserved slots exist so urgent work is not starved; assumed, owner can change).
- Thresholds had no stated defaults: 20 percent comes from the owner's quote, 10 minutes freshness and the half step are conservative picks, all configurable and inert while opt-in is off.

## Test plan

- [x] `bats tests/autopilot_state.bats tests/autopilot_quota_steer.bats tests/hud_data.bats` all pass (temp state, config and cache files only).
- [x] `claude plugin test .`: only the 2 known failures (T20261211-332871).

## Done criteria

- [x] Opt-in, default off, existing output unchanged: `tests/autopilot_quota_steer.bats` "off by default", full `autopilot_state.bats` green.
- [x] Fresh data only, absent or stale means no change: "on, no cache file", "on, stale cache".
- [x] Burn rate versus time left, tighter window wins: "burn rate matters, not percent alone", "the tighter window wins".
- [x] Effective value, configured never rewritten, floor `reserved_slots + 1`: "10% left with hours to go", "floor follows reserved_slots".
- [x] Floor pauses dispatch: `routine-free` 0 in the floor test.
- [x] Thresholds configurable: "config: new keys validated", "quota_low_pct is configurable".
- [x] Visible in status and HUD: "report and status --long", `hud/pure.test.ts` quota steering test, `tests/hud_data.bats` quota merge test.
- [x] Caveats documented: `autopilot/parallel.md` "Quota steering (opt-in)".

## Closed (2026-12-11)

- Shipped in the PR that moves this file to the journal; implemented via /drive under autopilot cycle (job 950).
- Met: all done criteria above. Not verified live: behaviour against a real shared quota (cache lag across sessions is the documented caveat).
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): no baseline record exists for these files, so the deltas are totals; shellcheck counts on autopilot-state.sh and hud-lib.sh are unchanged against main, max_fn_lines is the existing config-show function area and file_loc is the large existing files touched.
- Follow-ups: none filed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the code in one pass
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
