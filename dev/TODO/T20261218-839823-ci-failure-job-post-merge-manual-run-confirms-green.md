---
status: In Progress
estimation: 1
source: owner conversation, 2026-12-18 ("do we have a task to always fix the ci after we rca, and immediately launch a manual run to ensure the CI is green?")
description: CI-failure job ends only when a manual run of the affected workflow, dispatched after the fix merges, is green
type: feature
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261218-839823: CI-failure job: after the fix merges, dispatch the affected workflow manually and confirm green

## Problem

- **Type**: feature
- **Gap**: the CI-failure job goes `/rca` -> `/task new` -> `/task top` -> `/drive`, then stops; nothing proves the fix worked.
  - Procedure: `agent-pairing/ci-failure.md:24` (Action section); prompt steps: `agent-pairing/scripts/ci-failures.sh:96-99`.
  - Only the infra-flaky case re-runs (`ci-failures.sh:96`, `ci-failure.md:40`); a real fix waits for the next nightly (up to a day).
- **Done looks like**: after the fix PR merges, the job dispatches the failing workflow itself and reports a green run, or hands back `NEEDS INPUT`.

## Owner decision

- Question (owner, 2026-12-18): "do we have a task to always fix the ci after we rca, and immediately launch a manual run to ensure the CI is green? we don't wait for the next nightly." Then: "do it."
- Standing decision recorded in the dispatcher ledger (owner decision, 2026-12-18): "After a CI failure RCA, always fix it and immediately launch a manual run ... do not wait for the next nightly".

## Proposed change

- Add a final step to the job prompt (`cf-prompt`, `agent-pairing/scripts/ci-failures.sh:90-104`) and mirror it in `agent-pairing/ci-failure.md` (Action section):
  - After the fix PR merges, `gh workflow run` the failing workflow on the default branch, with the same inputs as the failed run where readable.
  - Wait with a bounded poll for the result (`gh run watch` or a capped `gh run view` loop); report green.
  - Red: one more RCA round, bounded by the existing `CCXP_CI_RUN_FIX_CAP` (default 2 fix PRs, `ci-failures.sh:88`).
  - The task closes only on a green manual run, or on `NEEDS INPUT`.
- Keep step 1's flaky shortcut (re-run green is the investigation); it already is a manual run.
- Reuse the existing stops line (`ci-failures.sh:102`) rather than adding a second copy of it.

## Limits

- Nightly-style test workflows only; never release, publish, promote or tag, and no `--admin` (same line as `ci-failure.md:41`).
- A run that needs secrets or expired credentials, or inputs not readable from the failed run: `NEEDS INPUT`, never a guess.
- Poll is bounded (fixed max wait); a timeout is `NEEDS INPUT` naming the run URL, never an open-ended wait (`ci-failure.md:39` already forbids loops and polling for the dispatcher; this bound applies inside the job only).

## Test plan

- Extend `tests/ci_failures.bats` (prompt tests at lines 74-120): prompt text contains the dispatch step, the bounded poll, the green-or-`NEEDS INPUT` close, the fix-cap link, and the never-release limit.
- Cap override still reflected: `CCXP_CI_RUN_FIX_CAP=3` names 3 in the verify step too.
- `bats tests/ci_failures.bats` green; doc lint clean on `agent-pairing/ci-failure.md`.

## Done criteria

- [ ] `agent-pairing/scripts/ci-failures.sh` `cf-prompt` has the post-merge dispatch, poll and green-or-`NEEDS INPUT` step.
- [ ] `agent-pairing/ci-failure.md` Action and Limits sections describe it, naming the cap and the excluded workflow kinds.
- [ ] `tests/ci_failures.bats` covers the new prompt text.
- [ ] Persona summary of the CI-failure section updated if it restates the steps.
