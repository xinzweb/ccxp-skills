---
status: In Progress
estimation: 1
source: job 1956 finding on v7.4.0, 2026-12-11
related: T20261211-580051
type: bug
description: inbox-clean window walk must emit calendar-date queries, not epoch seconds
claimed_by: cc1-50ac6891:1573f17f14b95b60
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-240463: inbox-clean window walk emits calendar dates

## Problem

- **Type**: bug
- `inbox-clean.sh window` prints `in:inbox after:<epoch> before:<epoch>` (`inbox-clean/scripts/inbox-clean.sh`, `ic-window`).
- The Gmail MCP connector's `search_threads` ignores epoch-second `after:`/`before:`, so the walk added in 7.2.0 does not narrow the search.
- Fix: emit `after:YYYY/MM/DD before:YYYY/MM/DD` at day granularity, halving down to 1 day (`stuck` at the cap), contiguous windows, epoch only internal.
- Update BATS and the "Whole-inbox runs" text in `inbox-clean/SKILL.md`; then cut the next release.
