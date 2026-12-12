---
status: In Progress
scheduled: 2026-12-07
estimation: 2
source: gap analysis of T20261021-337802 (problem 2)
related: [T20261021-337802]
description: capture lessons as they happen and promote them through /memory-to-skill
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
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
