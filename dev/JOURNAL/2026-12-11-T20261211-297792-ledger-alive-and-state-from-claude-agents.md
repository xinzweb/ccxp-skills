---
status: Done
estimation: 2
type: feature
source: result of spike T20261207-406741 (adopt in part), 2026-12-11
related: T20261207-406741, E2
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-297792: Ledger reconcile and HUD job state read from claude agents --json

## Problem

- Spike T20261207-406741 found that `state`, `name`, `id` and `waitingFor` of `--bg` jobs are native, while the dispatcher still hand-builds the `--alive` list for `ledger.sh reconcile` and the HUD shows only WORKING.
- Scope: add an additive reader (a new `ledger.sh reconcile --alive-from-agents`, or a helper script) that derives alive job numbers from `claude agents --json --all` names `j<N>-` with state `working|blocked`; keep rows with no native session alive on the dispatcher's own list.
- HUD: optional BLOCKED cell from native `state`/`waitingFor`. Existing commands and output stay unchanged.
- Fix the `failed` line in `agent-pairing/bg-jobs.md` (native state now).

## Done criteria

- [x] New flag or helper covered by a bats test using `tests/fixtures/agents/claude-agents-all-sample.json`: `tests/ledger_agents_alive.bats` (9 tests).
- [x] Existing `tests/ledger.bats` and `tests/agent_pairing_jobs.bats` pass unchanged.
- [x] `bg-jobs.md` and `hud-ledger.md` describe the native read.

## Closed (2026-12-11)

- Shipped: `ledger.sh reconcile --alive-from-agents` (alone or with `--alive`); native `working|blocked` `j<N>-` jobs only add alive numbers. Timeout `CCXP_AGENTS_TIMEOUT` (5 s), override `CCXP_AGENTS_JSON_FILE`. Missing, slow or bad read: today's output with `--alive` (stderr warning), exit 3 without it.
- Docs: `bg-jobs.md` (failed is a native state), `scripts/ledger.md`, `hud-ledger.md`, `hud/README.md`.
- Met: tests `tests/ledger_agents_alive.bats` pass; `tests/ledger.bats`, `tests/agent_pairing_jobs.bats` pass unchanged.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): ledger.sh is a 1400-line single-dispatch script; the 37-line addition lands inside the `reconcile` case of the existing `ledger()` function (max_fn_lines) and a new bats file counts as touched. Splitting ledger.sh is out of scope.
- Not built: the optional HUD BLOCKED cell from native `waitingFor` (task marks it optional; no follow-up filed).
- Design approved in-task (scope and done criteria were already in the file).

## Skills invoked

- TDD (`ccxp-skills:tdd`): tests written alongside, fixture-based
- Verification (`ccxp-skills:verification-before-completion`): yes, bats run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
