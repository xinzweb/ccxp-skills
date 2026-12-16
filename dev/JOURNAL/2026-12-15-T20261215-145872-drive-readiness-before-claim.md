---
status: Done
estimation: 2
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: /drive runs the readiness check and reads the design before it claims; a task that cannot move ends NEEDS-ATTENTION with a [probe] mark and no claim; a cycle that ends blocked after claiming releases its claim
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-145872: /drive readiness phase before the claim, [probe] mark, release of a claim on a blocked end

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "Solution" and "Decisions")
- **Problem**: see the parent task, `T20261215-188784`
- **Solution**: /drive runs the readiness check and reads the design before it claims; a task that cannot move ends NEEDS-ATTENTION with a [probe] mark and no claim; a cycle that ends blocked after claiming releases its claim

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table.
- Backward compatible by rule: a bare or human-typed `/drive` behaves as before except that it checks readiness first; the old autopilot text keeps working (it reads a `[probe]` stop as an ordinary `NEEDS-ATTENTION` and records a hold until S4 lands).

## Solution

- `drive/SKILL.md` Phase 1: readiness step (run `task-ready.sh`, read the design and guardrail cases, read-only) before any status write or claim PR.
- Under `--auto-selected` a `NOT-READY` or guardrail stop ends `NEEDS-ATTENTION: T<id> — [probe] <reason>`: no claim, no claim PR, no status flip. A human-typed `/drive T<id>` keeps Phase 6 step 1a and claims only when there is real work to push.
- `drive/scripts/release-claim-pr.sh <id>`: the inverse of `claim-pr.sh` (branch `t<id>-release`, `release-others` status mapping for the one task, commit; never pushes, never takes a live claim of another session). `drive/SKILL.md` runs it at the end of a `NEEDS-ATTENTION`, `STUCK` or `WAITING` cycle that claimed, unless an open PR or a pushed `t<digits>` branch under 24 h old is in flight; a mixed report (`ADVANCED` and `NEEDS-ATTENTION`) follows the same rule, the advance usually leaves a branch or PR so the claim stays.
- Docs: `drive/SKILL.md` (new phase order, the mark, the release step). `autopilot/dispatch-prompt.md` is S4's: it documents the `[probe]` line there.

## Test plan

- [x] `tests/drive.bats` and `tests/drive_claim_pr.bats`: a blocked task makes no claim commit and no branch; the `[probe]` line shape; a human-typed run claims only with work to push.
- [x] `tests/drive_release_claim.bats`: the release commit and its status mapping, claim kept when a young branch or open PR exists, no release of a live peer claim.
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Done criteria

- [x] A blocked task ends with no claim and no claim PR: `tests/drive.bats`, `drive/SKILL.md` Phase 1.
- [x] A cycle that ends blocked after claiming releases its claim: `tests/drive_release_claim.bats`, `drive/scripts/release-claim-pr.sh`.
- [x] An owner-typed run on a blocked goal claims only with real work to push: `tests/drive_claim_pr.bats`.
- [x] `claude plugin validate .` shows zero warnings.

## Closed (2026-12-15)

- Shipped in PR #561 (claim PR #560). `drive/scripts/ready-gate.sh` (new), `claim-pr.sh --ready-check`, `drive/scripts/release-claim-pr.sh` (new), `drive/SKILL.md` (Readiness step, claim flags, "Ending a cycle blocked after a claim"), `tests/drive.bats`, `tests/drive_claim_pr.bats`, `tests/drive_release_claim.bats`.
- Done criteria met: a blocked task under `--auto-selected` ends with the `[probe]` line and no claim, branch or commit (`tests/drive.bats` ready-gate cases, `tests/drive_claim_pr.bats` `--ready-check` cases); a typed run claims a blocked goal only with `--work-to-push` and never over a live peer claim; a claimed cycle that ends blocked releases its claim on `t<id>-release`, keeps it while an open PR or a pushed branch under 24 h old exists (`tests/drive_release_claim.bats`); `claude plugin validate .` passes with no warnings; the `drive` size score stays at its baseline of 75.
- Design notes beyond the task text: the readiness step runs before self-isolation (a first-time stop leaves no worktree or branch; a resume runs inside its existing worktree); a crashed readiness script is exit 4, never a stop line; only the exact `t<digits>-claim` and `t<digits>-release` branches are ignored by the in-flight check; a cross-repo task is checked with `cross-repo-guard.sh` before a release.
- Not done here by design: `autopilot/dispatch-prompt.md` and `classify` reading `[probe]` (S3b, S4); until then the installed loop reads a `[probe]` stop as an ordinary `NEEDS-ATTENTION`.
- Quality probe: 7 files, shellcheck 0 errors and 0 warnings (3 info notes); no regression.
- Follow-up noticed, not filed: `task-ready.sh` ignores any remote branch ending in `-claim` or `-release` in its snapshot (a slug ending that way is also dropped); harmless for the verdict, worth a look in S3a.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no explicit skill call; tests were written alongside the scripts and run before every push
- Verification (`ccxp-skills:verification-before-completion`): yes, by hand at Phase 3.6 and in the /address-pr loop (fresh test, lint and plugin-validate runs before each push)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): not available in this session; four independent review rounds, each finding fixed or judged, all addressed before the clean bill
