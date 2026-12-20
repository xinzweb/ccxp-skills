---
status: In Progress
scheduled: 2026-12-14
estimation: 3
depends_on: [ext:ccxp-gh installed and linked as gh/git in ~/workspace/.bin on the owner's machine]
source: T20261020-231370 stage 2 close 2026-12-15; its design says a follow-up task migrates call sites to bare gh/git, then the forwarders are deleted
related: T20261020-231370, T20261016-278922, T20261211-329948
description: migrate the ~375 `bash _gh/gh.sh` / `_gh/git.sh` call references to bare gh/git, then delete the forwarders and _gh/shims
claimed_by: cc1-9f320372:6d4a17124e35b6b1
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-624512: Migrate gh.sh / git.sh call sites to bare `gh` / `git`, delete the forwarders and bash shims

## Problem

- After T20261020-231370 stage 2, `_gh/gh.sh` and `_gh/git.sh` are forwarders to `ccxp-gh`; with no binary they run plain `gh`/`git` (no account switching).
- The forwarders and `_gh/shims/` (+ `tests/gh_shims.bats`, `_gh/shims/install.sh`) are the last bash in the gh/git path.
- Evidence: `grep -rhoE '_gh/(gh|git)\.sh'` finds about 375 references (SKILL.md prose, scripts, tests, lint scripts).

## Plan

- Gate: the owner has installed `ccxp-gh` (`bash _gh/go/install.sh`) and linked `gh`/`git` into `~/workspace/.bin` (outside any PR).
- Replace `bash <skills-root>/_gh/gh.sh ...` with bare `gh ...` and `_gh/git.sh` with `git ...` in skills, scripts and tests; keep behavior for non-workspace callers in mind (implicit mode acts only under `~/workspace`).
- T20261016-278922 (lint forbidding bare `gh`/`git`) was retired as superseded by this task (owner, 2026-12-20).
- Delete `_gh/gh.sh`, `_gh/git.sh`, `_gh/shims/`, the tests that only cover them (`tests/gh-wrapper-*.bats`, `tests/gh_shims.bats`), and fix `_session/_lib.sh`'s `_session_gh`.
- GitHub Actions: no `ccxp-gh` there, bare `gh`/`git` use the runner's `GH_TOKEN`.

## Test plan

- [ ] `grep -rn '_gh/gh.sh\|_gh/git.sh'` finds no live reference
- [ ] full `bats tests/` green in CI
- [ ] real-machine smoke: `gh api user --jq .login` and `git push` pick the right account in two repos

## Done criteria

- [ ] No call site, forwarder or bash shim remains - the grep above.
- [ ] CI green - the bats shards.

## Closed

(pending)

## Skills invoked

(pending)
