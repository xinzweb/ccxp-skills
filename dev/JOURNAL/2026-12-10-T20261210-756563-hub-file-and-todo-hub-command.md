---
status: Done
estimation: 3
source: owner decisions d234-d237, 2026-12-10 (hub queue research, job 1913)
description: dev/HUB.md format plus a read-only /todo hub aggregate view across member repos
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261210-756563: dev/HUB.md format and a read-only `/todo hub` aggregate view

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: one company, seven queue repos, no single view or ranking of the open work; `queue.md` lines cannot point at other repos because `todo-sweep.sh` removes any line with no local task file.
- **Solution**: a hub repo carries `dev/HUB.md` (members plus pins); `todo-hub.sh` (`/todo hub`) reads it and prints every member's open tasks, pins first, then ascending task id; read-only, never a member working tree.
- Phase 1 of 3: the HUD cell and pin helpers are the phase 2 task, member autopilots following pins is the phase 3 task.

## Problem

- Owner (d234): "synxdb-team, will be the one repo rules all repos" and "one view of everything, and ranking them."
- Owner (d235): ranking is "by task id, e.g. the time of creation and the random ID, i.e. if the tasks opened within the same date, then they can be executed in random order." Unpinned tasks rank by ascending task id (date first); within one date any order is fine.
- Owner (d236): members are "only repos finished migration (i.e. with queue.md)"; "synx-skills is" a member, "ccxp-skills is not". The file must not be named UMBRELLA; the dispatcher picked `dev/HUB.md`.
- Owner (d237): "autopilot can follow those pins"; pins can be changed by "anybody through a PR" in the hub repo.
- Why not queue lines: the parse regex in `todo/scripts/_lib.sh:13` accepts a reference line, but `todo-next.sh` skips lines whose task file is not local, and `todo-sweep.sh:169` (`REMOVE`) deletes them (research r1913, design option d).

## Context

- Registry: `_repos/repos.sh` writes `ccxp-repos.json` (`path`, `name`, `slug` = owner/repo from origin, `aliases`); `repo-match-name` in `_repos/resolve.sh` matches those keys. Linked worktrees collapse under the main repo.
- Read-only reads of another clone: `git -C <path>` only, no fetch, no checkout (`_repos/README.md` Guarantees). `origin/<default>` is whatever the clone last fetched.
- Readers that follow the pointer: `todo-list.sh`, `todo-next.sh` via `todo-default-queue-dir` (`todo/scripts/_lib.sh`). The new command reuses the same hub lookup.
- Parsing helpers to reuse: `todo-fm-get`, `todo-gated`, `todo-deps` in `todo/scripts/_lib.sh`.

## Solution

- **`dev/HUB.md`** in the hub repo, outside `dev/TODO` so `todo-sweep.sh` (which only globs `dev/TODO` and `dev/PARKING`) never sees it:
  - `## Members`: one bullet per repo, `- owner/repo`, optional local path hint `- owner/repo (path: ~/workspace/x/repo)`.
  - `## Pins`: one bullet per pin in rank order, `- repo:T<id>`, optional note after ` — `; `repo` is the bare name or `owner/repo` of a member.
  - Any other heading or prose is ignored, so the file can carry a short explanation.
