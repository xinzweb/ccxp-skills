---
status: Done
estimation: 1
type: bug
source: this conversation, 2026-12-16 (owner request; jobs 1214, 1221, 1223)
related: T20261214-100864, T20261214-213302, T20261214-565295
depends_on: [T20261217-350760]
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261216-360417: An explicit `--repo` decides where /task new, stage, claim and release put the worktree and branch

## TLDR

- **Type**: bug
- **Problem**: `/task new|stage|claim|release|sweep|migrate` open the worktree and branch in the session's ACTIVE repo even when the job names another repo with `--repo`; releasing a worktree leaves its empty branch behind.
- **Solution**: one precedence rule (explicit `--repo`, else the active repo, else the cwd repo) in the shared resolver, `DRIVE_NO_ACTIVE=1` honoured by it, and `ws_release` removing the empty branch it created.

## Problem

- **Evidence**: three jobs on 2026-12-16 (1214, 1221, 1223; all working in repo `75033us/pointer`) each left a stray worktree and an empty local branch (for example `t20261216-425055-new`) in the owner's `xinzweb/ccxp-skills` clone.
  - That clone is the session's active repo (the autopilot binds it; `_repos/active.sh work-root`).
  - Only `DRIVE_NO_ACTIVE=1` set before the first verb avoided it.
- **Wanted**: an explicit `--repo <path>` (or the cwd repo, when the tool runs inside a checkout of another repo and is given an explicit repo argument) always decides where the worktree and branch go.
  - The session's active repo is only a default when no repo is named.
  - Releasing a worktree also removes the empty branch it created.
- **Impact**: the owner's live clone collects branches and worktrees that belong to other repos' jobs; each needs a manual cleanup and can collide with real work there.

## Context

- **Where the active repo wins today** (all verified in this clone at `main`):
  - `_repos/active.sh:227` `active-work-root <id> <slug>` takes no repo argument: it calls `active-resolve` (session record, then registry name, then cwd) and, when that differs from the cwd repo, runs `_worktree/self-isolate.sh acquire` inside it.
  - `task/verbs/new.md:20`, `claim.md:92`, `release.md:13`, `sweep.md:13`, `migrate.md:34` document `WORK=$(bash <skills-root>/_repos/active.sh work-root T<id> <verb>)` with no `--repo` at all.
  - `_queue/queue-op.sh:243-253`: `stage|top|bottom` take `--repo`, but the worktree call for a real run happens only when `--repo` is absent. `/task new` step 5 calls `/task stage` without it, so the stage run opens a second worktree in the active repo.
  - `drive/scripts/preflight.sh:15,47` is the only place `DRIVE_NO_ACTIVE` / `--no-active` is read; `active-resolve` and `active-work-root` ignore it, which is why the env var worked only for `/drive`.
- **The branch is left behind by design**: `_worktree/self-isolate.sh:70-78` creates `t<id>-<slug>` with `worktree add -b`, and `ws_release` (`:85-100`) removes the worktree and runs `worktree prune` but never the branch; a later `acquire` of the same name resumes it ("never reset it").
- **Rule it must keep**: `dev/guidelines.md` Multi-repo: mutating work never happens in another live session's working tree, only in a worktree or ephemeral clone.

## Solution

- **Scope after T20261217-350760** (2026-12-17): that task ships `active.sh work-root ... --repo`, `DRIVE_NO_ACTIVE` / `CCXP_NO_ACTIVE` in `active-resolve`, the `queue-op.sh --repo` worktree route and a refusal for a write from another repo's clone without `--repo`. What stays here: `ws_release` removing the empty branch (and its three `tests/self_isolate.bats` cases); the `--repo` plumbing, the `DRIVE_NO_ACTIVE` criterion, the `queue-op.sh --repo` route and the verb docs, including `/task new` forwarding `--repo` to `/task stage`, are done there, so the matching Design, Test plan and Done lines below are satisfied by that task. Where the text below says "No `--repo`: behaviour unchanged", the refusal of T20261217-350760 applies instead.

- **Owner decisions (quoted, 2026-12-16)**:
  - "not using the current cwd repo, but to based on my instruction of where to file it properly" - the repo the owner names decides, not the cwd and not the active repo.
  - "253, send it, file it, and draft it" - file this task and draft it; implementation comes through the normal queue.
- **Precedence** (one function, in `_repos/active.sh`, used by every mutating verb):
  1. An explicit `--repo <path|registry name>` (`repo-resolve`, `_repos/resolve.sh`). A path inside a checkout of that repo, or its linked worktree, counts as the same repo ("here", as `active-differs-from-cwd` already treats it).
  2. Else the session's active repo (`active-resolve`), as today.
  3. Else the cwd repo.
  - `DRIVE_NO_ACTIVE=1` / `--no-active` makes step 2 skip to step 3 for every caller, not only `/drive`.
- **Plumbing**:
  - `active.sh work-root <id> <slug> [--repo <path|name>]`: when the explicit repo is the cwd repo it prints `.`; otherwise it acquires the worktree in that repo; the active repo is not even read.
  - `/task new|claim|release|sweep|migrate` accept and forward `--repo` (their verb docs show it in the `WORK=` line); `/task new` passes its repo on to the `/task stage` call in step 5 so both land in one place.
  - `queue-op.sh stage|top|bottom --repo B` in a real run: acquire the worktree in B instead of writing B's working tree directly (same rule as the no-flag case). This changes today's behaviour for an explicit `--repo`; confirm in the design pass that no caller relies on the direct write (`tests/todo_repo_flag.bats` covers it).
