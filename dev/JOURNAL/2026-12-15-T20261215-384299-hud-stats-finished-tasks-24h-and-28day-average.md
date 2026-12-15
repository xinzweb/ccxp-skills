---
status: Done
estimation: 1
source: Owner question in this conversation, 2026-12-15, plus the owner's rolling 4-week, finished-tasks and "just 24hr + 28days avg" corrections (owner's wording is the source)
related: T20261214-821921
type: bug
description: HUD stats - show only the finished tasks of the last 24 h and the rolling 28-day average per day, both from the journal, instead of the inflated jobs-started average
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-384299: HUD stats - finished tasks in the last 24 h and a rolling 28-day average, from the journal

## TLDR

- **Type**: bug
- **Problem**: the HUD jobs cell divides all-time jobs by a span that covers only the last 1.8 days (`hud/scripts/ledger.sh:228-252`), so it shows ~654/day, and it counts job launches, not finished tasks.
- **Solution**: a new journal reader (`hud/scripts/journal-stats.sh`) counts tasks finished in the last 24 h and over a rolling 28-day window from `origin/<default>:dev/JOURNAL` (archive included, digests excluded); `ledger.sh stats` and the HUD cell show only those two numbers.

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

## Context

- Verified: `ledger.sh stats` reads the start log `ccxp-ledger-starts.log` (`hud/scripts/ledger.sh:228-252`); `hud-lib.sh` passes its JSON through (`hud/scripts/hud-lib.sh:450-456`); `model.ts` renders it (`hud/model.ts:81-87`, `hud/model.ts:996-1008`); the type is `JobStats` (`types/index.d.ts:112-124`).
- Verified: `hud-data.sh` already resolves the repo the HUD describes as `id_root` (active repo or cwd clone, `hud/scripts/hud-data.sh:94-115`) and `sl-default-branch` names `origin/<default>` without network (`hud/scripts/hud-lib.sh:562-575`).
- Verified: a journal entry is `dev/JOURNAL/YYYY-MM-DD-T<id>-<slug>.md`; `_journal/compact.sh` moves a completed month to `dev/JOURNAL/archive/YYYY-MM/` and writes `dev/JOURNAL/YYYY-MM-digest.md` (`_journal/compact.sh:1-30`); non-task notes exist (`2026-12-07-ipm-weekly.md`, `2026-12-10-daily-summary.md`).
- Out of scope: the autopilot's own stats (`autopilot/scripts/autopilot-state.sh:878-942`), and the start log writer (`ledger-log-start`), which stays but is no longer read by `stats`.

## Root cause

- Numerator `lifetime_jobs` covers all history; the denominator is `now - first` where `first` is the `#seed` estimate of the start log (`hud/scripts/ledger.sh:234-246`), so a log seeded 1.8 days ago divides ~1178 jobs by 1.8.
- Introduced with the 24h jobs cell (`ledger-stats`, `git log -S ledger-stats -- hud/scripts/ledger.sh`): an oversight in the unit (launches) and the window (all-time over a log span), not a deliberate choice; the owner decision above replaces both.

## Solution

- **New reader** `hud/scripts/journal-stats.sh` (sourceable, `journal-stats [--json] [--repo <dir>]`, `LEDGER_NOW` is the test clock):
  - Lists `dev/JOURNAL` recursively at `refs/remotes/origin/<default>` with `git ls-tree` (read-only, no checkout, no network); no remote ref falls back to the working tree.
  - Counts only names matching `YYYY-MM-DD-T<digits>...md` (a task entry), under `dev/JOURNAL/` or `dev/JOURNAL/archive/YYYY-MM/`; digests (`YYYY-MM-digest.md`) and notes never match; one basename counts once.
  - **28-day average**: entries dated from today minus 27 days through today (local dates), divided by the window length. The window is 28 days, or the journal's own span in days (first entry to today, inclusive) when shorter. Numerator and divisor always cover the same days.
  - **24 h count**: entries whose add-commit time is in (now-86400, now].
    - Command: `git log <ref> --diff-filter=A --no-renames --format=@%ct --name-only -- ':(glob)dev/JOURNAL/**/<date>-T*'` for the last four local dates; the `:(glob)` magic is required (the default pathspec reads `**/` as needing a slash, so top-level entries would not match). Verified in a fixture repo: it matches both `dev/JOURNAL/<f>` and `dev/JOURNAL/archive/<m>/<f>`.
    - Earliest add time per basename, so a compacted entry keeps its original time (the archive move adds the name again later).
    - An entry with no commit time falls back to its date prefix equal to today. A shallow repository (`git rev-parse --is-shallow-repository`) uses that fallback for every entry, because the boundary commit would "add" every file at its own time and inflate the count.
  - **Two clocks, by design**: the average buckets by the file's date prefix (the finish day the close wrote), the 24 h count uses the merge instant of the journal move; an entry dated yesterday and merged today counts in today's 24 h figure. The trend arrow compares the two.
  - **Repo**: the stats follow the repo the HUD describes (`id_root`: the active repo, else the cwd clone), unlike the rest of the ledger cell, which stays with the session's clone. Documented in the README.
  - **Cost**: one `git ls-tree -r` of `dev/JOURNAL` plus one `git log` over four pathspecs per refresh; the implementation measures it on this repo (about 600 entries) and adds a cache keyed on the ref's commit sha and the date only if it exceeds about 150 ms.
  - **Output**: `{finished_24h, avg_finished_day, window_days, trend}` and the text `24h: 8 finished · 28d average 9.25/day`; nothing when the journal holds no task entry. No lifetime figure, total or first-entry date is printed.
