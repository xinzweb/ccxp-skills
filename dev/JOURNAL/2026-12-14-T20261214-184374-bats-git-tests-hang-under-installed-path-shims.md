---
status: Done
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-387988 (running every bats file locally)
related: [T20261214-387988, T20261021-164802]
description: gh-go and git bats files hang, and gh_shims fails, when the installed gh/git PATH shims are on PATH
claimed_by:
claimed_role:
---

# T20261214-184374: gh and git bats files hang under the installed PATH shims

## TLDR

- **Type**: bug
- **Problem**: with the `gh`/`git` PATH shims on `PATH`, `tests/git.bats` and `tests/gh-go.bats` never finish and `tests/gh_shims.bats` fails 12 of 12.
- **Solution**: `tests/test_helper.bash` drops shim directories from `PATH`, and the shim templates stop assigning `REAL_GIT` / `REAL_GH`.

## Problem

- Verified 2026-12-14 on `main` at `43b1c478`, each file under `timeout -k 5 45`:
  - `tests/gh_shims.bats`: exit 1, 12 of 12 `not ok`, `git shim: recursion detected (depth 9)`.
  - `tests/git.bats`: exit 124, hangs on the first of 11 tests.
  - `tests/gh-go.bats`: exit 124, 12 of 15 pass, then hangs.
- Impact: a local full-suite run never ends, and hung processes pile up (one was 16 hours old on 2026-12-14).

## Context

- The shims (`~/workspace/.bin/git`, `gh`) are on `PATH` in every shell on this machine; CI has none, so CI stays green.
- Outside `~/workspace` a shim is meant to be a transparent passthrough, which is where bats temp repos live.
- `_gh/shims/install.sh:16-17` renders the templates, so an installed shim changes only when the owner runs it again.

## Root cause

- Verified, hang (`git.bats`, `gh-go.bats`):
  - `tests/git.bats:23` and `tests/gh-go.bats:23` set `REAL_GIT="$(command -v git)"`, which is the shim, and pass it exported to `tests/fixtures/git/fake-git.sh:52` (`exec "$REAL_GIT"`).
  - `_gh/shims/git.tmpl:38` (same line in the installed copy) assigns `REAL_GIT="$(command -v git)"`. Assigning to an exported variable changes the exported value, and `command -v` now finds the fake `git`.
  - So the fake `git` execs itself forever. The shim is never entered again, so `_GIT_SHIM_DEPTH` cannot fire.
  - Check: `REAL_GIT=/sentinel ~/workspace/.bin/git -c alias.x='!echo "$REAL_GIT"' x` prints `/opt/homebrew/bin/git`.
- Verified, failure (`gh_shims.bats`): its stub `git` execs the installed shim (`tests/gh_shims.bats:14-18`), which strips only its own directory, finds the stub again, and loops until the depth guard stops it.
- Git archaeology:
  - `git.bats` has captured `REAL_GIT` this way since `5afe8358` (2026-09-28, initial release), `gh-go.bats` since `8a1dacca` (2026-10-20).
  - The templates took the name from the installed shims when they were versioned in `a00a8a4c` (2026-12-12). Oversight: nothing reads the variable after the shim.

## Solution

- `tests/test_helper.bash`: a `drop_path_shims` function, called at load, removes every `PATH` directory whose `git` or `gh` is a `#!` script with a `CCXP_GIT=` / `CCXP_GH=` line. This works with the shims installed today.
- `_gh/shims/git.tmpl`, `gh.tmpl`: rename the shim's own variable to `_real_git` / `_real_gh`, so a caller's exported variable is left alone. Takes effect at the owner's next `install.sh` run.
- Rejected:
  - Only `BATS_TEST_TIMEOUT`: turns the hang into a failure, not a pass.
  - Only renaming the variable in the tests or fixtures: `gh_shims.bats` still fails, and tests still run through the machine's shims.
  - Only fixing the templates: the installed copies are outside the repo. Even after a reinstall the fake `git` would exec the shim, which finds the fake again until the depth guard stops it (read from the code, not run).
  - Matching the directory `~/workspace/.bin`: machine-specific; `install.sh` accepts any directory.
- Cost: other tools in a shim directory also leave the tests' `PATH`. Today it holds only `git`, `gh` and a backup.

## Test plan

- [x] `tests/test_helper_fakes.bats`: `drop_path_shims` removes a rendered shim directory and keeps every other entry, in order (red first).
- [x] `tests/gh_shims.bats`: an exported `REAL_GIT` / `REAL_GH` reaches the real binary unchanged (red first).
- [x] With the installed shims on `PATH`: `gh-go.bats`, `git.bats` and `gh_shims.bats` finish and pass.
- [x] Full suite locally with the shims on `PATH`, and CI.

## Done criteria

- [x] The three files finish and pass with the shims on `PATH` (`tests/test_helper.bash` `drop_path_shims`; local run of the three files).
- [x] The helper's filter is covered where no shim is installed (`tests/test_helper_fakes.bats`, CI).
- [x] A shim rendered from the templates keeps a caller's `REAL_GIT` / `REAL_GH` (`tests/gh_shims.bats`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `tests/test_helper.bash` | 26-30 | every bats file loads it; home of the filter |
| `_gh/shims/git.tmpl` | 38-90 | shim that overwrites `REAL_GIT` |
| `_gh/shims/gh.tmpl` | 21-58 | same for `REAL_GH` |
| `tests/fixtures/git/fake-git.sh` | 51-52 | execs `$REAL_GIT` |
| `tests/gh_shims.bats` | 14-33 | builds its stubs from the real `git` |

## Closed (2026-12-14)

- Shipped in PR #443 (`5312226d`, `9ba521c5`); claim PR #441, design PR #442.
- Met on merged `main` with the installed shims on `PATH`: `git.bats` 11/11, `gh-go.bats` 15/15, `gh_shims.bats` 14/14. CI green on all four bats shards.
- Full local run on the branch before the rebase, shims on `PATH`: 230 files, 4350 ok, 2 skipped, 1 failure.
  - `1password_env_setup.bats` test 49 failed once with four files in parallel and passed 3 of 3 alone; filed as T20261214-235304.
- Not done, owner's step: the installed shims keep the old `REAL_GIT` name until the next `_gh/shims/install.sh` run. Tests do not depend on it.
- Seen, not touched: hung `ccxp-gh git` processes from earlier sessions' bats runs were still alive (about 17 hours).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes — Phase 3.0, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — Phase 3.6, its post-merge checklist at 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — the cause was found during design
- Receiving code review (`superpowers:receiving-code-review`): no — only small accuracy findings, all applied