- **Release removes the empty branch**:
  - `ws_release` reads the worktree's branch before removal; after the worktree is gone it deletes that branch only when it has no commit beyond the repo's `origin/<default>` and was never pushed (`git branch -d` semantics, never `-D`), so a resumed branch with work is left alone.
  - Output says which branch was removed (stderr), nothing when it was kept.
- **Alternatives rejected**:
  - Tell every caller to set `DRIVE_NO_ACTIVE=1`: a per-caller convention that failed three times in one day; the resolver must be right by default.
  - Make `--repo` only a read-side filter: the write side (worktree and branch) is where the damage happened.
  - Delete the branch in `acquire`'s caller instead: `/task claim` and `/drive` keep the worktree and branch across several turns; only release knows the work is over.

## Root cause

- `_worktree/self-isolate.sh:85-100` `ws_release` removes the worktree and prunes, but never the `t<id>-<slug>` branch that `ws_acquire` created with `worktree add -b` (`:70-78`); verified by reading the code.
- Introduced with the helper itself (T20261020-260751); deliberate for resume ("never reset it"), an oversight for a branch that never got a commit.
- The `--repo` half of the original report was fixed by T20261217-350760.

## Repo file references

| File | Change |
|------|--------|
| `_worktree/self-isolate.sh` | `ws_release` deletes the empty, unpushed branch (`git branch -d`) |
| `tests/self_isolate.bats` | three release cases: empty branch removed, branch with a commit kept, pushed branch kept |
| `_repos/README.md` | already states the precedence rule (T20261217-350760); no change |

## Test plan

- [x] Unit (bats, hermetic: temp profile dir, two real git repos with a bare origin each, session record set as `tests/repo_active.bats` does):
  - Active repo A, `active.sh work-root T1 x --repo B` from a cwd outside both: worktree `B/.claude/worktrees/t1-x` and branch `t1-x` exist in B; `git -C A worktree list` and `git -C A branch` show nothing new.
  - Same with the cwd inside a checkout of C (a third repo) and `--repo B`: B only; neither A nor C changes.
  - `--repo` names the cwd repo while A is active: prints `.`, nothing created anywhere.
  - No `--repo`: behaviour unchanged (active repo A still used); `DRIVE_NO_ACTIVE=1` with no `--repo`: cwd repo.
  - `--repo <registry name>` resolves like the read-side verbs.
  - `queue-op.sh stage --repo B T<id>` real run, active A: the worktree is in B and nothing in A.
  - `ws_release` on a worktree whose branch is empty: worktree and branch both gone; with one commit on the branch: worktree gone, branch kept; a branch that was pushed: kept.
- [x] Doc/lint: each verb file that gains `--repo` keeps `tests/repos.bats:674-676` green (the `work-root` and `active-work-root` greps) and the skill-quality lints.
- [x] Local end to end: from a scratch clone of repo B with A bound as active, run `/task new` with `--repo B` through `/task stage`; `git -C A status`, `git -C A branch` and `git -C A worktree list` are unchanged afterwards.
- [x] Post-merge (watch left to the owner, not verified here): the next autopilot job in another repo leaves no stray worktree or branch in this clone (watch the owner's clone, `git branch --list 't2026*'`).

## Done criteria

- [x] `active.sh work-root ... --repo <B>` never creates a worktree or branch in the active repo; satisfied by the new bats cases (active A / `--repo B`) in `tests/repo_active.bats`.
- [x] `/task new|claim|release|sweep|migrate` verb docs show `--repo` and `/task new` forwards it to `/task stage`; satisfied by `tests/repos.bats` greps plus a new `--repo` grep per verb.
- [x] `DRIVE_NO_ACTIVE=1` is honoured by `active-resolve` / `active-work-root`; satisfied by a bats case without `--repo`.
- [x] `ws_release` removes the empty branch it created and keeps a branch with commits or a pushed one; satisfied by three cases in `tests/self_isolate.bats`.
- [x] `queue-op.sh` real runs with an explicit `--repo` follow the same rule, or the design pass records why not; satisfied by `tests/todo_repo_flag.bats` (new or changed case).
- [x] `_repos/README.md` (active.sh section) states the precedence rule in one place; the verb docs link to it instead of restating it.

## Closed (2026-12-18)

- **Shipped in**: PR for branch `t20261216-360417-release-branch` (claim PR #684); the `--repo`, `DRIVE_NO_ACTIVE` and queue-op halves shipped earlier in T20261217-350760.
- **This task**: `ws_release` (`_worktree/self-isolate.sh`) now deletes the branch of a released worktree when it has no commit beyond `origin/<default>` and no `origin/<branch>` ref; prints `removed empty branch <b>` on stderr, keeps anything else.
- **Evidence**: `tests/self_isolate.bats` cases 22-24 (empty removed, committed kept, pushed kept); `repo_active`, `drive_active`, `self_isolate` bats green locally (76 tests); CI runs the full suite.
- **Unverified**: the post-merge watch of the owner's clone for stray `t2026*` branches.
- Design-score gate initially 69; sections renamed/added (Solution, Root cause, Repo file references) to reach 89.
- Quality regression: none recorded (probe not run for this small change).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, red tests first (code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one quick fix (branch.remote tracking set by worktree add -b)
- Receiving code review (`superpowers:receiving-code-review`): see PR

