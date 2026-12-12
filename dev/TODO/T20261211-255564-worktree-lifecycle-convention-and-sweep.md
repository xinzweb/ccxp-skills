---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: T20261019-174788 gap analysis, 2026-12-11
description: one convention for where task/PR worktrees live and a sweep that removes finished or abandoned ones
related: [T20261019-174788, T20261020-260751]
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-255564: Worktree lifecycle convention and stale-worktree sweep

## Problem

- **Type**: feature
- Worktrees are created in several places with no shared naming or cleanup: `isolation: "worktree"` jobs (`<repo>/.claude/worktrees/*`), the persona's other-repo rule (`<scratch-dir>`, `agent-pairing/assets/ccxp-agent.md:125`), legacy sibling `ccxp-skills-wt-*` folders, and `/tmp` clones for autopilot and cross-repo `/drive`.
- Nothing removes them after merge or abandon (`ccxp/scripts/sync-and-prune-branches.sh` prunes branches, not worktrees). `_repos/repos.sh list` shows linked worktrees but cannot tell a live one from a dead one.

## Solution

- Pick one location and name per kind (for example `<repo>/.claude/worktrees/t<id>-<slug>`), and write it once in `_repos/README.md`.
- Add a read-first sweep (`_repos/worktrees.sh list|sweep`, dry-run by default): a worktree is stale when its branch is merged or its remote branch is gone, and it has no uncommitted changes; removal goes through `git worktree remove` (never plain `rm`).
- Call the sweep from the `/ccxp` sync step and from `/cleanup-branch`.

## Test plan

- [ ] Bats on a fixture repo: merged-clean worktree is swept, dirty worktree and unmerged worktree are kept, dry-run removes nothing.

## Done criteria

- [ ] Convention written in `_repos/README.md`.
- [ ] `sweep` removes only merged, clean worktrees; checked by the bats file above.
