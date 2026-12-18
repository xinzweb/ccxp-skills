---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-198333]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: Autopilot members: discovery, member-sync, namespaced clones, failure isolation
---

# T20261218-419896: Autopilot members: discovery, `member-sync`, namespaced clones, failure isolation

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- New `autopilot-state.sh members` lists the `## Members` of H's HUB.md (from H's dispatch clone `origin/<default>`), H excluded; new `clone-path --member <slug> [--slot N]` gives `/tmp/autopilot-hub-<hub-key>-<member-key>-<hash8>[-sN]`, never the member's own `ap-clone-path` (`:1381-1392`).
- New `member-sync <slug>`: clone from H's origin URL with the path swapped when missing, `git pull --ff-only` under a timeout, record `members.<slug>.{status ok|failed|owned, at, reason}`; exit 0 on a member failure; `owned` when the member's own state file says `on` (read only).
- Fresh clones only, never an owner clone; no registry read.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats` (new `@test`s, local bare repos as origins): `members` lists members and leaves H out; `clone-path --member` differs from `clone-path` of the same repo.
- `tests/autopilot_state.bats`: `member-sync` clones once, a second call only pulls (idempotent); an unreachable origin records `failed` and exits 0.
- `tests/autopilot_state.bats`: a member whose own state is `on` is recorded `owned` and is not cloned.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
