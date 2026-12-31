---
status: Open
estimation: 3
source: owner decision d265 (2026-12-20), filed from synxdb-team T20261220-359794
related: T20261220-359794
---

# T20261221-316289: Remove the GitHub Project board mirror and the `project-pat` board path

## Problem

- Self-check 2026-12-30: the board status is never set to In Progress (`_session/_lib.sh:174`), one more reason to retire the path.
- **Type**: chore
- Owner decision d265: "Project board is not used: no repo is added to the board or to sync-tasks; it should be retired".
- ccxp-skills still ships the board code. Found by read-only research on 2026-12-20 (see synxdb-team T20261220-359794).
- Self-check 2026-12-31: more reasons to retire it. With a Project token `actions/sync-tasks/sync.py:38` uses it for every issue call, `sync.py:758` overwrites the board's Start date, and `pr/verbs/address.md:414` sets Done for tasks that are not finished.

## Scope

- `_session/status.sh`, `_session/set-pr-ref.sh`, `_session/_lib.sh`, `_session/iteration.sh`, `_session/task_claim.sh`: remove the Project V2 Status mirror and the task-to-PR title ref (`PROJECT_OWNER`, `PROJECT_NUMBER`, `SESSION_TOKEN`, `PROJECT_PAT`). Update the callers in `drive`, `address-pr` (`pr-sync.sh`) and the other skills that call `status.sh`.
- `actions/sync-tasks/` (`sync.py`, `README.md`, `test_sync.py`): drop the `project-pat` board path in a NEW tag, or retire the action. Never move an existing `sync-tasks@vN` tag.
- Docs: `README.md` (about lines 63-106 and 388), `_session/README.md`, `lifecycle.md`: drop `PROJECT_OWNER`, `PROJECT_NUMBER`, `PROJECT_PAT` and the board mirror.
- Keep the task `.md` frontmatter as the single source of truth.

## Test plan

- `bats tests/` passes after the removal.
- `grep -ri "PROJECT_NUMBER\|PROJECT_OWNER\|project-pat"` finds no live code or docs.

## Done criteria

- No script calls a Project V2 API; each removed call site has its test updated or removed.
- The `sync-tasks` action has no board input in the newest tag, or is retired; no existing tag moved.
- Docs no longer describe the board.
