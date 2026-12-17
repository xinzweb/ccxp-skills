---
status: Done
estimation: 1
source: this conversation, 2026-12-16 (owner feedback after updating to 8.2.0)
related: T20261216-917005
type: feature
description: /hud details tints the rows of each group with a background (config sectionFill), not the label foreground
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-906176: /hud details: a background colour per group, not a label tint

Design approved in-conversation 2026-12-16 (the owner's request and the spec in the task brief); no separate design PR.

## TLDR

- **Type**: feature
- **Problem**: 8.2.0 told the three `/hud details` groups apart by a foreground tint of the label column; the owner wants a background colour per group instead
- **Solution**: a `sectionFill` config key (blue / purple / gray by default) drawn per row group through the existing fill machinery; dividers return wherever the background cannot be drawn
- **Done when**: `claude plugin test .` is green, the docs describe the key, and the dividers fall back under NO_COLOR, a narrow width, an unknown theme and `sectionFill: false`

## Problem

- **Type**: feature
- Owner, after updating to 8.2.0: "hud, nice try on the color, but I don't want the color to change the front color to disinguish 3 session, but to change the background color of those rows, can you do it? (that will also change the hud's config on background color)"
- 8.2.0 (T20261216-917005, PR #609) tints the label column per group (foreground): blue for CI/RCA/SUPPORT, magenta for SESSION/WORK/RELEASE/LEDGER, gray for CLONE/HUB/QUEUE/AUTOPILOT; under NO_COLOR the two dividers come back
- Wanted:
  - no foreground tint; labels go back to their previous look
  - every row of a group (top: CI, RCA, SUPPORT; session: SESSION, WORK, RELEASE, LEDGER; repo: CLONE, HUB, QUEUE, AUTOPILOT), across the full width as the fill bar is drawn today, gets that group's background (`fillStyleFor` per row group, `hud/render.tsx`, `hud/fill.ts`)
  - config key `sectionFill: { top, session, repo }`, each value like `fillColor` (named colour with theme tints, or `#rrggbb`); defaults blue / purple / gray; `fillColor` stays the one-row band fill and the fallback for an unset group; `sectionFill: false` turns it off
  - `/hud config` shows and writes the key next to `fillColor`
  - NO_COLOR, unknown width, under 40 columns, or `sectionFill: false`: no per-group background and the two dividers come back; red alert rows keep winning
- Done: tests in `hud/pure.test.ts`, `hud/configure.test.ts`, `hud/hooks.test.tsx`; `hud/README.md` (config table, Fill, details layout) and `hud/HELP.md` updated; the owner's config file is not edited

## Context

- Verified: one background today, `fillColor`, drawn per row in `hud/render.tsx` (`bandTree`) from `fillStyleFor(theme, color)` in `hud/fill.ts`; the 8.2.0 tint was `GROUP_COLOR` and `LABEL_GROUP` in `hud/model.ts` (PR #609)
- Verified: `detailRows` built one flat `Seg[][]`, so the renderer could not tell which row belongs to which group
- Verified: a named fill colour on an unknown theme is reverse video, the same for every colour, so three groups would look identical there

## Solution

- `hud/model.ts`: `detailBlocks` returns `{row, group}` per row (`detailRows` maps it back to rows); `GROUP_COLOR`, `LABEL_GROUP` and the label tint are removed; the dividers are drawn when asked (`dividers` argument, was `noColor`)
- `hud/fill.ts`: `SECTION_FILL_DEFAULT` (blue, purple, gray), `parseSectionFill`, `canFill`, `sectionFillStyles(theme, sectionFill, fillColor)`; an unset group uses `fillColor`
- `hud/render.tsx`: `bandTree` takes the per-group styles; `grouped` is true only for `/hud details` with colour, a fill bar (known width of 40 or more) and styles; rows are drawn on their group's background, else one fill plus dividers; a whole-red row stays the reverse-video red bar
- `hud/config.ts`, `hud/show.ts`, `hud/configure.ts`: the key (default, parse, report, `withConfig`) and a `Group fill` question after the fill colour (default, off, or three colours under Other)
- Alternatives rejected:
  - one config value `sectionFill: "blue,purple,gray"`: an object is self-describing and lets a group fall back to `fillColor`
  - tinting the whole row's foreground: the owner said no foreground change
  - drawing reverse video per group on an unknown theme: all three would look the same, so that case uses the dividers

## Test plan

- [x] Unit (`hud/pure.test.ts`): group tagging and dividers, `sectionFill` parse and merge, styles per theme, the config answer, `configReport`
- [x] Unit (`hud/configure.test.ts`): the `Group fill` question, off, three colours, retry, unchanged, header and option limits
- [x] Render (`hud/hooks.test.tsx`): the background per group (dark, light, config, fallback), NO_COLOR, `sectionFill: false`, under 40 columns, unknown theme, a red cell
- [x] Static (`tests/hud_config.bats`) and the whole `claude plugin test .` run
- [ ] Post-merge: the owner runs `/hud config` and `/hud details` in a real terminal (his config file is not touched here)

## Done criteria

- [x] No label foreground tint: `hud/pure.test.ts` "details groups: every row is tagged with its group, the label column is not tinted" and `hud/hooks.test.tsx` "dark theme, defaults"
- [x] Per-group background across the full width, defaults blue / purple / gray: `hud/hooks.test.tsx` "dark theme, defaults" and "light theme", `hud/fill.ts:200`
- [x] `sectionFill` key, `fillColor` fallback, `false` off: `hud/pure.test.ts` "sectionFill: parse accepts" and "styles per theme", `hud/hooks.test.tsx` "sectionFill false"
- [x] `/hud config` shows and writes it: `hud/configure.test.ts` "off writes sectionFill false", `hud/pure.test.ts` configReport test
- [x] Fallbacks with dividers (NO_COLOR, under 40 columns, unknown theme) and the alert row wins: `hud/hooks.test.tsx` "NO_COLOR", "under 40 columns", "unknown theme", "red CI"
- [x] Docs: `hud/README.md` (config table, Fill, details layout) and `hud/HELP.md` (colors, details)

## Closed (2026-12-16)

- Shipped in PR #613 (`feat(hud): per-group row backgrounds in /hud details, sectionFill config`); `claude plugin test .` 379 pass, 0 fail
- Met: every Done criterion above; the dividers fall back under NO_COLOR, under 40 columns, `sectionFill: false` and an unknown theme
- Unverified until the owner runs it: a real terminal look (`/hud config`, then `/hud details`); his config file was not touched
- Quality probe: T20261216-906176 (2026-12-16) 15 files, shellcheck clean, design score 83; no regression
- Follow-ups filed: none

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate cycle; tests were written with the code, then the old tint tests rewritten, all green
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #613 review comment