- **`ledger.sh stats`** delegates to the reader (repo = `--repo`, else the cwd's repo); the old jobs-started math is deleted. `hud-lib.sh` `sl-ledger-json` takes the HUD's `id_root` and passes the reader's JSON through; `hud-data.sh` hands it over.
- **HUD** (`model.ts`): the cell reads `last 24h: 8 tasks finished ▲ / 28d average 9.3/day` (`9d average` for a young journal); trend arrow as before; `approx` and `avg_approx` are gone.
- **Alternatives rejected**:
  - Date-prefix-only 24 h count: a day bucket cannot say 24 h and over-counts up to 48 h.
  - A rolling jobs average over the start log: the owner wants finished tasks, not launches.
  - Counting the working tree: lags origin and varies per clone; the owner asked for `origin/<default>`.
  - Removing the start log: wider than this bug; it stays unread by `stats`.

## Test plan

- [x] `tests/journal_stats.bats`: fixture repo (mktemp) with an `origin` remote and dated commits: 24 h boundary, 28-day window, young journal divides by its span, archived entries counted, digest and note not counted, no remote falls back to the working tree, empty journal prints nothing, no lifetime or first-entry key.
- [x] `tests/ledger.bats` `stats:` cases rewritten to the delegation; `tests/hud_data.bats` `ledger.stats` keys.
- [x] `hud/pure.test.ts` and `hud/hooks.test.tsx`: the cell text, arrows, young-window label.
- [x] Shallow clone: the 24 h count uses date prefixes (a shallow fixture does not inflate it).
- [x] Compaction check: covered by the archived-entry and compacted-add-time cases in `tests/journal_stats.bats` (a real `compact.sh` run was not needed: it only `git mv`s task files into `archive/<month>/` and writes a digest, both shapes are fixtures).
- [x] Reference check (read-only): this repo reads 9.43/day over 28 days at the fixed point of the check (measured 9.25 earlier the same day; the window moves).

## Done criteria

- [x] The HUD shows only the 24 h finished count and the 28-day average: `hud/pure.test.ts` (jobs line test) and `tests/journal_stats.bats` (keys).
- [x] Both figures come from the journal including `archive/`, never digests or notes: `tests/journal_stats.bats` (archive, digest, note cases).
- [x] Numerator and divisor cover the same window; a young journal says so: `tests/journal_stats.bats` (young case), `hud/model.ts` cell label.
- [x] No lifetime average, total or first-entry date in the text, `--json` or cell: `tests/journal_stats.bats` (keys case), `tests/hud_data.bats`.
- [x] Docs updated: `hud/README.md` (Jobs 24h cell), `hud/HELP.md`, `hud/scripts/ledger.md`, `hud/scripts/ledger.sh` header.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/scripts/ledger.sh` | `228-252`, header `12`, `118-123` | old stats math to replace; header comments |
| `hud/scripts/hud-lib.sh` | `447-456` | `sl-ledger-json` pass-through |
| `hud/scripts/hud-data.sh` | `161` | caller; hands over `id_root` |
| `hud/model.ts`, `types/index.d.ts` | `81-87`, `996-1008`; `112-124` | parser and cell; the type |
| `hud/README.md`, `hud/HELP.md`, `hud/scripts/ledger.md` | `105-110`, `371`, `393`; stats section; `180-184` | docs |
| `tests/ledger.bats`, `tests/hud_data.bats`, `hud/pure.test.ts`, `hud/hooks.test.tsx` | `1146-1200`; `590-600`; `892-916`; `461` | tests to rewrite |

## Closed (2026-12-15)

- Shipped in the PR that carries this close (journal move in the same PR); design PR #528, claim PR #527.
- Met: the HUD jobs line shows only `last 24h: N tasks finished / 28d average M/day` from the journal of `origin/<default>` (archive counted, digests and notes not); a young journal divides by its own span and says so; no lifetime, total or first-entry date.
- Evidence: `tests/journal_stats.bats` (12 cases), `tests/hud_data.bats`, `tests/ledger.bats`, HUD TypeScript suite 335 pass (`claude plugin test .`), docs in `hud/README.md`, `hud/HELP.md`, `hud/scripts/ledger.md`.
- Cost: about 160 ms per call on this repo (most of it process starts; `git log` is bounded with `--since`), so the optional cache from the design was not added.
- Known limits (answered in the design PR review): a shallow clone counts entries dated today; an entry dated more than three days ago and merged in the last 24 h is not seen; the start log is still written by `ledger.sh start` but nothing reads it.
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc,design_score): the probe measures whole touched files and the change touches the 2000-line `hud/scripts/ledger.sh`, `hud/model.ts` and `hud/pure.test.ts`, so their pre-existing findings count as the task's; the new `hud/scripts/journal-stats.sh` itself is shellcheck clean (design score 86 against the probe's prior record).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; tests written first (`tests/journal_stats.bats` red, then green)
- Verification (`ccxp-skills:verification-before-completion`): yes, test suites run fresh before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no skill available; design review findings fixed or answered on PR #528
