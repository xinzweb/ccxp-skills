---
status: Open
estimation: 1
source: field lessons, December 2026
type: bug
description: "wait-pr.sh settles wrongly on a stuck or a partly registered check"
---

# T20270101-290825: wait-pr.sh settles wrongly on a stuck or a partly registered check

## Problem

Run on `main` (`a7296c0d`) with a stub gh (`GH_SH`), `WAIT_PR_INTERVAL=0`, merge state and check list as given:

- One check `status: IN_PROGRESS`, `conclusion: SUCCESS`: `still-pending` (exit 11) on every call until the budget ends (17).
  - Nothing names the way out that worked in the field, `gh run rerun --job <id>`.
- One check completed with success, merge state `CLEAN`, a second one not registered yet: `green-not-merged` (exit 10).
  - `address-pr/scripts/pre-merge-check.sh` catches this only where a job is named `all-tests`; elsewhere a PR can merge before CI ends.
- An empty check list reads green too: already filed in `T20261231-146364`.

Field lessons: l16, l25, l63 (a finished check stuck in progress); l9, l14, l15, l42, l72, l137 (green before CI had finished). That the second group comes from late registration is assumed: a registered pending check does read pending today.

## Wanted

- A finished check that still reads in progress is named, with the command that clears it.
- A head is not `green-not-merged` until the checks it is due to get are registered.

## Test that is red today

- BATS in `tests/address_pr_wait_pr.bats`: the two cases above.
