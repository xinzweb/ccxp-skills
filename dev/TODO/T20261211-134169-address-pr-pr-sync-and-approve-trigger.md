---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: T20261124-444596 survey (epic E2)
description: address-pr: pr-sync.sh (§1.5 status and PR ref) and approve trigger decision
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-134169: address-pr: pr-sync.sh (§1.5 status and PR ref) and approve trigger decision

## Problem

- **Type**: chore
- Survey rank 3 (T20261124-444596). `address-pr/SKILL.md` §1.5 (Status Review, set-pr-ref, in-this-repo) and the §2.d `TRIGGER` shell block (`has-lgtm.sh` + `--clean-bill`/`--lgtm-by`/`--findings-open` choice) are fixed decision tables written as prose and shell.
- Fold the trigger choice into `approve-dispatch.sh` (new `--auto` mode, old flags unchanged) and add a `pr-sync.sh` for §1.5.
- Follow `skill-conventions`; behaviour identical; existing bats stay green; script plus bats tests, `SKILL.md` shortened to a call.

## Done criteria

- The script lands with bats tests; the SKILL.md prose is replaced by one call (verify: `tests/` file for the script, `git diff` of the SKILL.md).
