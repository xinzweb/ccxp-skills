---
status: Done
scheduled: 2026-12-14
estimation: 2
source: T20261124-444596 survey (epic E2)
description: address-pr: pr-sync.sh (§1.5 status and PR ref) and approve trigger decision
claimed_by:
claimed_role:
---

# T20261211-134169: address-pr: pr-sync.sh (§1.5 status and PR ref) and approve trigger decision

## Problem

- **Type**: chore
- Survey rank 3 (T20261124-444596). `address-pr/SKILL.md` §1.5 (Status Review, set-pr-ref, in-this-repo) and the §2.d `TRIGGER` shell block (`has-lgtm.sh` + `--clean-bill`/`--lgtm-by`/`--findings-open` choice) are fixed decision tables written as prose and shell.
- Fold the trigger choice into `approve-dispatch.sh` (new `--auto` mode, old flags unchanged) and add a `pr-sync.sh` for §1.5.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).

## Done criteria (verified)

- [x] `address-pr/scripts/pr-sync.sh` and `approve-dispatch.sh --auto` with bats: `tests/address_pr_auto_trigger.bats` (14 tests); `git diff` of `address-pr/SKILL.md` shows both prose/shell blocks replaced by calls.

## Closed (2026-12-12)

- Shipped in the PR that adds `pr-sync.sh` (§1.5) and `approve-dispatch.sh --auto` (§2.d trigger choice; new exit 14 `no-trigger`; old flags unchanged, strictness unchanged).
- Verified: address_pr_* bats (excluding slow wait_pr), in_this_repo, set_pr_ref all green.
- No follow-ups.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside the script
- Verification (`ccxp-skills:verification-before-completion`): yes — bats runs above
- Diagnosing bugs: no — didn't get stuck
- Receiving code review: no — see PR
