---
status: Done
estimation: 1
source: owner request, 2026-12-26
description: Every job brief tells the job to try the local model first for long output, file search and picture checks
type: feature
related: T20261224-145829
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-121247: First pass local inside every job brief

## TLDR

- One command, `agent-pairing/scripts/first-pass.py`: run, keep the whole output in a file, a script picks the failing lines, `--ask` has the local model answer, each quoted line is checked.
- The standing part of a job brief is printed by the job's own `ledger.sh start` line (every job runs it) and ends the autopilot dispatch prompt.
- On where the lane is set up; off with `"firstpass": false` or `CCXP_FIRSTPASS=0`; fails open to the file.

## Problem

- **Type**: feature (point 4 of 5 of the local-model plan)
- Owner, 2026-12-26: 「ccxp這裡 看 怎麼修改 儘量使用 本地模型」, then 「批」 to the five-point plan.
- Tool output read by Claude jobs over 3 days to 2026-12-26: about 10.4M tokens from shell commands and 2.1M from file reads; the main session added 1.5M from shell commands and 356 pictures.
- The reading-list scout (T20261224-145829) covers the start of a job only.

## Context

- A job brief is written by the dispatcher by hand (`agent-pairing/assets/ccxp-agent.md`, "Prompting jobs"), so no script holds its text. Two scripts run for every job: its own `ledger.sh start` line (`hud/scripts/ledger.sh`) and, under autopilot, `autopilot-state.sh dispatch-prompt`.
- The persona is 5 bytes under its cap (`tests/session_brief_hook.bats`), so new standing text cannot go there.
- The lane answers one job at a time; `local-job.py run --kind batch` already checks each quote against its file (`agent-pairing/scripts/local_direct.py`, `run_batch`).

## Root cause

- *Verified*: nothing between a command's output and the Claude job's context. The lane's kinds need a prompt, a folder and a check file, which costs a job more turns than reading the output does.
- *Verified*: the reminder added with the lane (T20261223-204860) speaks to the dispatcher, not to the job.

## Solution

- `first-pass.py run [--ask Q] [--pick RE] -- <command>` / `file <path>` / `brief`.
- Script first: output of at most 40 lines is printed whole; else failing and error lines plus the last 8. `--ask` sends at most 48 KB to a batch (wait 60 s, 150 s for the model) and keeps only answers whose quoted line stands in the full output.
- A wrapper hides its command from the PreToolUse hooks, so the plugin's Bash guards are asked about the command first, and publish or merge commands are refused.
- A credential-shaped string in the output keeps it out of the model and is masked in what is printed.
- Own scorecard kind `firstpass` (`local-job.py run --card-kind`); such a record is not counted in the HUD's share of jobs that went local.
- Alternatives rejected: a persona paragraph (at its byte cap, and a reminder is what was skipped); a PreToolUse hook that rewrites the Agent prompt (it would also have to allow the call, changing the permission flow); a PostToolUse hook that shortens output (the job could not ask a question, and every command would pay); teaching each guard the wrapper's syntax (three parsers to keep in step).

## Repo file references

| File | Change |
|---|---|
| `agent-pairing/scripts/first-pass.py` | new |
| `agent-pairing/scripts/local-job.py` | `firstpass` switch, `--card-kind`, HUD count, `on`/`reset firstpass` |
| `hud/scripts/ledger.sh` | `ledger-first-pass` on the job's own start line |
| `autopilot/scripts/autopilot-state.sh` | `ap-dispatch-prompt` ends with the part |
| `agent-pairing/local-lane.md`, `hud/scripts/ledger.md` | docs |
| `tests/first_pass.bats`, `tests/local_job.bats`, `tests/test_helper.bash` | tests |

## Test plan

- [x] `bats tests/first_pass.bats` (brief with and without the lane and the switch; run, --ask, fail open, guards, credential)
- [x] `bats -f card-kind tests/local_job.bats`
- [x] One run on a real 415 KB suite log with the local model: 3.5 KB out, the 3 failures found, 8 s with the model loaded

## Done criteria

- [x] The brief holds the part with the lane set up, and not without it or with the switch off: `tests/first_pass.bats` "a job's brief holds the part ..."
- [x] One command does run, keep, ask, check and fails open: `tests/first_pass.bats` "--ask: each answer carries a line ..." and "--ask fails open ..."
- [x] A wrapped command cannot slip past the guards: `tests/first_pass.bats` "what a guard or the publish rule refuses ..."

## Weak

- The line is checked, the answer is not; on output over 48 KB the model sees a part.
- A job that ignores the printed text reads as before. Nothing counts that.
- The user's own permission rules see `first-pass.py`, not the wrapped command.
- Saving is measured on one log, not over jobs.

## Closed (2026-12-26)

Done as designed. Checks: 1402 bats tests of the affected files and `claude plugin test .` (421) pass.

- Quality regression (shellcheck_info,max_fn_lines,file_loc): the probe sums the touched files (ledger.sh, local-job.py are large); the new script and test file add their own lines.
- Weak: as under "Weak" above.

## Skills invoked

- `ccxp-skills:drive`, `ccxp-skills:pr`
- TDD (`ccxp-skills:tdd`): no - tests written together with the code
