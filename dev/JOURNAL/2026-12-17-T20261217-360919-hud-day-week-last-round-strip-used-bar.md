---
status: Done
estimation: 3
source: owner conversation 2026-12-17 (preview r1314, "let's do it")
related: T20261217-382291
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-360919: HUD DAY/WEEK: always visible, last round as gray strip background, bars count USED

## TLDR

- **Type**: feature
- **Problem**: DAY drops at every 5-hour rollover, the strip shows `·` for the future, and the bar and percent count what is LEFT while the strip counts USED.
- **Solution**: keep DAY and WEEK always (a rolled window is 0% used), draw not-yet-reached strip cells from the last round in dim gray, make bar and percent count USED with `$` as the share of window time elapsed, and keep 15 days of weekly history so a last-week strip exists.

## Problem

- Owner, 2026-12-17: "I want a new improvement of HUD on DAY and WEEK. (1) first, always keep them visible. (2) second, using gray out to show the "last round" numbers, and the full brightness for current round numbers. So that I know are we getting better or worse (3) third, reverse the remaining % bar to the used % bar to keep the histogram and current consistent."
- "I don't need arrow to show better or worse, the last round is the background, so I will directly see it."
- "I mean the histogram not restart from the "." but to use last round's number as background? and the current usage, is same as today. Also, I believe we decide to change the | into $."
- After the preview and the explanation that the `$` pace tick then marks the share of window TIME passed: "I see. I see. you are right. Let's try yours first. let's do it."
- Target look: the owner's r1314 preview (`ccxp-context/previews/r1314-proposed.txt` and `.ansi` in the owner's profile, not in this repo; the three layouts are under "Target look" below). Evidence of today's behaviour: `rateWindows` returns no window once `resetsAt` has passed (`hud/model.ts:558-568`), `usageStrip` draws `·` for every future cell (`hud/model.ts:632`), `usageBar(left, ...)` and `leftOf` count what is left (`hud/model.ts:570`, `639`).
- No release, version bump, tag or publish: the owner asks for the release after this wave.

## Target look

- From the owner's preview; gray cells are drawn here with the braille ramp (`⢀⣀⣄⣤⣦⣶⣷⣿` = the same 8 levels as `▁..█`) because plain text cannot show gray; in the HUD they are `▁..█` in ANSI 90.

```text
(a) mid-window: DAY 42% used, 3.1h in; WEEK 58% used, day 4.3 of 7
DAY ▁▂▃▄⣦ ████░$░░░░ 42% ↻18:20 || WEEK ▁▂▃▄▅⣶⣷ █████$░░░░ 58% ↻12-18 16:00 CST
DAY  ▁▂▃▄⣦   │ ████░$░░░░  42% │ reset 18:20 CST
WEEK ▁▂▃▄▅⣶⣷ │ █████$░░░░  58% │ reset 2026-12-18 16:00 CST

(b) just after a DAY rollover: new window, reset not known yet
DAY ⣀⣦⣶⣷⣷ $░░░░░░░░░ 0% ↻--:-- || WEEK ▁▂▃▄▅⣶⣷ █████$░░░░ 58% ↻12-18 16:00 CST
DAY  ⣀⣦⣶⣷⣷   │ $░░░░░░░░░   0% │ reset not known yet

(c) DAY 4% used, WEEK 96% used, no last week in the log yet
DAY ▁⣦⣶⣷⣷ $░░░░░░░░░ 4% ↻18:20 || WEEK ···▃▅█· ███████$██ 96% ↻12-18 16:00 CST
```

## Context

