---
status: Done
estimation: 3
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: anchor and active_repo registry fields, default rules, CCXP_ANCHOR, name rules, held-anchor refusal, /session anchor rename, and the SessionStart env-export spike
claimed_by:
claimed_role:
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

## TLDR

- **Type**: feature (registry layer of the approved session-anchor design, T20261212-346166 sections 1 and 5)
- The registry record gets `anchor`, `anchor_status`, `active_repo` (and `refused_anchor` / `child_of` when they apply); the label is the anchor.
- One live session per anchor; a held anchor is refused with the free list, no silent `-2`; `session.sh anchor [NAME]` renames.
- The SessionStart env spike is positive: the mechanism exists (below), so sub-task 2 can build on it.
- Design approved by the owner on the merged design PR #360 ("L597 approve design"); this task needs no separate design PR.

## Context

- Spike 1, `CLAUDE_ENV_FILE` (verified against the hooks reference, `code.claude.com/docs/en/hooks.md`, "Persist environment variables"): SessionStart hooks get `CLAUDE_ENV_FILE`; `export` lines appended to it persist "for the shell commands Claude runs later in the session" (Bash tool commands). It is available only to SessionStart, Setup, CwdChanged and FileChanged hooks, and a PowerShell hook has none. Consequence: `CCXP_SESSION=<anchor>` reaches every `ledger.sh`/`session.sh` call the agent makes through Bash; other hooks (UserPromptSubmit, Stop) and the statusline do not see it and keep resolving by session id and pid from the registry. Not exercised live here (a real `claude` run needs the owner's account); sub-task 2 ships the hook and its bats test with a fake `CLAUDE_ENV_FILE`.
- Spike 2, `CCXP_ANCHOR=<name> ccx` (read-only look at the launcher, `~/.local/bin/ccx:294`, `exec "$real" --dangerously-skip-permissions "$@"`): the final `exec` inherits the caller's environment and no line of the launcher mentions `CCXP_*`, so the variable reaches claude unchanged. Re-verified 2026-12-12; `ccx` was not edited or run.
- `_session/session.sh` `session_register_locked` allocated `label` from the repo name with `-2`, `-3` on a clash; that is replaced by the anchor rules.

## Solution

- `session_register_locked` resolves the anchor: the same process keeps its bound anchor (so a rename sticks across `touch` and `/clear`); a new process takes `CCXP_ANCHOR` / `register --anchor`, else the bound one (`--resume`), else the default (repo name, which for a hub is the hub's name, else the folder basename).
- A held anchor (live record with the same slot name or bus slug) is refused unless the holder is a process ancestor (a nested `claude` joins it, `child_of`). The refused session is `unanchored-<pid>` with `anchor_status: refused`, and register prints the warning with the free anchors (known folders and dead records with no live holder).
- `session.sh anchor [NAME]` prints or renames (valid name, free, slot folder moved under the ledger lock, old name kept in `aliases`).
- Alternatives rejected: keep the silent `-2` (an address must name one session, design section 5); refuse at the hook with a non-zero exit (a SessionStart hook cannot abort a session).

## Test plan

- [x] `tests/session_anchor.bats`: defaults, override, invalid names, held and free list, dead holder, slug clash, resume and `/clear`, rename sticks, child joins, rename rules.
- [x] `tests/session_registry.bats`, `tests/session_slots.bats` updated: the old `-2` expectations are now the refusal.

## Done criteria

- [x] Default and explicit anchors resolve as in section 1 (`tests/session_anchor.bats` "default anchor", "CCXP_ANCHOR names the session", "invalid anchor names").
- [x] A held anchor is refused with the free list (`tests/session_anchor.bats` "held anchor").
- [x] The anchor survives `--resume` and `/clear` (`tests/session_anchor.bats` "--resume").
- [x] `/session anchor` renames to a free anchor only (`tests/session_anchor.bats` "rename"; the slash command itself is a thin wrapper over `session.sh anchor`).
- [x] Spike answered: env export from SessionStart is possible (Context above); `CCXP_ANCHOR` passes through `ccx` (Context above, `~/.local/bin/ccx:294`).

## Closed (2026-12-12)

- Shipped in the PR titled "feat(session): session anchor in the registry (T20261212-574891)"; tests `tests/session_anchor.bats` (12), `tests/session_registry.bats`, `tests/session_slots.bats` green; `tests/todo-next.bats` fails the same way on unmodified `origin/main` (not touched here).
- Spike answers: SessionStart can export env through `CLAUDE_ENV_FILE` (Bash tool commands only); `CCXP_ANCHOR` passes through `ccx` unchanged. No stop needed.
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the anchor rules added about 460 lines to `session.sh`, including a longer `session_register_locked`; the unused-variable warnings were fixed before the PR, remaining info items are the existing SC1091 source-follow notes.
- Not done here: the `/repo switch` write of `active_repo` (T20261212-121402), the hook binding and `CCXP_SESSION` export (T20261212-235846), the bus allocation that still keeps its own `-2` (T20261212-190407).
- Follow-ups: none filed.

## Skills invoked

- `ccxp-skills:tdd` (yes, code-class), `ccxp-skills:drive`.
