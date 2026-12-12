---
status: In Progress
estimation: 2
type: feature
source: result of spike T20261207-406741 (adopt in part), 2026-12-11
related: T20261207-406741, E2
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-297792: Ledger reconcile and HUD job state read from claude agents --json

## Problem

- Spike T20261207-406741 found that `state`, `name`, `id` and `waitingFor` of `--bg` jobs are native, while the dispatcher still hand-builds the `--alive` list for `ledger.sh reconcile` and the HUD shows only WORKING.
- Scope: add an additive reader (a new `ledger.sh reconcile --alive-from-agents`, or a helper script) that derives alive job numbers from `claude agents --json --all` names `j<N>-` with state `working|blocked`; keep rows with no native session alive on the dispatcher's own list.
- HUD: optional BLOCKED cell from native `state`/`waitingFor`. Existing commands and output stay unchanged.
- Fix the `failed` line in `agent-pairing/bg-jobs.md` (native state now).

## Done criteria

- [ ] New flag or helper covered by a bats test using `tests/fixtures/agents/claude-agents-all-sample.json`.
- [ ] Existing `tests/ledger.bats` and `tests/agent_pairing_jobs.bats` pass unchanged.
- [ ] `bg-jobs.md` and `hud-ledger.md` describe the native read.