- Strips exist since T20261214-795038 (DAY) and T20261214-821921 (WEEK); the `$` tick since T20261217-382291 (bb8d87e0). Both rows draw through `usagePiece` (band) and `usageLine` (`/hud details`).
- The history logs (`rate-history.jsonl`, 3 days; `rate-history-week.jsonl`, 8 days) hold `{t,u,r}` lines; `r` is the window's reset time, so one file already holds several rounds (verified: `hud/scripts/hud-rate-cache.sh` `_hrc-log-sample`).
- Successive windows differ in `r` by at least the window length (a 5-hour window starts at the first request after the last one expired; the weekly one is anchored), far more than the 60 s match tolerance of `history`, so a round is a cluster of `r` values (assumed from the engine's behaviour, covered by tests with synthetic logs).

## Solution

- **Data, no schema change**: two new read verbs `rounds` and `rounds-week` print the newest rounds of a log, newest first, at most 3: `[{"r":<resets_at>,"s":[{"t","u"},...]}]`. A round groups lines whose `r` is within 60 s. Weekly retention rises from 8 to 15 days (`_HRC_WEEK_KEEP_SEC`). On-disk lines are unchanged.
- **Plumbing** (`hud/scripts/hud-data.sh`): the helper JSON carries the rounds of both logs as `rate_rounds` (absent without a log), so the mod spawns nothing extra and a window is known before the engine's first report.
- **Model** (`hud/model.ts`):
  - `rateWindows` keeps a window the engine no longer reports: newest round still live gives its last `u` and `r`; newest round expired gives a rolled window (0% used, no reset time, `rolled`).
  - `usageStrip` returns styled cells: reached cells from this round (bold, as today), unreached cells from the previous round in gray (`gray`), past gaps `·` dim; an unreached cell with no previous round stays `·`.
  - Bar and percent count USED: fill `round(used / 10)` cells, `$` at `clamp(round(timeElapsedPct / 10), 1, 10)`; `58% used` for a window with no reset time; rolled windows show `↻--:--` (band) and `reset not known yet` (details).
- **Render** (`hud/render.tsx`, `hud/fill.ts`): `Seg.gray` draws ANSI 90 (`gray`); under `NO_COLOR` no colour is passed, the dim (non-bold) attribute stays.
- **Docs and legend**: `hud/legend.ts` USAGE group, `hud/HELP.md` rate section, `hud/README.md` (rate row, logs, retention 15 days).
- **Alternatives rejected**:
  - Arrows or a delta for better/worse: the owner dropped them ("the last round is the background").
  - Ghost of last round inside the bar: the preview and the owner's choice keep the bar plain.
  - A new log file or a `prev` field per line: a schema change (MAJOR under d100000184, needs `/migrate`); rounds are derivable from `r`.
  - Reading the whole log from the mod every 15 s: a memoised read per live window is enough, the previous round does not change within a window.

## Test plan

- [x] `hud/pure.test.ts`: `usageStrip` (this round bright, last round gray, past gap `·`, rolled all gray, week 7 cells), `usageBar` (used fill, `$` at start, middle, end), `rateWindows` (rolled DAY kept, newest round live, expired beyond reach), usage row and details strings, `NO_COLOR`, legend drift.
- [x] `hud/hooks.test.tsx`: rounds output fills the gray cells through the mod, rollover keeps DAY with `↻--:--`, no limits and no history draws nothing and writes nothing.
- [x] `tests/hud_rate_history.bats`: weekly retention 15 days, `rounds` / `rounds-week` (newest first, at most 3, grouping by `r`, empty is quiet, bad input exits 64).
- [x] CI: `claude plugin test .`, bats, markdown lint, repo checks.

## Done criteria

- [x] DAY and WEEK stay visible at a rollover: `hud/pure.test.ts` rateWindows and usage row rollover cases.
- [x] Strip: reached cells bright, unreached last-round cells gray, past gaps `·`: `hud/pure.test.ts` usageStrip cases, `hud/hooks.test.tsx` gray cell case.
- [x] Bar and percent count USED, `$` marks time elapsed (start, middle, end): `hud/pure.test.ts` usageBar and usage row cases.
- [x] Band and `/hud details` agree: `hud/pure.test.ts` details usage cases.
- [x] `NO_COLOR` removes colour only: `hud/hooks.test.tsx` NO_COLOR case.
- [x] Weekly retention is 15 days and `rounds` verbs read previous rounds: `tests/hud_rate_history.bats`.
- [x] Legend, HELP.md and README updated, drift tests green: `tests/hud_legend.bats`, `tests/hud_help.bats`.

## Closed (2026-12-17)

- Shipped in the implementation PR of this file's close commit: `hud/model.ts` (`rateWindows`, `usageStripCells`, `usageBar`), `hud/render.tsx`, `hud/fill.ts`, `hud/legend.ts`, `hud/HELP.md`, `hud/README.md`, `hud/scripts/hud-rate-cache.sh` (`rounds`, 15 days), `hud/scripts/hud-data.sh` (`rate_rounds`).
- Verified before the PR: `claude plugin test .` 377 pass, 0 fail; `bats tests/` 4875 cases, the only failures came from this session's `CCXP_NO_ACTIVE`, `DRIVE_NO_ACTIVE` and `GH_CONFIG_DIR` variables and pass without them; `claude plugin validate .` passed; a render from a real usage log matched the preview's case (c). The independent review's three minor findings were fixed (stand-in percent from `rate-limits.json`, plain-text and `NO_COLOR` last-round cells, stale wording).
- Not verified: the look in a live session (needs the next release and `/reload-plugins`). The gray is `#767676`.
- Known limits: the gray last week appears only once the weekly log holds two weeks; a session on an older plugin still cuts that log back to 8 days; an account that switched from a subscription to an API key keeps its last rows until the HUD cache is removed.
- No release, version bump or tag (the owner asks for the release after this wave).
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe compares against the previous task's different files; this one touches the large `hud-data.sh`, `model.ts` and test files, and the shellcheck notes are the pre-existing unfollowed `source` lines.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, the skill was not loaded; tests were updated and added with the change, not red first
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 (pre-pr)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, review findings were checked and fixed directly
