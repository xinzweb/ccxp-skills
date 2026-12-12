---
status: Done
scheduled: 2026-12-07
estimation: 2
source: gap analysis of T20261021-337802 (problem 2)
related: [T20261021-337802]
description: capture lessons as they happen and promote them through /memory-to-skill
claimed_by:
claimed_role:
---

# T20261211-135837: Dispatcher lesson capture trigger and promote step

## Problem

- **Type**: feature
- Problem 2 of T20261021-337802: lessons (stale plugin cache, `op` sessions invisible to agent shells, gh wrapper account choice with `--repo`, /tmp wiped by reboot, tokened URLs in comments, and similar) are written nowhere at the moment they are learned.
- Verified on main: `memory-to-skill/SKILL.md` runs only on request; `agent-pairing/decisions.md` logs owner rules only, not lessons; no `ledger.sh lesson` verb exists (`grep` of `hud/scripts/ledger.sh` verbs).

## Plan

- Job prompts add one line: a job that hit a surprise ends its report with `LESSON: <one line>` entries.
- The dispatcher appends each to a small lessons file next to the ledger (JSONL, one line each: date, repo, text, source job), never with secrets.
- `/memory-to-skill` and `/retro` Phase 1b read that file as an input and promote entries into a skill, doc or hook, then mark them promoted.

## Done criteria

- A lesson written by `ledger.sh` (or a sibling script) shows in the file and in `/memory-to-skill` dry-run output: tested in a new bats file.
- The persona and the job-prompt section name the `LESSON:` line: `agent-pairing/assets/ccxp-agent.md` "Writing a job prompt".

## Closed (2026-12-12)

- Shipped in the PR titled for T20261211-135837. New `hud/scripts/lessons.sh` (add, from-report, list, promote, file): JSONL `ccxp-lessons.jsonl` beside the ledger, mode 600, secrets and tokened URLs masked, instruction-like text refused (exit 3), dedupe, at most 5 per report. `ledger.sh` untouched.
- Done criteria: lesson shows in file and in the `lessons.sh list` input of `/memory-to-skill` step 2b and `/retro` Phase 1b (`tests/lessons.bats`, 7 tests); persona "Writing a job prompt" names `LESSON:` (`agent-pairing/assets/ccxp-agent.md`, plus `lessons.sh from-report` in the Bash carve-out list) and `agent-pairing/job-prompt.md` "Lesson line".
- The "Writing a job prompt" size cap in `tests/agent_pairing.bats` moved 2900 to 3100 for the one new bullet. Persona edits sit on different lines from open PR #287.
- Tests run: lessons, memory_to_skill, agent_pairing, persona_check (all green); full `bats tests/` not run (can hang).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the script
- Verification (`ccxp-skills:verification-before-completion`): tests and doc lint run fresh
- Diagnosing bugs: no
- Receiving code review: see PR
