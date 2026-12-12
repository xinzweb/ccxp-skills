---
status: Done
scheduled: 2026-12-14
estimation: 2
source: T20261019-174788 gap analysis, 2026-12-11
description: one convention for where task/PR worktrees live and a sweep that removes finished or abandoned ones
related: [T20261019-174788, T20261020-260751]
claimed_by:
claimed_role:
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

## Design notes (as built)

- Script: `_repos/worktrees.sh` (`list`, `sweep [--apply] [--min-age H]`); dry run by default.
- Kinds: `job` (`<repo>/.claude/worktrees/*`), `legacy` (`<repo>-wt-*` siblings), `other` (never touched).
- Removal mechanism: directory moved to the Trash via `agent-pairing/scripts/trash.sh`, then `git worktree prune` drops the registration (`git worktree remove` needs the directory, already gone). Failed trash keeps the worktree. No plain `rm`.
- Keeps: dirty or untracked, commits not on `origin/<default>` (ancestor or `git cherry` patch match), locked, detached, live process cwd inside (`lsof`), younger than 24 h.
- Callers are opt-in so existing outputs stay unchanged: `/cleanup-branch worktrees [--apply]`, `sync-and-prune-branches.sh --worktrees` (dry-run report).
- Alternatives rejected: `rm -rf` on the directory (owner delete rule); treating `[gone]` upstream as merged (could hide unpushed work); sweeping `other` worktrees.
- Not done here: the persona's other-repo line (`agent-pairing/assets/ccxp-agent.md`) still says `<scratch-dir>`; the README names the convention it should use, left for a follow-up since PR #287 is editing the persona.

## Test plan

- [x] Bats on a fixture repo (`tests/repos_worktrees.bats`): merged-clean worktree is swept, dirty worktree and unmerged worktree are kept, dry-run removes nothing; also live-process, locked/detached/other, age guard, failed-trash cases.

## Done criteria

- [x] Convention written in `_repos/README.md` "Worktrees" (kinds, names, sweep rules).
- [x] `sweep` removes only merged, clean worktrees; checked by `tests/repos_worktrees.bats` (12 tests).

## Closed (2026-12-12)

- Shipped in the PR closing this task: `_repos/worktrees.sh`, `tests/repos_worktrees.bats` (12 tests pass), README convention, `/cleanup-branch worktrees`, `--worktrees` in the ccxp sync script.
- Never run against real repos; tests use temp repos and a private trash dir.
- Follow-up: point the persona's `<scratch-dir>` at `<clone>/.claude/worktrees/t<id>-<slug>` once PR #287 settles.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes in practice, tests written with the script, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, two small test failures fixed directly
- Receiving code review (`superpowers:receiving-code-review`): see PR
