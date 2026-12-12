---
status: Open
estimation: 3
source: owner decisions d234-d237, 2026-12-10 (hub queue research, job 1913); phase 2 of 3
description: HUD hub cell plus /top --hub and /pin helpers that open a PR in the hub repo
depends_on: [T20261210-756563, T20261212-183657, T20261212-219007]
---

# T20261210-433758: HUD hub cell and pin helpers (`/top --hub`, `/pin`)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Phase 2 of 3. Phase 1 ([T20261210-756563](T20261210-756563-hub-file-and-todo-hub-command.md)) ships `dev/HUB.md` and the read-only `/todo hub`; this phase makes the hub visible in the HUD and editable by PR.
- Owner (d234): "synxdb-team, will be the one repo rules all repos" and "one view of everything, and ranking them."
- Owner (d235): unpinned tasks rank "by task id, e.g. the time of creation and the random ID, i.e. if the tasks opened within the same date, then they can be executed in random order." Pins override that order.
- Owner (d237): "autopilot can follow those pins"; pins can be changed by "anybody through a PR" in the hub repo.
- Scope:
  - A HUD hub cell: total open tasks across members, pin count, and the top pin; shown when the working repo is the hub or names one.
  - `/top --hub T<id>` (or `/top --hub <repo>:T<id>`) and `/pin <repo>:T<id> [--before <repo>:T<id>] [--note ...]`, plus an unpin verb: edit `dev/HUB.md` in a fresh clone of the hub on a branch and open a PR via `_gh/land.sh`; never write to the cwd repo or a member.
  - A lint for `dev/HUB.md`: every pin names a member and an existing open task (warn-only in CI of the hub).
- Not in scope: autopilot behaviour (phase 3, [T20261210-270381](T20261210-270381-autopilot-follows-hub-pins.md)).
- Split on 2026-12-12 into [T20261212-183657](T20261212-183657-hub-pin-helpers.md) (pin helpers, `/pin`, `/top --hub`, lint) and [T20261212-219007](T20261212-219007-hud-hub-cell.md) (HUD cell); this task closes when both are done, with the release.
- Done looks like: BATS for the pin edit and the HUD cell, docs in `todo/SKILL.md`, `top/SKILL.md`, `hud/README.md`, a release.
