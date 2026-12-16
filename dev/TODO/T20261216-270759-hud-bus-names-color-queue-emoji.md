---
status: Design
estimation: 1
source: owner request via bus session job 1245, 2026-12-16
related: T20261216-324587
description: bus session names in their own colour (HUD cell, details row, human-facing bus output); emoji for the queued and late counts
claimed_by: cc1-9f320372:a3fe6fe103d158c1
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-270759: HUD and bus: bus session names in their own color, emoji for queued/late counts

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner, verbatim: "also, if that's a bus name, use a different color, so I can ready it easily."
  - Asked where: the HUD bus cell/row, the bus note display, or both? Owner answered **"Both"**.
- Owner, verbatim: "and also the "1 queue (late)" can also use emoji's right?"
- Today: `hud/model.ts` `busVariants` draws `bus home/pointer · ↑9 ↓14 · 1 queued (late) · work 3h` as one plain (or warning) segment; names look like the rest of the text.
- Today: `_bus/bus.sh` `read` and the hook print notes as `<ccxp-note from="work" session="x" ...>` with no colour at all.
- Done looks like:
  - Peer and session names (`work/synxdb-team`, `home/pointer`, `work`) share one colour that differs from the cell's other text, in the band cell, the details row and human-facing bus output.
  - `N queued` / `(late)` / `(N late)` become emoji glyphs, widths counted correctly, README and HELP explain every glyph.

## Design (decided)

- **Owner choice, recorded**: "Both" (HUD and the bus note display).
- **Colour**: one named colour, `cyan` (`BUS_NAME_COLOR` in `hud/model.ts`), on name segments only.
  - The row is split into segments so the name keeps cyan even inside a warning-coloured (unread) cell.
  - Under `NO_COLOR` Ink drops colours, so the text stays plain; the glyphs carry the meaning.
- **Model-facing output is never coloured**: the hook's `additionalContext` (`<ccxp-notes>` block), its `systemMessage` summary, and anything the agent reads from `bus.sh read` through a pipe.
  - Why: an escape code inside `from="..."` would corrupt what the agent parses, and the hook block is never shown coloured to the user.
  - Human-facing `bus.sh read`, `peers` and `status`: names coloured only when stdout is a terminal, `NO_COLOR` is empty, and `TERM` is not `dumb`. `BUS_COLOR=always|never` overrides (tests, `less -R`).
  - Only values already validated as `[a-z0-9-]{1,32}` are ever wrapped, so no sender text reaches the escape sequence.
- **Emoji**: queued is `⏳N` (the glyph the band already uses, so one meaning keeps one glyph); late is `⏰N` (count of late notes).
  - Details row: `bus home/pointer · ↑9 ↓14 · ⏳1 ⏰1 · work 3h`; band cell is unchanged except the name colour (late stays the warning colour).
  - Both glyphs are wide (2 columns) but one UTF-16 unit; `widthOf` in `hud/model.ts` counted `.length`. It now uses `displayWidth` from `hud/fill.ts` so the shrink steps and the fill math agree.
- Out of scope: T20261216-324587 (DAY and WEEK on one row).

## Test plan

- `hud/pure.test.ts`: bus cell and details row (segments, colours, text), `widthOf` with wide glyphs, the old queued/late words are gone.
- `tests/bus.bats` and friends: read/peers/status colour on with `BUS_COLOR=always`, off in a pipe, off under `NO_COLOR`, hook output never has an escape byte.
- Docs: `hud/README.md` (bus cell) and `hud/HELP.md` (bus topic) explain `⏳`, `⏰` and the name colour.
