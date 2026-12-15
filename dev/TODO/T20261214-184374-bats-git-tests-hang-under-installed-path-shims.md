---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-387988 (running every bats file locally)
related: [T20261214-387988, T20261021-164802]
description: gh-go and git bats files hang, and gh_shims fails, when the installed gh/git PATH shims are on PATH
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-184374: gh and git bats files hang under the installed PATH shims

## Problem

- On a machine whose `PATH` holds the installed `gh`/`git` shims (`~/workspace/.bin`), `tests/gh-go.bats` and `tests/git.bats` never finish and `tests/gh_shims.bats` fails 12 of 12 ("recursion detected (depth 9)").
- Seen 2026-12-14 on `main` at `8574f867`; with that directory removed from `PATH`, all 230 files on the PR #437 branch pass.
- Hung `gh-go.bats` processes from earlier sessions were still running 15 hours later.
- CI has no shims, so it stays green. The cause of the hang is not investigated.

## Done

- The three files finish and pass with the shims on `PATH`, for example by dropping shim directories from `PATH` in `tests/test_helper.bash`.
