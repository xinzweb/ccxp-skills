---
status: Done
estimation: 1
source: this conversation, 2026-10-22 (user asked to verify `claude --bg` and teach ccxp-agent to dispatch detached jobs)
description: ccxp-agent dispatches long or risky jobs as detached `claude --bg` sessions through a launcher script
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261022-349299: ccxp-agent dispatches detached `claude --bg` jobs

## Problem

- In-process Agent-tool subagents die with the dispatcher session; long or risky jobs (builds, promotes, waits over ~10 minutes) need to survive a dispatcher restart.
- User ask: "verify your discovery, and then we need to incorporate those into our ccxp-agent, so the agent knows how to dispatch in background processes".
- Probes on `claude` 2.1.307 (see `agent-pairing/bg-jobs.md` Verified facts) confirmed `--bg` works from a Bash tool and survives the launcher, with these gotchas:
  - shell env is not inherited (only the settings `env` block)
  - a git root needs its own workspace trust
  - `--resume` with flags or on a live session starts an unsandboxed copy
  - `--add-dir` swallows a trailing prompt
- Done looks like:
  - `job-launch.sh`, `job-status.sh`, `job-resume.sh` under `agent-pairing/scripts/`, with BATS tests using a fake `claude` shim
  - persona section (about 25 lines) plus `agent-pairing/bg-jobs.md` runbook

## Closed (2026-12-11)

- Shipped earlier on main: commits 9edb19c, 681b031 (scripts `job-launch.sh`, `job-status.sh`, `job-resume.sh`, `tests/agent_pairing_jobs.bats`, `agent-pairing/bg-jobs.md`, persona section "Detached jobs" in `agent-pairing/assets/ccxp-agent.md:129`).
- Verified 2026-12-11 by reading code and running `bats tests/agent_pairing_jobs.bats` (all pass, fake `claude` shim; no real `--bg` session launched).
- Quality regression: none (no code changed in this close).

## Skills invoked

- TDD: no, docs-class close of already-shipped work
- Verification: yes, bats run on main before close
- Systematic debugging: no
- Receiving code review: no
