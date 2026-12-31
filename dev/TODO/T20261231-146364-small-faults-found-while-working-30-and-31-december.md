---
status: Open
estimation: 1
source: found while working, 30 and 31 December 2026
type: bug
description: "Small faults in landing, waiting, closing and checking, each tried on main or read in the file"
---

# T20261231-146364: Small faults found while working on 30 and 31 December

## Problem

Each was tried on `main` (8c507033) on made-up repositories, or read in the file named. The two lines marked self-check come from the run on `c16bea9b`.

- `_gh/land.sh`: a listed file that was removed with `git rm` ends the run with `fatal: pathspec 'gone.txt' did not match any files` (exit 128).
- `address-pr/scripts/wait-pr.sh`: an open, mergeable PR whose checks have not started yet (empty check list) reads `green-not-merged`, so right after a push it is green too early.
- `drive/SKILL.md` (Phase 1.5 and the close phase): temporary clones are removed with `rm -rf`, without the check for work that exists nowhere else (`_worktree/only-here.sh remove-clone`).
- `pr/verbs/address.md` and `pr/verbs/land.md` still say `git checkout main`: the default branch may have another name, and the owner's clone is not to be switched.
- `hud` usage lines (`ledger.sh`, `ledger.md`, `README.md`) still show `--quote "<owner words>"`, though the words must be passed as `"$W"`: a shell runs backticks typed inside quotes.
- `/task stage` run in place from a feature branch does not return to it: `land.sh` leaves the clone on `docs/stage-*`.
- The last step of `/pr address` (`session-sync.sh merged`) fast-forwards the owner's clone even when the job was told to keep out of it.
- `drive/scripts/task-ready.sh`: a task file whose slug starts with a digit (`T…-3d-printing.md`) is `no task file` (exit 3).
- Persona, "CI failure response" (`agent-pairing/assets/ccxp-agent.md`): the listing names `--status failure` only; `ci-failure.md` also names `timed_out` and `startup_failure`. The owner knows and did not object.
- `secrets-check/scripts/secrets-check.sh`: says `clean` about a committed binary file it did not read.
- Self-check 2026-12-31: the default branch is still assumed to be `main` in `pr/verbs/land.md:80` and `task/verbs/top.md:37`; in a repo with another default branch `/pr land` and `/task top` fail. `cleanup-branch/scripts/cleanup-branch.sh:77` now reads the default branch, but its checkout still fails when another worktree holds that branch, and is reported as 'likely uncommitted changes'.
- Self-check 2026-12-31: `address-pr/scripts/pre-merge-check.sh:151` likewise passes a code PR as `docs-only` when no check is registered yet and the repo has no job named `all-tests`, so `/pr address` can merge before CI has started.

## Wanted

- Each of these behaves as said above it should, or the file that claims otherwise is corrected.

## Test that is red today

- BATS: `land.sh` lands a path removed with `git rm`.
- BATS: `wait-pr.sh` does not call a head with no checks green until it has waited for them.
- BATS: `task-ready.sh` finds a task whose slug starts with a digit.
