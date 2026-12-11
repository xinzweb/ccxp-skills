---
status: In Progress
estimation: 2
source: split of T20261123-424791 (HUD shows RCA progress per Slack failure alert)
related: T20261123-424791
description: alerts-due.sh gets a record/list/prune pair that keeps a local per-alert state file for the HUD
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-271843: Local alert-state file written by the Slack alerts check

## Problem

- The HUD may read local state only, so the persona must record each failure alert it sees; today `alerts-due.sh` keeps only `last-check`, `last-seen`, `hold` (`agent-pairing/scripts/alerts-due.sh:20-30`).
- Settled by the repo, not open (guardrail f): channel is `#slack-automation-alerts` only (d115, `agent-pairing/alerts.md`); "RCAed" is the existing handled rule of `alerts-due.sh plan` (thread reply, context file or ledger row), a merged fix is not tracked; window is the last 7 days (decided in T20261123-424791).
- Done when:
  - `alerts-due.sh record <ts> <state> [run-id] [workflow]` upserts one line in `${CCXP_ALERTS_DIR}/alerts.tsv` (states `reported|running|done|unhandled`), atomic write, idempotent, never moves a `done` back.
  - `alerts-due.sh list` prints the lines of the last 7 days; `record` prunes older ones.
  - `agent-pairing/alerts.md` tells the persona when to call `record` (after `plan`: `dispatch` -> `running`, handled -> `done`).
  - No network or Slack call anywhere in the script.

## Test plan

- [ ] `tests/alerts_due.bats`: temp `CCXP_ALERTS_DIR`; record, upsert, no downgrade of `done`, 7-day prune, bad input rejected.
