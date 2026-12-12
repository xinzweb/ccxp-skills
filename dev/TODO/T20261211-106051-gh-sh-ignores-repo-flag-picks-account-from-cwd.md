---
status: In Progress
estimation: 2
type: bug
source: T20261021-164802 Part A review (2026-12-11)
related: T20261021-164802, T20261016-278922
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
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

- [ ] `tests/gh.bats`: `-R`, `--repo`, `--repo=`, `GH_REPO`, host-prefixed slug each pick the account for that slug (fake gh), and the cache entry is keyed on it.
- [ ] Same checks run from a non-repo cwd.
- [ ] No flag: behavior unchanged (existing tests stay green).

## Done criteria

- [ ] Account is chosen for the `-R/--repo/GH_REPO` target: `tests/gh.bats` new cases.
- [ ] Works with no `origin`: `tests/gh.bats` non-repo case.
