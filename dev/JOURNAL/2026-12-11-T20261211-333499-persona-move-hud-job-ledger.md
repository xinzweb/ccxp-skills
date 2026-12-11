---
status: Done
scheduled: 2026-12-07
estimation: 3
source: epic E2 (decision d155), next cluster after T20261124-315192
description: Move the persona's HUD job ledger procedure into agent-pairing docs and scripts
claimed_by:
claimed_role:
---

# T20261211-333499: Persona move 4: HUD job ledger becomes a pointer

## TLDR

- **Type**: chore
- **Problem**: persona section "HUD job ledger" is 8001 B, the largest in `agent-pairing/assets/ccxp-agent.md` (measured: `bash retro/scripts/persona-review.sh size`).
- **Solution**: new `agent-pairing/hud-ledger.md` holds the procedure; the persona keeps only the rules that fire before a doc is opened.

## Problem

- **Type**: chore
- Epic E2, same pattern as T20261124-420719 and T20261124-315192: move the persona-only rules of "HUD job ledger" into the agent-pairing docs and scripts first, then shrink the persona section to a pointer that keeps the rules that must fire before a doc is opened.
- Measure with `retro/scripts/persona-review.sh size` before and after; add a bats test for the size cap and for each moved rule.

## Context

- Moves 1-3 (PRs #169, #181, #183) set the pattern; the persona was 41678 B (cap 48500 B in `tests/agent_pairing.bats`).
- Several existing bats tests grep persona phrases from this section (`tests/agent_pairing.bats:219-239`, `:575-600`, `:680-690`), so kept phrases stay verbatim.

## Solution

- Keep in the persona: ledger file is the source of truth and `reply` output verbatim; the two job-prompt lines verbatim; `start --prompt-stdin` when dispatching; real briefing file for every item (briefing-not-one-liner, stub check); the closed Bash carve-out list; park/unpark and job-died-early carve-outs; no secrets.
- Move to `agent-pairing/hud-ledger.md`: `check` and counters, context file naming (d142), required briefing content, `## Decision needed` detail, flags, ref numbering, HUD cell notes.
- Alternatives rejected: also moving the "Ledger" section (it holds the reply-format rules the owner sees every turn; not asked by the task); deleting the carve-out list from the persona (it is a safety rule that must fire before a doc is opened).

## Root cause

- The section grew by accretion over many ledger tasks (d142 naming, stub check, thread refs), each adding procedure to the persona instead of a doc; deliberate at each step, never revisited. Same cause as moves 1-3 (`git log --oneline -- agent-pairing/assets/ccxp-agent.md`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `agent-pairing/assets/ccxp-agent.md` | `146-166` | section being shrunk |
| `agent-pairing/hud-ledger.md` | `1-40` | new home of the procedure |
| `tests/agent_pairing.bats` | `219-239`, `575-600`, `689-720` | tests that pin kept phrases; new test appended |

## Test plan

- [x] `bats tests/agent_pairing.bats tests/persona_check.bats tests/terms.bats tests/repo_active.bats` green (new test `HUD job ledger is a pointer`, `tests/agent_pairing.bats`).
- [x] `bash retro/scripts/persona-review.sh size` before/after recorded in the epic.

## Done criteria

- Section is a short pointer, behaviour identical: `agent-pairing/assets/ccxp-agent.md` section "HUD job ledger" under 5000 B, checked by the new test (`tests/agent_pairing.bats:700-730`).
- Every moved rule exists in `agent-pairing/hud-ledger.md`, checked by the same test (`tests/agent_pairing.bats:715-725`).
- Epic E2 updated with the measured result in `dev/EPICS/E2-persona-to-skills.md`.

- Section is a short pointer, behaviour identical, tests green, epic E2 updated with the measured result.

## Closed (2026-12-11)

- Shipped in the PR titled "persona HUD job ledger becomes a pointer" (see Epic E2 link): new `agent-pairing/hud-ledger.md`; persona section shrunk, keeping the source-of-truth/verbatim-reply rule, the two job-prompt lines, `--prompt-stdin`, the briefing-file rule, the closed carve-out list and the no-secrets rule.
- Measured with `retro/scripts/persona-review.sh size`: persona 41678 B to 38398 B (-3280 B); HUD job ledger 8001 B to 4721 B. The "Ledger" section was left unchanged (not asked).
- Tests: new bats test in `tests/agent_pairing.bats`; `bats tests/agent_pairing.bats tests/persona_check.bats tests/terms.bats tests/repo_active.bats` green (full `bats tests/` not run: can hang on gh-go/bus/terms tests).
- Epic E2 updated with the measured result.
- Quality regression: none (docs and tests only).

## Skills invoked

- TDD: no (docs-class persona text, bats test added alongside)
