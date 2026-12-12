---
status: In Progress
scheduled: 2026-12-07
estimation: 2
source: gap analysis of T20261021-337802 (problem 4)
related: [T20261021-337802]
description: automated check of memory size caps and per-memory verify-by dates
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
---

# T20261211-251553: Memory lint: size caps and verify-by dates

## Problem

- **Type**: feature
- Problem 4 of T20261021-337802: the CLAUDE.md caps (project 50 lines / 3 KB, memory files 100 lines / 5 KB) are only a rule; memory entries carry no verify-by date, so staleness is found only by a manual `/memory-to-skill` run.
- Verified on main: `memory-to-skill/scripts/` holds only `find-memory-dir.sh`; no lint script checks caps (`grep -rn "verify-by"` finds no implementation).

## Plan

- Add `memory-to-skill/scripts/memory-lint.sh`: reports files over cap, memory files lacking a `verify_by:` frontmatter line, and entries past it. Report only, never deletes.
- `/memory-to-skill` writes `verify_by:` on new memories and runs the lint first.
- Flag credential-looking text in memory files (same patterns the ledger refuses), masked in output.
- Optional: a session-start hint when the lint reports anything (owner decides if wanted).

## Done criteria

- The script exits non-zero on an over-cap, overdue or credential-bearing fixture: new bats file under `tests/`.
- `memory-to-skill/SKILL.md` documents the field and the lint step.
