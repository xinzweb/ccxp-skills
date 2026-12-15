---
status: Done
scheduled: 2026-12-14
estimation: 1
source: follow-up of T20261213-381954 (the /repo refusal line was left alone: the refusal landed on main while that task was in review, and the file is in flux under T20261213-371253)
related: [T20261213-381954, T20261214-664125, T20261213-371253]
type: feature
description: The refused soft switch also says the new ccx session will be reachable as <profile>/<name> on the bus
claimed_by:
claimed_role:
---

# T20261214-240060: soft switch refusal names the bus address

## TLDR

- **Type**: feature
- **Problem**: T20261213-381954 made every ccx session reachable as `<profile>/<anchor>`, but the refused soft switch of `/repo` (`repos-soft-switch-gate`, `_repos/repos.sh`) only prints `cd <path> && ccx --anchor <anchor>`.
- **Solution**: add `then reachable as <profile>/<anchor>` to that message and a case to `tests/repos.bats`.

## Problem

- The refusal is on `main` (T20261214-664125, `_repos/repos.sh` `repos-soft-switch-gate`); T20261213-381954 left it alone because the line is still being reshaped by the sub-tasks of T20261213-371253 and `tests/repos.bats` ("refusal prints cd <path> && ccx --anchor <anchor>") reads the anchor from the end of the output, so the clause must go before `; open it yourself` or that test must change.
- The profile part is the target repo's profile name, which the refusing session does not know when the target uses another `CLAUDE_CONFIG_DIR`; the line can only say `<profile>/<anchor>` generically unless the bus registry or the profile scan names it.

## Solution

- Extend the one refusal line with `(then reachable on the bus as <profile>/<anchor>)`, using the anchor the line already computes and the profile name only when `bus.sh` can derive it for the target profile folder (`bus_folder_name`), else the generic `<profile>`.
- Alternatives rejected: wait for the new session to register and print its live address (needs a wait primitive, deferred with `/repo open`); say nothing about the bus (the owner asked for the address in the refusal).

## Test plan

- [x] `tests/repos.bats`: the refusal text carries the bus-address clause, for an anchor that needed sanitising and for a plain one.

## Done criteria

- [x] The refusal prints the bus-address clause: `tests/repos.bats` refusal cases.
- [x] `repo/SKILL.md` and `bus/SKILL.md` mention it in one line each: docs lint and review.

## Closed (2026-12-14)

- Shipped in the PR that carries this file: the soft switch refusal now says `the new session is reachable on the bus as <profile>/<anchor>` before `open it yourself` (`repos-bus-profile`, `repos-soft-switch-gate` in `_repos/repos.sh`).
- `<profile>` follows the bus registration rules (`bus_auto_name`, split out of `bus_auto_init`): the config name, else the folder name; literal `<profile>` when the target folder is unknown. The clause is left out when that profile gives no address (bus off, no bus-safe name, folder name used by another profile).
- Verified: `tests/repos.bats` (new refusal cases; the first four were red before the change), with `drive_active`, `autopilot_binding` and `hud_hub` bats: 100 of 100 pass; skill score ratchet and docs lint pass.
- Follow-up filed: T20261214-106261 (three HUD tests fail between 00:00 and 00:05, seen on this PR's CI; no HUD file is changed here).
- `tests/repos.bats` also parses `repos.sh` and `bus.sh` with `/bin/bash`: review caught a comment that broke bash 3.2, which Linux CI cannot see.
- Quality regression (max_fn_lines): the 137-line function is the untouched `repos-scan`; the delta compares against another task's file set. The new helpers are under 25 lines.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, skill not loaded; tests were written first and seen failing, by hand
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR (repos, repo_active, repo_profile, repo_account bats 105 of 105; `claude plugin validate .` passed)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, not needed before the PR
