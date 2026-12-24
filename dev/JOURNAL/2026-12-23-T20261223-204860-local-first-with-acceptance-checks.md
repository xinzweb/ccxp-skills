---
status: Done
scheduled: 2026-12-21
estimation: 5
source: owner, 2026-12-23 ("582 add it", then "acceptance test" verified by the ccxp-agent)
description: Per-job acceptance checks, the local model first in AMBER and RED, a queueing reminder and a scorecard of local results
type: feature
related: T20261223-166071, T20261218-385153, T20261223-185705
claimed_by:
claimed_role:
claimed_session:
---

# T20261223-204860: Local model first in AMBER and RED, proven by per-job acceptance checks

## TLDR

- **Type**: feature
- Each job can carry acceptance checks the dispatcher writes first; a hash binds them; `verify-delivery.sh` runs them; `unclear` is never a pass.
- In AMBER and RED the local model goes first, checked; only a result that fails goes to a Claude model.
- Local results are scored good or redone from those checks. Design approved in-conversation 2026-12-23.

## Problem

- Owner (2026-12-23): "for subagent, during the amber mode and red mode, i'd like you try local agent first, and evaluate their quality. if the result is not good, then retry with the CC models... make sense?" and "582 add it".
- Owner (2026-12-23): "let's prioritize the items to improve the ccxp to use the local agent more often and still using "acceptance test" verified by the ccxp-agent to ensure the subagent's work quality."
- Evidence: `verify-delivery.sh` checks delivery only (PR, branch, task), not whether the work is right (`agent-pairing/delivery.md:14`); quotes were checked by hand (75 of 75, then 326 kept and 19 thrown away).

## Context

- The lane: `agent-pairing/scripts/local-job.py:608` checks the form of an answer only.
- T20261218-385153 decided: the dispatcher verifies with a script, a failure goes back to the job, commands from a report face an allow-list.
- The persona is under a tested size cap (`tests/session_brief_hook.bats:89`).

## Root cause

- Introduced by design, not an oversight: `7c66f60e` and earlier give no place to say before a job what "done well" means.

## Solution

- **Acceptance checks** (PR 1): a JSON file per job, each check with `id`, `must` and one of `run` (read-only command, `exit`, `output`), `quotes` or `ask`; `hidden` keeps it out of the job prompt.
  - `ledger.sh checks bind` stores the hash beside the ledger; `start` and `queue add` take `--checks` / `--no-checks <why>` and remind when neither is there.
  - One entry point, `verify-delivery.sh`, with `agent-pairing/scripts/acceptance.py` behind it.
  - Commands: allow-list, no shell, time limit; on macOS inside `sandbox-exec` with no network and no writes; without that fence, programs that run repo code are `unclear`.
  - Failed: a Claude job gets it back once; a local job goes to a Claude model (RED: queued).
  - `local-job.py` kind `extract` checks quotes itself and tells the model to write 「」 inside a quote.
- **Local first** (PR 2): the rule in `local-lane.md` and one persona line; a reminder at queueing in AMBER and RED where the lane is configured.
- **Scorecard** (PR 2): good = every check passed at the first try; unchecked shows as unmarked; no question text, file names or titles.

## Alternatives rejected

- A second verifier job per delivery: costs a Claude job, and RED refuses it.
- Checks written by the job: a job marks its own work.
- A new entry script: T20261218-385153 keeps one.

## Repo file references

| File | Why |
|---|---|
| `agent-pairing/scripts/acceptance.py` | new: validate, bind, run |
| `agent-pairing/scripts/verify-delivery.sh` | entry point |
| `agent-pairing/scripts/local-job.py:608` | quotes check |
| `hud/scripts/ledger.sh:1721` | `--checks`, reminder |

## Test plan

- [x] `bats tests/acceptance.bats`: pass, FAIL, unclear, changed file, allow-list, fence, quotes, hidden.
- [x] `bats tests/local_job.bats tests/verify_delivery.bats tests/ledger_queue.bats`.

## Done criteria

- A changed checks file does not pass (`tests/acceptance.bats`).
- `unclear` never counts as a pass (`tests/acceptance.bats`).
- `extract` fails on a quote not in its source (`tests/local_job.bats`).
- Persona stays under its cap (`tests/session_brief_hook.bats:89`).

## Progress

- [x] PR 1: acceptance checks (all of `tests/*.bats` run locally)
- [x] PR 2: local first, reminder, scorecard

## Closed (2026-12-23)

- Shipped in PR #854 (acceptance checks) and PR #855 (local first, reminder, scorecard); no release.
- Verified: CI green on both, `tests/acceptance.bats`, the new cases in `tests/local_job.bats`, the persona cap.
- Not verified: a real local job with checks on this machine after an install; that needs a release.
- Claim and design landed with PR #854 rather than in PRs of their own, to save budget.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written beside the code, not loaded as a skill
- Verification (`/check done`): no, evidence from test runs and CI
- Diagnosing bugs (`/diagnose`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, findings fixed, one pushed back on PR #855
