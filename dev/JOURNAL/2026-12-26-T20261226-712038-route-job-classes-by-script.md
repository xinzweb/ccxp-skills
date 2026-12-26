---
status: Done
estimation: 1
source: owner request, 2026-12-26
description: Job classes get a lane (local, script, Claude) decided by script, not by reminder
type: feature
related: T20261224-145829
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-712038: Routing to the local lane decided by script

## TLDR

- A dispatch now names a job class from a short fixed list; `agent-pairing/scripts/job-route.py` holds the lane of each (local, script, Claude).
- In AMBER and RED `ledger.sh start` / `queue add` refuse (exit 4) a local-class job with no checked local try, a script-class job, and a job with no class.
- `local-job.py run --for <n> --checks <file>` is that one try; a lane that is busy or down counts, so no job waits long.
- The scorecard counts classes, tries, `--no-local` overrides and refusals; the HUD `LOCAL` row shows today's local share.

## Problem

- **Type**: feature (point 2 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- *Verified*: the local lane was used only when a model remembered it: 21 local jobs in all (19 done, 2 failed as not JSON), none since 2026-12-24 00:50, 2 judged in the scorecard.
- *Verified*: Claude jobs, 3 days to 2026-12-26: 9,485 sonnet calls, 1,838.7M cached reads, 12.0M output tokens.
- *Observed by the dispatcher*: the reminder was answered with `--no-local` nearly every time, also for jobs with parts that could go local.

## Context

- `hud/scripts/ledger.sh` `ledger-local-remind` printed a note at a dispatch and did nothing else.
- A local job saves only when it removes Claude turns: cost is turns times context.
- Standing decisions: on by default with one off switch; every local result checked; slow is fine in AMBER and RED; loopback only.

## Root cause

- Introduced by T20261223-204860 (the note), deliberate then: the lane was new and unmeasured. A note costs nothing to pass, so it does not route.

## Solution

- One table in `job-route.py`; the class words are `pick-model.sh`'s kinds plus `extract`, `picture`, `batch`, `ops`, `advice`.
- The gate runs only at a dispatch (`--agent`, `--class` or the prompt), never at a job's own start line.
- The try record is `<ledger>.tries/<n>.json`, written only by `local-job.py --for`; the gate asks that its kind equal the class.
- A try waits 120 s for the one slot; no slot, memory, server down or a refused config are written as `unavailable` and open the start.
- A Claude class needs no reason: a required reason would be the old reminder again. `--no-local` stays accepted there and is counted.
- Off: `"route": false` or `CCXP_ROUTE=0`; then the old note is back.
- Limit: the Agent call itself is not blocked, only the ledger row; the persona says to run `start` first in AMBER and RED.

Alternatives rejected:

- A free-text reason that opens a local class: it is what was waved through.
- Refusing in the `Agent` PreToolUse hook: the row and its class do not exist yet at that point, and a parse of job prompts is guesswork.
- Guessing the class from the prompt with a model: not a script's decision, and it costs a call per dispatch.

## Repo file references

| File | What |
|---|---|
| `agent-pairing/scripts/job-route.py` | table, gate, route log, scorecard lines |
| `agent-pairing/scripts/local-job.py` | `--for`, the `route` switch, `claude_today` |
| `hud/scripts/ledger.sh` | `--class`, the gate at `start` and `queue add` |
| `hud/model.ts` | the share in the `LOCAL` row |
| `tools/ledger-tools.ts` | `class`, `no_local` of `job_start` |

## Test plan

- `tests/job_route.bats`: refusals, the four try states, classes, GREEN, the off switch, the scorecard.
- `tests/local_job.bats`: `--for` writes passed, failed and unavailable; a usage error writes nothing.
- `claude plugin test .`: the share in the `LOCAL` row and the tool fields.

## Done criteria

- [x] A local-class start in AMBER without a try is refused and names the command: `tests/job_route.bats` first test.
- [x] With a checked try (pass or fail) it starts: `tests/job_route.bats` second test, `tests/local_job.bats` `--for` test.
- [x] GREEN and the off switch behave as before: `tests/job_route.bats` GREEN and off-switch tests.
- [x] The HUD cell has a unit test for the share: `hud/pure.test.ts` "local row: the share of the jobs that went local today".

## Closed (2026-12-26)

- Shipped in the PR that carries this file: the gate, the try (`--for`), the scorecard lines and the HUD share; all four done criteria checked above.
- Checks: the whole bats suite (5502 tests) run once: one failure from the runner's own `GH_CONFIG_DIR` (passes without it), two from the persona's byte cap, fixed and rerun; `claude plugin test .` 421 pass.
- Unverified: the gate in a live AMBER dispatch (first after the next release); the share it gives.
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe sums the touched files, and this change touches large ones (ledger.sh, local-job.py, pure.test.ts); the scripts gain no new shellcheck warning, the one new one was in a test and is fixed
- Weak: the `Agent` call itself is not blocked, only the ledger row; a dispatcher can still name a Claude class for work that could go local (the scorecard shows the classes).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - tests written together with the code
- Verification (`/check done`): yes - test runs above
- Diagnosing bugs (`/diagnose`): no - didn't get stuck
- Receiving code review: see the PR comments
