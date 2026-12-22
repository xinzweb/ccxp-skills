---
status: In Progress
estimation: 1
type: chore
source: owner request in a hub session, 2026-12-22
related: T20261220-268959
description: HUD jobs cell shows the queued count as the ⏳ icon and number, without the word QUEUED
claimed_by: cc1-9f320372:96b899256787639c
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261222-394779: HUD jobs cell drops the word QUEUED and keeps the icon

## TLDR

- **Type**: chore
- **Problem**: the jobs cell spells out `QUEUED` beside `⏳`, so the word repeats what the icon says.
- **Solution**: show only `⏳ n` after `WORKING` or `READY`; the legend still explains the icon.

## Problem

- The owner, 2026-12-22: "ccxp HUD 里面 图标就够了 QUEUED 这个字去掉" (the icon is enough, remove the word).
- Today the band reads `WORKING 🔨 2 QUEUED ⏳ 1` (`hud/model.ts:1219`) and `WORKING (2) QUEUED ⏳ 1` (`hud/model.ts:1324`).

## Context

- The count comes from the jobs the usage-mode gate refused (T20261220-268959); the data does not change.
- The narrow form is already `⏳2` (`hud/model.ts:1325`), so only the wide forms carry the word.
- The bus cell also draws `⏳`, always inside its `BUS` cell (`hud/model.ts:1598`), so the two cannot be read as one.

## Solution

- Wanted: `WORKING 🔨 2 ⏳ 1` (grouped look), `WORKING (2) ⏳ 1` and `READY ⏳ 3` (plain look), yellow, nothing at 0, `⏳2` when narrow.
- `WORKING` and `READY` stay words.
- Rejected: dropping the space to reuse the narrow form everywhere, because the wide forms space every icon from its number.
- Out of scope: the web page's own ledger row (`hud/web/page.js`), which is not this cell.

Files changed:

| File | Change |
|---|---|
| `hud/model.ts` | the two wide forms and their comments |
| `hud/legend.ts` | the `⏳` example |
| `hud/HELP.md`, `hud/README.md`, `README.md`, `agent-pairing/hud-ledger.md` | examples of the cell |
| `hooks/dop-hook.sh`, `hud/scripts/ledger-running.sh` | the text that says what the HUD shows |
| `hud/pure.test.ts`, `tests/ledger_queue.bats` | expectations |

## Test plan

- Change the expectations in `hud/pure.test.ts` and `tests/ledger_queue.bats` first and see them fail.
- Then `claude plugin test .` and `bats tests/ledger_queue.bats` pass.

## Done criteria

- [ ] Band cell reads `WORKING (2) ⏳ 1` and `READY ⏳ 3`, yellow, nothing at 0: `hud/pure.test.ts` "queued jobs: the band shows".
- [ ] Narrow form stays `⏳2`: `hud/pure.test.ts` "queued jobs: narrow forms".
- [ ] Details WORK row reads `WORKING 🔨 2 ⏳ 1 🅿️ 2`: `hud/pure.test.ts` "queued jobs: the details WORK row".
- [ ] Legend still explains `⏳`, with the new example: `hud/pure.test.ts` "queued jobs: the legend lists".
- [ ] No HUD source draws the word: `tests/ledger_queue.bats` "HUD emoji".
