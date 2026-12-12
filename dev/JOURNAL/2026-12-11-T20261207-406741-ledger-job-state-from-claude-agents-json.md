---
status: Done
estimation: 1
type: spike
source: follow-up of T20261207-306853 (dev/docs/2026-12-08-ccxp-best-practice-research.md), 2026-12-08
related: T20261207-306853, E2
claimed_by:
claimed_role:
---

# T20261207-406741: Spike: ledger and HUD job state from claude agents --json

## Problem

- **Type**: spike
- Claude Code's `claude agents --json` is the supported read of background session state (agent view docs); ccxp keeps its own job rows in `hud/scripts/ledger.sh`.
- Question: which ledger fields can come from `claude agents --json` (state, name, id) and which must stay (task id, thread, owner question)?
- Also compare `job-launch.sh` and `job-status.sh` against native `claude --bg --name --agent`.
- Source report: `dev/docs/2026-12-08-ccxp-best-practice-research.md` (check the cited page again first; several features are research previews).
- Done looks like: a short written result (keep, adopt or drop) with a test or demo, and a follow-up implementation task if adopted.

## Result (2026-12-11): ADOPT in part, keep the rest

- **TLDR**
  - Adopt: live state, name and short id of `--bg` jobs come from `claude agents --json --all`; the ledger stops being the judge of "alive".
  - Keep: task id, thread, owner question, context, prompt, flags, resumed count, and every job the dispatcher runs as an in-session subagent (no native row).
  - Keep `job-launch.sh` (native flags are already used; the glue adds what native lacks). `job-status.sh` is already a thin native read: keep.
  - Follow-up: T20261211-297792 (implementation, staged).

### Verified facts (CLI 2.1.346 plus <https://code.claude.com/docs/en/agent-view>, research preview, fetched 2026-12-11)

- `claude agents --json` prints live sessions; `--all` adds completed background ones; `--cwd <path>` filters.
- Background entry: `id` (short), `sessionId`, `name`, `cwd`, `kind`, `startedAt` (ms), `state` (`working|blocked|done|failed|stopped`), `pid`/`status` (`busy|waiting|idle`) while alive, `waitingFor` when waiting (`permission prompt`, `input needed`, ...).
- Interactive entry: no `id`, no `state`, only `status`. Without `--all` a finished job is absent.
- Hooks `Notification` types `agent_needs_input` and `agent_completed` fire only while agent view is open (so not a headless wake).

### Field map

| Job field | Source | Why |
|---|---|---|
| alive / state (WORKING, BLOCKED, DONE, FAILED, STOPPED) | native `state` | the supported read; richer than ledger row existence |
| job number, title | `name` (`j<N>-<slug>`, set by `job-launch.sh`) | name is native; the number is our convention |
| short id, session id, start time | native `id`, `sessionId`, `startedAt` | no need to store |
| waiting reason | native `waitingFor` | lets the HUD show why a job is blocked |
| task id, thread, owner question | ledger | native has no such concept |
| context file, prompt path and hash, agent, flags, resumed | ledger | ccxp resume and briefing data |
| rows without a native session (in-session subagent jobs) | ledger | `claude agents` never lists them |

### Launcher compare

- Native `claude --bg --name --agent` is what `job-launch.sh` already calls. The script adds: default deny of push, PR and release commands with quoted-authorization grants; a 0600 settings file with env by name; a `Stop` hook marker; the trusted-workspace workaround; job dir and `job.json`. None exists natively: **keep**.
- `job-status.sh` is already a filter over `claude agents --json --all`: **keep**. `bg-jobs.md` says `failed` is derived from the final line; the docs now list `failed` as a native state (doc fix in the follow-up).

### Alternatives rejected

- Replace the ledger by agents --json: loses task id, thread, question and subagent rows.
- Parse `~/.claude/jobs/`: the docs say it is not a stable interface.

### Test and demo

- `tests/agents_json_spike.bats` with the sanitized fixture `tests/fixtures/agents/claude-agents-all-sample.json` (fake ids and names): native rows to state and id, an alive list derived from native state driving the existing `ledger.sh reconcile`, and the fields native lacks staying in the ledger. `ledger.sh` is unchanged.

## Done criteria

- [x] Written keep/adopt/drop with reasons: this section.
- [x] Test or demo using a fixture: `tests/agents_json_spike.bats` (3 tests, pass).
- [x] Follow-up filed because adopted: T20261211-297792.

## Closed (2026-12-11)

- Shipped in the spike PR (result, fixture, `tests/agents_json_spike.bats`); no live behavior changed.
- Met: keep/adopt/drop written (adopt in part), test with sanitized fixture passes.
- External or unverified: agent view is a research preview; field names may change (re-check when implementing).
- Follow-up filed: T20261211-297792 (staged at the front of the queue).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, spike (test-only addition)
- Verification (`ccxp-skills:verification-before-completion`): yes, bats run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: pending PR review
