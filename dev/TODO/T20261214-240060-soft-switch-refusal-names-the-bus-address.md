---
status: Open
scheduled: 2026-12-14
estimation: 1
depends_on: [T20261214-664125]
source: follow-up of T20261213-381954 (the /repo refusal line could not be extended: the refusal is not on main yet)
related: [T20261213-381954, T20261214-664125, T20261213-371253]
type: feature
description: The refused soft switch also says the new ccx session will be reachable as <profile>/<name> on the bus
---

# T20261214-240060: soft switch refusal names the bus address

## TLDR

- **Type**: feature
- **Problem**: T20261213-381954 made every ccx session reachable as `<profile>/<anchor>`, but the refused soft switch of `/repo` (T20261214-664125) only prints `cd <path> && ccx --anchor <anchor>`.
- **Solution**: once that refusal is on `main`, append `then reachable as <profile>/<anchor>` to the line, and add the case to `tests/repos.bats`.

## Problem

- The refusal message is specified in T20261214-664125 and is not on `main` (`grep "soft switch refused"` finds only task files), so T20261213-381954 could not extend it.
- The profile part is the target repo's profile name, which the refusing session does not know when the target uses another `CLAUDE_CONFIG_DIR`; the line can only say `<profile>/<anchor>` generically unless the bus registry or the profile scan names it.

## Solution

- Extend the one refusal line with `(then reachable on the bus as <profile>/<anchor>)`, using the anchor the line already computes and the profile name only when `bus.sh` can derive it for the target profile folder (`bus_folder_name`), else the generic `<profile>`.
- Alternatives rejected: wait for the new session to register and print its live address (needs a wait primitive, deferred with `/repo open`); say nothing about the bus (the owner asked for the address in the refusal).

## Test plan

- [ ] `tests/repos.bats`: the refusal text carries the bus-address clause, for an anchor that needed sanitising and for a plain one.

## Done criteria

- [ ] The refusal prints the bus-address clause: `tests/repos.bats` refusal cases.
- [ ] `repo/SKILL.md` and `bus/SKILL.md` mention it in one line each: docs lint and review.
