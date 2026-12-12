---
status: In Progress
scheduled: 2026-12-07
estimation: 2
source: T20261124-444596 survey (epic E2)
related: [T20261124-444596]
description: drive claim-pr.sh: claim branch, release-others, acquire, status-preserve
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-156876: drive claim-pr.sh: claim branch, release-others, acquire, status-preserve

## Problem

- **Type**: chore
- Survey rank 2 (T20261124-444596). `drive/SKILL.md` Phase 1 Claim PR (branch, `release-others`, `acquire`, revert unrelated edits, commit) plus the status-preserve snippet duplicated in `address-pr/SKILL.md` §1.6 (`free`/`new`) and `ipm/SKILL.md` step 3.4. All deterministic; the one judgment (Design versus In Progress) is an argument.
- Risk: it writes task files; a live /drive uses the prose, so keep arguments of `task_claim.sh` untouched.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## TLDR

- New `drive/scripts/claim-pr.sh <id> [--status S] [--keep <id>]... [--no-branch] [--no-commit]`: branch `t<id>-claim`, `release-others`, `acquire`, status-preserve, commit.
- `drive/SKILL.md` Phase 1 step 2, `address-pr/SKILL.md` §1.6 (`free`/`new`, status-preserve) and `ipm/SKILL.md` step 3.4 shrink to one call each.
- `task_claim.sh` and its arguments are untouched; the script never pushes, never uses `acquire --force`, never takes over a live claim.
- Opt-in `--keep <id>` reverts `release-others`' edit to a claim that must stay (the dispatcher guard for T20261021-164802 and T20261124-177980).

## Context

- The claim steps are duplicated: `drive/SKILL.md:141` (release-others, acquire), `address-pr/SKILL.md:107-125` (same plus a status-preserve snippet), `ipm/SKILL.md:116-130` (acquire then hand-edit to Design). *Verified* by reading each file.
- `task_claim.sh acquire` hard-sets `status: In Progress` (`_tc_acquire` `none` branch), which is why the status-preserve snippet exists. *Verified* in `address-pr/SKILL.md:112`.
- `release-others` frees every claim this clone holds, so a claim commit can carry edits to other task files (`_session/task_claim.sh:683`). The dispatcher reverts two of them by hand today.

## Solution

- One script, sourcing nothing: it calls `task_claim.sh read`, `release-others`, `acquire` and (for the status write) the same `_tc_fm_set` the snippet used, so behaviour is identical.
- Default status rule equals the old snippet (restore a pre-status that is neither Open nor In Progress); `--status Design` covers `/drive`'s "Open to Design" choice, the one judgment, as an argument.
- `--no-branch --no-commit` cover `/address-pr` `new` (stay on the PR branch) and `/ipm` (no commit).
- Prints `released:<id>`, `kept:<id>`, `claimed:<id> status=<s>`; exit 4 when acquire refuses.
- Alternatives rejected:
  - Adding a flag to `task_claim.sh`: rejected, a live loop uses it and its arguments must stay untouched.
  - Also pushing and opening the PR in the script: rejected, `gh` steps and `/address-pr` hand-off are workflow judgment and need the caller's repo context.
  - A `--force` or takeover option: rejected by the autopilot limits.

## Root cause

- Not a bug: survey rank 2 (T20261124-444596) found the claim steps pasted in three skills, with a status-preserve workaround only in `address-pr`. Introduced piecemeal; `ipm/SKILL.md:116-130` still hand-edits `status:` after `acquire`.

## Repo file references

| File | Change |
|---|---|
| `drive/scripts/claim-pr.sh` | new |
| `tests/drive_claim_pr.bats` | new |
| `drive/SKILL.md:141` | prose replaced by the call |
| `address-pr/SKILL.md:107-125` | prose and snippet replaced |
| `ipm/SKILL.md:116-130` | prose replaced |

## Test plan

- [x] `tests/drive_claim_pr.bats`: usage errors, unknown task, branch plus commit scope, Design preserved, `--status Design`, `release-others` rides along versus `--keep`, live foreign claim refused with no commit, `--no-commit`. Temp repos only.
- [x] `bats tests/drive_claim_pr.bats tests/drive_close_move.bats tests/drive.bats` green; `skill_score.py --coverage --coverage-check` shows no new gap.

## Done criteria

- [x] The script lands with bats tests (verify: `tests/drive_claim_pr.bats`, `drive/scripts/claim-pr.sh`).
- [x] The SKILL.md prose is replaced by one call in drive, address-pr and ipm (verify: `git diff` of `drive/SKILL.md`, `address-pr/SKILL.md`, `ipm/SKILL.md`).
- [x] Opt-in keep option documented (verify: `drive/scripts/claim-pr.sh` header, `drive/SKILL.md:141`).
