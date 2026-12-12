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

# T20261211-329948: git wrapper and PATH shim silently bypass account picking in three cases

## TLDR

- Three bypasses of the gh/git account picking: alias-host origins, git global options before the subcommand, `insteadOf` covering only `github.com`.
- Fix in repo code: `_gh/git.sh` honors `-C`/`-c`/`--git-dir`/`--work-tree`; alias-host origins exec plain git (the ssh alias key is kept).
- Shim sources are now versioned in `_gh/shims/` (templates plus `install.sh`), with tests. Installing them over `~/workspace/.bin` stays a manual owner step.
- Decision recorded in the `_gh/git.sh` header: alias hosts keep ssh.

## Problem

- Alias-host origin (`git@github-<alias>:owner/repo`): the shim routed only `*github.com*` origins (**verified**: `~/workspace/.bin/git`, `~/workspace/.bin/gh`, read 2026-12-12), so the wrapper never ran.
- Global options: the shim tested `$1` against `push|pull|fetch|ls-remote`, so `git -C dir push` skipped it; `git.sh` also read `$PWD`'s origin (`_gh/git.sh:70` before the fix), ignoring `-C dir`.
- `insteadOf` rewrote `github.com` forms only (`_gh/git.sh:61-63`), so on an alias clone the credential helper is never consulted.
- Repro: bats cases in `tests/git.bats` (`-C` from a non-repo PWD died with "no github 'origin' remote") and `tests/gh_shims.bats` (templates did not exist).

## Root cause

- The shim and `git.sh` were written for the plain `github.com` HTTPS shape and `$PWD`; alias hosts and global options were never in scope.
- Introduced in the original wrapper (T20260911-140914) and the shim copy under `~/workspace/.bin` (not in the repo, so never tested). Oversight, not deliberate.

## Context

- PR #300 (T20261211-106051) taught `_gh/gh.sh` `-R/--repo`/`GH_REPO`; this builds on it and leaves `gh.sh`'s `main()` untouched.
- The wrapper redesign tasks (T20261021-164802, T20261016-278922, T20261020-231370) wait on owner decisions and are not touched.

## Solution

- `_gh/gh.sh`: `_gh_repo_slug` runs `git ${_GH_GIT_PRE[@]} remote get-url origin`; `_GH_GIT_PRE` is empty for gh.sh, so its behavior is identical.
- `_gh/git.sh`: `_git_parse_global_opts` fills `_GH_GIT_PRE` from the leading options; slug lookup and credential wiring use it; all original argv is still passed to git.
- Alias hosts (`_git_origin_is_alias`: origin host is not `github.com`, case-insensitive): exec plain git; no token exported (ssh never uses it), no remote rewrite, no config write
- Shims: `_gh/shims/{git,gh}.tmpl` match origin by shape (`github.com`, `github-*`, `github.com-*`, or `GIT_SHIM_ALIAS_HOSTS` globs) and skip global options when finding the subcommand; `_gh/shims/install.sh <bin-dir>` renders them.
- Alternatives rejected:
  - export the picked account's token for alias clones: ssh ignores it, and it would leak to hooks and ssh helpers (review finding)
  - rewrite alias hosts to HTTPS: overrides the owner's deliberate per-account ssh key and breaks machines without the matching gh account
  - a hardcoded alias allowlist only: new aliases would bypass silently again
  - editing `~/workspace/.bin` in place: machine state outside the repo
- Default path unchanged: plain `github.com` origin with no global options takes the same code and prints the same output.

## Test plan

- [x] bats: shim routes alias-host origin, `git -C dir push`, `git -c k=v fetch`; passes through `git status` (`tests/gh_shims.bats`).
- [x] bats: `git.sh -C dir push` uses `dir`'s origin (`tests/git.bats`).
- [x] bats: alias origin runs plain git, no token, remote and config untouched.

## Done criteria

- [x] Each bypass case is covered by a bats case that fails before the fix: `tests/gh_shims.bats` (alias, `-C`, `-c`), `tests/git.bats` ("git.sh -C dir push ...", "alias-host origin ...").
- [x] The alias-host decision is written in the header of `_gh/git.sh`.

## Repo file references

| File | Change |
|---|---|
| `_gh/git.sh` | global-option parsing, alias handling, header decision |
| `_gh/gh.sh` | `_GH_GIT_PRE` in `_gh_repo_slug` |
| `_gh/shims/` | git/gh templates, `install.sh` |
| `tests/git.bats`, `tests/gh_shims.bats`, `tests/fixtures/git/fake-git.sh` | tests |

## Closed (2026-12-12)

- Shipped in PR #302 (review fixes: alias glob expansion in shims, no token for alias, case-insensitive host); design approved in-conversation by the task text (decide-per-case), recorded here.
- Met: all three bypass cases covered by bats; alias decision in `_gh/git.sh` header.
- Alias decision: alias-host clones keep ssh; wrapper execs plain git (no token, no rewrite).
- Not done by this PR (machine state, owner one-step): run `bash _gh/shims/install.sh ~/workspace/.bin` to replace the untracked shims (old ones are kept as `.bak-<stamp>`); until then the old shims still bypass.
- Not covered: `gh -R owner/repo` from a non-git directory is still passed through by the gh shim (no origin to match).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written alongside and run red/green on the new cases
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 evidence (bats output)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one test-fixture hang diagnosed directly (owner shim on PATH made REAL_GIT the shim)
- Receiving code review: see PR #302
