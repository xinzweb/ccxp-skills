---
status: Done
estimation: 1
source: Split of T20261213-371253 at drive time (phase 2); owner decision d100000031
description: /task list and next read origin/<default> of the active repo; stage, top, bottom, sweep, claim, release, new and migrate act in their own worktree of the active repo; one record-first resolver for HUD, reads and writes
related: T20261213-371253
type: feature
claimed_by:
claimed_role:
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

- [x] `todo-list.sh` and `todo-next.sh` on a dirty working tree return the `origin/<default>` content.
- [x] `queue-op.sh` real runs for `stage|top|bottom` use their own worktree of the active repo; the active clone's working tree is untouched.
- [x] A pointer file written by another session is ignored when the record resolves; no record resolving falls back to the cwd repo.
- [x] HUD, `/task list` and `/task stage` resolve the same repo (one shared test over the resolver).

## Done criteria

- [x] `/task list|next` read `origin/<default>`; a dirty tree is invisible: `tests/repo_active.bats` "list and next read origin/<default>".
- [x] Mutating verbs act in their own worktree of the active repo: `tests/repo_active.bats` "queue-op ... its own worktree".
- [x] Read and write verbs and the HUD resolve the same repo; a foreign pointer changes nothing: `tests/repo_active.bats` ("another session's pointer file", the HUD cases).
- [x] Rule text and docs updated, `repo/SKILL.md` no longer lists `/task` as cwd-only: doc guard in `tests/repos.bats` "docs (T20261214-100864)".

## Closed (2026-12-14)

- Shipped in one PR: `_repos/active.sh` is the one resolver (`active-queue-dir` over `active-resolve`; new `active-default-ref`, `active-snapshot`, `active-snapshot-label`, `active-work-root`, plus `work-root` and `snapshot` subcommands); `todo-list.sh`, `todo-next.sh` (every flag, including `--skip-gated|--check|--ids|--tier|--exclude`) and `task-query.sh` read an `origin/<default>` `git archive` snapshot of the session's repo when it is not the cwd repo; `queue-op.sh` previews read the snapshot and real runs work in their own worktree of that repo (branch `t<id>-queue-<verb>`); `hud-data.sh` resolves through `active-resolve` (run from the HUD input's repo); `todo-hub.sh` keeps the clone path (`todo-default-repo-dir`). Claim PR #418, split PR #404.
- Rule text: `dev/guidelines.md` and the guidelines template ("Mutating work stays in a worktree or ephemeral clone"), `repo/SKILL.md`, `_repos/README.md`, `task/verbs/{list,next,stage,top,bottom}.md` and an Active-repo note in `sweep`, `claim`, `release`, `new`, `migrate`, the ccxp-agent dispatcher lines.
- Met: all four done criteria. Tests: `tests/repo_active.bats` (dirty tree invisible, picking flags follow the session's repo, another session's pointer file changes nothing, queue-op worktree, no-record fallback), `tests/repos.bats` doc guard, `tests/todo_hub.bats` (record-driven hub lookup), the helper now switches the session record off by default (`CCXP_ACTIVE_SESSION_OFF=1`) so suites never see the real session.
- Defaults used (parent task): no session record resolves, so the cwd repo only; the cwd repo is read from the working tree as before (only another repo is read at `origin/<default>`).
- Deviations and limits:
  - Only the queue-changing verbs have code (`stage|top|bottom` through `queue-op.sh`); `sweep|claim|release|new|migrate` are agent-run flows, so they get the same worktree rule through `active.sh work-root` in their docs, not a code change.
  - The optional rate-limited detached fetch for the snapshot is not added: the snapshot reads the clone's local `origin/<default>` ref (the HUD keeps its own fetch), and a clone with no such ref is read from its working tree with a stderr note.
  - Snapshots are cached per repo and commit under `${CCXP_SNAPSHOT_DIR:-$TMPDIR/ccxp-active-snap-<uid>}` (mode 700, owner-checked; entries older than a week are removed).
  - A queue edit in the worktree is committed and landed by the caller (`/land`), as for any other branch; `queue-op.sh` only prepares it.
- Quality regression (max_fn_lines): `active.sh` gained `active-snapshot` and `active-work-root` (one longer function each, with their error branches); no existing function grew.
- Review round 1 (PR #419): the autopilot's own picks (`ap-top`, `ap-pickable`) pin `todo-next.sh` to their dispatch clone with `TODO_QUEUE_DIR`, so the new session-repo reads cannot reach a stale snapshot of the main clone; a linked worktree of the session's own repo counts as "here"; each queue-op real run gets its own worktree (`t<id>-queue-<verb>-<timestamp>`, so never a stale resumed branch); the HUD reads the session record with one file read (`sl-active-record`, by the hook's session id) and only runs the full resolver when the record names a repo without a path; the snapshot cache is owner-checked, archived at the commit its key names and pruned after a week; `active-work-root` has no opt-out for another repo.
- Review round 2 (PR #419): the snapshot prune removes only directories carrying its own note file; `/drive`'s auto-pick call in `drive/SKILL.md` is pinned to its clone (`TODO_QUEUE_DIR=.`) until part E makes `/drive` follow the active repo (T20261214-565295); `active-work-root` resolves `self-isolate.sh` by an absolute path; the queue-op worktree slug carries the pid. Accepted lows: a hook payload without `session_id` shows no switched repo in the HUD (no record, no switch); a snapshot may be pruned while another process still reads it a week after it was made.
- Follow-ups: none filed. Part E (T20261214-565295, /drive) follows.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class (cases written against the design before the helpers)
- Verification (`ccxp-skills:verification-before-completion`): yes, per-criterion evidence run in Phase 3.6
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
