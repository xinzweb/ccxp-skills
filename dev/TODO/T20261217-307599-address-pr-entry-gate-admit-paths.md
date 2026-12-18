---
status: Design
estimation: 1
source: issue #647 and its follow-up comment, owner request 2026-12-17 ("709 gate bug, fix it")
description: /address-pr entry gate admits claim-only PRs, own-claim PRs, parked docs-only PRs and close PRs of a dead local clone
related: T20261215-137322
claimed_by: cc1-50ac6891:2219b25f3dc1af01
claimed_role: interactive
claimed_session: 2bcc17df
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
- **Case 1** reuses `claim-takeover.sh` (same checks: head pinned, base is default branch, one modified file, non-claim lines and body byte-identical) with a `--free` mode:
  - base `claimed_by` empty or `none`; head `claimed_by` = this clone; `claimed_takeover_from` absent or empty
  - status `In Progress`, `Design` or unchanged; no `reclaimable` test (nothing to reclaim)
  - another holder on `main` never reaches it (verdict `owned:`); a race is arbitrated by the merge conflict on the `claimed_by` line, as before
- **Case 2** only changes the verdict when `main` is free AND the head file (same task path, resolved by id on the head) holds this clone's claim; any other value, a missing file or a cross-repo `Task:` link keeps `free`.
- **Case 3**:
  - task found in the parking dir on `main`, `claimed_by` empty there and on the head
  - changed-file list complete (count equals `changedFiles`), each path is `*.md`, or under `dev/` or `docs/` and not a code extension (`sh bash zsh py js mjs ts rb pl bats`)
  - no changed path under the task dir (`dev/TODO`): that would be un-parking
- **Case 4**:
  - PR is exactly the task's move: one `renamed` entry, or one `removed` TODO file plus one `added` JOURNAL file for the same id
  - base file holds `<holder>`; journal copy has status `Done` and no claim fields set
  - holder shape `cc1-<id of this machine>:<hash>`; `reclaimable <id> --exclude-pr <n>` says `reclaimable` (a gone clone: at once; otherwise the usual stale window)
  - any other holder, a live holder, or a PR with more files stays `owned:` (exit 21)
- **Alternatives rejected**:
  - change the claimant identity to a clone family: touches every claim on `main`, needs `/migrate`, too risky for a gate fix
  - relax `merge.sh` to accept exit 10: skips the gate's purpose, `free` means a claim is still missing
  - admit on the author alone for close PRs: no proof the holder is dead
  - un-park on docs-only PRs: parking is a triage decision, not a side effect
- **Follow-ups, not done here**: close PR carrying files besides the move; a holder on another machine; parked task with other-extension docs.

## Test plan

- `tests/address_pr_claim_takeover.bats`: `--free` and `--close` admit and every refusal below
- `tests/address_pr_entry_gate.bats`: stubbed new admits, exit codes, `admitted` values, order (foreign first)
- `tests/task_claim*.bats`: `pr-head-claim`, `pr-parked-docs` against the offline repo stub
- `tests/address_pr_merge.bats`: `merge.sh --match-head` proceeds on the new `admitted` values

## Done criteria

- Claim-only admitted; refused for: other holder on `main`, extra file, foreign author, wrong claimant on head, body change (claim_only tests)
- Own claim read as `mine`; stays `free` for: head claim by another, empty head claim, main claimed, cross-repo link (head claim tests)
- Parked docs-only admitted; refused for: code file, TODO file touched, task claimed, task not parked, foreign author, head claims (parked tests)
- Close admitted for a gone holder; refused for: foreign author, live holder, other machine, extra files, status not Done, claim not cleared (close tests)
- All existing tests green; SKILL.md 1.4 and 1.6 updated; `claude plugin validate .` clean
