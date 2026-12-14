---
status: Open
estimation: 1
source: Owner chat 2026-12-14 (job 1118)
related: T20261124-168446, T20261124-140678
description: HUD usage indicator - 5-hour used-level strip, %left bar with pace tick, reset time
---

# T20261214-795038: HUD usage indicator: 5-hour used-level strip, %left bar with pace tick, reset time

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- The `rate` cell (opt-in) shows `20% left · runs out in 28m · reset 13:55 CST` (`rateSegs`, `hud/model.ts`). It says nothing about how usage got there, and `runs out in` only appears once a runout is already projected.
- Goal, in the owner's words: "the goal is want to see if the current usage rate of the tokens will be able to run out of subscription limits before the refill". Also: "I also like to know the historical usage of the tokens by hours".
- No usage history exists: `hud-rate-cache.sh` keeps one latest snapshot (`rate-limits.json`) and overwrites it, so a trend cannot be drawn.
- Scope chosen by the owner: option 1 (window-aligned), the 5-hour window only ("let's do 5 hour").

## Design

### Layout

One cell: `<strip> │ <bar> <pct>% │ reset <clock time> <tz abbrev>`. Three sections, each with one job.

- **Strip** (left, "histogram is the compliment of %left, e.g. %used = 1 - %left, so that I can see the usage"):
  - 20 cells of 15 minutes covering the current 5-hour window. Left edge = last refill (`resets_at` minus 5 h), right edge = next refill (`resets_at`).
  - Each cell is the %used LEVEL at that time (not the hourly change), drawn with the 8 height glyphs `▁▂▃▄▅▆▇█` over a fixed 0-100 scale (about 12.5% per step). No auto-scale: the 5-hour window climbs from 0 to 100.
  - A cell in the future, or with no sample, is `·` (a gap, never zero).
- **Bar** (middle, "using a bar to show current %left, with full width indicating 100%, and color coding the remaining bar in red and green. If we are in the red zone, we may runout of tokens before refill, if we are in the green zone, we will be ok"):
  - 10 cells, fill = %left. A `┃` tick marks the share of the window's TIME still left.
  - Red when the fill is shorter than the tick, which is the same as %used greater than the share of the window elapsed. Green otherwise. 0% left is red.
  - Red fill glyph `▓`, green `█`, so the state reads without colour (proposed default, owner has not confirmed).
- **Reset** (right, "keep the right section"): clock time with the timezone abbreviation as today (`reset 05:00 CST`). Owner decisions d166 and d167 stand: no `5h` or `5-hour limit` label, no API-equivalent cost. Proposed default: clock time only, no countdown.

### Mockups (colour in brackets)

```
0% used, 1 h in      ▁▁▁▁················ │ ████████┃█ 100% │ reset 05:00 CST   [green]
30% used, 2 h in     ▁▁▁▂▂▃▃▃············ │ ██████┃█░░  70% │ reset 05:00 CST   [green]
30% used, 1 h in     ▁▁▂▃················ │ ▓▓▓▓▓▓▓┃░░  70% │ reset 05:00 CST   [red]
100% used, 3 h in    ▁▁▂▃▄▅▆▇▇▇██········ │ ░░░░┃░░░░░   0% │ reset 05:00 CST   [red]
```

### Zone rule (one rule, reused)

- Red iff `rateRunoutSec(used, resetsAt, nowMs)` in `hud/model.ts` is non-null, or %left is 0. Green otherwise. No second formula.
- Same thresholds as that function (needs 1% used and 2 minutes into the window), so the bar colour and the existing `runs out in` text never disagree about whether a runout is projected.
- Tick position = `(resetsAt - now) / 18000`, clamped to 0..1, drawn at the nearest of the 10 cells.

### Data: a snapshot log

- New append-only log written by `hud/scripts/hud-rate-cache.sh` next to `rate-limits.json` in `<profile>/state/hud-cache/` (`$CCXP_HUD_CACHE_DIR` still overrides). Proposed name `rate-history.jsonl`, one line per sample: `{"t":<slot start epoch s>,"u":<five_hour used %>,"r":<five_hour resets_at>}`. The five-hour window only.
- One sample per 15-minute slot at most (slot = `floor(epoch / 900)`), deduped under a lock. The first sample of a slot wins (append-only); the strip's current cell is drawn from the live reading instead, so the newest cell is never up to 15 minutes stale.
- Append is atomic and under a lock. `mkdir`-style lock like `hud-ci.sh` (no `flock` on macOS); a busy lock skips the sample, never waits.
- Retention a few days (proposed 3), pruned on write; size cap (proposed 64 KiB, oldest lines dropped first). Mode 600. Numbers and times only, no secrets.
- A write failure (no cache dir, full disk, jq missing, lock stuck) never breaks the HUD: exit 0, silent, same as `write` today.
- Reading (`hud-rate-cache.sh history`): prints the samples whose `r` equals the live window's `resets_at` (small tolerance for jitter) as JSON; none means all gaps.
- **History starts when logging starts**: after the upgrade the strip is mostly `·` until samples accrue; docs and the details row say so.

### Band degradation (widest first)

