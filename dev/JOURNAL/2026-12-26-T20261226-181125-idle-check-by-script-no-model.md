---
status: Done
estimation: 1
source: owner request, 2026-12-26
description: The half-hour idle check runs as a script in one background command and wakes the model only on a finding
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-181125: Idle check by script: no model wake without a finding

## TLDR

- **Type**: feature (point 1 of 5 of the local-model plan).
- A shell watcher does the half-hour idle check and ends only with a finding, so an idle session makes no model call.
- On by default; `CCXP_IDLE_WATCH=0` brings the timed wake back.

## Problem

- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- Before this change the persona scheduled a `ScheduleWakeup` every 30 minutes that usually found nothing (`agent-pairing/idle-wake.md` on `2a22e8c0`).
  - *Measured* (3 days to 2026-12-26): about 3 calls with the whole context per wake, about 0.77M cached read tokens.
  - An idle day is about 37M, about a fifth of the main session's daily average.

## Context

- `agent-pairing/scripts/idle-wake.sh` already owned the opt-outs and the per-session state.
- The checks are scripts already: `ci-failures.sh plan`, `routine-due.sh list`, `usage-mode.sh`, `bus.sh status`, `alerts-due.sh check --peek`.
- *Verified*: a background Bash command keeps running across turns and re-invokes the model when it ends; a trial loop ran over 45 minutes on 2026-12-26.

## Solution

- New `agent-pairing/scripts/idle-watch.sh`: loops in the shell, ends with one line per finding.
- `idle-wake.sh plan` prints `watch <command>`, `schedule <seconds>` (old way) or nothing.
- Settled points:
  - One watcher a session: `watch.lock` holds its pid and the Claude Code process, each with its start time.
  - Reported runs and routines are kept in `watch-known`; a broken check is said once until it works again.
  - `/compact` leaves it running; a restart or a dead process is taken over; sleep is covered by wall-clock time.
  - Autopilot on or the check switched off: no new watcher, a running one waits.
  - Slack alerts need a model: only a session started with `--alerts` is woken for them, at `alerts_minutes`.
  - No HUD idle-wake cell exists, so the HUD is unchanged.
- Rejected:
  - A hook or a cron job: neither can wake this session with a finding without a model or a new service.
  - The local model reading the check output: the output is already structured, a script decides it.
  - Ending the watcher when autopilot starts: that costs one wake for nothing.

## Test plan

- `bats tests/idle_watch.bats tests/idle_wake.bats`
- A real pass with a scratch `CCXP_IDLE_DIR`: `idle-watch.sh run --once`, twice, then with one known id removed.

## Done criteria

- [x] No output without a finding: `tests/idle_watch.bats` "nothing new"; real second pass printed nothing.
- [x] One line for a finding, and again only when its id is removed: "a known run never wakes twice"; real run 51763619519.
- [x] Each branch has a test: finding, known run, dead lock, mode change, routine, broken gh, switch off (`tests/idle_watch.bats`).
- [x] One switch back to the old way: "plan: watch by default with --alerts passed on".
- [x] The persona and docs describe it: `tests/agent_pairing.bats` "Idle wake rule".

## Root cause

- Not a bug: the timed wake was the design of T20261120-105513, when cost per wake was not measured.

## Repo file references

| File | Role |
|---|---|
| `agent-pairing/scripts/idle-watch.sh` | the watcher |
| `agent-pairing/scripts/idle-wake.sh` | plan, switches, lock helpers |
| `agent-pairing/assets/ccxp-agent.md` | the persona's "Idle wake" |
| `agent-pairing/idle-wake.md` | the procedure |

## Closed (2026-12-26)

- Shipped in PR #874; not released, so sessions get it with the next plugin release and a persona refresh.
- Met: every done criterion above, by the named test or a real pass.
- Not yet seen: a live persona session driving the new `watch` line through a plugin release.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): one new script and the plan's second path; the added info notes are unfollowed `source` lines.
- Points 2 to 5 of the plan stay filed: T20261226-712038, T20261226-422790, T20261226-121247, T20261226-342115.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no; code-class, but the script was written before its tests
- Verification (`/check done`): yes, once before the PR
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, the skill is not installed here
