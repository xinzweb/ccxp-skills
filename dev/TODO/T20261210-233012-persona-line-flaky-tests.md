---
status: Open
estimation: 1
source: /distill apply 2026-12-10 (job 1921), decision d220
description: Docs PR adding one persona line, flaky tests get a root-cause fix, never retry or skip
---

# T20261210-233012: Persona docs PR, one line on flaky tests

## Problem

- **Type**: chore
- Owner decision d220: flaky tests must be made deterministic (fix the cause), not retried or skipped. General and cheap, so it belongs in the persona `agent-pairing/assets/ccxp-agent.md`.
- Persona size: 44884 B of a 48500 B cap, headroom 3615 B; the added line must fit (or trim an equal amount).
- Deliver as one docs PR; the owner approves the persona edit, an agent never edits the persona outside this PR.
- Done: line merged; then `ledger.sh decision enforce d220 <PR>` so the decision retires.
