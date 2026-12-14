---
status: In Progress
estimation: 1
source: Split of T20261213-371253 at drive time (phase 2); owner decision d100000031
description: /task list and next read origin/<default> of the active repo; stage, top, bottom, sweep, claim, release, new and migrate act in their own worktree of the active repo; one record-first resolver for HUD, reads and writes
related: T20261213-371253
type: feature
claimed_by: cc1-9f320372:079adf5b6dc200b9
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261214-100864: /task verbs follow the active repo

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: after a soft switch `/task next` reads the pointer's working tree but `/task stage|top|bottom` and the other mutating verbs still act on the cwd repo, and the HUD, reads and writes can each pick a different repo.
- **Solution**: one record-first active-repo resolver (session record, never the profile pointer file) used by the HUD, reads and writes; reads come from `origin/<default>`; mutating verbs run in their own worktree of the active repo; the rules text changes accordingly. Phase 2 of T20261213-371253.

## Problem

- Reads follow the pointer file, writes do not: `task/verbs/stage.md:19`, `top.md:25`, `bottom.md:17` say a real run always acts on the cwd repo; `todo-next.sh:68` ignores the pointer for `--skip-gated`, `--check`, `--ids`, `--tier`, `--exclude`.
- Reads of the pointed clone read its working tree, which may hold another session's uncommitted edits.
- The profile pointer file is per profile (`_repos/README.md:39`), so another session's switch moves this session's reads.
- Owner d100000031: "yes, and "/drive" and "/task" will follow the active repo."

## Context

- Depends on part B (T20261214-213302), which adds the record-first resolution (`active_repo_path`, exact registry lookup, cwd fallback with a reason) and `active_repo` in the session record.
- The soft switch (part A) already guarantees the same `CLAUDE_CONFIG_DIR` and GitHub account, so no per-verb profile check (d98 ownership of repos is handled by that refusal).
- `todo-hub.sh` already reads another repo at `origin/<default>` with `git show` / `git archive`; the HUD already runs a rate-limited detached `git fetch origin <default>`.
- Open-question defaults (recorded in the parent task): no session record resolves (no registry, no jq) falls back to the cwd repo only, so `/task`, the HUD and `/autopilot on` agree.

## Solution

- **One resolver** (`active-resolve` in `_repos/active.sh`, created by part B and used here unchanged; this part only points the HUD and `/task` at it): record `active_repo_path`, else exact registry name of `active_repo`, else cwd repo. The profile pointer file stops driving `/task`, the HUD and `/drive`; `active-get` stays only for the `/repo active` display and the legacy reader of old sessions. `hud-data.sh` (`:99-104`) moves to it.
- **Reads**: `todo-list.sh`, `todo-next.sh` (including `--skip-gated|--check|--ids|--tier|--exclude`) and `task-query.sh` read tasks and `queue.md` from `origin/<default>` of the active repo via `git show`/`git archive`; a rate-limited detached fetch is allowed, nothing else touches that clone.
- **Writes**: `stage|top|bottom|sweep|claim|release|new|migrate` run in their own worktree (`_worktree/self-isolate.sh acquire`) of the active repo when it differs from the cwd repo; claims key on the worktree path so `claim status` looks in the active repo's worktrees. Before the first write, read that repo's own `CLAUDE.md` and `dev/guidelines.md`.
- **Rule text**: "Mutating work stays in the launch repo" (`dev/guidelines.md:99`, `repo-conventions/templates/guidelines.md`) becomes "in the cwd repo or the active repo, always in a worktree or ephemeral clone, never in another live session's working tree"; `repo/SKILL.md:28,55,57,59`, `_repos/README.md`, `task/SKILL.md`, `task/verbs/*.md` "Active repo" paragraphs and `agent-pairing/assets/ccxp-agent.md:112` change with it.
- **Alternatives rejected**:
  - Keep following the profile pointer file: another session's switch would redirect this session's writes.
  - Read the active clone's working tree: sees another session's uncommitted edits.
  - A per-verb profile and account check: redundant after the soft switch gate and slows every verb.

## Root cause

- Reads and writes were split on purpose when the pointer was profile-wide ("a pointer set by another session must never redirect `/drive` or `/task new`", `stage.md:19`); d100000031 makes the repo per session, which removes the reason for the split.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_repos/active.sh` | whole | resolver home |
| `todo/scripts/todo-next.sh`, `todo-list.sh`, `task-query.sh` | `todo-next.sh:68` | reads at `origin/<default>` |
| `_queue/queue-op.sh` | stage, top, bottom | writes in own worktree |
| `task/verbs/stage.md`, `top.md`, `bottom.md` | `:19`, `:25`, `:17` | rule text |
| `hud/scripts/hud-data.sh` | `92-105` | move to the record-first resolver |
| `dev/guidelines.md`, `repo-conventions/templates/guidelines.md`, `repo/SKILL.md`, `agent-pairing/assets/ccxp-agent.md` | `guidelines.md:99`, `ccxp-agent.md:112` | docs |
| `tests/repo_active.bats`, `tests/repos.bats`, `tests/todo_hub.bats`, `tests/test_helper.bash` | n/a | tests |

## Test plan

- [ ] `todo-list.sh` and `todo-next.sh` on a dirty working tree return the `origin/<default>` content.
- [ ] `queue-op.sh` real runs for `stage|top|bottom` use their own worktree of the active repo; the active clone's working tree is untouched.
- [ ] A pointer file written by another session is ignored when the record resolves; no record resolving falls back to the cwd repo.
- [ ] HUD, `/task list` and `/task stage` resolve the same repo (one shared test over the resolver).

## Done criteria

- [ ] `/task list|next` read `origin/<default>`; a dirty tree is invisible: `tests/repo_active.bats` "list and next read origin/<default>".
- [ ] Mutating verbs act in their own worktree of the active repo: `tests/repo_active.bats` "queue-op ... its own worktree".
- [ ] Read and write verbs and the HUD resolve the same repo; a foreign pointer changes nothing: `tests/repo_active.bats` ("another session's pointer file", the HUD cases).
- [ ] Rule text and docs updated, `repo/SKILL.md` no longer lists `/task` as cwd-only: doc guard in `tests/repos.bats` "docs (T20261214-100864)".

## Closed (YYYY-MM-DD)

Pending.

## Skills invoked

Pending.
