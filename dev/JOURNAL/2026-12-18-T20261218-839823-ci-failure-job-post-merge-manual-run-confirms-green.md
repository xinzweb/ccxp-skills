---
status: Done
estimation: 1
source: owner conversation, 2026-12-18 ("do we have a task to always fix the ci after we rca, and immediately launch a manual run to ensure the CI is green?")
description: CI-failure job ends only when a manual run of the affected workflow, dispatched after the fix merges, is green
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
related: T20261207-514966
---

# T20261218-839823: CI-failure job: after the fix merges, dispatch the affected workflow manually and confirm green

## TLDR

- **Type**: feature
- **Problem**: the CI-failure job stops after the fix PR merges; nothing proves the workflow is green until the next nightly.
- **Solution**: add a final step to `cf-prompt`: dispatch the failing workflow, bounded poll, green or `NEEDS INPUT`.

## Problem

- **Type**: feature
- **Gap**: the CI-failure job goes `/rca` -> `/task new` -> `/task top` -> `/drive`, then stops; nothing proves the fix worked.
  - Procedure: `agent-pairing/ci-failure.md:24` (Action section); prompt steps: `agent-pairing/scripts/ci-failures.sh:96-99`.
  - Only the infra-flaky case re-runs (`ci-failures.sh:96`, `ci-failure.md:41`); a real fix waits for the next nightly (up to a day).
- **Done looks like**: after the fix PR merges, the job dispatches the failing workflow itself and reports a green run, or hands back `NEEDS INPUT`.

## Owner decision

- Question (owner, 2026-12-18): "do we have a task to always fix the ci after we rca, and immediately launch a manual run to ensure the CI is green? we don't wait for the next nightly." Then: "do it."
- Standing decision recorded in the dispatcher ledger (owner decision, 2026-12-18): "After a CI failure RCA, always fix it and immediately launch a manual run ... do not wait for the next nightly".

## Solution

- Add a final step to the job prompt (`cf-prompt`, `agent-pairing/scripts/ci-failures.sh:90-104`) and mirror it in `agent-pairing/ci-failure.md` (Action section):
  - After the fix PR merges, `gh workflow run` the failing workflow on the default branch, with the same inputs as the failed run where readable.
  - Wait with a bounded poll for the result (`gh run watch` or a capped `gh run view` loop); report green.
  - Red: one more RCA round, bounded by the existing `CCXP_CI_RUN_FIX_CAP` (default 2 fix PRs, `ci-failures.sh:88`).
  - The task closes only on a green manual run, or on `NEEDS INPUT`.
- Keep step 1's flaky shortcut (re-run green is the investigation); it already is a manual run.
- Reuse the existing stops line (`ci-failures.sh:103`) rather than adding a second copy of it.

- Alternatives rejected:
  - A dispatcher-side poll: rejected, `ci-failure.md` forbids the dispatcher looping or polling; the bound lives inside the job.
  - A new cap variable: rejected, the existing `CCXP_CI_RUN_FIX_CAP` already bounds fix rounds.

## Limits

- Nightly-style test workflows only; never release, publish, promote or tag, and no `--admin` (same line as `ci-failure.md:42`).
- A run that needs secrets or expired credentials, or inputs not readable from the failed run: `NEEDS INPUT`, never a guess.
- Poll is bounded (fixed max wait); a timeout is `NEEDS INPUT` naming the run URL, never an open-ended wait (`ci-failure.md:40` already forbids loops and polling for the dispatcher; this bound applies inside the job only).

## Root cause

- Oversight, not a deliberate choice: the Action steps end at `/drive` (`agent-pairing/ci-failure.md:24`, `ci-failures.sh:96-99`); only the flaky shortcut re-runs (`ci-failures.sh:96`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `agent-pairing/scripts/ci-failures.sh` | `90-104` | `cf-prompt` text gains the verify step |
| `agent-pairing/ci-failure.md` | `24-30`, `40` | Action and Limits describe it |
| `tests/ci_failures.bats` | `74-149` | prompt tests |

## Test plan

- [x] Extend `tests/ci_failures.bats` (prompt tests at lines 74-120): prompt text contains the dispatch step, the bounded poll, the green-or-`NEEDS INPUT` close, the fix-cap link, and the never-release limit.
- [x] Cap override still reflected: `CCXP_CI_RUN_FIX_CAP=3` names 3 in the verify step too.
- [x] `bats tests/ci_failures.bats` green; doc lint clean on `agent-pairing/ci-failure.md`.

## Done criteria

- [x] `cf-prompt` has the post-merge dispatch, poll and green-or-`NEEDS INPUT` step: `agent-pairing/scripts/ci-failures.sh:100`, test `prompt ends with a post-merge manual run`.
- [x] Action and Limits describe it, naming the cap and excluded kinds: `agent-pairing/ci-failure.md:25`.
- [x] New prompt text covered: `tests/ci_failures.bats` test `prompt ends with a post-merge manual run`.
- [x] Persona summary left unchanged on purpose: it points at `agent-pairing/ci-failure.md` for the procedure, and `tests/session_brief_hook.bats:88` caps the persona at 38422 bytes (8 bytes spare).

## Closed (2026-12-18)

- Shipped in PR #701 (claim PR #700); tests in `tests/ci_failures.bats`.
- Persona summary left unchanged (byte cap), so the persona does not mention the step; `ci-failure.md` does.
- External: the first real CI-failure job run confirms the dispatch step works live (unverified until a failure occurs).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, prompt text change checked by a bats prompt test
- Verification (`ccxp-skills:verification-before-completion`): yes, pre-PR and /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, one CI failure (persona byte cap) fixed directly
