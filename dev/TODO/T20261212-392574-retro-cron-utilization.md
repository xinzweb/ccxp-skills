---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: retro: script Phase 1 step 11's cron-utilization log loop
related: T20261211-274104 (survey), T20261212-366577 (sibling retro script, stale-escalations.sh), skill-conventions section 9
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-392574: retro: script Phase 1 step 11's cron-utilization log loop

## TLDR

- **Type**: chore
- **Problem**: `retro/SKILL.md` Phase 1 step 11 makes the model re-run a 10-line grep loop over `ccxp-*.log` every retro (`retro/SKILL.md:57-71`); it is deterministic and untested.
- **Solution**: port it to `retro/scripts/cron-utilization.sh <log-dir> [--since <date>]`, same output lines, bats fixtures for parity, SKILL.md step shortened to one call.

## Problem

- **Type**: chore
- Phase 1 step 11 is a log-grep loop (active minutes, max cost, tool calls, stop reason, preflight ratio per `ccxp-*.log`). Script it as `retro/scripts/cron-utilization.sh <log-dir> [--since]` with fixture logs in bats.
- Follow `skill-conventions` §9: script under `retro/scripts/`, bats cases in `tests/`, SKILL.md step shortened to one call, behaviour identical.
- Evidence (verified): the loop is the fenced block at `retro/SKILL.md:58-68`; no script or test mentions it (`grep -rn cron-utilization` hits only the task, queue and epic E2).
- Impact: a model re-derives the loop each week, and its `tr -d 'duration=s'` char-set idiom is easy to mangle; the `.log.gz` case ("gunzip as needed", `retro/SKILL.md:57`) has no code at all.

## Solution

- `retro/scripts/cron-utilization.sh <log-dir> [--since <YYYY-MM-DD|ISO timestamp>]`, sourceable, function-wrapped like `retro/scripts/stale-escalations.sh`.
  - One line per day, identical to today: `<YYYYMMDD> active=<N>min cost=$<X> tools=<N> stop=<reason|-> preflight=<fires>/<fires+idle>`.
  - Reads `ccxp-<YYYYMMDD>.log`, and `ccxp-<YYYYMMDD>.log.gz` through `gzip -dc` (the `.log` wins when both exist for a day); names not matching `ccxp-<8 digits>.log[.gz]` are skipped.
  - `--since` keeps days on or after the date (the first 10 characters, so `$SINCE_ISO` from `window.sh` works as is); without it, every day.
  - Exit 0 (no day in range prints nothing), 2 usage, 3 log dir missing or unreadable (SKILL.md reports "no cron logs reachable" and skips the cron rows).
- Stays in prose: finding the log dir (`crontab -l` / fallback) and the "n/a (pre-gate)" wording for `0/0`, both judgment around the script.
- Alternatives rejected:
  - Fold into `metrics.sh`: it is JSON over gh/git for the window; log files are another source and would couple its exit codes.
  - Emit JSON: the Phase 3 table is filled from these lines today; changing the shape breaks "behaviour identical".

## Root cause

- Not a defect: the loop was written inline in the skill (introduced with the retro cron rows, before §9 existed); nothing made it a script. Assumed, not re-verified by `git log -S`.

## Repo file references

| File | Change |
|---|---|
| `retro/scripts/cron-utilization.sh` | new |
| `tests/retro_cron_utilization.bats` | new, fixture logs under `$BATS_TEST_TMPDIR` |
| `retro/SKILL.md` step 11 | fenced loop replaced by one call |

## Test plan

- [ ] Unit (bats, fixture logs only): one day with several `DONE duration=` lines sums to rounded minutes; cost is the max of repeated cumulative `cost=$` values; `] TOOL ` lines counted; last `STOPPED reason=` wins, `-` when none; preflight `actionable/(actionable+idle)`.
- [ ] Unit: a pre-gate log (no PREFLIGHT lines) prints `preflight=0/0`; an empty log prints zeros and `stop=-`.
- [ ] Unit: `--since` filters by day (date and ISO timestamp forms), `.log.gz` is read, a stray file name is skipped, missing dir exits 3, bad flag exits 2.
- [ ] Local: `claude plugin validate .` and `skill_score.py retro` show no new warning; Markdown lint on the edited files.
- [ ] CI: all required checks green on the PR.

## Done criteria

- [ ] The script lands with bats cases (verify: `tests/retro_cron_utilization.bats`, all cases pass).
- [ ] The SKILL.md prose is replaced by a call and behaviour is identical (verify: `git diff` of `retro/SKILL.md` step 11; the parity cases in the bats file).
- [ ] No orphan script or missing-script flag (verify: `skill_score.py --coverage retro` clean).

## Closed

- Pending: filled in at close.

## Skills invoked

- Pending: filled in at close.
