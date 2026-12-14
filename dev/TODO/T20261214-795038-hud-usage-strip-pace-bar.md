---
status: In Progress
estimation: 1
source: Owner chat 2026-12-14 (job 1118)
related: T20261124-168446, T20261124-140678
description: HUD usage indicator - 5-hour used-level strip, %left bar with pace tick, reset time
claimed_by: cc1-9f320372:b73134a9b959d356
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261214-795038: HUD usage indicator: 5-hour used-level strip, %left bar with pace tick, reset time

## TLDR

- **Type**: feature
- **Problem**: the opt-in `rate` cell (`rateSegs`, `hud/model.ts:582`) shows one number and no history, and colours by minutes to runout, so it cannot tell whether usage will outlast the window.
- **Solution**: a 20-cell strip of the 5-hour %used level (new snapshot log), a 10-cell %left bar with a pace tick, the reset clock time, and one three-tone rule `usageTone` for every coloured part; weekly window in `/hud details` plus a `▲` marker.

## Problem

- **Type**: feature
- The `rate` cell (opt-in) shows `20% left · runs out in 28m · reset 13:55 CST` (`rateSegs`, `hud/model.ts`). It says nothing about how usage got there, and `runs out in` only appears once a runout is already projected.
- Goal, in the owner's words: "the goal is want to see if the current usage rate of the tokens will be able to run out of subscription limits before the refill". Also: "I also like to know the historical usage of the tokens by hours".
- No usage history exists: `hud-rate-cache.sh` keeps one latest snapshot (`rate-limits.json`) and overwrites it, so a trend cannot be drawn.
- Scope chosen by the owner: option 1 (window-aligned), the 5-hour window only ("let's do 5 hour").

## Solution

- Alternatives considered and rejected:
  - Keep `gapTone` (minutes to runout) beside the new bar: rejected, a runout 2 hours away read green in the text while the bar was red (owner: "keep consistent").
  - Two-tone red/green only: rejected by the owner ("add amber zone"); the amber margin stays a named constant so it is easy to tune.
  - Hourly-change histogram or auto-scaled strip: rejected, the 5-hour window climbs 0 to 100, so a fixed 0-100 level scale is the readable one.
  - Reading history from the engine: rejected, only the latest snapshot exists (`hud/scripts/hud-rate-cache.sh`), hence the new log.

### Layout

One cell: `<strip> │ <bar> <pct>% │ reset <clock time> <tz abbrev>`. Three sections, each with one job.

- **Strip** (left, "histogram is the compliment of %left, e.g. %used = 1 - %left, so that I can see the usage"):
  - 20 cells of 15 minutes covering the current 5-hour window. Left edge = last refill (`resets_at` minus 5 h), right edge = next refill (`resets_at`). Decided: 20 cells ("5: ok").
  - Each cell is the %used LEVEL at that time (not the hourly change), drawn with the 8 height glyphs `▁▂▃▄▅▆▇█` over a fixed 0-100 scale. Glyph index = `min(7, floor(used / 12.5))`. No auto-scale: the 5-hour window climbs from 0 to 100.
  - A cell in the future, or with no sample, is `·` (a gap, never zero). The current (in-progress) cell is drawn from the live reading.
  - Cell mapping: `resets_at` is not on a 15-minute grid (the README example is 13:55), so log slots and cells are offset. Cell `i` covers `[start + 900 i, start + 900 (i + 1))` with `start = resets_at - 5 h`; a sample (slot start `t`) belongs to cell `floor((t - start) / 900)`, a sample whose slot straddles `start` goes to cell 0, and when two samples land in one cell the later one wins. Test with an unaligned `resets_at`.
- **Bar** (middle, "using a bar to show current %left, with full width indicating 100%, and color coding the remaining bar in red and green. If we are in the red zone, we may runout of tokens before refill, if we are in the green zone, we will be ok"):
  - 10 cells. Fill = `Math.round(left / 10)` cells. Tick `┃` overlays cell `k = clamp(Math.round(timeLeftPct / 10), 1, 10)`, where `timeLeftPct` is the share of the window's TIME still left.
  - Colour is the zone tone (next section), taken from the function, never re-derived from the drawn cells (cell rounding can put the fill and the tick in the same cell).
