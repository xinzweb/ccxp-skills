---
status: Done
estimation: 1
type: bug
source: owner, 2026-12-20 ("for hud, i saw WEEK runs out in 119.xh, then the MODE should be AMBER, but it's still GREEN"; "767 amber before reset")
related: T20261219-251657
description: usage MODE is AMBER whenever a window's projected run-out comes before its reset, with no marker rounding
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-896827: usage MODE is AMBER whenever a window runs out before its reset

## Problem

- **Type**: bug
- Owner's words: "for hud, i saw WEEK runs out in 119.xh, then the MODE should be AMBER, but it's still GREEN." then "767 amber before reset".
- `agent-pairing/scripts/usage-mode.sh` makes a window AMBER only when the drawn marker cell is not the end (`round(p) < 10`, i.e. `p < 9.5`), so a run-out in the last 5% of the window stays GREEN.
  - Live example: WEEK used 29%, rate 0.6%/h, run-out in 119.9 h, reset in about 126 h, `p` 9.63, mode GREEN.
- New rule (owner's decision, supersedes d100000190's "GREEN only when the marker is at the end"):
  - AMBER whenever `runout_h` is not null and earlier than the time left to reset (equivalently `p < 10`, no rounding).
  - GREEN only when no window runs out before its reset.
  - RED keeps its current condition. The HUD may still draw the marker rounded.
- Update the spec comment of `usage-mode.sh`, `agent-pairing/model-picking.md`, README mentions, any HUD text stating the old rule, and the bats tests (`HUD_RATE_NOW` clock).
- Behaviour change = MINOR (d100000184): no version bump, tag or release.

## Decisions (guards)

- Warmup (no AMBER while the window is younger than `USAGE_MODE_WARMUP` = 900 s) stays: early-window burn rate is noisy and does not contradict the new rule (RED still applies).
- Hold (AMBER/RED returns to GREEN only after "no run-out before the reset" has held for `USAGE_MODE_HOLD` = 600 s) stays; it matters more now that the threshold is exact, so a run-out hovering at the reset does not flap.
- A tiny float tolerance (1e-6 cell) so a run-out exactly at the reset reads as "at the end" (GREEN).

## Closed (2026-12-20)

- Shipped in the PR titled "fix(usage-mode): AMBER whenever a window runs out before its reset (T20261220-896827)": `usage-mode.sh` now colours a window AMBER when `p < 10` (exact; GREEN needs `p >= 10 - 1e-6`), `runout_h` is null exactly when the window is GREEN-eligible.
- Met: the 119.9 h of 126 h case is AMBER, a run-out exactly at or after the reset is GREEN, RED unchanged (`tests/usage_mode.bats` tests 13 and 14; the old script fails test 13). Docs aligned: spec comment, `agent-pairing/model-picking.md`, `README.md`, `hud/HELP.md`, `hud/README.md`, `hud/legend.ts`.
- Guards kept (decision): warmup 900 s (RED still immediate) and the 600 s hold before returning to GREEN, now counted from the moment no run-out before the reset is projected; the hold also stops flapping while the run-out hovers at the reset.
- Test change: the old "0.6%/h never leaves GREEN" fixture sat exactly on the reset (168 h), so it moved to 0.55%/h.
- Behaviour change = MINOR (d100000184); no version bump, tag or release.
- Quality probe: ran only on the claim commit (the probe saw no code change), so no scoreboard line was kept; shellcheck was clean on usage-mode.sh.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests first (new case failed on the old script, then green)
- Verification (`ccxp-skills:verification-before-completion`): yes, bats run fresh before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr on the PR
