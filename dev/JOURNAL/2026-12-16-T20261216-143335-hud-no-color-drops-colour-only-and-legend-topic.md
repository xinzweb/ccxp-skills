---
status: Done
estimation: 1
source: owner request in conversation, 2026-12-16 (after running /hud help); follows PR #613 (T20261216-906176, the retro look)
related: T20261216-906176
type: feature
description: HUD NO_COLOR drops colour only (no fallback machinery) and a new /hud help legend topic
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-143335: HUD: NO_COLOR drops colour only, and add /hud help legend

## TLDR

- NO_COLOR now only removes colour: the same rows and text as the retro look, with bold, underline and the marks kept.
- Deleted the NO_COLOR-only paths: `plainSegs` and the `plain` text, the `marker` uppercasing in `alertSegs`, the gray fill (`FILL_BG`, `fillRow`, `fillStyleFor`, `themeOf`), the reverse video and the two dividers.
- Under 40 columns or with an unknown width the same retro look is drawn (only the cut to the width differs).
- New `/hud help legend`: every glyph by row, built from one table (`hud/legend.ts`), guarded by a TS test and `tests/hud_legend.bats`.

## Problem

- **Type**: feature
- Owner's words after running `/hud help`: "well, let's also patch up the hud. I am not sure why we support both colored an uncolored? also, it will be good to have a quick legend for the emojis we used."
- Asked what to do with NO_COLOR, the owner answered "Drop colour only (Recommended)": keep honouring NO_COLOR (it is a standard), but delete the extra fallback machinery (the dividers coming back, the plain fill glyphs, the uppercased alert markers). Under NO_COLOR the screen just loses colour.
- Today (after PR #613) NO_COLOR and a terminal under 40 columns (or an unknown width) still draw the OLD fallbacks: gray fill, reverse-video failure, the two dividers, shouted markers, block fill glyphs.

### What "done" looks like

- **NO_COLOR = colour removed only**
  - Same rows and text as the retro look, minus the colours (no foreground colour, no background, no inverse anywhere); bold, underline and the check and cross marks stay, so a failure reads as bold + underline + cross.
  - Removed: the `plain` fill-text swap (`plainSegs`), the marker uppercasing in `alertSegs`, the dividers, the gray fill, the reverse video.
  - Under 40 columns or with an unknown width: the same retro look, no dividers (if impossible, one line of reasoning in the PR).
  - Code and tests that only served those paths are deleted.
- **`/hud help legend`**
  - New help topic, listed in the topics list, showing every glyph the HUD draws, grouped by row (WORK, QUEUE, AUTOPILOT, bus, usage, CI and nightly, the retro failure style), one line per glyph: glyph, meaning, example.
  - Built from one table in code if practical, with a test that every glyph literal used in `hud/model.ts` appears in the legend, so it cannot drift.
  - No extra row in `/hud details`; at most a dim pointer to `/hud help legend` in the existing help text.
- **Docs**: `hud/README.md` and `hud/HELP.md` updated (the NO_COLOR text, the colors topic, the legend topic).

## Context

- PR #613 (T20261216-906176) shipped the retro look but left the old fallbacks for NO_COLOR and under 40 columns (`hud/render.tsx` `bandTree`, `alertSegs`, `plainSegs`; `hud/fill.ts` `fillRow`, `fillStyleFor`, `FILL_BG`; `hud/model.ts` the `dividers` argument, `Seg.plain`, `Seg.marker`).
- Verified: the retro branch already drew everything with `fitSegs`, so under 40 columns it only needed a guard for an unknown width (no `NaN` cut).
- Verified: the VS Code status line (`compactLine`) was the one other user of `Seg.plain`; it now draws the band's `█` fill like everything else (no tone glyph swap).

## Solution

- `bandTree` has one path: rows from `detailBlocks` or `bandRows`, `fitSegs` when the width is known, `retroProps(seg, color)` with `color` left out under NO_COLOR.
- `detailBlocks` and `detailRows` lose the `dividers` argument; every row always has its group.
- `legend.ts` holds `LEGEND` (groups of glyph, meaning, example) and `legendText()`; `helpText` swaps the body of the `legend` topic for it, so `HELP.md` only has the index line.
- Alternatives rejected:
  - Keep `plain` for the VS Code line only: it would keep the `▓ ▒` glyphs the owner wants gone, and the legend would need to explain them.
  - A legend written by hand in `HELP.md`: it drifts; a table plus a test cannot.
  - Reading `model.ts` in the TS test: the test runner refuses `node:fs`, so the source scan is a bats test and the TS test renders a full snapshot and checks the drawn glyphs.

## Root cause

- PR #613 (commit `fbfab2cf`, T20261216-906176) drew the retro look only when colour was on and the width known (`hud/render.tsx` `const retro = !noColor && canFill(columns)`), and kept the older gray, reverse-video and divider look as "for now" fallbacks. Deliberate, and flagged in the code as temporary; this task is the follow-up it promised.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/render.tsx` | `bandTree` | one drawing path; `noColor` leaves out the colour |
| `hud/fill.ts` | `retroProps`, `fitSegs` | retro props without colour; the gray fill helpers are removed |
| `hud/model.ts` | `Seg`, `detailBlocks`, `usageLine` | `plain`, `marker` and the dividers removed |
| `hud/legend.ts` | `LEGEND`, `legendText` | the one glyph table |
| `hud/help.ts` | `helpText` | prints the legend for the `legend` topic |
| `hud/HELP.md`, `hud/README.md` | colors, legend, Look | docs |
| `tests/hud_legend.bats`, `tests/hud_config.bats` | whole files | source-level guards |

## Test plan

- [x] `hud/hooks.test.tsx`: NO_COLOR details has the same texts as colour with no colour, background, inverse or divider; failure is bold and underlined; under 40 columns and an unknown width are the retro look.
- [x] `hud/pure.test.ts`: `retroProps` without a colour; no dividers at any width; the usage bar is `█` in every tone; legend table, `/hud help legend`, and a rendered-glyph drift guard.
- [x] `tests/hud_legend.bats`: every non-ASCII literal in `hud/model.ts` is in `hud/legend.ts`; `tests/hud_config.bats`: the removed paths stay removed.

## Done criteria

- [x] NO_COLOR is the same rows and text minus colour: `hud/hooks.test.tsx` "/hud details with NO_COLOR: the same rows and text as in colour".
- [x] Failure under NO_COLOR is bold + underline + the cross, not shouted: `hud/hooks.test.tsx` "CI red with NO_COLOR".
- [x] NO_COLOR-only paths and their tests are gone: `tests/hud_config.bats` "the gray NO_COLOR fallback is gone".
- [x] Under 40 columns or unknown width is the retro look without dividers: `hud/hooks.test.tsx` "/hud details with under 40 columns" and "with an unknown width".
- [x] `/hud help legend` is listed and complete, one line per glyph from one table: `hud/pure.test.ts` "legend: the groups cover every row" and "legend: /hud help legend prints the table".
- [x] Every glyph of `hud/model.ts` is in the legend: `tests/hud_legend.bats` "every glyph literal used in hud/model.ts appears in hud/legend.ts" and `hud/pure.test.ts` "legend: every glyph a rendered band or details screen draws".
- [x] Docs updated: `hud/README.md` (Look, usage, CI) and `hud/HELP.md` (overview, colors, legend, details).

## Closed (2026-12-16)

- Shipped in **PR #616** (staging PR #614, claim PR #615). All done criteria above are met by tests that ran green locally (`claude plugin test .`: 365 pass) and in CI.
- Quality probe: shellcheck clean on the touched files; no scanners installed locally (`jscpd`, `gitleaks`, `kcov` skipped), so no regression to explain.
- Design note: the VS Code status line (`compactLine`) lost its `▓ ▒` tone glyphs with `Seg.plain`; it draws the band's `█` fill now.
- External or unverified: none. No follow-up tasks filed. Release: none cut (owner's call).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes in practice, Phase 3.0 code-class: the new and changed tests were written first and run red (12 fails) before the code change.
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 evidence (tests, bats, lint) and /address-pr §2.a
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR comments
