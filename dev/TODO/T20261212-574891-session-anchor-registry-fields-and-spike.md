---
status: Design
estimation: 3
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: anchor and active_repo registry fields, default rules, CCXP_ANCHOR, name rules, held-anchor refusal, /session anchor rename, and the SessionStart env-export spike
claimed_by: cc1-9f320372:ed39e399c599d88d
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-574891: Session anchor: registry fields, default rules, one-live-per-anchor, SessionStart env spike

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- Add `anchor` and `active_repo` to the registry record; default anchor (hub name, else repo name, else folder basename); `CCXP_ANCHOR` override; name rules (letters, digits, . _ -, max 40, not hidden; bus-slug clash refused) (design sections 1, 5).
- One live session per anchor: a held anchor is refused with the list of free anchors and the hint `CCXP_ANCHOR=<free> ccx`; no silent -2; children of the holder are the same session; `/session anchor <name>` renames to a free anchor only, keeping the old name in `aliases`.
- Spike first: can a SessionStart hook export an env var to the session (`CLAUDE_ENV_FILE`)? Also verify `CCXP_ANCHOR=<name> ccx` reaches claude through the real launcher (read-only; never edit `~/.local/bin/ccx`). If the mechanism is impossible, stop and report findings before building on it.
- Tests: `tests/session_anchor.bats` with scratch `CCXP_PROFILE_DIR`/`CCXP_SESSIONS_DIR`, never the real profile.
