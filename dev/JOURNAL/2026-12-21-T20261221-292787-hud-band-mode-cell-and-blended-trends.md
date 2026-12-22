---
estimation: 1
status: Done
type: feature
source: owner request in a hub session, 2026-12-21
related: T20261220-125644, T20261126-122285, T20261217-416803
description: HUD band shows the usage mode without `rate`; weekly trends blend into their cells
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261221-292787: HUD band shows the usage mode and blends the trends into their cells

## TLDR

- **Type**: feature (fixes a visibility bug on the way)
- **Problem**: the usage mode is missing from the band unless `rate` is in `fields`, and the trend sits on a row of its own.
- **Solution**: `mode 🟢 G` becomes a main-row cell; each sparkline moves into the cell it describes; the trend row goes.

## Problem

- The owner, 2026-12-21: "i still didn't see the MODE on the HUD band... why? It should be visible on the trend line. hmm, at the second thought, the trend line should blend in, similar to what we did on the HUD details. can you redesign it, and show me 2 examples?"
- Of two mockups he picked this one ("I like 762 version"; numbers illustrative):

```text
acme/proj @ main* │ WORKING 🔨 3 │ 📋27 🟢12 🔗6 ▄▅▇▆██* ±0 │ mode 🟢 G │ you 20:55
```

- `modeSegs` is drawn in the band only at the end of `usageRow` (`hud/model.ts`).
- `bandRows` builds that row only when `cfg.fields` has `rate`, which `DEFAULTS.fields` (`hud/config.ts`) does not.

## Context

- `trendRow` (`hud/model.ts`) draws the band's bottom row; `/hud details` already ends each section with its sparkline (`trendTail`).
- The data needs no change (verified):
  - `hud/scripts/hud-data.sh` runs `usage-mode.sh --json --no-write` (local files only) and passes `usage_mode` whatever `fields` says.
  - `hud/register.tsx` sends no `rate` switch to the helper and writes the rate cache whether or not `rate` is on.
- `usage-mode.sh` answers GREEN with no known window when there is no data at all, so the HUD must not draw a cell for that.

## Solution

What the owner picked:

- No separate trend row in the band; the queue sparkline and its change follow the queue numbers inside the queue cell.
- The mode is a main-row cell (`mode 🟢 G` / `🟡 A` / `🔴 R`), shown whenever usage-mode data exists, without `rate`.
- The CI row stays on top.

What the dispatcher proposed with the mockup (the owner did not object):

- The autopilot trend goes into the autopilot cells, so it shows only while autopilot is on.
- The support trend goes into the issues cell.
- Narrow terminals: the sparkline is dropped first, the mode cell stays longest.
- `DAY` and `WEEK` stay in `/hud details`; with `rate` on the usage row stays but the mode is not shown twice.
- `trend: false` still hides the sparklines and stops their lookups; an old explicit `fields` list keeps working.

How it is built:

- The mode cell sits right after the queue cell in both modes and is not a `fields` entry.
- "Data exists" = the helper sent `usage_mode` and at least one window is known to it or to the HUD.
- Cell forms: the autopilot trend reads `▂▃▅▆▇▅* 32/wk` after the 24h cell (the AP cell when there is no 24h cell).
- Sparklines go first, one at a time (autopilot, support, queue), before any other shrink step.
- The mode cell is given up after every other removable cell; it needs no shorter form, since the band is at least 20 columns.
- With usage-mode data the `rate` row is `DAY || WEEK` in full or nothing, which keeps the narrow rule of T20261220-125644.
- `/hud details` is unchanged.

Rejected:

- Keeping the trend row and adding the mode to it: the owner chose the blended layout.
- A `mode` entry in `fields`: an old explicit list would hide the mode again, which is the bug.

Design approved in-conversation 2026-12-21: the owner picked the mockup and said "do it here".

## Test plan

- [x] `hud/pure.test.ts`: default config shows the mode; GREEN, AMBER, RED; no usage data means no cell
- [x] `hud/pure.test.ts`: AP off and AP on rows at 80, 100 and 160 columns
- [x] `hud/pure.test.ts`: `rate` on shows the mode once; `trend: false`
- [x] `claude plugin test .`, the `tests/hud_*.bats` files and `claude plugin validate .` pass
- [ ] CI on the PR

## Done criteria

- [x] The band shows the mode under the default config (`hud/pure.test.ts`)
- [x] No trend row; queue, issues and autopilot cells carry their sparklines (`hud/pure.test.ts`)
- [x] `hud/README.md`, `hud/HELP.md`, `hud/legend.ts` and `hud/show.ts` describe the new layout (`tests/hud_help.bats`, `tests/hud_legend.bats`)

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | `trendSpark`, `usageRow`, `bandRows`, `fitRow` | band layout |
| `hud/pure.test.ts` | trend and usage-mode tests | behaviour |
| `hud/README.md`, `hud/HELP.md`, `hud/legend.ts`, `hud/show.ts` | trend and mode text | docs |

## Closed (2026-12-21)

- Shipped: the mode is a main-row cell under the default config, the trend row is gone and each weekly sparkline sits in its cell (`hud/model.ts`).
- Band as rendered (AP off, three running jobs, illustrative data):

```text
160: acme/proj @ main* │ WORKING (3) │ 📋27 🟢12 🔗6 📚0 ▄▅▇▆██* ±0 │ mode 🟢 G │ you 20:55
 80: acme/proj @ main* │ WORKING (3) │ 📋27 🟢12 🔗6 📚0 │ mode 🟢 G │ you 20:55
```

- Differs from the mockup: the band's jobs cell is `WORKING (3)` (`🔨` is the `/hud details` form), and the queue cell also shows its `📚` epic count.
- On a full AP-on row the autopilot sparkline is the first to go (absent at 160 columns).
- Local run: `claude plugin test .` 398 pass; `claude plugin validate .` passed; `tests/hud_*.bats` pass (one `hud_issues.bats` case fails only when `GH_CONFIG_DIR` is set in the shell and passes without it).
- Not released: no version bump.

## Skills invoked

- `/task new`, `/drive T20261221-292787 --no-isolate`, `/tdd`, `/pr address`, quality probe.
