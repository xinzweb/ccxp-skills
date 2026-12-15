---
status: In Progress
estimation: 1
source: Owner chat 2026-12-14 (job 1134)
related: T20261214-795038, T20261124-140678
description: HUD - weekly usage strip like the 5-hour one, usage on its own band lines, no "history since" note
claimed_by: cc1-9f320372:dee994be9e1703e4
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261214-821921: HUD: weekly usage strip, usage on its own lines, drop the "history since" note

## TLDR

- **Type**: feature
- **Problem**: the weekly limit shows only as a `▲` marker and a text row, usage shares the main band row, and `/hud details` carries a `history since` note the owner does not want.
- **Solution**: the 7-day window gets the same strip, %left bar and reset as the 5-hour one; the two windows get their own column-aligned lines in the band and in `/hud details`; the note is removed.

## Problem

- Owner, 2026-12-14: "for the hud, we don't need to know \"history since\". feel free to do the similar histogram for weekly usage similar to the 5-hour usage. also, this token usage can be on their own line."
- `rateDetailRows` (`hud/model.ts`) appends `history since <time>` or `no history yet`.
- The weekly window has no strip and no bar (`weekMarker`, `textSegs(w7, ...)` in `hud/model.ts`); the snapshot log records `five_hour` only and keeps 3 days (`_HRC_HIST_KEEP_SEC`, `hud/scripts/hud-rate-cache.sh`).

## Context

- Builds on T20261214-795038 (`dev/JOURNAL/2026-12-14-T20261214-795038-hud-usage-strip-pace-bar.md`): strip, bar, pace tick, `usageTone`, `NO_COLOR` fill glyphs and the snapshot log.
- The `rate` cell stays opt-in (`fields`); `/hud details` draws the usage lines whether or not it is on.
- `rate-limits.json` and `write|read|path` are an autopilot contract (T20261124-140678): unchanged.

## Solution

Defaults below come from the job brief under the owner's "feel free to do"; he may change any of them. No separate design PR: the design is on `main` and the owner approved the work in conversation on 2026-12-14.

- **History note**: `history since ...` and `no history yet` are removed from code, tests and docs.
- **Weekly strip**: 21 cells of 8 hours, left edge = `resets_at` minus 7 days.
  - Same glyphs and 0-100 scale as the 5-hour strip; `·` for a future cell or one with no sample; the current cell is the live reading.
  - Same bar, pace tick, percent, `usageTone` rule (7-day window) and `NO_COLOR` fills (`▓` red, `▒` amber, `█` green).
  - Reset is always date, time and timezone (`reset 2026-12-17 13:55 CST`), also when it is today.
- **Log**: weekly samples go to a sibling file `rate-history-week.jsonl`, same line shape `{"t","u","r"}`, one per hour and window, kept 8 days, 64 KiB cap.
  - Why a sibling file: a session still running the previous plugin version rewrites `rate-history.jsonl` with its 3-day cutoff, which would cut the weekly history.
  - The 5-hour file, its 3-day retention and its lines do not change, so old lines still parse.
  - No backfill: the weekly strip starts mostly empty and fills over the week.
  - Read with a new verb, `history-week RESETS_AT`; `history` is unchanged.
- **Own lines**: the usage lines leave the main band row and sit after it, before the trend row.
  - Line 1 starts with the label `DAY` (5-hour window), line 2 with `WEEK` (7-day window), each padded to 5 columns; the window label is only in front.
    - Owner, 2026-12-14: "then 745, you can add "DAY" and 746, you can add "WEEK" in the front, and also align them. let me see".
    - The owner's labels override the "no window label" wording of d166 and d167 for these two lines only.
  - **Aligned (hard requirement)**: at every width form, both in the band and in `/hud details`, the strip start, the `│`, the bar, the percent and `reset` start in the same columns on both lines. The 20-cell strip is padded with a space to 21 columns and the percent is right-aligned in 4 columns.
    - Owner, 2026-12-14: "can you align the bars? you can pad some empty spaces there".
  - A window that is not reported has no line; a lone line keeps its label, so it still says which window it is.
  - A window with no `resets_at` shows the short text form (`DAY  58% left`, `WEEK 66% left`); it has no bar to align.
- **Narrowing** (both lines take the same form, the widest one where both fit):
  - strip, bar, percent, reset (73 columns with both lines), then bar, percent, reset;
  - then one fill glyph, percent, reset; then the percent alone. The labels stay at every form and the lines are never dropped.
- **Marker**: the weekly `▲` is removed; the week has its own line.
- **Details**: the same two lines, on their own rows of the SESSION section.
  - The form is chosen by the same rule from the space right of the section label (10 columns less than the band), so details can be one step narrower than the band; both lines stay in one form.
  - Details never drops to the percent alone, so the reset time stays; the longer line wraps instead (found while implementing: the details view must not lose information).
  - A red line gets `runs out in` after its reset time (details only, as today). It does not take part in choosing the form; a line that then does not fit wraps.
- **Rejected**:
  - One shared log file with extra keys: the old-version pruning above.
  - Dropping the usage lines on a narrow terminal: they have their own rows, so nothing competes with them.

### Layout

30% used in both windows, 2 hours into the 5-hour one and 3.5 days into the week:

```
DAY  ▁▁▁▁▂▂▂▃▃···········  │ █████┃█░░░  70% │ reset 22:59 CST
WEEK ▁▁▁▂▂▂▃▃▃▃▃·········· │ ████┃██░░░  70% │ reset 2026-12-18 13:55 CST
```

## Test plan

- [ ] `hud/pure.test.ts`: weekly strip cells (unaligned `resets_at`, gaps, current cell), exact strings for both lines at 0%, 30% and 100% used with and without `NO_COLOR` asserting matching column positions of the strip start, `│`, bar, percent and `reset`, the `DAY` and `WEEK` labels, each narrowing step, one-window and no-reset cases, no `▲`, no history note.
- [ ] `hud/hooks.test.tsx`: the mod reads both histories and draws both lines in the band and in `/hud details`.
- [ ] `tests/hud_rate_history.bats`: weekly samples (hourly slot, 8-day retention, cap, new window), `history-week`, old 5-hour lines, `rate-limits.json` unchanged.

## Done criteria

- [ ] No `history since` or `no history yet` usage note in `hud/`, `types/`, README or HELP (`hud/pure.test.ts` asserts it for details).
- [ ] With `rate` on, the band shows the `DAY` and `WEEK` lines with strip, `│`, bar, percent and `reset` in the same columns at every width form; `/hud details` shows the same.
- [ ] `rate-history-week.jsonl` covers more than 7 days within its size cap.
- [ ] README and HELP describe both lines with 0%, 30% and 100% examples.

## Repo file references

| File | Purpose |
|---|---|
| `hud/model.ts` | strip, lines, narrowing, details rows |
| `hud/register.tsx` | reads the weekly history |
| `hud/scripts/hud-rate-cache.sh` | weekly log and `history-week` |
| `hud/README.md`, `hud/HELP.md` | docs |
| `types/index.d.ts` | `rate7History` |
