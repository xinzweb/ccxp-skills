---
status: Open
estimation: 1
source: owner conversation, 2026-12-18 ("a new task to fix the missed-check gap")
description: Red nightly runs on the build-pipeline repo were found about 11 hours late because the dispatcher's checks run only inside an open session; add a durable check and fix routine placement
type: bug
tier: 1
---

# T20261218-284476: Fix the missed-check gap (red nightlies found about 11 hours late)

## Problem

- **Type**: bug
- **Incident (2026-12-18)**: two red runs on `synxdb-build-pipeline` main were found about 11 hours late.
  - Nightly Orchestrator run 50237106298, scheduled 06:05Z.
  - Build SynxDB run 50247171172, dispatched 07:19Z.
  - The dispatcher's per-turn checks (CI failures, `#slack-automation-alerts`, routines) run only while a session is open; there is no background watcher.
- **Dispatcher lapse**: it did not run the checks at the start of the owner's morning turn (the session had resumed after compaction).
- **Alerts marker (verified 2026-12-18)**: `~/.claude-work/ccxp-alerts/last-seen` holds `1796082253.000000`, a Slack ts of 2026-11-30 23:44Z (file dated Dec 1).
  - `last-check` is current (epoch 1797616300, 2026-12-18 17:51Z), so the check runs but the seen-marker has not advanced since Dec 1.
  - Cause UNKNOWN: either no new alerts were read, or the reader cannot advance the marker.
- **Routine placement (partly verified)**: state is per repo under `~/.claude-work/ccxp-routines/<repo>-<hash>/`.
  - `nightly-health` state exists under `synxdb-build-pipeline-*` (last 2026-12-01) and under `synxdb-team-*` (last 2026-12-15, which investigated a nightly), so "only under build-pipeline" is not right today.
  - Still UNKNOWN: whether a claim made from the `synxdb-team` session covers build-pipeline nightlies. `nightly-health` has `scope: any` in `ccxp-routines.yml`, so the routine may be once-per-day per repo, not per machine.
- **Config defect**: `~/.claude-work/ccxp-routines.yml` line 10, routine `support-queue` has `enabled: true` and no steps, so `routine-due.sh` warns and drops it.
- **Tooling gap**: the Slack tools available to the dispatcher cannot search channels, so it cannot find the alerts channel id by name (UNKNOWN: whether the id is configured anywhere).
- **Done looks like**: a red nightly on any watched repo reaches the owner within a bounded time (target to decide in Design) with no session open, and the per-turn check also runs after compaction or resume.

## Design options (decide in `/drive` Phase 2; recommendation last)

| Option | Cost | Failure it leaves |
|---|---|---|
| A. Run the checks on every turn, including the first turn after compaction or resume | Small: fix the trigger in the persona or session-brief hook | Still blind with no session open |
| B. Durable check outside sessions: GitHub Actions scheduled alert in the watched repo | A workflow per repo; alerts to Slack on a red scheduled or dispatched run | One workflow per repo; needs a Slack webhook secret, owner-held |
| C. Durable check outside sessions: a launchd job on the owner's machine | No repo changes; reuses `/nightly-check` | Machine must be awake; per-machine setup and `/migrate` unit |
| D. Fix routine placement so `nightly-health` covers every watched repo from any session repo | Edit routine state keying or `scope` handling | Does not help when no session is open |
| E. Fix the `support-queue` entry (add steps or remove it) and the alerts marker advance | Config edit plus a reader fix | None on its own; hygiene |

- Recommendation: A + B + E, then revisit D and C.
  - A closes the lapse that caused this incident at near-zero cost.
  - B is the only option that works with no session open and no machine awake; it is also the natural place for a Slack alert on red runs.
  - E removes the standing warning and the stale marker; D only after verifying the placement question above.
- Open for Phase 2: the alert latency target; where the Slack channel id comes from; whether B needs T20261001-319589 (bot-token Web API) first.

## Done criteria

- [ ] The UNKNOWN items above are resolved and recorded in this file (marker not advancing, routine claim coverage, channel id source).
- [ ] The per-turn checks run on the first turn after compaction or resume (test or documented hook proof).
- [ ] A durable scheduled check alerts on a red nightly or dispatched run with no session open (option B or C, as decided).
- [ ] `last-seen` advances when alerts are read; `support-queue` no longer produces a routine-due warning.
- [ ] Profile files are edited only by the shipped tooling or by the owner, never by hand in this task's filing PR.

## Test plan

- Replay the 2026-12-18 timeline: red run at 06:05Z with no session open; the alert reaches Slack within the target.
- Simulate a resumed-after-compaction session: the first turn runs the CI-failure, alerts and routine checks.
- `routine-due.sh` against the fixed config prints no warning; `last-seen` moves after an alert read.
