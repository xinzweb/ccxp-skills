---
status: Done
estimation: 1
source: this conversation, 2026-10-19
description: design how the ccxp skillset works across repos, each task/PR in its own worktree, repos staying on main
related: [migrate-task]
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261019-174788: Make the ccxp skillset multi-repo aware: a dispatcher/agent that works each task/PR in its own git worktree while all repos stay on main

## Problem

- **Type**: research
- **Goal**: manage the repos like teams that collaborate, not isolated silos.
  - Keep every repo checkout on its default branch (e.g. `main`), never switched.
  - A dispatcher, or a new `ccxp-agent`, creates a worktree and works one task/PR there.
  - Open question the user asked: can this be achieved at all? Answer it, then design it.
- **Current state**:
  - Tasks are organized per repo (`dev/TODO` queue each), in one shared parent workspace directory: ccxp-skills, synx-skills, synxdb-team, synxdb-build-pipeline, synxdb-cloud-omnistrate, synxdb-devenv-launcher, synxdata.com.
  - `/migrate-task` moves tasks between repos (triage between teams).
  - `/drive` and `/address-pr` create their own branch/clone and work in it, so the checkout is switched.
  - Sibling worktrees already exist (`ccxp-skills-wt-*`, `.claude/worktrees/*`) with no shared convention.
- **Open questions to design**:
  - Worktree location, naming, and cleanup (who removes it, when, after merge or abandon).
  - How `/drive` and `/address-pr` resolve the target repo from a task ID or PR.
  - Cross-repo task lookup and an aggregated queue view across all repos.
  - Claim semantics across worktrees (claim currently per clone).
  - Dispatcher vs a new `ccxp-agent` role: who owns worktree lifecycle.
  - Interaction with existing sibling worktrees (`ccxp-skills-wt-*`).
- **Done looks like**: a short design doc answering feasibility and the questions above, with follow-up implementation tasks filed. Nothing implemented here.

## Answer and design (2026-12-11)

**Can it be achieved at all?** Yes, and most of it already ships. Git worktrees share one object store, so every repo checkout can stay on its default branch while each task or PR runs in a linked worktree (or an ephemeral clone). Nothing in the suite needs a checkout to be switched.

**Inventory on main versus the goal (verified by reading main at 2026-12-11):**

- Dispatcher role: the `ccxp-agent` persona (`agent-pairing/assets/ccxp-agent.md`) dispatches one background job per task. Repo-changing jobs in its own repo MUST use `isolation: "worktree"` (line 173); a job for another repo first runs `git fetch`, then `git worktree add -b <branch> <scratch-dir> origin/<default>` and never writes in the shared clone (line 125); multi-repo requests get one job per repo (line 127). Unattended runs use `/autopilot`'s dedicated dispatch clone.
- Cross-repo task lookup: `_repos/repos.sh` (scan, list, resolve, switch, active) plus `/repo`; `todo/scripts/todo-hub.sh` gives one aggregated ranking across the repos pinned in `dev/HUB.md` (`todo/hub.md`); `--repo` on `todo-list.sh`, `todo-next.sh`, `queue-op.sh`.
- Target resolution in `/drive`: `drive/scripts/preflight.sh` returns `cross-repo` when the task lives in another repo, and Phase 1.5 then clones that repo fresh under `/tmp`; `/migrate-task` moves a task between repos.
- Claim semantics: the claim key is machine plus the clone's toplevel path hash (`_session/claimant-id.sh`), so each worktree is a separate seat with its own claim; stale ones are the subject of T20261019-187676.
- Worktree-aware listing: `_repos/repos.sh list` collapses linked worktrees under their main repo.

**Answers to the open questions:**

| Question | State on main | Remaining |
|---|---|---|
| Location, naming, cleanup | Several unrelated conventions, no sweep | T20261211-255564 |
| `/drive` and `/address-pr` resolve target repo | `/drive` yes (preflight plus Phase 1.5); `/address-pr` works from the PR's own repo | none |
| Cross-repo lookup, aggregated queue | Done (`_repos/`, `todo-hub.sh`, `dev/HUB.md`) | none |
| Claim across worktrees | Per-seat claim, works; orphan reclaim open | T20261019-187676 (already filed) |
| Dispatcher versus agent owns lifecycle | Persona dispatches and isolates; each skill owns its own clone | in-skill self-isolation: T20261020-260751 (already filed) |
| Legacy `ccxp-skills-wt-*` siblings | Unmanaged | folded into T20261211-255564 |

**Gap summary:** the only real gap with no task was worktree lifecycle (one location convention and a stale-worktree sweep); filed as T20261211-255564. The other gaps already have tasks (T20261020-260751, T20261019-187676). No open owner decision was found; nothing was implemented here, as the task asked.

## Closed (2026-12-11)

- Research deliverable is the section above; no code PR. Closed via the PR that carries this file.
- Met: feasibility answered, open questions mapped to shipped features or tasks.
- Follow-up tasks filed: T20261211-255564 (worktree lifecycle convention and sweep).

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, docs-class
- Verification (`superpowers:verification-before-completion`): partial, doc-only
- Systematic debugging (`superpowers:systematic-debugging`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
