---
status: Done
estimation: 1
source: owner request via bus session job 1245, 2026-12-16
related: T20261216-324587
description: bus session names in their own colour (HUD cell, details row, human-facing bus output); emoji for the queued and late counts
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-270759: HUD and bus: bus session names in their own color, emoji for queued/late counts

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: bus names read like the rest of the text, and `1 queued (late)` is wordy.
- **Solution**: cyan name segments in the HUD and on a human terminal, `⏳N ⏰N` for queued and late, `widthOf` counts wide glyphs.
- Owner choice recorded: asked "HUD cell/row, bus note display, or both?", answered **"Both"**.

## Problem

- Owner, verbatim: "also, if that's a bus name, use a different color, so I can ready it easily."
- Owner, verbatim: "and also the "1 queue (late)" can also use emoji's right?"
- Evidence (verified, `hud/model.ts` `busVariants`): the details row is one segment, `bus home/pointer · ↑9 ↓14 · 1 queued (late) · work 3h`, plain or warning; names look like the rest.
- Evidence (verified, `_bus/bus.sh` `bus_cmd_read`, `bus_cmd_peers`, `bus_cmd_status`): human output has no colour at all.
- `widthOf` (`hud/model.ts`) counts `.length`, but `⏳` and `⏰` are one UTF-16 unit and two columns (`hud/fill.ts` `WIDE`), so any width math undercounts them (verified by reading both).

## Context

- HUD segments are `{text, color?, dim?, bold?}`; colours are theme tokens or named colours, Ink drops them under `NO_COLOR` (`hud/render.tsx`).
- Model-facing output (assumed from `bus/SKILL.md` section 3, hook JSON in `_bus/bus.sh` deliver): `additionalContext` and `bus.sh read` run by an agent are parsed as data, so no escape bytes may enter them.
- `bus.sh` validates every name it prints as `[a-z0-9-]{1,32}` (`okname`, `bus_valid_name`), so a coloured name can never carry sender text.
- Out of scope: T20261216-324587 (DAY and WEEK on one row).

## Solution

- **HUD** (`hud/model.ts`): `BUS_NAME_COLOR = 'cyan'`; `busVariants` splits its one segment into text and name segments.
  - Details row: the word bus, the name, the counts, `⏳1 ⏰1`, then each other agent name coloured with its age.
  - Band cell: the unread sender and the clash name are coloured; the cell stays warning-coloured around them.
  - Queued is `⏳N` (the glyph the band already uses), late is `⏰N` in the warning colour; the words `queued` and `late` are gone.
  - `widthOf` uses `displayWidth` from `hud/fill.ts` (wide glyphs count 2) so shrink steps agree with the fill.
- **Bus output** (`_bus/bus.sh`): a `bus_color_init` check (stdout is a terminal, `NO_COLOR` empty, `TERM` not `dumb`, `BUS_COLOR=always|never` overrides) gates cyan on `read` (the `from=` and `session=` values), `peers` (addresses) and `status` (the sender).
  - `deliver` and `watch` (the hook, `<ccxp-notes>` block, `systemMessage`) never colour: model-facing, and the user does not see that block coloured.
- **Alternatives rejected**:
  - Colour inside the hook block: breaks parsing of `from="..."` and the user never sees it coloured.
  - Always colour `read`: the agent runs it through a pipe and would read escape bytes as data.
  - `📮` for queued: a second glyph for what the band already shows as `⏳`; one meaning, one glyph.
  - A new `--color` flag: the environment switch (`BUS_COLOR`) covers tests and `less -R` without a new CLI surface.

## Repo file references

| File | Change |
|---|---|
| `hud/model.ts` (`busVariants`, `widthOf`) | name segments, `⏳N ⏰N`, display width |
| `hud/pure.test.ts` (~2536-2580) | segments, colours, glyphs, width |
| `_bus/bus.sh` (`bus_cmd_read`, `bus_cmd_peers`, `bus_cmd_status`) | gated cyan |
| `tests/bus.bats` | colour on with `BUS_COLOR=always`, off in a pipe, off under `NO_COLOR`, hook never coloured |
| `hud/README.md` (~250), `hud/HELP.md` (~107), `_bus/README.md` | explain the glyphs and the colour |

## Test plan

- [x] `hud/pure.test.ts`: bus cell and details row segments (cyan on names, no cyan elsewhere), `⏳N ⏰N`, old words gone, width of the row with wide glyphs.
- [x] `tests/bus.bats`: `BUS_COLOR=always` colours `read`, `peers`, `status` names; a pipe does not; `NO_COLOR=1` does not; `deliver` output holds no escape byte even with `BUS_COLOR=always`.
- [x] Local: full `hud` vitest/bun run and the bus bats files green; CI green.

## Done criteria

- [x] Names cyan in the HUD band and details row: `hud/pure.test.ts` bus cell tests.
- [x] `queued`/`late` words replaced by `⏳N ⏰N` and widths counted: `hud/pure.test.ts` width test.
- [x] Human `bus.sh read|peers|status` coloured on a terminal only; hook never: `tests/bus.bats`.
- [x] Docs explain each glyph and the colour: `hud/README.md`, `hud/HELP.md`.

## Closed (2026-12-16)

- Shipped in PR #599 (xinzweb/ccxp-skills): HUD and bus colour and glyphs as designed; owner choice "Both" honoured (HUD and the human-facing bus output).
- Evidence: `claude plugin test .` 346 pass; bats bus, bus_autoreg, bus_hooks, bus_sessions, bus_names, bus_receipts, bus_slots, hud_bus, hud_help pass; design-score 83.
- Quality probe: shellcheck clean, other scanners not installed (recorded in `dev/quality/metrics.jsonl`).
- Not covered: the named colour `cyan` was not drawn in a live HUD session; `hud/config.ts` already passes a bare named colour (`yellow`) as a Text colour, so the same path is assumed. If a theme ignores it, only the colour is lost.
- Follow-ups: none filed; T20261216-324587 (DAY and WEEK on one row) stays its own task.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; red tests first for the HUD segments and the bus colour, then the implementation
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs before the PR and /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, the slow-test regression was a one-step fix (ASCII fast path in `widthOf`)
- Receiving code review (`superpowers:receiving-code-review`): see the PR review comments
