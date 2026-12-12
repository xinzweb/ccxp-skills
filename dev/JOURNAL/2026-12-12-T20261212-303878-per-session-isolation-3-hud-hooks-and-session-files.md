---
status: Done
estimation: 2
depends_on: [T20261212-235218, T20261212-150481]
source: sub-task of T20261212-144625 (per-session isolation), design PR #314, filed 2026-12-12
related: T20261212-144625
description: per-session isolation 3/7: HUD, hooks and per-session files
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-303878: per-session isolation 3/7: HUD, hooks and per-session files

> `<skills-root>` here means the plugin root; paths are repo-relative.

## Problem

- **Type**: feature (sub-task of [T20261212-144625](dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md))
- Parent design: `dev/TODO/T20261212-144625-per-session-isolation-own-folder-ledger-hud.md`, "Proposed sub-tasks" row 3 and sections 2-4. Read those sections first; the design and its Q1-Q12 answers are authoritative.
- Owner's goal, quoted in the parent: "I don't want them to share the same HUD, they should have their own HUD. Hence the two sessions are totally separated from one another."
- Scope: statusline slot lookup (reads the registry by session_id, no spawn), idle-wake `next-at`, rule-book surfaced stamp, line counter, start log, and HUD caches carrying the slot; no `+N other sessions` footer.
- Depends on: sub-tasks 1 and 2 (T20261212-235218, T20261212-150481).

## Test plan

- [x] Tests use scratch dirs only (`CCXP_PROFILE_DIR`, `CCXP_SESSIONS_DIR`, `CCXP_LEDGER_FILE`); none reads or writes the owner's real files under `$CLAUDE_CONFIG_DIR` or `~/workspace/.bin`.
- [x] Legacy path (flag absent, single session) stays byte-identical (parent section 8).
- [x] Related bats files pass locally and CI is green.

## Closed (2026-12-12)

- Shipped in the PR titled "feat(session): HUD, hooks and per-session files on slots (T20261212-303878)"; tests in `tests/session_isolation_files.bats` (12 cases, scratch dirs only).
- Statusline: `sl-slot-dir`/`sl-ledger-file <session_id>` in `hud/scripts/hud-lib.sh` read `<sessions>/<id>.json` (or the record listing the id in `aliases`) directly, no spawn; unresolved falls toward an empty ledger (`.none`), never another slot. With the flag on `sl-session-json` returns nothing (no chip, no filter). `hud-data.sh` passes the stdin `session_id`.
- Per-session files via the new `ccxp_slot_file <name>` in `_session/profile-dir.sh` (flag absent returns 1, so the legacy path is used byte-identically): `idle/next-at`, `rulebook-stamp` (marker stays profile-wide; `clear` removes slot stamps), `line-counter`, HUD bus cache `hud-bus-info`. Start log and `ledger.md` already follow the slot ledger (sub-task 2).
- `hud-redci.sh` treats a CI failure handled in any slot ledger or context as handled (the cell describes the repo).
- No `hooks.json` change: `session.sh register` already creates the slot folder.
- Not done here (next sub-tasks): `ci-failures.sh` still reads the legacy ledger path; filtered views removal (5); persona and job prompts (6).
- Quality regression (shellcheck_error,shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe sums metrics over the touched files; the touched large files (`hud/scripts/hud-lib.sh`, `hud/scripts/hud-data.sh`, `hud-redci.sh`, `profile-dir.sh`) carry shellcheck findings and long functions that predate this change (SC2066 at hud-lib.sh:33 and SC2016 at the jq filter are untouched lines), and the new 12-case bats file plus ~60 added lines count toward file_loc; nothing refactored here, left to a cleanup task.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written with the change (code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats files run locally, CI full suite
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