- **Reset** (right, "keep the right section"): clock time with the timezone abbreviation as today (`reset 05:00 CST`). Owner decisions d166 and d167 stand: no `5h` or `5-hour limit` label, no API-equivalent cost. Decided: "3: clock time only", no countdown.
- **Colour scope** (default, not asked): the bar fill, the percent, the `runs out in` text and the `▲` marker carry the zone tone. The strip is dim and the reset time uses the default text colour.
- **Where `runs out in` shows**: the `/hud details` SESSION rows only (5-hour and weekly) and the no-5-hour-window text fallback. The five-part band layout above has no slot for it (the text fallback in the band is the exception, it keeps today's form): in the band the red bar, red percent and `▲` carry the warning. Decided here so the four band forms need no extra width for it.

### Zone rule: one three-tone function, used everywhere

- Owner: "1: let's add amber zone, 2: I need real color, red, amber, and green." and "keep consistent, e.g. red, amber, green".
- One new pure function `usageTone(used, resetsAt, nowMs, windowSec): Tone` in `hud/model.ts`, returning the HUD's own palette tokens `error` (red), `warning` (amber, the existing yellow) and `success` (green). The bar, the percent text, the `runs out in` text and the weekly `▲` marker all take their colour from one call per window per refresh, so they cannot disagree.
- **Red** (`error`): `left == 0`, or `rateRunoutSec(...)` is non-null, meaning the existing linear-runout rule says 100% is reached before the reset. Same function, same guards (needs 1% used and 2 minutes into the window). Equivalent on the bar: the fill is shorter than the tick (used% greater than the share of the window elapsed).
- **Amber** (`warning`): not red, the same guards hold, and the projected use at the reset is above `RATE_AMBER_PROJECTED_PCT = 80`. Projected use is `used / elapsedShare`, so 100 is exactly the red line. On the bar: the fill ends less than `0.2 × elapsed%` points above the tick.
- **Green** (`success`): everything else, including no reset time, and a window with under 1% used or under 2 minutes elapsed (too little to project).
- Why a relative margin of 80% of the limit (proposed, owner may tune it):
  - Scale-free: no noise early in the window. At 5 minutes in, 1% used is a projected 60%, green. A fixed margin of 10 points would turn that same reading amber.
  - It grows with the window: 0 points at the start, 10 points (one bar cell) half way, 16 points at 4 hours, when a miss is the most costly.
  - Boundaries: projected exactly 100% is amber, not red (`rateRunoutSec` needs the runout strictly before the reset); projected exactly 80% is green, strictly above is amber.
- **Relation to `gapTone`**: `gapTone`, `RATE_GAP_GREEN_MIN` (30) and `RATE_GAP_YELLOW_MIN` (10) grade by minutes to runout, so a runout 2 hours away read green in the text while the new bar is red. Owner answer: keep consistent. They are retired for the `rate` cell and removed (nothing else in `hud/` uses them); `usageTone` replaces them everywhere, including the details row. Consequences:
  - `runs out in` shows exactly when the tone is red and left > 0, so the text and the colour agree by construction; the whole-minute rounding is no longer needed for the colour, only for the text.
  - Amber never carries `runs out in` text (no runout is projected).
  - The d166 behaviour "colour by gap to runout, percent does not colour" changes by this owner decision; note it in the README.

### Fill glyph and colour off

- With colour on the fill glyph is `█` in all three zones; the colour alone says the zone ("I need real color").
- With colour off the fill uses `▓` red, `▒` amber, `█` green so the zone still reads. Empty cells stay `░`, the tick `┃`.
- Detection (existing code): the only no-colour mode is `NO_COLOR`, read once per render in `register.tsx` (`noColorOf`, backed by `noColorValue` in `render.tsx`) and already passed down to the renderer (`alertSegs(row, noColor)`). `bandRows` and `detailRows` in the model do not know about it, so the model gives the fill segment `text: '█…'` plus a `plain` field (the colour-off text), and `render.tsx` swaps `text` for `plain` when `noColor` is set, next to `alertSegs`. No new environment read. `compactLine` (the VS Code status line, which joins `bandRows` text at 200 columns) has no colour-off mode and keeps `█`; the colour-off `▓` red fill shares its glyph with the ctx `meter()`, accepted: the ctx meter sits in another cell and is labelled `ctx`, and the zone is also carried by the percent text.

### Mockups

Colour on (fill `█`; tone in brackets). "N h in" = elapsed in [N h, N h + 15 min), so the current cell is drawn.

```
0% used, 1 h in      ▁▁▁▁▁··············· │ ███████┃██ 100% │ reset 05:00 CST   [green]
30% used, 2 h in     ▁▁▁▁▂▂▂▃▃··········· │ █████┃█░░░ 70% │ reset 05:00 CST   [green]
36% used, 2 h in     ▁▁▁▂▂▂▃▃▃··········· │ █████┃░░░░ 64% │ reset 05:00 CST   [amber]
30% used, 1 h in     ▁▁▂▂▃··············· │ ███████┃░░ 70% │ reset 05:00 CST   [red]
100% used, 3 h in    ▁▁▂▃▃▄▅▅▆▇▇██······· │ ░░░┃░░░░░░ 0% │ reset 05:00 CST   [red]
```

- Zones: 30% at 2 h projects 75% (green); 36% at 2 h projects 90% (amber); 30% at 1 h projects 150% (red); 100% used is red.

Colour off (NO_COLOR): the same lines with the fill swapped, for the red and amber examples.

```
30% used, 1 h in     ▁▁▂▂▃··············· │ ▓▓▓▓▓▓▓┃░░ 70% │ reset 05:00 CST
36% used, 2 h in     ▁▁▁▂▂▂▃▃▃··········· │ ▒▒▒▒▒┃░░░░ 64% │ reset 05:00 CST
```

### Weekly window

- **The cell's window changes** (owner: "let's do 5 hour"; weekly via row and `▲`): today the cell shows whichever window runs out first (d167 amended, `firstToRunOut`). The new cell always shows the 5-hour window; the weekly window is reachable only through the SESSION row and the `▲`, which fires when it is worse. `firstToRunOut` stays, used for the `▲` tie-break. Docs and tests below follow this.

- Owner: "4: ok" (the weekly window in a `/hud details` row plus a `▲` marker in the band when it runs out first).
- The 7-day window gets its own `/hud details` SESSION row, e.g. `week 66% left · reset 2026-12-17 13:55 CST`, with `runs out in 38h` when red; the `week` label is a default, since the 5-hour cell carries no label (d166, d167).
- Band marker `▲`, coloured by `usageTone(...)` of the 7-day window (`windowSec` = 7 days, same function, same guards): shown when the 7-day tone is worse than the 5-hour tone (red over amber over green), or both are red and the 7-day runout comes first (`firstToRunOut` ordering). Placed after the reset time, kept in every band form that still shows the cell.
- No 5-hour window reported (the engine can drop one window on its own): the cell falls back to today's text form for the 7-day window (`66% left · runs out in 38h · reset ...`, no strip or bar), coloured by the same rule.
- A 5-hour window with no `resets_at`: the strip, tick and reset time cannot be placed, so the cell uses the same text form as the no-5-hour fallback without the reset part (`66% left`), tone from `usageTone` (green, red at 0% left). Covered by a test.
- `▲` needs a 5-hour window with a `resets_at` to compare against: in either fallback form (no 5-hour window, or no `resets_at`) the cell already carries the weekly or the bare reading and `▲` is not drawn. The text fallback keeps today's form and today's narrowing (`rateSegs` with its existing variants, `runs out in` included when red, so the band text fallback is the one band form that can show it); the third `step:rate` simply maps to the narrowest existing variant (`fitRow` clamps the variant index).

### Data: a snapshot log

- New append-only log written by `hud/scripts/hud-rate-cache.sh` next to `rate-limits.json` in `<profile>/state/hud-cache/` (`$CCXP_HUD_CACHE_DIR` still overrides). Proposed name `rate-history.jsonl`, one line per sample: `{"t":<slot start epoch s>,"u":<five_hour used %>,"r":<five_hour resets_at>}`. The five-hour window only.
- One sample per 15-minute slot at most (slot = `floor(epoch / 900)`), deduped under a lock. The first sample of a slot wins (append-only); the strip's current cell is drawn from the live reading, so the newest cell is never up to 15 minutes stale.
- Append is atomic and under a lock. `mkdir`-style lock like `hud-ci.sh` (no `flock` on macOS); a busy lock skips the sample, never waits.
- Retention a few days (proposed 3), pruned on write; size cap (proposed 64 KiB, oldest lines dropped first). Mode 600. Numbers and times only, no secrets.
- A write failure (no cache dir, full disk, jq missing, lock stuck) never breaks the HUD: exit 0, silent, same as `write` today.
- Reading (`hud-rate-cache.sh history`): prints the samples whose `r` equals the live window's `resets_at` (tolerance 60 s for jitter; the history read shares the 60 s unchanged-reading skip of `write`, so it can be up to 60 s stale, harmless because the current cell is drawn live) as JSON; none means all gaps.
- **History starts when logging starts**: after the upgrade the strip is mostly `·` until samples accrue; docs and the details row say so (details wording: `history since <HH:MM>` where the time is the first sample of the live window, or `no history yet` when there is none).

### Band degradation (widest first)

- Same slot in the cell order as the `rate` cell today; the band steps (`step:rate`, `drop:rate` in the `off` and `on` ladders in `model.ts`) decide when it narrows.
- The ladders have two `step:rate` entries today (three forms, then drop). Four forms need a **third `step:rate`** in both ladders, right after the existing two and before `drop:rate`; the `rate` cell's form index runs 0-3 and the cell drops after step 3.
- Forms: strip + bar + pct + reset (about 60 columns) -> bar + pct + reset -> one fill glyph (`█`, or the colour-off glyph of the tone) + `pct%` + reset time -> tone-coloured pct only -> dropped. The `▁` strip and `▲` follow the rules above; `▲` is appended to every form and is not counted in the form widths. Tests: one case per form (strip form 60 columns, bar form, glyph form, pct-only form) at the width where each applies.
- `/hud details`: the SESSION row shows the full text, strip and bar included, plus `runs out in` when red.

### Relation to the existing `rate` cell

- Extend `rate` (same field, same opt-in; the config fields are unchanged). The current text form (`20% left · runs out in 28m · reset 13:55 CST`) stays only for the no-5-hour-window fallback; the details row uses the full layout (see Band degradation).
- **Plumbing** (the model is pure over `Snapshot`): add an optional `rateHistory` field to `Snapshot` (the samples of the live window: `{t, u}[]`, empty or absent means all gaps). `register.tsx` fills it by running `hud-rate-cache.sh history` at the same refresh that already calls `write`, never on the render path and with the same silent-failure rule; a read failure leaves it empty. This is the one change to `register.tsx` beyond the `plain` swap in `render.tsx`.
- The cache-file contract for the autopilot is unchanged: `rate-limits.json`, `hud-rate-cache.sh write|read|path`, exit codes, quota steering (T20261124-140678). The log is an extra file and a new verb.

## Decisions (owner, 2026-12-14)

- "1: let's add amber zone, 2: I need real color, red, amber, and green. 3: clock time only, 4: ok, 5: ok, 6: ok. L431, keep consistent, e.g. red, amber, green."
- Amber zone: yes. Real colours red, amber (the existing yellow), green; non-colour glyphs only with colour off. One rule everywhere.
- Reset: clock time only. Weekly: details row plus `▲`. Width: 20 cells of 15 minutes. 24-hour strip: later.

## Remaining small defaults (no owner answer needed unless they object)

- The amber margin (projected use above 80% of the limit) is proposed by this task; the owner may change the number.
- Strip dim and reset time in the default colour (colour is on the bar, percent, runout text and `▲`).
- The details-row label `week` for the weekly window.
- `runs out in` is not shown in the band, only in the details rows and the text fallback (the band's red bar, red percent and `▲` carry the warning). This reverses what the README and HELP promise for the band today; the owner may ask for it back.

## Follow-up (not filed here)

- 24-hour history strip: reuses the same log, with retention raised above 24 h. Own task when wanted.

## Done criteria

- [x] With `rate` on, a wide band shows `<strip> │ <bar> <pct>% │ reset <clock> <tz>` for the 5-hour window, matching the five mockups above in glyphs and tone, in real theme colours (`success`, `warning`, `error`). Verified by `hud/pure.test.ts` (mockup strings), `hud/hooks.test.tsx`.
- [x] One function, `usageTone`, colours the bar, the percent, the `runs out in` text and the `▲` marker; `gapTone` and its constants are gone; `runs out in` (details rows and the text fallback) shows exactly when the tone is red and left > 0. Verified by `hud/pure.test.ts` (usageTone and agreement grid).
- [x] Red agrees with `rateRunoutSec` (same guards) while `left > 0`; amber is projected use above 80% and not red; 0% left is red, where `left == 0` means `Math.round(used) >= 100` (the `leftOf` rounding). Verified by `hud/pure.test.ts` (usageTone boundaries).
- [x] Colour off (`NO_COLOR`) swaps the fill to `▓` red, `▒` amber, `█` green in the band and details; colour on is `█` throughout. Verified by `hud/pure.test.ts`, `hud/hooks.test.tsx` (w.noColor).
- [x] The strip is window-aligned (left edge last refill, right edge next refill), uses the fixed 0-100 scale, and shows `·` for future cells and cells with no sample. Verified by `hud/pure.test.ts` (strip tests).
- [x] The snapshot log meets the data rules above: one sample per slot, retention, size cap, mode 600, atomic append under a lock, a failed write changes nothing. Verified by `tests/hud_rate_history.bats`.
- [x] The cell narrows through the four forms and drops, in the existing ladder position, with a third `step:rate` added to both ladders. `Snapshot.rateHistory` is filled from `hud-rate-cache.sh history` at the refresh that already writes the cache. The weekly window has its details row and its `▲` marker. Verified by `hud/hooks.test.tsx` (width walk, weekly row).
- [x] The autopilot cache contract is unchanged (`rate-limits.json`, `write|read|path`, exit codes). Verified by `tests/hud_rate_cache.bats`: every case passes, one assertion edited: "no leftover temp files" counted every file in the cache directory, and the new history log lives in the same directory, so it now ignores `rate-history.jsonl` (the test's intent, no leftover temp files, is kept).
- [x] Docs updated; this file's decisions section stays the record of the owner answers. Verified by `hud/README.md`, `hud/HELP.md`.

## Test plan

- [x] `hud/pure.test.ts` (pure maths, no UI):
  - `usageTone` boundaries: projected 79.9 / 80 / 80.1 (green, green, amber), 99.9 / 100 / 100.1 (amber, amber, red), the guards (used 0.99 vs 1, elapsed 119 s vs 120 s: green below), `left == 0` and `used == 100` red, no reset time green, a reset in the past dropped.
  - Text/bar agreement over a grid of (used, elapsed): `runs out in` (details rows and the text fallback) present iff the tone is red and left > 0; the bar, percent and text segments carry the same tone token; amber never has runout text.
  - For `left > 0`, `usageTone` red iff `rateRunoutSec` is non-null (property over the grid), for both `windowSec` values (5 h, 7 d). `rateRunoutSec` returns null at `used >= 100`, so the full-window case is the separate `left == 0` case in the previous item.
  - strip: level to glyph at the step boundaries (0, 12.4, 12.5, 100), gaps for no sample and for future cells, window edges (first cell at `resetsAt - 5h`, last cell ends at `resetsAt`), samples of an older window ignored.
  - bar: fill rounding, tick cell `k` including the clamps at 1 and 10.
  - the five mockups as exact strings (colour on) and the two colour-off lines.
  - no `resets_at` and no-5-hour-window cells: text fallback form, tone from `usageTone`, no `▲`, steps through the ladder indices as described; the details row shows `history since <HH:MM>` or `no history yet`.
  - weekly `▲`: shown when the 7-day tone is worse, when both are red and 7-day runs out first, not when 5-hour is worse or equal; coloured by the 7-day tone; no 5-hour window falls back to the text form.
  - the old `gapTone` tests, the colour assertions in the `rate cell` tests and the "window that runs out first" tests are rewritten to the new rules.
- [x] Render layer (`hud/pure.test.ts` or `hud/hooks.test.tsx`): `plain` text replaces the fill when `noColor` is set and is ignored otherwise.
- [x] `hud/hooks.test.tsx` (the cell through the mod): the history read fills `rateHistory` (a failing or empty read gives all gaps, never an error); wide band shows the new layout, narrower widths walk the four forms then drop, `rate` off shows nothing, no limits (API-key login) shows nothing and writes nothing, details SESSION row carries the full text and the weekly row, `NO_COLOR` (existing `w.noColor`) shows `▓` `▒` `█`.
- [x] `tests/hud_rate_cache.bats` (or a new `tests/hud_rate_history.bats`): slot dedupe (two writes in one slot give one line, the next slot a second), retention prune, size cap drops oldest, lock held means skip without waiting, unwritable dir and missing jq exit 0 silently, mode 600, `history` filters by window (including the 60 s tolerance on `r`) and prints nothing for an unknown window.

## Docs to update

- `hud/README.md`: "Subscription limits cell (`rate`)" (new layout, the three-tone rule and its margin, `gapTone` retired and the old colour paragraph at line 286 replaced, `NO_COLOR` glyphs, weekly row and `▲`), "Rate-limit cache file" (the history log and `history` verb, retention, "history starts when logging starts"), `/hud details` SESSION row.
- `hud/HELP.md`: the `## rate` section, the SESSION line (`/hud details`) and the `## colors` bullet for `▲`/`▼`: the new `▲` is an amber or red weekly-limit warning, a different meaning from the green `▲` / red `▼` above or below average in other cells; say so there.
- Also in `hud/README.md`: the "Which window" paragraph (the cell is now always the 5-hour window) and the SESSION table entry (about line 333).
- Terms: use `glossary.md` wording (repo root); there is no `TERMS.md`. Add no new term without owner sign-off.
- Per-task decisions go in this file's Design section with the owner quotes (d85), not the global decisions log.

## Root cause

- The cell grew from the autopilot cache work (T20261124-168446): `rateSegs` colours by `gapTone` (`hud/model.ts:465`) and reads one latest reading from `rate-limits.json`, so no history and no pace reference exist (owner decision d166, amended by this task).
- Introduced deliberately as the first `rate` cell; this task is the planned extension, not a regression.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | 461-470, 535-600, 1050, 1552 | `gapTone` (removed), `rateWindows`, `rateSegs`, the band cell and the details row |
| `hud/render.tsx` | 40-60 | `alertSegs` and the `plain` swap for colour off |
| `hud/register.tsx` | 186-250 | `usagePart`, `writeRateCache`, where `rateHistory` is filled |
| `hud/scripts/hud-rate-cache.sh` | whole file | new `history` verb and the snapshot log |
| `types/index.d.ts` | 350-360 | `Snapshot.rateHistory` |

## Notes

- Out of scope: the weekly strip, the 24-hour strip, the autopilot steering changes (T20261124-140678 reads the unchanged cache).
- Foundation: T20261124-168446 (the cache file and the first `rate` cell, done).
