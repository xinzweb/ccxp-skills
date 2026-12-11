---
status: In Progress
estimation: 1
source: owner request via job 1948, 2026-12-11 ("fix inbox paging")
description: inbox-clean covers the whole inbox by date-window slicing and has one default undo dir
claimed_by: cc1-50ac6891:a433895d87500793
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-580051: Fix inbox-clean paging and default undo dir

## Problem

- **Type**: bug
- `/inbox-clean --window all` reviewed about 100 of 198 inbox threads: Gmail MCP `search_threads` returned no `nextPageToken`, so the skill could not page (job 1944, 2026-12-11).
- The script refused to run without an undo dir (`CCXP_PROFILE_DIR` unset when the script runs alone); older undo files sit in `ccxp-context/inbox-clean-undo/`, new ones in `ccxp-inbox-clean/`.
- `agent-pairing/routines.examples.yml` and `agent-pairing/rituals.md` still call the clean step not implemented (stale).
