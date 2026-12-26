---
status: Parked
estimation: 1
source: owner request, 2026-12-25
type: chore
description: Remove the switches that turn picture checks and batches off (next MAJOR, if they gave no trouble)
related: T20261225-413950
---

# T20261225-332829: Remove the switches that turn picture checks and batches off (next MAJOR)

## Problem

- **Type**: chore
- The local lane's `picture` and `batch` kinds ship on by default, each with a switch to turn it off. Owner rule: a new feature is on by default and keeps an off switch; when it gave no trouble, a later release removes the switch, and that release is a MAJOR (`dev/docs/versioning.md`).
- Registry rows: `local-picture-off-switch` and `local-batch-off-switch` in `dev/DEPRECATIONS.md`.
- Since 10.10.0 also the four switches of the local-model plan, same rule: `idle-watch-off-switch`, `local-route-off-switch`, `local-firstpass-off-switch` and `local-code-off-switch` (what each one is: its registry row).

## Before removing

- [ ] No trouble: the self-watch switched neither off, and the owner turned neither off

## Scope

- [ ] Remove `CCXP_PICTURE`, `CCXP_BATCH` and the `picture` and `batch` keys of `ccxp-local.json` (an unknown key refuses every local job, so an old file that still has one needs a `/migrate` unit or a tolerant reader)
- [ ] The four switches added in 10.10.0: each only when its own gate in the registry is met; a switch that must stay keeps its row
- [ ] Keep the self-watch and the `vision` check
- [ ] Docs, tests, registry rows
