---
status: In Progress
estimation: 2
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: SessionStart hook binds the anchor (startup, resume, /clear), sets CCXP_SESSION, creates the folder, agent hand-off values
claimed_by: cc1-9f320372:e3764b384b5b8ee4
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-235846: Session anchor: SessionStart hook binds the anchor

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- SessionStart hook reads `CCXP_ANCHOR`, else the registry record of this session id or alias (so `--resume` and `/clear` re-bind), else the default; sets `CCXP_SESSION=<anchor>` (env-file channel per the spike, fallback: resolve from registry) and creates the folder (design section 4).
- Agent hand-off passes the anchor as `CCXP_SESSION`; the dispatcher persona (`agent-pairing/assets/ccxp-agent.md`) is NOT edited here; any persona change is its own owner-approved PR.
