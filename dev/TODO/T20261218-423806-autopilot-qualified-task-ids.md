---
status: Open
estimation: 1
depends_on: [T20261218-272044]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: Autopilot state commands accept qualified ids owner/repo:T<id>
---

# T20261218-423806: Autopilot state commands accept qualified ids `owner/repo:T<id>`

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- A member task is named `<owner/repo lower-case>:T<id>`; H's own tasks stay bare, so old state files read unchanged.
- `visit`, `probe-decision`, `busy on`, `_ap_cursor_set`, `plan --fallback` and `classify` accept the qualified form (`autopilot/scripts/autopilot-state.sh:567-580, 885, 1086-1095, 1134-1141`); `busy on` must not drop it silently.
- Add a split helper (`_ap_qid_repo`, `_ap_qid_id`); cursors for a member use the key `<slug>#<tier>`; `_ap_fresh` (`:407-433`) carries a `members` object over `off`/`start`.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `busy on owner/repo:T...` stores the qualified id in the slot; a bare id behaves as before.
- `tests/autopilot_state.bats`: `visit` and `probe-decision` round-trip a qualified key in `visit_log`.
- `tests/autopilot_state.bats`: an old state fixture (no `members`) loads, runs `next-visit` and `visit`, and `off` then `start` keeps `members`.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
