---
status: Design
estimation: 1
source: 'owner conversation 2026-12-20 (job 1406), asked "in our hud, do we have a queue for the WORKING due to the AMBER limit?"'
description: a queued state in the HUD ledger for jobs the usage-mode (dop) gate refused
type: feature
claimed_by: cc1-9f320372:14a6637e8cbf9ecf
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-268959: HUD queued jobs: a ledger queue for jobs the dop gate refused

## TLDR

- **Type**: feature (MINOR, d100000184: new commands; no version bump, tag or release).
- **Problem**: a job refused by the dop gate (`hooks/dop-hook.sh`, `agent-pairing/scripts/dop-gate.sh`) exists only in the dispatcher's head; the HUD cannot show it and a restart loses it.
- **Solution**: `ledger.sh queue add|list|pop|drop` keeps refused jobs, with their prompt, in a separate `queued` array of the ledger; the HUD shows `QUEUED ⏳ n` next to WORKING; the persona, `hud-ledger.md` and the hook refusal tell the dispatcher to queue and pop.

## Problem

- Owner, 2026-12-20: "in our hud, do we have a queue for the WORKING due to the AMBER limit?", then "do the 4. and for the HUD, put an emoji for the QUEUED as other emojis" (verified: `hooks/dop-hook.sh:20` only says "Queue this request" and nothing stores it).
- A refused dispatch lives in the dispatcher's notes only: not in `hud/scripts/ledger.sh`, not in the HUD, gone after a restart or compaction.

## Context

- The one running-now definition is `hud/scripts/ledger-running.sh` (started rows of `.running`, never `(reserved)` ones); the gate (`dop-gate.sh:25`), the HUD WORKING count and `reconcile` all read `.running`.
- The HUD already uses `⏳` for notes queued in the bus cell (`hud/model.ts`, `busVariants`), `🔨` running, `🅿️` parked, `🙋` waiting, `📂` open, `✅` finished, `📋` the task queue.

## Solution

- **Ledger** (`hud/scripts/ledger.sh`): a `queued` array beside `running`, normalized by `ledger-read` and omitted from the file view while empty (so `show` of an old ledger is byte for byte unchanged).
  - `queue add <n> "<title>" --context <f> --agent <t/m> [--flags ..] (--prompt-stdin | --prompt-file <f>)`: saves the prompt like `start`, takes over a `(reserved)` number, refuses a running one, prints `q<n>`.
  - `queue list [--json]` oldest first; `queue pop` moves the oldest row into `running` (a started row, so a dispatcher that dies before the Agent call leaves something `reconcile` finds) and prints it as JSON, exit 3 when empty; `queue drop <n>` removes the row and its prompt copy.
- **HUD**: the helper (`hud-lib.sh` `sl-ledger-json`) sends `ledger.queued` (a count, session-filtered like `running`); `model.ts` draws `QUEUED ⏳ n` (yellow, only above 0) in the band jobs cell (`⏳n` when narrow) and in the details WORK row (`WORKING 🔨 2 QUEUED ⏳ 1 🅿️ 0`); legend, HELP, README and the web page follow.
- **Emoji**: `⏳` (hourglass): it already means "queued" in the HUD's bus cell, and no other HUD glyph is an hourglass; `📋` is taken by the task queue. Alternatives rejected: `🚦` (new glyph for the same idea), `🕐` (a clock reads as time, not waiting).
- **Dispatcher text**: `agent-pairing/assets/ccxp-agent.md` (at its size cap: shortened in the same "Usage mode" bullets) and `agent-pairing/hud-ledger.md`: gate refuses, `queue add`; a job finishes and the gate has a slot, `queue pop` and dispatch; session start runs `queue list` after `reconcile`. `dop-hook.sh` names `ledger.sh queue add` and `queue pop` in its refusal.
- **Rejected**: counting queued rows as `running` with a flag (would touch the one running-now definition and every reader of it); keeping the queue in the dispatcher's memory (the status quo).

## Test plan

- [x] `tests/ledger_queue.bats`: add, list, pop, drop, reserved number, running number refused, credential-like prompt refused, restart persistence, other writers keep the rows, reconcile ignores them, hud-data count, emoji and legend, persona and hud-ledger text.
- [x] `tests/dop_gate.bats`: queued rows are not counted by the gate; the hook refusal names `ledger.sh queue add` and `queue pop`.
- [x] `hud/pure.test.ts` (run with a local shim of the claude-code test runner): band cell, narrow forms, details WORK row, `parseHelper`, legend entry.
- [x] Whole bats suite: only failures that also fail on `origin/main` (a `GH_CONFIG_DIR` leak in `hud_issues.bats`, a busy-port flake in `hud_web.bats`).

## Done criteria

- [x] `queue add|list|pop|drop` exist, survive a restart and are never counted as running: `tests/ledger_queue.bats` (add, list, pop, drop, restart, reconcile tests), `tests/dop_gate.bats` (gate test).
- [x] The HUD shows `QUEUED ⏳ n` in the band and in details and the hud-data JSON has `ledger.queued`: `hud/pure.test.ts` (queued jobs tests), `tests/ledger_queue.bats` (hud-data and emoji tests); emoji `⏳`, `hud/model.ts` `QUEUED`, `hud/legend.ts` WORK group.
- [x] Persona (within its 38738-byte cap, `tests/session_brief_hook.bats`) and `agent-pairing/hud-ledger.md` say queue on refusal, pop on a free slot, `queue list` at session start: `tests/ledger_queue.bats` (dispatcher text test).
- [x] `dop-hook.sh` names `ledger.sh queue add`: `tests/dop_gate.bats` (hook refusal test).
