---
status: Design
estimation: 2
depends_on: [T20261211-271843]
source: split of T20261123-424791 (HUD shows RCA progress per Slack failure alert)
related: T20261123-424791
description: HUD data helper reads the local alert-state file and exposes an rca field to the model
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-217400: HUD helper field for RCA progress

## TLDR

- **Type**: feature
- **Problem**: the HUD has no data on RCA progress of Slack failure alerts; the alert state file exists (PR #165) but nothing reads it for the band
- **Solution**: new `hud/scripts/hud-rca.sh` (called by `hud-data.sh`) turns `alerts-due.sh list` into an `rca` object; `hud/model.ts` parses it defensively; new config key `rcaGraceMinutes` (default 30) reaches the helper as stdin `rca_grace_minutes`
- **Scope**: data only; drawing the cell is sub-task 3 of T20261123-424791

## Problem

- The band needs `rca: {done, total, unhandled, items[]}` from the state file of T20261211-271843, read locally (no Slack, no network on the render path).
- Done when:
  - `hud/scripts/hud-data.sh` emits an `rca` object (counts for the last 7 days, items with ts, run id, workflow, state, age); absent file means no field.
  - `hud/model.ts` parses it defensively (untrusted input, same style as `ci`, `hud/model.ts:195`).
  - `unhandled` counts alerts in state `reported|unhandled` older than a grace period (default 30 minutes, config key `rcaGraceMinutes`).

## Context

- State file: `<state dir>/alerts.tsv`, lines `<ts> <state> <run-id> <workflow> <updated-epoch>` (`-` = empty), written by `alerts-due.sh record` (`agent-pairing/scripts/alerts-due.sh:ad-record`, documented in `agent-pairing/alerts.md`).
- `alerts-due.sh list` already resolves the state dir (`CCXP_ALERTS_DIR` or profile dir), honours `CCXP_ALERTS=0` and drops lines older than 7 days (`ad-list`), so the helper reuses it instead of re-parsing paths (verified by reading the script).
- Helper stdin keys flow from `hud/register.tsx:172` (`ci_ttl`, `show_trend`, ...); config keys are parsed in `hud/config.ts:parseConfigText`.

## Solution

- `hud/scripts/hud-rca.sh`: `hud-rca-json <grace-minutes>` prints `null` when `list` prints nothing (no file, or no line in the last 7 days: both mean no data to show) or fails; lines with an unknown state are dropped, else `{done,total,unhandled,items:[{ts,run,workflow,state,age}]}`.
  - `total` = lines in the last 7 days; `done` = state `done`; `age` = whole minutes since the alert `ts` (clamped at 0).
  - `unhandled` = state `reported` or `unhandled` with `age` greater than the grace; `running` never counts.
  - `items` newest first, at most 20; `run` and `workflow` are `""` when the file holds `-`; `ts` is the Slack ts string (`digits.digits`).
  - No network, no Slack; one local `list` call per render.
- `hud-data.sh`: reads stdin `rca_grace_minutes` (a number: rounded and clamped into 0 to 1440, same rule as the config; a non-number means 30), emits `rca`. `hud-rca.sh` finds the state through `"$_HD_DIR/../../agent-pairing/scripts/alerts-due.sh" list` (same relative-path pattern as `ledger.sh`).
- Absent file: `rca` is `null` in the helper output (the key is present, value null, like `ci`); the model gives `rca: null`.
- `hud/model.ts` `parseHelper`: `rca` parsed like `ci`: known states only; `run` and `workflow` accept the empty string or a plain shape (`[A-Za-z0-9._ /-]{1,80}`), a bad value becomes `""` (the item stays); `ts` must be `digits.digits` else the item is dropped; counts clamped, `done <= total`, `unhandled <= total - done`; anything else gives `null`.
- Config: `rcaGraceMinutes` whole minutes, rounded and clamped into 0 to 1440 by `mergeConfig` (a non-number is ignored, so the default 30 stays), default 30; `register.tsx` passes it; `show.ts` lists it; `hud/README.md` documents it.
- Rejected: parsing `alerts.tsv` directly in the helper (duplicates path and retention rules); computing `unhandled` in TypeScript (the task says the helper emits it; keeps the model a thin validator).

## Test plan

- [ ] Bats `tests/hud_rca.bats` with a temp `CCXP_ALERTS_DIR`: absent file gives null, each state counts, grace boundary, dash fields, old lines dropped, `CCXP_ALERTS=0`, bad grace falls back to 30, hud-data emits the key.
- [ ] `claude plugin test .` model tests (`hud/pure.test.ts`): empty, malformed, each state, clamps; config key parse and clamp.
- [ ] No new failures beyond the two known on main (T20261211-332871).

## Done criteria

- [ ] `hud-data.sh` emits `rca` with counts, items and unhandled: `tests/hud_rca.bats`.
- [ ] Absent file means `rca: null`: `tests/hud_rca.bats` absent case.
- [ ] `hud/model.ts` parses defensively: `hud/pure.test.ts` rca cases.
- [ ] `rcaGraceMinutes` default 30 and honoured: `hud/pure.test.ts` config case, `tests/hud_rca.bats` grace case.
