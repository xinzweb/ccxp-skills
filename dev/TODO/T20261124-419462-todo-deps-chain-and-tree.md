---
status: In Progress
estimation: 2
blocks: [T20261124-177980]
depends_on: [T20261125-366351]
source: owner request 2026-11-24 (decision d158), epic E3
description: todo-deps.sh chain and tree: the derived dependency chain view with cycle detection and the first open leaf
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261124-419462: todo-deps.sh chain and tree

## Problem

- **Type**: feature
- Epic E3 (`dev/EPICS/E3-dependency-chain.md`); owner's words: "I want to remove 'blocked', and replace by its dependency chain."
- Depends on the compat reader from the schema task (T20261124-320024).
- Do: `todo/scripts/todo-deps.sh chain T<id>` prints `T<goal> <- T<dep1> <- T<dep2>` with each node's status and claimant, names a cycle instead of looping, caps depth at 10, and prints the first open leaf; `tree` lists every task with open dependencies. Read-only; `--json` for the HUD.
- A leaf claimed by a live peer shows as in progress by that peer. Tests in a new `tests/todo-deps.bats` (chain, diamond, cycle, depth cap, peer-claimed leaf, legacy `Blocked by` via the compat reader). Docs: one short paragraph in `todo/SKILL.md`, detail in a script header.

## TLDR

- **Type**: feature
- **Problem**: no view of the derived dependency chain now that `blocked` is replaced by `depends_on`.
- **Solution**: add read-only `chain` and `tree` subcommands to `todo/scripts/todo-deps.sh`, built on the compat reader `todo-deps` in `todo/scripts/_lib.sh:49`.

## Context

- Verified: `todo-deps.sh` has only `dependants` and `migrate` (`todo/scripts/todo-deps.sh`); `todo-claim-state` (`_lib.sh:133`) gives the claimant.
- Open tasks = ids with a file in the task dir; ids without one are done and omitted.

## Solution

- `chain`: depth-first walk, one line per path, `T<id>[status, claim note]` joined by ` <- `.
  - Cycle: the repeated id is printed with `(cycle)` and the walk stops; depth capped at 10 (`(depth cap 10)`).
  - Last line: `first open leaf:` = first leaf in dependency order (a peer-held leaf still shows, annotated "in progress by peer").
- `tree`: one line per task with open deps; `--json` on both via `jq`.
- Existing subcommands and outputs are unchanged.
- Alternatives rejected:
  - A python helper: the compat reader and claim state already live in bash.
  - Exit non-zero on a cycle: a read-only view must not break callers; the cycle is named in the output and in `--json` (`cycle: true`).

## Test plan

- [x] `bats tests/todo-deps.bats`: chain, diamond, cycle, depth cap, peer-claimed leaf, legacy `Blocked by`, `--json`, `tree` (`tests/todo-deps.bats`, tests 14-21).
- [x] `bats tests/todo-next.bats` still green (script outputs of next/sweep untouched).

## Done criteria

- [x] chain prints status and claimant per node: `tests/todo-deps.bats` "chain: linear chain" and "peer".
- [x] cycle named, depth capped, first open leaf printed: `tests/todo-deps.bats` "cycle", "depth is capped".
- [x] `tree` and `--json`: `tests/todo-deps.bats` "--json" and "tree lists".
- [x] docs: paragraph in `todo/SKILL.md`, header in `todo/scripts/todo-deps.sh:1`.

## Root cause

- Not a defect: the E3 schema work (`todo/scripts/_lib.sh:49`, T20261124-320024) and the blocks migration (`todo/scripts/todo-deps.sh`, commit `2ada4dd`) shipped the data model but no chain view.
- Deliberate: the view was scoped as its own task in epic E3.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `todo/scripts/todo-deps.sh` | `1-200` | new `chain` and `tree` subcommands and header docs |
| `todo/scripts/_lib.sh` | `49-75`, `133-171` | compat reader and claim state, reused unchanged |
| `tests/todo-deps.bats` | `165-260` | chain and tree cases (temp boards only) |
| `todo/SKILL.md` | `66-67` | one short paragraph |
