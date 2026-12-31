---
status: In Progress
estimation: 1
source: owner request, job 1756, 2026-12-30
type: chore
description: Date the 30 due deprecation rows 12.0.0, with the reason, so release 11.0.0 can be cut
related: T20261220-170310, T20261225-332829, T20261225-416730
claimed_by: cc1-9f320372:f15be4ff9f101dd9
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-275912: Release 11.0.0: date the 23 old skill names and 7 off switches again, with the reason

## TLDR

- **Type**: chore (words and dates only, no behaviour change)
- The owner ordered release 11.0.0; the release checklist stops on 30 rows that read `next MAJOR`.
- 11.0.0 is a safety release: the old names and the off switches stay, dated `12.0.0`, with the reason in each row.

## Problem

- `bash migrate/scripts/release-checklist.sh 11.0.0` exits 1 with 30 rows under `## Due` (verified 2026-12-30): 23 alias skills (T20261220-170310) and 7 off switches (T20261225-416730, T20261225-332829).
- Nobody was told that the old names go away with 11.0.0, and scheduled routines still call some of them.
- Done: the checklist exits 0 for 11.0.0 and nothing is removed.

## Context

- `upgrades.md:55`: a row may move only to the next MAJOR after the one it names, never skip one.
- `migrate/scripts/release-checklist.sh:189`: a `next MAJOR` row is due at every `X.0.0` cut.
- `repo-conventions/scripts/lint_deprecations.py:153`: `remove in` is `next MAJOR` or an `X.0.0` version, so `12.0.0` needs no lint change.

## Solution

- `dev/DEPRECATIONS.md`: the 30 rows get `12.0.0` in "remove in" and the reason at the end of the gate cell.
- `README.md`, `_alias/README.md`, the alias lint's docstring and the three parked tasks say `12.0.0`.
- The turnstile-spin note in `README.md` names `11.0.0`.
- Alternative rejected: remove the 30 things in 11.0.0 (breaks routines that still call old names, and takes the switches away with no trouble-free period).
- Alternative rejected: change the alias notice sentence (after 11.0.0 "the next major release" is 12.0.0, so it stays true).

## Test plan

- `bash migrate/scripts/release-checklist.sh 11.0.0` exits 0.
- `python3 repo-conventions/scripts/lint_deprecations.py` and `lint_tasks.py --all` pass.
- The alias bats tests pass.

## Done criteria

- [ ] 30 rows read `12.0.0` with a reason: `dev/DEPRECATIONS.md`
- [ ] Release checklist for 11.0.0 exits 0: `migrate/scripts/release-checklist.sh`
- [ ] Deprecation lint and task lint pass: `repo-conventions/scripts/lint_deprecations.py`
- [ ] Alias tests pass: `tests/alias_notice.bats`
- [ ] The removal task starts by changing the callers: `dev/PARKING/T20261220-170310-remove-renamed-skill-aliases.md`
