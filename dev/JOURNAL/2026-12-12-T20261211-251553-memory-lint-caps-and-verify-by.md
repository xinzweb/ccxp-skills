---
status: Done
scheduled: 2026-12-07
estimation: 2
source: gap analysis of T20261021-337802 (problem 4)
related: [T20261021-337802]
description: automated check of memory size caps and per-memory verify-by dates
claimed_by:
claimed_role:
---

# T20261211-251553: Memory lint: size caps and verify-by dates

## TLDR

- New `memory-to-skill/scripts/memory-lint.sh` (report only) checks size caps, `verify_by:` dates and credential-looking text.
- `/memory-to-skill` runs it first (step 1b) and writes `verify_by:` on memories it saves.
- CI runs the repo-file part (`--no-memory --repo-root .`) so CLAUDE.md and guidelines caps are enforced.

## Context

- Related: T20261021-337802 (memory hygiene); caps live in `.claude/CLAUDE.md` Context Budget table.

## Root cause

- Caps and staleness were prose rules only; no script existed (verified: `memory-to-skill/scripts/` held only `find-memory-dir.sh`).

## Problem

- **Type**: feature
- Problem 4 of T20261021-337802: the CLAUDE.md caps (project 50 lines / 3 KB, memory files 100 lines / 5 KB) are only a rule; memory entries carry no verify-by date, so staleness is found only by a manual `/memory-to-skill` run.
- Verified on main: `memory-to-skill/scripts/` holds only `find-memory-dir.sh`; no lint script checks caps (`grep -rn "verify-by"` finds no implementation).

## Plan

- Add `memory-to-skill/scripts/memory-lint.sh`: reports files over cap, memory files lacking a `verify_by:` frontmatter line, and entries past it. Report only, never deletes.
- `/memory-to-skill` writes `verify_by:` on new memories and runs the lint first.
- Flag credential-looking text in memory files (same patterns the ledger refuses), masked in output.
- Optional: a session-start hint when the lint reports anything (owner decides if wanted).

- Alternatives rejected:
  - A session-start hook that always runs the lint: rejected for now, the owner decides if wanted (the optional plan item stays unbuilt).
  - Auto-deleting overdue memories: rejected, deletion needs the judgment in `/memory-to-skill` step 3.
  - Reusing `ledger-secret-like` by sourcing `hud/scripts/ledger.sh`: rejected, that file is large with side effects; the regex is copied with a pointer comment.

## Test plan

- [x] `bats tests/memory_lint.bats` (fixture memory dirs in a temp dir only)

## Repo file references

| File | Change |
|---|---|
| `memory-to-skill/scripts/memory-lint.sh` | new lint |
| `tests/memory_lint.bats` | new tests |
| `memory-to-skill/SKILL.md` | step 1b |
| `.github/workflows/repo-checks.yml` | `context-budget` job |

## Done criteria

- [x] The script exits non-zero on an over-cap, overdue or credential-bearing fixture: new bats file under `tests/`: `tests/memory_lint.bats` (cap, overdue, MISSING, SECRET tests), script `memory-to-skill/scripts/memory-lint.sh:1`.
- [x] `memory-to-skill/SKILL.md` documents the field and the lint step: `memory-to-skill/SKILL.md` step 1b.
- [x] CI enforces the repo caps: `.github/workflows/repo-checks.yml` job `context-budget`; passes on main (`tests/memory_lint.bats` last test).

## Closed (2026-12-12)

- Shipped in the PR carrying this journal move; evidence: `bats tests/memory_lint.bats` (10 tests pass), design-score 87, quality probe shellcheck clean.
- Met: lint script, bats, SKILL.md step 1b, CI `context-budget` job (passes on main).
- Not built: the optional session-start hint (owner decides if wanted).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, script and tests written together; tests run before commit
- Verification (`ccxp-skills:verification-before-completion`): yes, tests, skill-quality and score ratchets run
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no findings expected on docs/script review