- Same slot in the cell order as the `rate` cell today, and the existing band steps (`step:rate`, `drop:rate` in the ladders in `model.ts`) decide when it narrows.
- Forms: strip + bar + pct + reset (about 60 columns) -> bar + pct + reset -> `▓` or `█` + `pct%` + reset time -> colour-coded pct only -> dropped.
- `/hud details`: the SESSION row shows the full text, strip and bar included, plus the existing `runs out in` text.

### Relation to the existing `rate` cell

- Preferred: extend `rate` (same field, same opt-in, `register.tsx` and config fields unchanged). The new layout is the wide form; the current text (`20% left · runs out in 28m · reset 13:55 CST`) stays as the narrow fallback.
- The cache-file contract for the autopilot is unchanged: `rate-limits.json`, `hud-rate-cache.sh write|read|path`, exit codes, quota steering (T20261124-140678). The log is an extra file and a new verb.
- Window choice: the existing cell shows the window that runs out first (`firstToRunOut`, 5-hour or 7-day). The strip and bar are 5-hour only; see open question 4.

## Open questions for the owner (recommended default first)

1. **Amber zone near the tick.** Default: none, red and green only (as the owner described). The old cell has yellow between 10 and 30 minutes to runout (`gapTone`); the bar forms would not.
2. **Glyph change.** Default: red fill `▓`, green fill `█`, so the state reads without colour. Alternative: one glyph for both, colour only.
3. **Countdown next to the reset time.** Default: no, clock time only (d166 and d167).
4. **Weekly window.** The engine also reports a 7-day window. Default: details row only (`7d 34% left, reset ...`), no strip. If the weekly window would run out first while the 5-hour bar is green, default: a red marker `▲` after the reset time in the band, and a spelled-out line in details. Alternative: swap the whole cell to the weekly window then (today's `firstToRunOut` behaviour).
5. **Cell width.** Default: 20 cells of 15 minutes. Alternative: fewer, wider slots (10 cells of 30 minutes) to save about 10 columns.
6. **24-hour history.** The owner first asked for hourly history; deferred in favour of the 5-hour view. Default: later task, reusing the same log (retention would grow to 24 h plus).
7. **Colour of the old text forms.** The narrow fallback keeps `gapTone` (green over 30 minutes to runout, yellow, red), so a runout 2 hours away is red on the bar but green in the fallback text. Default: bar forms use the red/green zone, text forms keep `gapTone`. Alternative: one rule everywhere (red iff a runout is projected), which drops the yellow warning.

## Done when

- With `rate` on, a wide band shows `<strip> │ <bar> <pct>% │ reset <clock> <tz>` for the 5-hour window, matching the four mockups above in glyphs and colour.
- Red/green agrees with `rateRunoutSec` and the `runs out in` text in every case (same function, same thresholds); 0% left is red.
- The strip is window-aligned (left edge last refill, right edge next refill), uses the fixed 0-100 scale, and shows `·` for future cells and cells with no sample.
- The snapshot log meets the data rules above: one sample per slot, retention, size cap, mode 600, atomic append under a lock, a failed write changes nothing.
- The cell narrows through the four forms and drops, in the existing ladder position; the old text remains as the narrow fallback.
- The autopilot cache contract is unchanged (`tests/hud_rate_cache.bats` existing cases pass untouched).
- Docs updated; the open questions are answered by the owner or the defaults recorded as decisions in this file.

## Test plan

- `hud/pure.test.ts` (pure maths, no UI):
  - strip: level to glyph at the step boundaries (0, 12.5, 100), gaps (`·`) for no sample and for future cells, window edges (first cell at `resetsAt - 5h`, last cell ends at `resetsAt`), samples of an older window ignored.
  - bar: fill rounding, tick position, tick clamped at both ends, red when fill is shorter than tick, green otherwise, 0% left red.
  - zone vs `rateRunoutSec`: same verdict across a grid of (used, elapsed), including the 1% and 2 minute thresholds.
  - the four mockups: 0% used 1 h in, 30% used 2 h in, 30% used 1 h in, 100% used 3 h in, as exact strings.
- `hud/hooks.test.tsx` (the cell through the mod): wide band shows the new layout, narrower widths walk the four forms then drop, the `rate` field off shows nothing, no limits (API-key login) shows nothing and writes nothing, details SESSION row carries the full text.
- `tests/hud_rate_cache.bats` (or a new `tests/hud_rate_history.bats`): slot dedupe (two writes in one slot give one line, the next slot a second), retention prune, size cap drops oldest, lock held means skip without waiting, unwritable dir and missing jq exit 0 silently, mode 600, `history` filters by window and prints nothing for an unknown window.

## Docs to update

- `hud/README.md`: "Subscription limits cell (`rate`)" (new layout, zone rule, narrow forms), "Rate-limit cache file" (the history log and `history` verb, retention, "history starts when logging starts"), `/hud details` SESSION row.
- `hud/HELP.md`: the `## rate` section and the SESSION line (`/hud details`).
- Terms: use `glossary.md` wording (repo root); there is no `TERMS.md`. Add no new term without owner sign-off.
- Per-task decisions (the answers to the open questions) go in this file's Design section with the owner quotes (d85), not the global decisions log.

## Notes

- Out of scope: the weekly strip, a 24-hour strip, the autopilot steering changes (T20261124-140678 reads the unchanged cache), any change to `firstToRunOut` ranking for the details row.
- Foundation: T20261124-168446 (the cache file and the first `rate` cell, done).
