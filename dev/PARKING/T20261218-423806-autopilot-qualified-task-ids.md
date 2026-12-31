---
status: Parked
estimation: 1
depends_on: [T20261218-272044]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: Autopilot state commands accept qualified ids owner/repo:T<id> and the hub#<slug>:<tier> cursor key
---

# T20261218-423806: Autopilot state commands accept qualified ids `owner/repo:T<id>` and the `hub#<slug>:<tier>` cursor key

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- A member task is named `<owner/repo lower-case>:T<id>`; H's own tasks stay bare, so old state files read unchanged.
- `visit`, `probe-decision`, `busy on`, `_ap_cursor_set`, `plan --fallback` and `classify` accept the qualified form (`autopilot/scripts/autopilot-state.sh:570-583, 888, 1089-1098, 1137-1144`); `busy on` must not drop it silently.
- Add a split helper (`_ap_qid_repo`, `_ap_qid_id`) and one key builder: a bare id gets its tier key `1` to `4` as today, a qualified id gets `hub#<slug>:<tier>` (tier read from the member clone with `_ap_tier_of` `:879`). `visit` (`:1109`) and `_ap_cursor_set` (`:888`) use it; `_ap_rotate` (`:899`) already takes any key.
- No change to `_ap_fresh` (`:410-433`): it already carries every string-valued `cursors` entry over `off`/`start` (`:416`), so the `hub#` keys survive; the earlier draft's `members` object is gone.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `busy on owner/repo:T...` stores the qualified id in the slot; a bare id behaves as before.
- `tests/autopilot_state.bats`: `visit` and `probe-decision` round-trip a qualified key in `visit_log`.
- `tests/autopilot_state.bats`: `visit` of a qualified id sets `cursors["hub#<slug>:<tier>"]` and leaves `cursors["<tier>"]` alone; a bare id still sets only the tier key.
- `tests/autopilot_state.bats`: an old state fixture (no `hub#` keys) loads and runs `next-visit` and `visit`; `off` then `start` keeps the `hub#` cursors.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
