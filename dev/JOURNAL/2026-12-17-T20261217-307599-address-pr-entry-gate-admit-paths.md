---
status: Done
estimation: 1
source: issue #647 and its follow-up comment, owner request 2026-12-17 ("709 gate bug, fix it")
description: /address-pr entry gate admits claim-only PRs, own-claim PRs, parked docs-only PRs and close PRs of a dead local clone
related: T20261215-137322
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-307599: /address-pr entry gate admits four legitimate PR shapes it now stalls on

## Problem

- **Type**: bug
- `entry-gate.sh` reads the task claim on `main` only, and `merge.sh --match-head` re-runs the gate and proceeds on exit `0` or `12` alone.
- Four real PR shapes therefore stall, with no sanctioned way to merge (issue #647):
  - claim-only PR on a free task: verdict `free` (exit 10), and the skill's own fix (a claim PR) is the PR itself
  - implementation PR that carries its own claim commit (`claim-pr.sh --no-branch`) on an existing free task: reads `free`, not `mine`
  - docs-only PR on a parked, unclaimed task: reads `free`; a claim PR would un-park it
  - close PR whose claim on `main` was written by a clone that no longer exists on this machine: reads `owned:<old hash>`, exit 21
- Real repros (references only, nothing is touched): `Synx-Data-Labs/synxdb-build-pipeline` #5848 (claim-only), #5849 (own claim + `.gitignore`), #5851 (close after dead clone); `Synx-Data-Labs/synxdb-team` #854 (parked docs-only).

## TLDR

- **Type**: bug
- Add four admit paths to `entry-gate.sh`, each decided by a script (never by the session), each narrower than what the gate refuses today, each with its own `admitted:` value:
  - `claim-only` (exit 12, verdict `reclaim`): our PR, one modified `dev/TODO/<id>*.md`, only claim fields change, task free on `main`, `claimed_by` = this clone. `claim-takeover.sh --free`.
  - `claim-in-pr` (exit 0, verdict `mine`): our PR whose head file carries `claimed_by` = this clone, while `main` is free. `task_claim.sh pr-head-claim`.
  - `parked-docs-only` (exit 0, verdict `untracked`): our PR, task in `dev/PARKING` and unclaimed on `main`, every changed file is docs, nothing under `dev/TODO`, no claim written. `task_claim.sh pr-parked-docs`.
  - `close-dead-clone` (exit 12, verdict `reclaim`): our PR whose diff is exactly the task's TODO to JOURNAL move, status `Done`, claim cleared, holder is `cc1-<this machine id>:<hash>` and `reclaimable` (a removed clone reads `gone`: at once). `claim-takeover.sh --close`.
- The identity scheme is NOT changed (claims stay keyed to the clone path hash).
- `/address-pr` SKILL.md 1.4 / 1.6 list the new values; the run report keeps `admitted by: <rule>`.

## Design

- **Where**: gate-side only. `pr-owner` output is unchanged, so `/drive`, `/ccxp` and every other reader see the same verdicts.
- **Always required**: PR author is the gh user (`admitted=gh-user`); a trusted author never gets these paths.
- **Head pin**: every new `admitted` value needs `merge.sh --match-head <sha>`, the exit-0 ones included (they depend on the diff). `merge.sh` refuses without it.
- **Case 1** reuses `claim-takeover.sh` (same checks: head pinned, base is default branch, one modified file, non-claim lines and body byte-identical) with a `--free` mode:
  - base `claimed_by` empty or `none`, base status Open, Design or In Progress
  - head `claimed_by` = this clone, `claimed_takeover_from` absent or empty, status In Progress or Design
  - no `reclaimable` test (nothing to reclaim); another holder on `main` never reaches it (verdict `owned:`)
- **Case 2** (`task_claim.sh pr-head-claim`) only changes the verdict when:
  - `main` is free, and both the `main` file and the head file carry a `claimed_by:` line (so two racing PRs edit the same line and the second conflicts)
  - the head file holds this clone's claim
  - no other file under `dev/TODO` or `dev/PARKING` (queue.md aside) changes; same-repo task only (no cross-repo `Task:` link)
  - anything else keeps `free`
- **Case 3** (`task_claim.sh pr-parked-docs`):
  - task found only in the parking dir on `main` (a same id in the task dir resolves there first and refuses), `claimed_by` empty there and on the head
  - changed-file list complete (count equals `changedFiles`); every path is a `.md` file under `dev/PARKING`, `dev/JOURNAL`, `dev/EPICS`, `dev/docs` or `docs/`, and never `SKILL.md`
  - nothing under `dev/TODO`: that would be un-parking
- **Case 4** (`claim-takeover.sh --close`):
  - PR is exactly the task's move: one `renamed` entry, or one `removed` TODO file plus one `added` JOURNAL file for the same id
  - base file holds `<holder>`; journal copy has status `Done` and `claimed_by`, `claimed_role`, `claimed_session`, `claimed_takeover_from` all empty or absent; its body is not constrained
  - holder shape `cc1-<id of this machine>:<hash>`; `reclaimable <id> --exclude-pr <n>` says `reclaimable` (a gone clone: at once, when the base status is In Progress or Review; otherwise the stale window, or `live`)
  - no other open PR names the task id (head branch, title or body): the work behind the close may still be in flight
  - any other holder, a live holder, or a PR with more files stays `owned:` (exit 21)
- **Alternatives rejected**:
  - change the claimant identity to a clone family: touches every claim on `main`, needs `/migrate`, too risky for a gate fix
  - relax `merge.sh` to accept exit 10: skips the gate's purpose, `free` means a claim is still missing
  - admit on the author alone for close PRs: no proof the holder is dead
  - un-park on docs-only PRs: parking is a triage decision, not a side effect
  - denylist of code extensions for case 3: misses configs the gate or CI read; allowlist instead
- **Follow-ups, not done here**: close PR carrying files besides the move; a holder on another machine; a Design-status holder; docs outside the allowlist; implementation PRs that add other task files.

## Test plan

- `tests/address_pr_claim_takeover.bats`: `--free` and `--close` admit and every refusal below
- `tests/address_pr_entry_gate.bats`: stubbed new admits, exit codes, `admitted` values, order (foreign first)
- `tests/task_claim*.bats`: `pr-head-claim`, `pr-parked-docs` against the offline repo stub
- `tests/address_pr_merge.bats`: `merge.sh` refuses the new `admitted` values without `--match-head` and with a moved head, proceeds with it

## Done criteria

- Claim-only admitted; refused for: other holder on `main`, extra file, foreign author, wrong claimant on head, body change (claim_only tests)
- Own claim read as `mine`; stays `free` for: head claim by another, empty head claim, main claimed, cross-repo link (head claim tests)
- Parked docs-only admitted; refused for: code file, TODO file touched, task claimed, task not parked, foreign author, head claims (parked tests)
- Close admitted for a gone holder; refused for: foreign author, live holder, other machine, extra files, status not Done, claim not cleared (close tests)
- A head that moved after the gate, `--force-claim` on a new-shape PR, another task's claim fields, a same id in TODO and PARKING, an open PR on the task: each refused (gate and merge tests)
- All existing tests green; SKILL.md 1.4 and 1.6 updated; `claude plugin validate .` clean

## Closed (2026-12-17)

- Shipped in PR #656 (design in PR #655); fixes issue #647 cases 1 to 4.
- New `admitted:` values: `claim-only`, `claim-in-pr`, `parked-docs-only`, `close-dead-clone`; `merge.sh` needs `--match-head` (never `--auto`) for them and for `claim-takeover`.
- Tests: `address_pr_claim_takeover`, `address_pr_entry_gate`, `address_pr_merge`, `task_claim` (805 related tests green, CI green).
- SemVer for the next release: MINOR (changed behaviour of an existing skill).
- Follow-ups (not done): close PR with files besides the move; holder on another machine; holder in status Design; docs outside the allowlist; implementation PRs that add other task files. A task for them is not filed yet.
- Quality regression: none recorded (quality probe not run).

## Skills invoked

- TDD: yes, tests written with each admit and refusal
- Verification: yes, local bats and CI before merge
- Receiving code review: yes, two independent reviews, all findings fixed
