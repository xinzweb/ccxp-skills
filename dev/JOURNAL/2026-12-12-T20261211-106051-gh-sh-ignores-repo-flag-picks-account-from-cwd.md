---
status: Done
estimation: 2
type: bug
source: T20261021-164802 Part A review (2026-12-11)
related: T20261021-164802, T20261016-278922
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-106051: `_gh/gh.sh` ignores `-R/--repo` and `GH_REPO`, so it picks the account for the wrong repo

## Problem

- `main()` takes the slug only from `$PWD`'s `origin` (`_gh/gh.sh:178`, `_gh_repo_slug` at `:42-59`). `grep -n -- '-R\|--repo\|GH_REPO' _gh/gh.sh _gh/git.sh` returns nothing (**verified** on main, 2026-12-11).
- Effect: `gh pr list --repo other/repo` from a clone of repo A probes and caches the account for A, not `other/repo`. A different-account target fails with 404 or a permission error.
- Outside a git repo the wrapper dies with `no github 'origin' remote` even for `gh api repos/OWNER/REPO` (`_gh/gh.sh:178`).
- Callers already pass `--repo "$TARGET_REPO"` (see the `/drive` Phase 6 cross-repo guard), so this is live, not hypothetical.

## Solution

- In `main()`, resolve the slug in this order: `-R X` / `--repo X` / `--repo=X` in argv, then `GH_REPO`, then `origin`. Accept `HOST/OWNER/REPO` and strip the host.
- Stop at `--` so a value after it is never read as a flag.
- When a slug came from argv or `GH_REPO`, skip the `origin` requirement (works outside a repo).
- `api repos/OWNER/REPO...` positional endpoints: optional follow-up; the flag forms are the fix here.

## Test plan

- [x] `tests/gh.bats`: `-R`, `--repo`, `--repo=`, `GH_REPO`, host-prefixed slug each pick the account for that slug (fake gh), and the cache entry is keyed on it.
- [x] Same checks run from a non-repo cwd.
- [x] No flag: behavior unchanged (existing tests stay green).

## Done criteria

- [x] Account is chosen for the `-R/--repo/GH_REPO` target: `tests/gh.bats` new cases.
- [x] Works with no `origin`: `tests/gh.bats` non-repo case.

## Closed (2026-12-12)

- Shipped: `_gh_target_slug` in `_gh/gh.sh` (`-R`, `-Rslug`, `--repo`, `--repo=`, then `GH_REPO`, then `origin`; stops at `--`; host prefix stripped); `main()` skips the `origin` requirement when a target is named. Tests: `tests/gh.bats` cases 20-28.
- Not changed: `_gh/git.sh` (no repo flag in `git`), the opt-in Go path, and `api repos/OWNER/REPO` positional endpoints (the task's optional follow-up).
- Quality probe: skipped (no scanner on this clone).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written with the change, same commit
- Verification (`ccxp-skills:verification-before-completion`): yes — `tests/gh.bats` 28/28, `gh-wrapper-usage`, `gh-wrapper-shebang-invocation` green
- Diagnosing bugs: no
- Receiving code review: see PR
