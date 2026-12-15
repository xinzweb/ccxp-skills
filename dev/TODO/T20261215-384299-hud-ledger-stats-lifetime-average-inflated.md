---
status: Open
estimation: 1
source: Owner question in this conversation, 2026-12-15, plus the owner's rolling 28-day suggestion (owner's wording is the source)
related: T20261214-821921
type: bug
description: HUD ledger stats - lifetime average per day is inflated (numerator all-time, denominator only since the start log began)
---

# T20261215-384299: HUD ledger stats - lifetime average per day is inflated

## Problem

- **Type**: bug
- Owner, verbatim: "for the avg 654.4/day, how did you compute that? since when? I am thinking the 'average' is life/all time avg..."
- Observed (plugin 7.14.1, 2026-12-15): `ledger.sh stats` prints `24h: 55 jobs started · lifetime 1178 jobs over 1.8 days · average ~654.24/day`; the HUD cell shows the same number as `/ average ~654.4/day`.
- Root cause: the numerator and the denominator cover different windows.
  - Numerator: `lifetime_jobs` (the highest job number ever, 1178), all history (`hud/scripts/ledger.sh`, function `ledger-stats`, the `$lt` variable).
  - Denominator: `max(1, (now - first) / 86400)` where `first` is the `#seed` row of `ledger-starts.log`, else `ledger-first-estimate` (oldest `ledger.json.bak-*` stamp, else log creation time).
  - This session's log was seeded on 12-13 at about 18:30 (job ~1107 current), so the denominator is 1.8 days while the numerator spans every job ever started.
- The `~` (`avg_approx`) flags the estimate, but the number is still wrong by an order of magnitude.
  - Upper bound on the truth: the oldest briefing files in the profile's ccxp-context date from Nov 10, so at most ~34 jobs/day.
  - The start log itself holds 72 starts over 1.8 days, about 40 jobs/day.
- The 24 h count is fine (the log covers that window).

## Fix direction (the designer decides at `/iterate`)

- **Owner's preferred direction** (their words: "or we can do rolling average of last 4 weeks"):
  - Replace the lifetime average with a rolling 28-day average of jobs started: count the start-log rows with `ts > now - 28d`, divide by 28 days.
  - While the start log is shorter than 28 days (this one began 12-13), divide by the log's own span and label it, for example `avg ~N/day over 1.8 days (log start)`.
  - Never divide the all-time job count (`lifetime_jobs`) by a window shorter than that count covers.
- Numerator and denominator must cover the same window in every case; when the window is only an estimate or the log does not reach back, show the span in the label or show no average.
- Update the HUD cell (`jobStatsSegs` in `hud/model.ts`), the `ledger.sh stats` text and `--json` fields (add the window days; `lifetime_*` fields may stay for the lifetime line or be dropped), and `hud/README.md`, `hud/HELP.md`, `hud/scripts/ledger.md`, `hud/scripts/ledger.sh` header comments.
- Tests in the existing bats suite (`tests/ledger.bats`, the `stats:` cases from line 1146) and HUD tests (`hud/pure.test.ts`, `hud/hooks.test.tsx`, `tests/hud_data.bats`):
  - a seeded log shorter than the lifetime job count must not produce an average over its own window's rate;
  - a log longer than 28 days averages only the last 28 days.

## Other consumers checked

- `hud/scripts/hud-lib.sh` (`sl-ledger-json`, about lines 447-455) only passes `ledger.sh stats --json` through; it computes nothing and is fixed by the `ledger.sh` change. `hud/model.ts` `jobStatsSegs` renders `avg_jobs_day` and `avg_approx`.
- The autopilot's own `stats` (`autopilot/scripts/autopilot-state.sh`, about lines 878-942) is separate and consistent: its lifetime totals carry over from the state with a matching `lifetime_started_at`, so numerator and denominator cover the same span. Not affected.
- Optional follow-up (not part of this fix): give the autopilot stats' lifetime average (merged per 24 h) the same rolling 28-day window; the owner's wording above is the source for the window.
