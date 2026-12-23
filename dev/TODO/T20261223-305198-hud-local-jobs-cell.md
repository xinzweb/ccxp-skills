---
status: In Progress
estimation: 3
source: owner 2026-12-23 ("hud 里面，可不可以现实 local agent的信息？")
description: The HUD shows local-model jobs, a llama icon with a number in the band and a LOCAL row in /hud details
claimed_by: cc1-9f320372:8bf09c1bed8a7a36
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261223-305198: HUD shows the local jobs

## TLDR

- **Type**: feature
- **Problem**: jobs on the local model are invisible in the HUD; they are not in `WORKING (N)` and nothing says whether the model holds GPU memory.
- **Solution**: a small llama cell after the usage-mode cell, and one `LOCAL` row in `/hud details`.

## Problem

- Owner, 2026-12-23: "hud 里面，可不可以现实 local agent的信息？" (can the HUD show the local agents).
- The band has no cell for them: `hud/model.ts` `ORDER` lists none.

## Context

- The local lane (T20261223-166071) keeps one record per job (number, title, state, times, token counts).
- `GET /api/version` and `GET /api/ps` of Ollama load no model and do not keep one in memory longer.
- Owner, on another cell: an icon is enough, no word ("图标就够了").

## Solution

- **Band**, main row, right after the usage-mode cell:
  - a local job runs: llama icon and count, green;
  - a model is loaded and nothing runs: the icon alone, dim;
  - a local job failed in the last hour: the icon with a red mark;
  - Ollama up with no model loaded, or down, and none of the above: no cell.
  - It is one of the first cells to go when the row is too wide.
- **`/hud details`**: one `LOCAL` row: Ollama up or down, model, the memory it really uses, a red mark when macOS reports memory pressure above normal (added after the machine ran short of memory), running and queued jobs (number, title, minutes), today's done and failed jobs and tokens handled locally.
  - The tokens are the launcher's own numbers, not "saved Claude tokens"; the help says so.
- **Data**: the two loopback GETs with a short timeout, cached, off the render path; no prompt or answer text.
- **Switch**: `local` in `fields`, on by default.
- **Alternatives rejected**:
  - counting local jobs in `WORKING (N)`: the owner's decision keeps them out of that number;
  - reading `/api/generate` or `/api/chat` for status: it can load the model or keep it in memory.

## Design approved in-conversation 2026-12-23

The owner's request and the job brief set every state of the cell and the row.

## Test plan

- [ ] Helper (`tests/hud_local.bats`, stub server): each state, the two GET paths only, the cache, no answer text.
- [ ] Model (`hud/pure.test.ts`): each cell state, the narrow row, the details row, the `fields` switch.
- [ ] Legend and help: `tests/hud_legend.bats`, `tests/hud_help.bats`.

## Done criteria

- [ ] Every state of the band cell: `hud/pure.test.ts`.
- [ ] The `LOCAL` details row: `hud/pure.test.ts`.
- [ ] Data only from the two loopback GETs and the job records: `tests/hud_local.bats`.
- [ ] README, help, legend and web dashboard describe it: `tests/hud_help.bats`, `tests/hud_legend.bats`, `hud/README.md`.

## Root cause

- Not a bug; no root cause to trace.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | `1642-1655` | band order and what goes first |
| `hud/scripts/hud-data.sh` | `82-277` | the data helper |
| `hud/legend.ts` | `1-139` | legend table |
