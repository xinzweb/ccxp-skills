---
status: Parked
estimation: 1
depends_on: [T20261218-272044, T20261218-198333]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: Autopilot members: discovery, member-sync, namespaced full clones, not-ready member
---

# T20261218-419896: Autopilot members: discovery, `member-sync`, namespaced full clones, not-ready member

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- New `autopilot-state.sh members` lists the `## Members` of H's HUB.md (from H's dispatch clone `origin/<default>`) in order, H marked, not dropped (H's own queue is walked at its position, or last when it is not listed); new `clone-path --member <slug> [--slot N]` gives `/tmp/autopilot-hub-<hub-key>-<member-key>-<hash8>[-sN]`, never the member's own `ap-clone-path` (`autopilot/scripts/autopilot-state.sh:1446-1457`).
- New `member-sync <slug>`: full clone from H's origin URL with the path swapped when missing, `git pull --ff-only` under a timeout. A failed clone or pull, an unreadable `queue.md`, or a member whose own state file says `on` (read only) makes the member not-ready: it is recorded in `lap.skipped_members` (slug, reason) and `member-sync` exits 0.
- `lap.skipped_members` lives in the lap object, so `lap-end` (`:1129`) clears it and the member is retried next lap; `visit` (`:1105`) and `ap-record` (`:833`) rebuild `lap` field by field and must carry it.
- Kept: one clone per (member, slot), kept across wakes, removed at `off` (T20261218-386037); fresh `/tmp` clones only, never an owner clone; no registry read.
- No per-member config and no persisted per-member status: `member_retry_minutes` and `members.<slug>` are dropped.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats` (new `@test`s, local bare repos as origins): `members` lists members in order; `clone-path --member` differs from `clone-path` of the same repo.
- `tests/autopilot_state.bats`: `member-sync` clones once, a second call only pulls (idempotent); an unreachable origin adds the member to `lap.skipped_members` and exits 0.
- `tests/autopilot_state.bats`: a member whose own state is `on` is skipped and not cloned; `lap-end` clears `lap.skipped_members`; `visit` keeps it.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
