---
status: Done
scheduled: 2026-12-14
estimation: 3
source: T20261020-231370 stage 2 close 2026-12-15; its design says a follow-up task migrates call sites to bare gh/git, then the forwarders are deleted
related: T20261020-231370, T20261016-278922, T20261211-329948
description: migrate the ~375 `bash _gh/gh.sh` / `_gh/git.sh` call references to bare gh/git, then delete the forwarders and _gh/shims
claimed_by:
claimed_role:
claimed_session:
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

- [x] `grep -rn '_gh/gh.sh\|_gh/git.sh'` finds no live reference outside `dev/` history (enforced by `tests/gh_bare_calls.bats`)
- [x] full `bats tests/` green in CI (each of PRs 760, 764, 765)
- [x] real-machine smoke: account check done by the owner's ccxp-gh 2 install plus dispatcher read-only checks on 2026-12-20: `gh api user --jq .login` gives 75033us in a 75033us repo and xinzweb in the ccxp-skills repo. No `git push` smoke test was run on the owner's repos.

## Done criteria

- [x] No call site, forwarder or bash shim remains - the grep above; `tests/gh_bare_calls.bats` checks the files are gone and no live file refers to them.
- [x] CI green - the bats shards on every PR.

## Closed (2026-12-20)

- Shipped in three PRs: #760 (SKILL.md, README and doc prose to bare `gh`/`git`), #764 (scripts and tests: `GH_SH`/`GIT_SH` and the other gh/git knobs default to bare `gh`/`git`; `_session_gh`, `taskid-gh`, `ci_triage_gh`, `lint_refs.gh_argv` drop the sibling-wrapper lookup), #765 (deletes `_gh/gh.sh`, `_gh/git.sh`, `_gh/shims/` and their tests; adds `tests/gh_bare_calls.bats`). Claim PR: #759.
- The external dependency (ccxp-gh installed and linked as gh/git in `~/workspace/.bin`) was met on 2026-12-20 and dropped from `depends_on`.
- T20261016-278922 (lint forbidding bare gh/git) was retired as superseded by this task (owner, d100000192); the retired idea is replaced by the opposite rule in `tests/gh_bare_calls.bats`.
- Removal for the next MAJOR and the release notes (d100000184, d100000193): `_gh/gh.sh`, `_gh/git.sh` and `_gh/shims/` are gone. Callers of `bash <plugin>/_gh/gh.sh` or the old bash PATH shims must switch to `gh`/`git`. No version bump, tag or release was made.
- Test helper: `drop_path_shims` also drops directories whose `gh`/`git` link to `ccxp-gh`; without it the suite fails on the owner's machine (the links are now real binaries on PATH).
- Left alone: `dev/TODO/T20261021-164802` (review and redesign the wrappers) still names the deleted files; it is now moot and a candidate to close. Local-only failures seen, unrelated: `tests/hud_issues.bats` (GH_CONFIG_DIR) and a profile-server port test.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class; the new `tests/gh_bare_calls.bats` was shown failing on a planted reference
- Verification (`ccxp-skills:verification-before-completion`): yes, per PR (fresh bats runs, CI states checked) and /address-pr x3
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, the hung test run and the machine-only failures were traced directly (stdin open, ccxp-gh links on PATH)
- Receiving code review: yes, 3 independent reviews of #760 (two fixes: a `-x` test of a non-executable file, a garbled sentence), 1 of #764 (clean)
