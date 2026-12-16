---
status: In Progress
scheduled: 2026-12-14
estimation: 2
depends_on: [T20261215-208108]
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: one script prints what the release gate in upgrades.md section 7 needs
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261215-215382: release-checklist.sh: due deprecations, units since the last tag, release notes block

## TLDR

- **Type**: feature (code: one script plus bats)
- **Problem**: the release gate (D7) is read by hand from the registry and `git diff <tag> -- migrate/migrations`.
- **Solution**: `release-checklist.sh <version>` prints due rows, rows too early, `since: next` leftovers, new units with number check, and the notes block skeleton.

## Problem

- Release steps in `dev/guidelines.md` 5 and 6 name checks no script performs; T20261215-206625 D7.

## Solution

- Script under `migrate/scripts/` or a new `release/` helper dir (decide by where `tests/` and `skill-coverage` expect scripts; a skill with a SKILL.md owns it).
- Input: the version being cut; reads `dev/DEPRECATIONS.md`, `git tag`, `git diff <last-tag> -- migrate/migrations`; prints sections Due, Too early, Leftover `next`, Units added, and a Release notes skeleton (Deprecated, Removed, Migrations due, Owner steps after updating). Exit 1 on Leftover `next` or a due row not removed.
- Alternatives rejected: folding it into the registry lint (the lint runs in CI on every PR, this only runs at release time); generating the whole GitHub Release (the maintainer still writes prose).

## Test plan

- [ ] bats: fixture repo with tags, a due row, a too-early row, a leftover `next`, a unit with a wrong number; each is reported; clean repo exits 0.

## Done criteria

- [ ] `release-checklist.sh` exists and is covered by its bats file (`tests/release_checklist.bats`).
- [ ] `dev/guidelines.md` step 6 names the script instead of a manual read; `lint-docs.sh` passes on it.
- [ ] `upgrades.md` sections 7 and 10 name it.

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.
