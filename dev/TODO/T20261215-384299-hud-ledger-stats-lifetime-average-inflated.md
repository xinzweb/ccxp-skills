---
status: Open
estimation: 1
source: Owner question in this conversation, 2026-12-15, plus the owner's rolling 4-week and finished-tasks corrections (owner's wording is the source)
related: T20261214-821921
type: bug
description: HUD stats - show finished tasks per day from the journal (lifetime and rolling 4 weeks) instead of the inflated jobs-started average
---

# T20261215-384299: HUD stats - finished tasks per day from the journal, not the inflated jobs-started average

## Problem

- **Type**: bug
- Owner, verbatim: "for the avg 654.4/day, how did you compute that? since when? I am thinking the 'average' is life/all time avg..."
- Owner's correction, verbatim: "yes, the finished tasks. I don't care about jobs, I care about the tasks."
  - The stat should measure FINISHED TASKS per day, not jobs started.
- Owner's earlier idea, verbatim: "or we can do rolling average of last 4 weeks".

## Background: why the current number is wrong

- Observed (plugin 7.14.1, 2026-12-15): `ledger.sh stats` prints `24h: 55 jobs started · lifetime 1178 jobs over 1.8 days · average ~654.24/day`; the HUD cell shows `/ average ~654.4/day`.
- Root cause: numerator and denominator cover different windows (`hud/scripts/ledger.sh`, function `ledger-stats`).
  - Numerator: `lifetime_jobs` (the highest job number ever, 1178), all history.
  - Denominator: `max(1, (now - first) / 86400)` where `first` is the `#seed` row of `ledger-starts.log`, else `ledger-first-estimate` (oldest `ledger.json.bak-*` stamp, else log creation time).
  - This session's log was seeded on 12-13 at about 18:30 (job ~1107 current), so the denominator is 1.8 days against a numerator that spans every job ever started.
- The `~` (`avg_approx`) flags the estimate, but the number is still wrong by an order of magnitude.
  - The oldest briefing files in the profile's ccxp-context date from Nov 10, so at most ~34 jobs/day; the start log holds 72 starts over 1.8 days, about 40 jobs/day.
- Jobs started is also the wrong unit for the owner: it counts launches (retries, scouting, filing), not finished work.

## Wanted

- **The stat becomes FINISHED TASKS per day, read from the journal.**
  - Source: the repo's `dev/JOURNAL/` entries, files named `YYYY-MM-DD-T<id>-<slug>.md`; the date prefix is the finish date. Read them from `origin/<default branch>` of the repo the HUD shows (cwd or the active repo).
  - Count only names that match the `T<id>` pattern; the folder also holds non-task notes (a weekly plan, a daily summary).
  - 24 h figure: tasks finished in the last 24 h from the journal (the date prefix is a day, so the designer decides how to bucket a rolling window).
  - Lifetime average: journal task entries divided by days from the oldest entry to today.
  - Also offer the rolling 28-day average (entries dated in the last 28 days divided by 28), the owner's rolling-4-weeks idea.
- Reference values the dispatcher measured on 2026-12-15, to sanity-check the implementation:

  | Repo | Entries | Since | Days | Lifetime/day | Last 28 days | 28-day/day |
  |---|---|---|---|---|---|---|
  | ccxp-skills | 388 | 2026-09-14 | 92 | 4.21 | 259 | 9.25 |
  | a personal repo | 155 | 2026-07-25 | 143 | 1.08 | 34 | 1.21 |

- **Compaction must not break the count.** `/journal-compact` (`_journal/compact.sh`) moves a completed month's entries into `dev/JOURNAL/archive/<month>/` and writes a `<month>-digest.md`.
  - The designer must check that counting survives it: count the archived entries too (recurse into `archive/`), and never count the digest as a task.
  - Check that the oldest-entry date still comes out right after a month has been compacted.

## Fix direction (the designer decides at `/iterate`)

- Numerator and denominator must cover the same window in every case; where the window is shorter than asked (a repo younger than 28 days), divide by its own span and label it.
- Keep or drop the jobs-started figures: the owner does not care about them, so the HUD cell and `ledger.sh stats` text should lead with finished tasks. Whatever of the start log stays must not show the all-time job count over the log's span.
- Update the HUD cell (`jobStatsSegs` in `hud/model.ts`), the `ledger.sh stats` text and `--json` fields (or move the stat to a journal reader), `hud/scripts/hud-lib.sh` (`sl-ledger-json`, about lines 447-455, which only passes the `stats` JSON through), and the docs `hud/README.md`, `hud/HELP.md`, `hud/scripts/ledger.md`, `hud/scripts/ledger.sh` header comments.
- Tests: the existing bats suite (`tests/ledger.bats`, `stats:` cases from line 1146; `tests/hud_data.bats`) and HUD tests (`hud/pure.test.ts`, `hud/hooks.test.tsx`).
  - A repo with fewer than 28 days of journal must divide by its own span.
  - Archived (compacted) entries are counted; a digest file is not.
  - No average may be the all-time count over a shorter window.

## Other consumers checked

- `hud/scripts/hud-lib.sh` only passes `ledger.sh stats --json` through; `hud/model.ts` `jobStatsSegs` renders `avg_jobs_day` and `avg_approx`.
- The autopilot's own `stats` (`autopilot/scripts/autopilot-state.sh`, about lines 878-942, merged per 24 h) is separate and consistent: its lifetime totals carry over from the state with a matching `lifetime_started_at`. Not affected.
- Optional follow-up (not part of this fix): give the autopilot stats' lifetime average the same rolling 28-day window; the owner's wording above is the source for the window.
