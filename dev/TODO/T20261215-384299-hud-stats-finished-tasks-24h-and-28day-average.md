---
status: In Progress
estimation: 1
source: Owner question in this conversation, 2026-12-15, plus the owner's rolling 4-week, finished-tasks and "just 24hr + 28days avg" corrections (owner's wording is the source)
related: T20261214-821921
type: bug
description: HUD stats - show only the finished tasks of the last 24 h and the rolling 28-day average per day, both from the journal, instead of the inflated jobs-started average
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-384299: HUD stats - finished tasks in the last 24 h and a rolling 28-day average, from the journal

## Problem

- **Type**: bug
- Owner, verbatim: "for the avg 654.4/day, how did you compute that? since when? I am thinking the 'average' is life/all time avg..."
- Owner's correction, verbatim: "yes, the finished tasks. I don't care about jobs, I care about the tasks."
  - The stat should measure FINISHED TASKS per day, not jobs started.
- Owner's earlier idea, verbatim: "or we can do rolling average of last 4 weeks".

## Background: why the current number is wrong

Evidence only. The jobs-started figures are no longer shown (see Decisions).

- Observed (plugin 7.14.1, 2026-12-15): `ledger.sh stats` prints `24h: 55 jobs started · lifetime 1178 jobs over 1.8 days · average ~654.24/day`; the HUD cell shows `/ average ~654.4/day`.
- Root cause: numerator and denominator cover different windows (`hud/scripts/ledger.sh`, function `ledger-stats`).
  - Numerator: `lifetime_jobs` (the highest job number ever, 1178), all history.
  - Denominator: `max(1, (now - first) / 86400)` where `first` is the `#seed` row of `ledger-starts.log`, else `ledger-first-estimate` (oldest `ledger.json.bak-*` stamp, else log creation time).
  - This session's log was seeded on 12-13 at about 18:30 (job ~1107 current), so the denominator is 1.8 days against a numerator that spans every job ever started.
- The `~` (`avg_approx`) flags the estimate, but the number is still wrong by an order of magnitude.
  - The oldest briefing files in the profile's ccxp-context date from Nov 10, so at most ~34 jobs/day; the start log holds 72 starts over 1.8 days, about 40 jobs/day.
- Jobs started is also the wrong unit for the owner: it counts launches (retries, scouting, filing), not finished work.

## Decisions

- **2026-12-15, owner**: "L481, just 24hr + 28days avg then" (answer to the proposal of a 28-day average, a 24-hour count and a total).
  - The HUD shows ONLY (1) the number of tasks finished in the last 24 hours and (2) the rolling 28-day average of finished tasks per day.
  - Both come from `dev/JOURNAL` entries, including `dev/JOURNAL/archive/<month>/`, never the digests.
  - Rejected: a lifetime average, a lifetime total, and a first-entry date. None of them is computed or shown.
  - Also out by the same decision: keeping the jobs-started figures in the HUD cell or in `ledger.sh stats` as a shown number.

## Wanted

- **The stat becomes FINISHED TASKS, read from the journal.** Two figures only:
  - **24 h**: tasks finished in the last 24 h.
    - Source: the repo's `dev/JOURNAL/` entries, files named `YYYY-MM-DD-T<id>-<slug>.md`; the date prefix is the finish date. Read them from `origin/<default branch>` of the repo the HUD shows (cwd or the active repo).
    - The date prefix is a day, so the designer decides how to bucket a rolling 24 h window (for example today plus the part of yesterday that falls inside it, or the commit time of the journal move).
  - **28-day average**: entries dated in the last 28 days divided by 28, per day.
    - Where the repo's journal spans fewer than 28 days (a young repo), divide by its own span and label it, so the window of numerator and denominator always match.
  - Count only names that match the `T<id>` pattern; the folder also holds non-task notes (a weekly plan, a daily summary).
- Reference values the dispatcher measured on 2026-12-15, to sanity-check the 28-day figure:

  | Repo | Last 28 days | 28-day/day |
  |---|---|---|
  | ccxp-skills | 259 | 9.25 |
  | a personal repo | 34 | 1.21 |

- **Compaction must not break the count.** `/journal-compact` (`_journal/compact.sh`) moves a completed month's entries into `dev/JOURNAL/archive/<month>/` and writes a `<month>-digest.md`.
  - The designer must check that counting survives it: count the archived entries too (recurse into `archive/`), and never count the digest as a task.
  - Both figures look back at most 28 days, so a compacted month only matters near a month boundary; verify that case.

## Fix direction (the designer decides at `/iterate`)

- Numerator and denominator must cover the same window in every case.
- Drop the lifetime figures and the jobs-started figures from the HUD cell and from the `ledger.sh stats` text. What remains of the start log must not show the all-time job count over the log's span.
- Update the HUD cell (`jobStatsSegs` in `hud/model.ts`), the `ledger.sh stats` text and `--json` fields (or move the stat to a journal reader), `hud/scripts/hud-lib.sh` (`sl-ledger-json`, about lines 447-455, which only passes the `stats` JSON through), and the docs `hud/README.md`, `hud/HELP.md`, `hud/scripts/ledger.md`, `hud/scripts/ledger.sh` header comments.
- Tests: the existing bats suite (`tests/ledger.bats`, `stats:` cases from line 1146; `tests/hud_data.bats`) and HUD tests (`hud/pure.test.ts`, `hud/hooks.test.tsx`).
  - The 24 h count and the 28-day average come from the journal, not from the start log.
  - A repo with fewer than 28 days of journal divides by its own span and says so.
  - Archived (compacted) entries are counted; a digest file is not; a non-task note is not.
  - No lifetime average, lifetime total or first-entry date appears in the stats text, the `--json` output or the HUD cell.
  - No average may be a count over a longer window than its divisor.

## Other consumers checked

- `hud/scripts/hud-lib.sh` only passes `ledger.sh stats --json` through; `hud/model.ts` `jobStatsSegs` renders `avg_jobs_day` and `avg_approx`.
- The autopilot's own `stats` (`autopilot/scripts/autopilot-state.sh stats`, about lines 878-942, merged per 24 h) keeps its lifetime line and is out of scope here: its lifetime totals carry over from the state with a matching `lifetime_started_at`, so it is separate and consistent.
- Optional follow-up (not part of this fix): give the autopilot stats the same 24 h plus rolling 28-day window; the owner's wording above is the source for the window.
