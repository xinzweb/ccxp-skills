---
status: Done
estimation: 1
source: this conversation, 2026-12-16 (owner feedback after updating to 8.2.0)
related: T20261216-917005
type: feature
description: /hud details draws each group on a fixed black or white background, not a label foreground tint
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-906176: /hud details: a background per group, not a label tint

Design approved in-conversation 2026-12-16 (the owner's request and the spec in the task brief); no separate design PR.

## TLDR

- **Type**: feature
- **Problem**: 8.2.0 told the three `/hud details` groups apart by a foreground tint of the label column; the owner wants the rows' background to tell them apart
- **Solution**: owner's final scheme (previews, 2026-12-16): top and repo groups black on white, session group white on black, status colours kept as text colours, no reverse video; fixed, no config key
- **Done when**: `claude plugin test .` is green, the docs describe the look, and the dividers fall back under NO_COLOR and under 40 columns

## Problem

- **Type**: feature
- Owner, after updating to 8.2.0: "hud, nice try on the color, but I don't want the color to change the front color to disinguish 3 session, but to change the background color of those rows, can you do it? (that will also change the hud's config on background color)"
- 8.2.0 (T20261216-917005, PR #609) tints the label column per group (foreground): blue for CI/RCA/SUPPORT, magenta for SESSION/WORK/RELEASE/LEDGER, gray for CLONE/HUB/QUEUE/AUTOPILOT; under NO_COLOR the two dividers come back
- Wanted (the first draft; the final scheme is under Solution):
  - no foreground tint; labels go back to their previous look
  - every row of a group (top: CI, RCA, SUPPORT; session: SESSION, WORK, RELEASE, LEDGER; repo: CLONE, HUB, QUEUE, AUTOPILOT), across the full width as the fill bar is drawn today, gets that group's background (`fillStyleFor` per row group, `hud/render.tsx`, `hud/fill.ts`)
  - config key `sectionFill: { top, session, repo }`, each value like `fillColor` (named colour with theme tints, or `#rrggbb`); defaults blue / purple / gray; `fillColor` stays the one-row band fill and the fallback for an unset group; `sectionFill: false` turns it off
  - `/hud config` shows and writes the key next to `fillColor`
  - NO_COLOR, unknown width, under 40 columns, or `sectionFill: false`: no per-group background and the two dividers come back; red alert rows keep winning
- Done: tests in `hud/pure.test.ts`, `hud/configure.test.ts`, `hud/hooks.test.tsx`; `hud/README.md` (config table, Fill, details layout) and `hud/HELP.md` updated; the owner's config file is not edited

## Context

- Verified: one background today, `fillColor`, drawn per row in `hud/render.tsx` (`bandTree`) from `fillStyleFor(theme, color)` in `hud/fill.ts`; the 8.2.0 tint was `GROUP_COLOR` and `LABEL_GROUP` in `hud/model.ts` (PR #609)
- Verified: `detailRows` built one flat `Seg[][]`, so the renderer could not tell which row belongs to which group
- History: a first version of this PR had a `sectionFill` config key (blue / purple / gray); after the owner saw previews he chose a fixed black and white scheme, so the key and its `/hud config` question were dropped before release (no migration)

## Solution

- `hud/model.ts`: `detailBlocks` returns `{row, group}` per row (`detailRows` maps it back to rows); `GROUP_COLOR`, `LABEL_GROUP` and the label tint are removed; dividers are drawn only when asked (`dividers` argument, was `noColor`)
- `hud/fill.ts`: `DETAIL_LOOK` (top and repo `#000000` on `#ffffff`, session `#ffffff` on `#000000`, with a darker status colour set on white and a brighter one on black) and `groupTextColor`; `canFill`
- `hud/render.tsx`: `bandTree` draws a details row in its group's look when colour is on and the fill bar is drawn (width of 40 or more); a red cell is bold red text, not reverse video; otherwise one fill plus the dividers, the old look; the one-row band is unchanged
- `fillColor` stays the one-row band's fill only; no new config key; `/hud config` is unchanged except the wording of its fill-colour question (it now says it is for the one-row band)
- Alternatives rejected:
  - a `sectionFill` key with per-group colours: the owner chose one fixed scheme
  - reverse video for the CI failure in details: the owner does not like it, bold red text instead
  - a theme-dependent look: black and white is the same on every theme

## Test plan

- [x] Unit (`hud/pure.test.ts`): group tagging and dividers, `DETAIL_LOOK` and `groupTextColor`, `sectionFill` gone
- [x] Render (`hud/hooks.test.tsx`): the look per group on dark, light and auto themes with a `fillColor` set, a red CI as bold red text without reverse video, NO_COLOR, under 40 columns, the one-row band unchanged
- [x] Static (`tests/hud_config.bats`) and the whole `claude plugin test .` run
- [ ] Post-merge: the owner looks at `/hud details` in a real terminal

## Done criteria

- [x] No label foreground tint: `hud/pure.test.ts` "details groups: every row is tagged with its group" and `hud/hooks.test.tsx` "top and repo rows are black on white"
- [x] Black on white for top and repo, white on black for session, full width: `hud/hooks.test.tsx` "top and repo rows are black on white" (dark, light, auto), `hud/fill.ts` `DETAIL_LOOK`
- [x] Status colours stay as text colours, readable on both: `hud/pure.test.ts` "details look", `hud/hooks.test.tsx` the `context 64% left` colour
- [x] No reverse video for a CI failure in details: `hud/hooks.test.tsx` "with a red CI"; the one-row band is unchanged: "the one-row band does not use the details look"
- [x] NO_COLOR and under 40 columns keep the one fill and the dividers: `hud/hooks.test.tsx` "with NO_COLOR", "under 40 columns"
- [x] Docs: `hud/README.md` (config table, Fill, details layout) and `hud/HELP.md` (colors, details)

## Closed (2026-12-16)

- Shipped in PR #613 (`feat(hud): fixed black and white row groups in /hud details`); `claude plugin test .` 377 pass, 0 fail
- Met: every Done criterion above; the dividers fall back under NO_COLOR and under 40 columns (a follow-up job simplifies NO_COLOR)
- Unverified until the owner runs it: a real terminal look of `/hud details`; his config file was not touched
- Quality probe: T20261216-906176 (2026-12-16) recorded on the first draft of this change (it still lists the dropped `sectionFill` files), shellcheck clean, design score 83; no regression
- Follow-ups filed: none

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate cycle; tests were written with the code, then the old tint tests rewritten, all green
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #613 review comment
