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

# T20261211-329948: git wrapper and PATH shim silently bypass account picking in three cases

## Problem

- **Alias-host origins skip the shim.** `~/workspace/.bin/gh` and `git` route only when `origin` matches `*github.com*`. A clone whose origin uses an SSH host alias (`git@github-<alias>:owner/repo`, the shape `_gh_repo_slug` explicitly supports at `_gh/gh.sh:45-49`, and the shape this very repo's clone has) falls through to the real binary. The wrapper never runs for the case it was written for (**verified** by reading the shim, 2026-12-11).
- **Global options hide the subcommand.** The git shim tests `$1` against `push|pull|fetch|ls-remote`, so `git -C <dir> push` and `git -c k=v push` are not routed. Inside `git.sh`, `_gh_repo_slug` and the credential wiring use `$PWD`, not `-C <dir>`.
- **`insteadOf` rewrites only `github.com`.** `_git_wire_credentials` (`_gh/git.sh:61-63`) rewrites `git@github.com:` and `ssh://git@github.com/`, not alias hosts, so on an alias-origin clone the credential helper is never consulted and `GH_TOKEN` is unused (git goes over ssh).
- The shim copies hardcode `/Users/<user>/workspace/synx-data-labs/ccxp-skills/_gh/*.sh`; they live outside the repo and are not versioned or tested (machine state, read-only for this review).

## Solution

- Decide per case with the owner-visible effect first: is an alias-host clone meant to use ssh (the alias key) or the wrapper? Document the answer in `_gh/git.sh` header either way.
- Shim: match the origin by shape (any host resolving to github via `_gh_repo_slug`, or an explicit alias allowlist) and skip git global options (`-C`, `-c`, `--git-dir`) when locating the subcommand.
- Ship the shim sources inside the repo (for example `_gh/shims/`) with a test, instead of an untracked copy under `~/workspace/.bin`. Installing them stays a manual owner step.

## Test plan

- [ ] bats: shim routes an alias-host origin, `git -C dir push`, `git -c k=v fetch`; passes through `git status`.
- [ ] bats: `git.sh -C dir push` uses `dir`'s origin.

## Done criteria

- [ ] Each of the three bypass cases is covered by a bats case that fails before the fix.
- [ ] The alias-host behavior decision is written in `_gh/git.sh`'s header.
