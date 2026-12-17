---
status: Done
estimation: 1
source: this conversation, 2026-12-16 (owner feedback after updating to 8.2.0)
related: T20261216-917005
type: feature
description: the HUD gets a fixed retro amber/green phosphor look; /hud details marks its three groups by text colour, not a label tint
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-906176: /hud details groups by colour, the HUD goes retro amber/green

Design approved in-conversation 2026-12-16 (the owner's request and the spec in the task brief); no separate design PR.

## TLDR

- **Type**: feature
- **Problem**: 8.2.0 told the three `/hud details` groups apart by a foreground tint of the label column; the owner wanted something different, and after previews chose a retro amber/green look
- **Solution**: one fixed look, no config key: no background, bold phosphor text; `/hud details` top and repo groups amber, session group green; the one-row band green with amber warnings and failures; a failure is bold, underlined and has its `✗`, never red, never reverse video
- **Done when**: `claude plugin test .` is green, the docs describe the look, `fillColor` is retired, and NO_COLOR and under 40 columns keep their older fallbacks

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

- Verified: before this task one fill, `fillColor`, was drawn per row in `hud/render.tsx` (`bandTree`) from `fillStyleFor(theme, color)`; the 8.2.0 tint was `GROUP_COLOR` and `LABEL_GROUP` in `hud/model.ts` (PR #609)
- Verified: `detailRows` built one flat `Seg[][]`, so the renderer could not tell which row belongs to which group
- History: drafts of this PR had a `sectionFill` key (never released), then a fixed black/white look; the owner viewed previews and picked retro amber/green ("love the retro"), including the band, so the previous drafts were replaced before release (no migration)
- Verified by probe: the engine refuses `<Text blink>` ("Text prop "blink" is not allowed"); the supported props are color, backgroundColor, dimColor, bold, italic, underline, strikethrough, inverse, wrap

## Solution

- `hud/model.ts`: `detailBlocks` returns `{row, group}` per row (`detailRows` maps it back to rows); `GROUP_COLOR`, `LABEL_GROUP` and the label tint are removed; dividers are drawn only when asked (`dividers` argument, was `noColor`)
- `hud/fill.ts`: `RETRO` (amber `#c08030`, green `#33ff33`), `DETAIL_COLOR` per group, `bandTextColor`, `retroProps` (bold unless dim, underline for an alert cell); `FILL_BG` and `fillStyleFor(theme)` shrink to the gray NO_COLOR fallback
- `hud/render.tsx`: `bandTree` draws every row in the retro look when colour is on and the width is known and at least 40; the older look (gray fill, reverse-video alert, dividers) stays for NO_COLOR, and the plain row with dividers for a narrow or unknown width, until job 1259
- `fillColor` is retired: dropped from the defaults, the types and the `/hud config` dialog (the dialog has CI, version, queue, scope), silently ignored in a file like `fill`; `/hud config` writes only `ci`, `version` and `queue`
- Alternatives rejected:
  - a `sectionFill` key, or a `style: retro|bw` key: the owner wanted one fixed look
  - the black and white backgrounds: the owner preferred retro after the previews
  - blinking text for a failure: not available in the engine; bold plus underline plus `✗` instead
  - keeping `fillColor` for the NO_COLOR fallback: it would be a setting for a look that job 1259 is about to simplify

## Test plan

- [x] Unit (`hud/pure.test.ts`): `RETRO`, `DETAIL_COLOR`, `bandTextColor`, `retroProps`, group tagging and dividers, `fillColor` retired
- [x] Unit (`hud/configure.test.ts`): the dialog without the colour question, headers and option limits
- [x] Render (`hud/hooks.test.tsx`): details amber/green on every theme with an old `fillColor`, a failing CI as bold underlined text, the retro band, NO_COLOR, under 40 columns, the hidden-rows line, the old gray fallback
- [x] Static (`tests/hud_config.bats`) and the whole `claude plugin test .` run
- [ ] Post-merge: the owner looks at `/hud details` and the band in a real terminal

## Done criteria

- [x] No label foreground tint, groups by text colour: `hud/pure.test.ts` "details groups: every row is tagged with its group", `hud/hooks.test.tsx` "top and repo rows are amber, session rows green"
- [x] Amber `#c08030` top and repo, green `#33ff33` session, bold, no background: `hud/hooks.test.tsx` "top and repo rows are amber", `hud/pure.test.ts` "retro look", `hud/fill.ts` `RETRO`
- [x] One-row band green with amber warnings, no fill: `hud/hooks.test.tsx` "the one-row band is retro too", "band tones", "colour band: no background at all"
- [x] A failure is bold, underlined, with its `✗`, no red, no reverse video: `hud/hooks.test.tsx` "with a red CI" (details) and "CI red" (band)
- [x] `fillColor` retired and out of `/hud config`: `hud/pure.test.ts` "fillColor and fill are retired keys", `hud/configure.test.ts`, `tests/hud_config.bats`
- [x] NO_COLOR and under 40 columns keep the older fallbacks: `hud/hooks.test.tsx` "with NO_COLOR", "under 40 columns", "NO_COLOR fallback"
- [x] Docs: `hud/README.md` ("Look", config table, details layout, `/hud config`) and `hud/HELP.md` (intro, colors, details, ci)

## Closed (2026-12-16)

- Shipped in PR #613 (`feat(hud): retro amber/green look, /hud details groups by colour`); `claude plugin test .` 369 pass, 0 fail
- Met: every Done criterion above; the older look stays under NO_COLOR and under 40 columns (job 1259 simplifies NO_COLOR)
- Unverified until the owner runs it: a real terminal look of `/hud details`; his config file was not touched
- Quality probe: T20261216-906176 (2026-12-16) recorded on the first draft of this change (it still lists the dropped `sectionFill` files), shellcheck clean, design score 83; no regression
- Follow-ups filed: none

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate cycle; tests were written with the code, then the old tint tests rewritten, all green
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR #613 review comment
