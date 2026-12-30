---
status: In Progress
estimation: 1
source: owner, 2026-12-30, on a six-point review of ccxp
type: bug
description: One command starts a job and refuses a missing part; hidden acceptance checks are kept where a job does not see them
claimed_by: cc1-9f320372:a836c1a790160d4f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-129241: One dispatch command, and hidden checks a job does not see

## TLDR

- **Type**: bug
- **Problem**: a job is started in many steps by hand, and a job can open the checks marked hidden.
- **Solution**: one command (`agent-pairing/scripts/dispatch.sh`) that refuses a missing part, the same check in the Agent hook, and sealed checks that job-facing output only counts.
- **Design approved in-conversation 2026-12-30** (owner: 「535 做」, do the first batch); no design PR.

## Problem

- The owner, 2026-12-30, on the review: 「535 做」 (do the first batch, points 1, 2, 4 and 5: it mends faults and does not change how ccxp is used). This task is points 1 and 2.
- Point 1, a job is started in many steps by hand (number, gate, brief, context file, checks, `ledger.sh start`, Agent call)
  - on 2026-12-30 two agents were started before their brief files existed
  - done: one command does the steps in order, refuses a missing part with one line, and the Agent hook refuses a numbered job that has no brief, no checks or no registration
- Point 2, hidden checks can be seen
  - `ledger.sh checks bind <n> --stdin` wrote the checks into `<profile>/ccxp-context/`, beside the brief (`agent-pairing/scripts/acceptance.py:567` at `b2532eeb`, verified); four jobs opened the file and saw the checks marked hidden (owner's report)
  - done: new checks files are kept elsewhere, job-facing output gives only the number of hidden checks, and a sub-agent's read of a checks file is refused

## Root cause

- The dispatch steps are prose in the persona (`agent-pairing/assets/ccxp-agent.md` "Writing a job prompt", "HUD job ledger"); no script checks that all were done (verified: `hooks/dop-hook.sh` at `b2532eeb` checked only the usage gate).
- Checks on stdin were written beside the briefs on purpose (T20261223-204860, introduced with `acceptance.py`): an oversight, the folder every job is told to read.
- `checks show` printed the whole binding with the file path, and run output printed hidden check ids.

## Solution

- `dispatch.sh`: validates every part before any write, then gate, number, `ledger.sh start` (or `queue add` when the gate is closed), checks bound, brief and context written; `pop`, `restart <n>`, `requeue <n>`.
- One brief template, `agent-pairing/assets/job-brief.md`, holds the fixed wording the dispatcher copied from old briefs; the persona keeps only what the goal must say.
- `dispatch-guard.sh`, called by `dop-hook.sh` after the gate: a numbered call needs a row, a non-empty brief and bound checks or a `--no-checks` reason (now kept on the row as `no_checks`).
  - let through: calls with `agent_id` (inside a sub-agent), `[#n]` helpers, no number, Explore, Plan, resumed, autopilot cycles (no brief by design), no ledger, any error
- Checks on stdin are sealed in `<profile>/state/ccxp-sealed/`; the binding says `sealed:<name>`; hidden checks print as `hidden-<k>`; old files keep working and are not named.
- `hooks/checks-guard.sh` (`Read|Grep|Glob|Bash`): refuses a sub-agent's call naming that folder, a checks file or `checks read`; `agent_id` is in the hook input only inside a sub-agent or teammate ([hooks reference](https://code.claude.com/docs/en/hooks.md), verified 2026-12-30).

### Alternatives rejected

- A hook that writes the brief itself at the Agent call: the hook cannot know the goal, and a failing hook must let the call through.
- Encrypting the checks: the job runs as the same user and could read the key; more code for the same accident protection.
- Refusing by `agent_type`: a main session started with `claude --agent` has it too, so the dispatcher would be refused.
- A second template per job kind: one template with few conditional blocks is enough.

## Repo file references

| File | Change |
|------|--------|
| `agent-pairing/scripts/dispatch.sh`, `assets/job-brief.md` | new: the command and the template |
| `agent-pairing/scripts/dispatch-guard.sh`, `hooks/dop-hook.sh` | new check on the Agent call |
| `agent-pairing/scripts/acceptance.py`, `hud/scripts/ledger.sh` | sealed folder, counts only, `checks read`, `no_checks` |
| `hooks/checks-guard.sh`, `hooks/hooks.json` | new sub-agent read guard |
| persona, `delivery.md`, `hud-ledger.md`, `job-prompt.md`, README | describe the one command and what the guard does not stop |

## Test plan

- [x] `bats tests/dispatch.bats`: each part missing or empty in turn, one complete dispatch, gate closed, pop, restart, requeue, detached
- [x] `bats tests/dispatch_guard.bats`: the refusals and every let-through case
- [x] `bats tests/checks_guard.bats`: sealed storage, outputs, old files, the hook's refusals and let-through cases
- [x] one trial in a throw-away profile folder with the real commands: every part missing in turn, one complete, one with the gate closed

## Done criteria

- One command starts a job and refuses a missing part with one line, nothing registered: `tests/dispatch.bats`.
- The Agent hook refuses a numbered job without brief, checks or registration, with one off switch: `tests/dispatch_guard.bats`.
- New checks are not in the context folder and job-facing output only counts hidden ones: `tests/checks_guard.bats`.
- A sub-agent's read of a checks file is refused and the main session's is not: `tests/checks_guard.bats`.
- The persona is shorter than its 38,738 byte cap: `tests/session_brief_hook.bats`.

## Closed

(filled at close)

## Skills invoked

(filled at close)
