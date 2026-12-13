---
status: Done
estimation: 2
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: SessionStart hook binds the anchor (startup, resume, /clear), sets CCXP_SESSION, creates the folder, agent hand-off values
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-235846: Session anchor: SessionStart hook binds the anchor

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- SessionStart hook reads `CCXP_ANCHOR`, else the registry record of this session id or alias (so `--resume` and `/clear` re-bind), else the default; sets `CCXP_SESSION=<anchor>` (env-file channel per the spike, fallback: resolve from registry) and creates the folder (design section 4).
- Agent hand-off passes the anchor as `CCXP_SESSION`; the dispatcher persona (`agent-pairing/assets/ccxp-agent.md`) is NOT edited here; any persona change is its own owner-approved PR.

## Done criteria

- [x] SessionStart binds the anchor on startup, resume and clear (`hooks/hooks.json` matcher `startup|resume|clear`; test `tests/session_start_hook.bats` hooks.json and /clear cases).
- [x] `CCXP_SESSION=<anchor>` reaches the agent's Bash via `CLAUDE_ENV_FILE` (`_session/session.sh` `session_export_env`; tests with a fake env file in `tests/session_start_hook.bats`).
- [x] Hand-off carries the anchor with no persona edit (`ledger.sh file` resolves `CCXP_SESSION` first; test "the exported value resolves the session first").

## Closed (2026-12-12)

- Shipped in PR #368 (design approved in-conversation via the owner-approved T20261212-346166 section 4).
- Folder creation and refusal were already in `register` (PR #363); this adds the `clear` matcher and the env-file export. Persona untouched.
- External, post-merge: owner starts a session on the live profile and checks `echo $CCXP_SESSION`.
- Quality regression (max_fn_lines,file_loc): `session_register_locked` grew by one call line and `session.sh` by the new 14-line helper; no complexity added.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — related bats run
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review
