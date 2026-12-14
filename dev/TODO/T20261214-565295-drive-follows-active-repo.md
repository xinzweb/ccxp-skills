---
status: In Progress
estimation: 1
source: Split of T20261213-371253 at drive time (phase 3); owner decision d100000031
description: /drive picks and works tasks in the active repo from a fresh clone or worktree of it; taskid helpers take the repo
related: T20261213-371253
type: feature
claimed_by: cc1-9f320372:079adf5b6dc200b9
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261214-565295: /drive follows the active repo

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: `/drive` and `/drive T<id>` resolve the task in the cwd repo even when the session's active repo is another one.
- **Solution**: `/drive` resolves the active repo (`active-resolve` from part B, wired into `/task` by part D); when it differs from the cwd repo it takes the Phase 1.5 route (fresh ephemeral clone by default, or a self-isolation worktree), so claim, design, PR and `/address-pr` all happen from there and never in the live working tree of the active clone; `_taskid/in-this-repo.sh` and `_taskid/url.sh` take the repo. Phase 3 of T20261213-371253.

## Problem

- `drive/preflight.sh` and the claim checks are cwd-based: a task id that lives in the active repo reports `cross-repo` or "no task file here" (`drive/SKILL.md:105`, verdict table at `:89-98`).
- `_taskid/in-this-repo.sh` and `_taskid/url.sh` resolve against the cwd repo only.
- Owner d100000031: "yes, and "/drive" and "/task" will follow the active repo."

## Context

- Depends on part D (T20261214-100864): the record-first resolver, `origin/<default>` reads and own-worktree writes for `/task`.
- Autopilot already dispatches `/drive` in its own clone with `--no-isolate`; the dispatch clone is keyed by slug after part C, so nothing else changes for it.
- Cross-repo mechanics already exist and are reused unchanged: Phase 1.5 fresh clone, `cross-repo-guard.sh`, hub journal-move PR; the repo rule's one home is the guidelines Multi-repo section.
- Decide at drive time (default): fresh clone, the safe choice; a self-isolation worktree is the alternative.

## Solution

- **Resolution**: bare `/drive` picks via `/task next` in the active repo; `/drive T<id>` looks the id up there. `preflight.sh` gets the active repo as a `detail` when the id lives there, verdict `go` with `repo=<path>`.
- **Working location**: when active != cwd, treat like Phase 1.5 (`/tmp/T<id>-<slug>-target`-style fresh clone of the active repo, or the self-isolation worktree), claim, design, implementation, PR and `/address-pr` from there; read the active repo's own `CLAUDE.md` and `dev/guidelines.md` first.
- **taskid helpers**: `_taskid/in-this-repo.sh` and `_taskid/url.sh` accept `--repo <path>` and default to the active repo.
- **Docs**: `drive/SKILL.md` (Phase 1 and 1.5), `dev/guidelines.md` Multi-repo, `repo/SKILL.md`, `README.md`.
- **Alternatives rejected**:
  - Always `cd` into the active clone: may be another live session's working tree, which the Multi-repo rule forbids.
  - Follow the pointer per autopilot cycle: dropped by the owner (autopilot binds at `on`).
  - A new file-level lock for the active clone: the claim PR is already the cross-session lock.

## Root cause

- `/drive` was written when the only other repo was a declared `Target repo` (Phase 1.5) and the session repo was always the cwd; the active repo is a third notion added by `/repo switch` that `/drive` never learned about (oversight, documented as deliberate in `repo/SKILL.md:28`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `drive/SKILL.md` | `87-110`, `168-215` | pick, preflight verdicts, Phase 1.5 |
| `drive/scripts/preflight.sh` | whole | verdict gate |
| `_taskid/in-this-repo.sh`, `_taskid/url.sh` | whole | repo-aware lookups |
| `dev/guidelines.md` | `96-104` | Multi-repo rule text |
| `tests/drive_active.bats`, `tests/taskid_in_this_repo.bats`, `tests/taskid_url.bats`, `tests/repos.bats` | n/a | tests |

## Test plan

- [x] Preflight with an active repo other than the cwd finds the task there and says where the work happens (`tests/drive_active.bats`: go with `repo=`, bare `-`, closed, `--no-active`, no record).
- [x] `in-this-repo.sh`/`url.sh --repo` and `--repo active` (`tests/taskid_in_this_repo.bats`, `tests/taskid_url.bats`).
- [x] A doc guard: `drive/SKILL.md` names the active-repo route and the fresh-clone default; `repo/SKILL.md` no longer lists `/drive` as cwd-only (`tests/repos.bats`, `tests/drive_active.bats`).
- [x] Nothing writes in the active clone's live working tree (dirty-clone fixture in `tests/drive_active.bats`).

## Done criteria

- [ ] `/drive` with an active repo other than the cwd works that repo's task from its own clone or worktree: preflight and doc tests above.
- [ ] Never writes in the live working tree of the active clone: dirty-fixture test.
- [ ] `_taskid` helpers take the repo: `tests/in_this_repo.bats`, `tests/taskid_in_this_repo.bats`.
- [ ] Docs updated; `repo/SKILL.md` has no cwd-only list: doc guard in `tests/repos.bats`.

## Closed (YYYY-MM-DD)

Pending.

## Skills invoked

Pending.
