---
status: Done
estimation: 1
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: /repo switch writes active_repo only; HUD chip shows anchor and the active repo when different
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-121402: Session anchor: /repo switch writes active_repo, HUD chip anchor · repo

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- `/repo switch` sets `active_repo` in the registry record; anchor, folder and bus address stay byte-identical (design sections 1, 7).
- HUD chip: `pointer · lsc-pa` when the repo differs, anchor alone otherwise; a registry file read, no process spawn. Tests in `tests/repo_active.bats` and a HUD chip test.

## Solution

- `_session/session.sh active-repo [NAME|--clear]` (new): prints or sets `active_repo` in this session's own record, under the registry lock. It is the only field written; anchor, label, slot, folder and bus address stay byte-identical (`tests/repo_active.bats`, "switch sets active_repo ...").
- `_repos/active.sh`: `active-set` and `active-clear` (so `/repo switch`, `--clear`, and switching to the cwd repo) call it best effort with the repo folder name; no registry or session changes nothing.
- `hud/scripts/hud-lib.sh` `sl-anchor-chip`: one read of the record file (id or alias), `anchor · repo` when the repo differs, the anchor alone otherwise, `unanchored` for `anchor_status` refused, nothing without a record; no `session.sh` spawn. `hud-data.sh` emits `anchor_chip`; `hud/model.ts` leads the jobs cell with it (`pointer · lsc-pa · WORKING (2)`), also in the two-session view.
- Docs: `_repos/README.md`, `repo/SKILL.md`, `hud/README.md`.

## Test plan

- [x] `tests/repo_active.bats` (cases 22-25) and `tests/hud_anchor_chip.bats` (7 cases) pass; the other `repo_active` cases, `session_anchor`, `session_registry`, `session_isolation_files`, `hud_lib` bats pass; `claude plugin test .` (HUD TS, includes the two new chip tests) 314 pass.

## Done criteria

- [x] `/repo switch` changes `active_repo` only (`tests/repo_active.bats` "switch sets active_repo ...", "switch --clear ...").
- [x] Chip `pointer · lsc-pa` and `pointer`, no spawn (`tests/hud_anchor_chip.bats`, `hud/pure.test.ts` "anchor chip").

## Closed (2026-12-12)

- Shipped in the implementation PR for this task (see the git log for `T20261212-121402`); claim PR #369.
- Met: all done criteria above. Not run: the owner check on the live profile (design test plan, last item), an owner step.
- Quality regression (shellcheck_error,shellcheck_info,max_fn_lines,file_loc): the probe measures whole touched files; the touched files (`_session/session.sh`, `hud/scripts/hud-lib.sh`, new bats files) are large and carry findings that predate this change (the one shellcheck error is SC2066 at `hud/scripts/hud-lib.sh:33`, untouched); the new code adds none above warning level.
- By design: the chip reads the session's own record, while the pointer file is per profile; a second session in the same profile does not show the switch in its chip (its own `/repo switch` does).
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - tests written alongside the code, all green before the PR (docs for the chip logic first read from the design).
- Verification (`ccxp-skills:verification-before-completion`): yes - fresh test runs listed above.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no - did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): see the PR thread.
