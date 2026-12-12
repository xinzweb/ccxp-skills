---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 4 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-186336]
description: reply and thread filters: --repo, --all, footer, thread default in scope
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-246068: reply and thread filters: --repo, --all, footer, thread default in scope

## Problem

- **Type**: feature (sub-task 4 of T20261211-307689; design in that file)
- Expose the scoping on the read commands (umbrella section 3, Default view; decision Q4).

## Scope

- `reply` and `thread list` take `--repo name`, `--all`, `--mine` (default when two or more sessions are live).
- Footer line for the rest, e.g. `+4 in other sessions (shop-api: 3 next, 1 running)`; no footer with one live session.
- `thread default` counts waiting threads inside the scope, so two repos with one waiting thread each no longer exit 3; cross-repo threads show in every session whose repo they name (decided Q6).

## Test plan

- [ ] Ledger bats: filters and footer text with two registered sessions; `thread default` exit code with one waiting thread per repo.

## Done criteria

- [ ] Default view shows this repo plus the `+N in other sessions` footer: `tests/ledger.bats` cases pass.