- **`todo/scripts/todo-hub.sh`**, surfaced as `/todo hub [--hub <path>] [--json] [--limit N]` (sibling of `list`/`next`/`sweep`, same read-only family, reuses `_lib.sh`):
  - Hub repo: `--hub <path>`, else `TODO_QUEUE_DIR`, else the `/repo switch` pointer, else the git toplevel of the cwd; it reads `<hub>/dev/HUB.md` from that working tree (the hub is the file's own home; a PR branch previews its edit).
  - Per member: registry lookup by slug or name (path hint breaks ties), then `git archive origin/<default> dev/TODO` into a temp dir and one awk pass over it; the member's working tree is never read.
  - Ranking: pins in pin order, then every other open task by ascending id (ties by repo name). Done and Parked statuses are skipped like `todo-next.sh`.
  - State per task: `pin`, `gated` (`Blocked by`, or a `depends_on` still open in that repo), `claimed:<by>` (raw `claimed_by`, no network), else `ready`.
  - Warnings (stderr, and a `warnings` array in JSON): member with no registry entry, registered path missing, no `origin/<default>` ref, pin naming a non-member or a task that is not open, duplicate pin. A bad member or pin is skipped, never fatal.
- **Docs**: `todo/SKILL.md` (Workflow: hub, argument list), `repo-conventions/SKILL.md` (dev/ layout: `HUB.md`, format, never swept), `_repos/README.md` pointer.
- **Release**: cut the next ccxp-skills release after merge (series per d229); MINOR, a new backward-compatible capability.
- **Alternatives rejected**:
  - Reference lines in a hub `queue.md`: swept away, breaks every queue consumer (research r1913 option a).
  - Pointer tasks per member task: two files per task, drift (option b).
  - Moving all task files into one repo: reverses the co-locate-with-code rule (option c).
  - A new top-level skill: the aggregate is one more backlog reader, so it belongs under `/todo`.
  - `git show` per task: about 400 forks for the full set; one `git archive` per member is enough.

## Test plan

- [x] Unit: `tests/todo_hub.bats` builds member repos with real git and a bare `origin`, a temp profile dir and registry; no network.
  - Parse: members, path hint, pins, notes, ignored prose.
  - Rank: pins first in order, then ascending id across repos; repo name on every line.
  - State: gated by status and by open `depends_on`, claimed, ready; Done and Parked skipped.
  - Isolation: a dirty or different-branch working tree does not change the output (reads `origin/<default>`).
  - Warnings: unregistered member, missing clone, no origin ref, stale pin, non-member pin, duplicate pin.
  - JSON: valid, fields, warnings array.
  - Hub lookup: `--hub`, `TODO_QUEUE_DIR`, active pointer, missing `HUB.md` exits 2.
- [x] `todo_sweep.bats` case: a sweep run with `dev/HUB.md` present leaves it byte-identical.
- [x] CI: `bats tests/`, `skill_score.py --check`, markdown lint, `claude plugin validate .` with zero warnings.
- [x] Post-merge: run `/todo hub --hub <hub clone>` against the real registry once the hub PR lands.

## Done criteria

- [x] `dev/HUB.md` format documented in `repo-conventions/SKILL.md` and `todo/SKILL.md` (pointing at `todo/hub.md`); parsing proven by `tests/todo_hub.bats` "parses members, path hint, pins and notes".
- [x] `todo-sweep.sh` never touches `dev/HUB.md`: `tests/todo_sweep.bats` "sweep leaves dev/HUB.md alone".
- [x] Output order (pins, then ascending id) and repo name per line: `tests/todo_hub.bats` "ranks pins first then ascending id" and "prints the repo name on every line".
- [x] Gated and claimed tasks shown with state: `tests/todo_hub.bats` "shows gated and claimed state".
- [x] Reads `origin/<default>`, never the working tree: `tests/todo_hub.bats` "reads origin not the working tree".
- [x] Missing clone or unregistered member warns and is skipped: `tests/todo_hub.bats` "warns and skips a member without a local clone".
- [x] `--json` output: `tests/todo_hub.bats` "json output".
- [x] Release of ccxp-skills cut from the repo's process (plugin.json bump PR, `claude plugin tag --push`), evidenced by the release URL in `## Closed`.

## Closed (2026-12-10)

- Shipped in [PR #19](https://github.com/xinzweb/ccxp-skills/pull/19) (`/todo hub`, `dev/HUB.md` format, tests, docs); tasks filed in [PR #13](https://github.com/xinzweb/ccxp-skills/pull/13); release bump [PR #23](https://github.com/xinzweb/ccxp-skills/pull/23).
- Release: [ccxp-skills 6.19.0](https://github.com/xinzweb/ccxp-skills/releases/tag/ccxp-skills--v6.19.0) (MINOR; series per d229).
- Hub file landed in the hub repo: [Synx-Data-Labs/synxdb-team PR #805](https://github.com/Synx-Data-Labs/synxdb-team/pull/805) (six members, empty pins).
- Design deviation: the long reference moved to `todo/hub.md` (the `todo` skill score baseline would otherwise have regressed); `todo/SKILL.md` keeps a 3-line section.
- Verified: `bats tests/todo_hub.bats` (17 cases) and the sweep case green in CI; smoke run against the real registry read 6 of 6 members (277 open tasks).
- Quality regression (shellcheck_info): two SC1091 info notes on the `source` lines, the same notes every sourcing script here carries without `shellcheck -x`; no warnings or errors.
- Follow-ups filed (open): [T20261210-433758](../TODO/T20261210-433758-hub-hud-cell-and-pin-helpers.md) (HUD hub cell, `/top --hub`, `/pin`), [T20261210-270381](../TODO/T20261210-270381-autopilot-follows-hub-pins.md) (autopilot follows pins).

## Skills invoked

- TDD (`superpowers:test-driven-development`): no formal invocation; tests written alongside the script and run red/green as the script came together (code-class)
- Verification (`superpowers:verification-before-completion`): gates run by hand before each PR (bats, skill score, plugin validate, lint-docs) and via `/address-pr` pre-merge checks
- Systematic debugging (`superpowers:systematic-debugging`): no, nothing got stuck
- Receiving code review (`superpowers:receiving-code-review`): reviewed by an independent agent; four nits, all fixed
