---
status: Done
estimation: 1
type: feature
source: follow-up of T20261207-306853 (dev/docs/2026-12-08-ccxp-best-practice-research.md), 2026-12-08
related: T20261207-306853
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261207-514966: CI auto-RCA: scope and cost caps, evidence rule

## Problem

- **Type**: feature
- GitHub Agentic Workflows' CI Doctor and community write-ups advise limiting scope to a few failure types, capping cost per failure and requiring evidence (log lines) before an action.
- Compare with the persona's CI failure response and `/rca`; add a per-run cap and an evidence line if missing.
- Source report: `dev/docs/2026-12-08-ccxp-best-practice-research.md` (check the cited page again first; several features are research previews).
- Done looks like: a short written result (keep, adopt or drop) with a test or demo, and a follow-up implementation task if adopted.

## TLDR

- Result: **keep and extend** the persona's CI failure response; the gaps were a per-run cap, an evidence line in the job prompt and a visible signal when the per-turn cap skips a failure.
- Owner constraint (standing rule, quoted): "if you detect the CI failure, ... immediately started investigation and create new task, top it, and drive it right away." Caps and the evidence rule bound cost and require cited log lines; they add no consent question and never delay the immediate investigation, task, `/top` and `/drive`.
- Design came from the autopilot dispatch brief (owner constraints), so no separate design PR.

## Comparison (verified 2026-12-12)

- gh-aw CI Doctor (<https://github.github.com/gh-aw/gallery/ci-failure-investigation/>, read): read-only permissions, `timeout-minutes: 10` as its only cost limit, at most one issue or comment per investigation, requires failing job and step, first meaningful error, log excerpts, commit SHA and a confidence level; not labelled preview on that page.
- Community write-up (<https://dev.to/bgener/github-agentic-workflows-building-self-healing-ci-for-net-5f7f>, read): track cost per failed run, restrict to one or two failure types, require uploaded evidence before the workflow acts.
- Ours: per-turn cap exists (`ci-job-cap.sh`, default 6, unchanged); one job per run id exists; `/rca` step 3 already demands cited log lines or a just-run command. Missing: per-run fix cap, evidence line in the job prompt and task body, loud skip signal. Failure-type scope is deliberately not narrowed (red is red, owner 2026-11-20).

## Solution

- `ci-failures.sh prompt`: adds the evidence line (job, step, first meaningful error, SHA in the task body; `Unconfirmed` plus instrumentation task when unprovable; explicitly never a wait or a question) and the per-run cap (`CCXP_CI_RUN_FIX_CAP`, default 2 fix PRs, then `NEEDS INPUT` naming the PRs).
- `ci-failures.sh plan`: when failures exceed the per-turn cap, a stderr notice with the count; stdout (`dispatch`/`next` lines) is unchanged.
- `ci-failure.md` section, one persona sentence. Alternative rejected: a hard stop when no log evidence exists (would violate the owner's immediate-response rule).

## Test plan

- `tests/ci_failures.bats`: evidence line plus no-wait wording, per-run cap default and override and invalid fallback, cap notice present over the cap and absent under it.

## Done criteria

- Evidence line and no consent question in the prompt: `tests/ci_failures.bats` "prompt carries the evidence rule".
- Per-run cap with default and override: `tests/ci_failures.bats` "per-run cap".
- No silent skip: `tests/ci_failures.bats` "a capped failure is never silent"; existing `ci-job-cap.sh` tests unchanged and green.
- Persona and doc updated, persona under its size cap: `agent-pairing/ci-failure.md`, `agent-pairing/assets/ccxp-agent.md`, `tests/agent_pairing.bats`.

## Closed (2026-12-12)

- Shipped in the PR of branch `t20261207-514966-ci-caps-evidence`: `agent-pairing/scripts/ci-failures.sh`, `agent-pairing/ci-failure.md`, persona sentence, `tests/ci_failures.bats`.
- Result: keep and extend (see Solution). Verified by `bats tests/ci_failures.bats tests/ci_job_cap.bats tests/agent_pairing.bats tests/ci-triage.bats tests/persona_check.bats` (all green). Full `bats tests/` not run (can hang on gh-go/bus/terms tests).
- No follow-up task: adopted and implemented here.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written red first, then green
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats files run
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: pending
