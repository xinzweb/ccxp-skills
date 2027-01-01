---
status: Open
estimation: 1
source: field retro, December 2026
type: bug
description: "The retro's Stale PRs count misses a PR that was stuck and merged before the retro ran"
---

# T20270101-218383: The retro's Stale PRs count misses a PR merged before the retro

## Problem

- `retro/scripts/metrics.sh` counts `prs.stale_open` from the PRs that are still open when it runs.
- Run on `main` (`a7296c0d`) with a stub gh (`METRICS_GH`): one PR created on day 1, merged on day 7, no open PR, `NOW` on day 8.
  - Output: `merged: 1`, `stale_open: 0`, `avg_cycle_hours: 146`.
- A week with a PR stuck for six days so reads as having no stale PR; only the average cycle time hints at it.

## Wanted

- The "Stale PRs" row also shows the PRs of the window that stayed open more than 3 days, merged or closed included, and names them.

## Test that is red today

- BATS in `tests/retro_window_metrics.bats`: the case above reports one stale PR.
