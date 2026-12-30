---
status: In Progress
estimation: 1
source: owner, conversation 2026-12-29
type: bug
description: HUD keeps a week percent the provider has set back, holds the mode at AMBER, and shows 0% for a window it does not know
claimed_by: cc1-9f320372:2a5e3d09501d45e0
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261229-272826: Fix stale HUD usage: a week set back within the same reset time is refused

## TLDR

- **Type**: bug
- **Problem**: the HUD showed `WEEK 74%` and the mode stayed AMBER while the true figure was 4%: the rate cache refuses a lower percent within one reset time.
- **Solution**: the reading a response brought or confirmed last wins, whatever its value; the rate is counted from the fall; a window without a reading is `--`, never `0%`.
- Not explained: why Claude Code sent no 5-hour window for hours.

## Problem

- Owner: "i may have bug in the current hud usage, can you fix it?" and "current week is 4%". The HUD showed `WEEK 74%`.
- Verified on the machine where it happened (Claude Code 2.1.358, plugin 10.13.0):
  - A copy of the cache holding 74, fed `{"seven_day":{"used_percentage":4,"resets_at":1798840800}}`, kept 74 and moved `written_at`.
  - After the live `rate-limits.json` was set aside, the running HUD wrote 4 within 40 s: the engine's reading was right.
- The history log took the refused value every hour, so the trailing samples sit above the true reading; `usage-mode.sh` then computes a negative rate, cuts it to 0 and cannot see a fast burn for up to 16.8 h.
- A day window the engine does not send is drawn as `0%` with an empty bar, as if it had been measured.

## Context

- The weekly use can be set back at any time, with the same reset time or another one.
- The engine repeats the numbers of its last response for as long as a session is idle, so a lower percent cannot be accepted blindly: an idle second session would bring the old number back.
- The mod API gives `rateLimits` ("The rate-limit windows the last API response reported ... empty when none has a reading") and `cost.usd`, but no time of a reading.

## Root cause

- `newer()` in `hud/scripts/hud-rate-cache.sh`: within one `resets_at` the higher `used_percentage` wins, and an earlier `resets_at` loses.
- Introduced in `1dc6138b` (2026-11-24, T20261124-168446), deliberately, against idle sessions. Its premise "within one window usage only grows" is false.
- `_hrc-log-sample` had the same rule, so the history took the refused value too.
- The `0%` of a window without a reading was chosen in T20261217-360919 to keep the row visible at a rollover.
- Why the 5-hour window was missing: **unknown**. The docs say each window may be independently absent; no documented reason or changelog entry covers a window missing while requests are made.

## Solution

- **Which reading wins** (`hud/scripts/hud-rate-cache.sh`):
  - The mod stamps each window with `as_of`: now when the number or reset time changed, the window appeared, or the session's cost grew; else the time kept before; 0 at the first look (`stampUsage` in `hud/model.ts`).
  - The newest `as_of` wins. A reading of unknown age only fills an empty or expired window. Writers take turns under a `mkdir` lock.
  - The file adds `changed_at`, `busy_s` and, after a fall of more than one point, `dropped_at` / `dropped_to`.
- **Rate and history**: the log takes the accepted reading and a fall replaces the slot's sample. `usage-mode.sh` drops the samples before the last fall (from `dropped_at`, else from the samples themselves, so old wrong rows do no harm).
- **Unknown window**: `DAY --` in the band, details and web page; neither window known means no row, as before.
- **Missing or old reading**: a window is computed as of `as_of`; a lost window keeps its saved colour until its reset; a live lower reading drops the saved colour and hold at once.
- **Since when**: `--explain` and `/hud details` say `week reading unchanged since HH:MM`, with `although requests were made` after 3 h of responses (cost growth is the count of requests).
- **Order in the mod**: the cache is written before the helper runs, so the mode shown already counts this reading.

Alternatives rejected:

- Accept any lower value: an idle session's repeat would flip the number back and forth.
- Accept a lower value only when it falls by many points: a small set back stays refused, and an idle session's old low number can still win.
- Order by `written_at`: it says when the file was written, not when the number was read.
- Ask an API for the usage with the login token: undocumented, and the token must not be read.

Limits:

- A session still on an older plugin writes by the old rule until it is restarted.
- A response whose cost the engine cannot price does not confirm an unchanged reading.

## Test plan

- [x] `tests/hud_usage_drop.bats` (19 cases, 18 red on the old code): the real series, two sessions in turn, another reset time, restart, account switch, two writers, rounding, log, mode, `--explain`.
- [x] `hud/pure.test.ts`, `hud/hooks.test.tsx`: the stamp, the accepted reading, `--`, the details mark, the write order (`claude plugin test .`).
- [x] The new scripts read this machine's live files with `--no-write`.

## Done criteria

- [x] A real drop is accepted and an idle session cannot undo it: `tests/hud_usage_drop.bats` "drop:" cases.
- [x] Rate and run-out count from the fall, old rows do no harm: "mode: the real series" and "mode: the live files".
- [x] A window without a reading is never `0%`: `hud/pure.test.ts` "rollover keeps DAY", `hud/hooks.test.tsx` "rollover keeps DAY".
- [x] The file and `--explain` and `/hud details` say since when a reading is unchanged: "drop: the file says when", "mode: --explain says since when", "details: since when".
- [x] A missing or old reading never loosens the mode, a live lower one does: "mode: an old reading", "mode: a window that went missing", "mode: a live lower reading".
- [ ] The owner's HUD runs the fix: needs a release, which the owner decides.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/scripts/hud-rate-cache.sh` | `_hrc-merge`, `_hrc-log-sample` | which reading wins, the history log |
| `agent-pairing/scripts/usage-mode.sh` | `um-compute` | rate from the fall, held colour, since when |
| `hud/model.ts` | `stampUsage`, `rateWindows` | reading times, accepted reading, `--` |
| `hud/register.tsx` | `stampedPart`, `refresh` | stamps and writes before the helper |
| `hud/README.md` | "Subscription limits row" | the rules as documented |
